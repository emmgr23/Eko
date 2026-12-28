//
//  CommandesScript.swift
//  Eko
//
//  Les commandes du dictionnaire Eko.sdef (28/10), comme l'interface de
//  script d'Audio Hijack : AppleScript, JavaScript (JXA), osascript.
//  Exemple : tell application "Eko" to change setting "Volume" named "gainDB" to -6
//

import Foundation
import AppKit

/// Socle commun : erreur lisible, et accès à la session sur le fil principal
/// (AppleScript appelle les commandes sur le fil principal).
class CommandeEnki: NSScriptCommand {
    func echec(_ message: String) -> Any? {
        scriptErrorNumber = -10_000
        scriptErrorString = message
        return nil
    }

    var texteDirect: String? {
        (directParameter as? String)?.trimmingCharacters(in: .whitespaces).nilSiVide
    }

    @MainActor func noeud(_ titre: String) -> Noeud? {
        let s = Session.shared
        return s.graphe.noeuds.first { $0.nom.caseInsensitiveCompare(titre) == .orderedSame }
            ?? s.graphe.noeuds.first { $0.type.nom.caseInsensitiveCompare(titre) == .orderedSame }
    }

    @MainActor func profilExiste(_ nom: String) -> String? {
        Session.shared.profils.first { $0.caseInsensitiveCompare(nom) == .orderedSame }
    }
}

extension String {
    var nilSiVide: String? { isEmpty ? nil : self }
}

@objc(EnkiCommandeDemarrer) final class EnkiCommandeDemarrer: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated {
            let s = Session.shared
            if let nom = texteDirect {
                guard let p = profilExiste(nom) else { return echec("No profile named “\(nom)”.") }
                if p == s.profilActif { if !s.enMarche { s.demarrer() } } else { s.demarrerArrierePlan(p) }
            } else if !s.enMarche { s.demarrer() }
            Journal.shared.log("Script : start \(texteDirect ?? "(fenêtre)")")
            return s.resumeEtat
        }
    }
}

@objc(EnkiCommandeArreter) final class EnkiCommandeArreter: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated {
            let s = Session.shared
            if let nom = texteDirect {
                guard let p = profilExiste(nom) else { return echec("No profile named “\(nom)”.") }
                if p == s.profilActif { s.arreter() } else { s.arreterArrierePlan(p) }
            } else { s.arreter() }
            Journal.shared.log("Script : stop \(texteDirect ?? "(fenêtre)")")
            return s.resumeEtat
        }
    }
}

@objc(EnkiCommandeOuvrir) final class EnkiCommandeOuvrir: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated {
            guard let nom = texteDirect, let p = profilExiste(nom) else { return echec("No profile named “\(texteDirect ?? "")”.") }
            Session.shared.choisirProfil(p)
            return Session.shared.resumeEtat
        }
    }
}

@objc(EnkiCommandeProfils) final class EnkiCommandeProfils: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        // La liste passe en [String] (Sendable), puis devient NSArray hors
        // de la fermeture : NSArray n'est pas Sendable (avertissement du 29/10).
        let profils = MainActor.assumeIsolated { Session.shared.profils }
        return profils as NSArray
    }
}

@objc(EnkiCommandeEnMarche) final class EnkiCommandeEnMarche: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        let noms = MainActor.assumeIsolated {
            let s = Session.shared
            return (s.enMarche ? [s.profilActif] : []) + s.enArrierePlan.keys.sorted()
        }
        return noms as NSArray
    }
}

@objc(EnkiCommandeEtat) final class EnkiCommandeEtat: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { Session.shared.resumeEtat }
    }
}

@objc(EnkiCommandeBlocs) final class EnkiCommandeBlocs: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        let noms = MainActor.assumeIsolated { Session.shared.graphe.noeuds.map(\.nom) }
        return noms as NSArray
    }
}

@objc(EnkiCommandeNiveau) final class EnkiCommandeNiveau: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated {
            let s = Session.shared
            let (g, d): (Float, Float)
            if let titre = texteDirect {
                guard let n = noeud(titre) else { return echec("No block named “\(titre)”.") }
                (g, d) = s.niveauBloc(n.id)
            } else {
                (g, d) = s.niveauProfil(s.profilActif)
            }
            // dBFS au dixième, -120 pour le silence (en dessous du bruit d'un fichier 24 bits).
            func db(_ v: Float) -> Double { v > 1e-6 ? (20 * log10(Double(v)) * 10).rounded() / 10 : -120 }
            return [db(g), db(d)] as NSArray
        }
    }
}

@objc(EnkiCommandeReglages) final class EnkiCommandeReglages: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated {
            guard let titre = texteDirect, let n = noeud(titre) else { return echec("No block named “\(texteDirect ?? "")”.") }
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let d = try? e.encode(n.reglages), let t = String(data: d, encoding: .utf8) else { return echec("Settings unreadable.") }
            return t
        }
    }
}

@objc(EnkiCommandeChanger) final class EnkiCommandeChanger: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated {
            guard let titre = texteDirect, let n = noeud(titre) else { return echec("No block named “\(texteDirect ?? "")”.") }
            guard let cle = evaluatedArguments?["nom"] as? String, let brute = evaluatedArguments?["valeur"] else {
                return echec("Give a setting name and a value: change setting \"\(titre)\" named \"gainDB\" to -6.")
            }
            let valeur = Self.valeur(brute)
            switch Self.changer(n.reglages, cle: cle, valeur: valeur) {
            case .success(let r):
                Session.shared.modifier(n.id) { $0 = r }
                let texte = (valeur as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() ? ($0.boolValue ? "true" : "false") : $0.stringValue } ?? "\(valeur)"
                Journal.shared.log("Script : « \(n.nom) » \(cle) = \(texte)")
                return texte
            case .failure(let e):
                return echec(e.message)
            }
        }
    }

    struct Refus: Error { let message: String }

    /// Le paramètre « to » est de type quelconque : AppleScript le livre en
    /// descripteur brut (mesuré le 28/10 : 'utxt' pour un texte). On le
    /// ramène à un nombre, un booléen ou un texte.
    static func valeur(_ x: Any) -> Any {
        guard let d = x as? NSAppleEventDescriptor else { return x }
        switch d.descriptorType {
        case typeTrue, typeFalse, typeBoolean: return NSNumber(value: d.booleanValue)
        case typeSInt16, typeSInt32, typeSInt64, typeUInt32, typeIEEE32BitFloatingPoint, typeIEEE64BitFloatingPoint:
            return NSNumber(value: d.doubleValue)
        default: return d.stringValue ?? ""
        }
    }

    /// Change une clé des réglages en passant par leur forme JSON : toutes
    /// les clés numériques, booléennes et textuelles, sans liste à tenir.
    static func changer(_ r: Reglages, cle: String, valeur: Any) -> Result<Reglages, Refus> {
        guard let d = try? JSONEncoder().encode(r),
              var dico = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return .failure(Refus(message: "Settings unreadable.")) }
        guard let ancien = dico[cle] else {
            return .failure(Refus(message: "Unknown setting “\(cle)”. “block settings” lists the names."))
        }
        let nouveau: Any
        switch (ancien, valeur) {
        case (is String, let v): nouveau = "\(v)"
        case (let a as NSNumber, let v as NSNumber):
            // Un booléen JSON reste un booléen ; un nombre reste un nombre.
            nouveau = CFGetTypeID(a) == CFBooleanGetTypeID() ? NSNumber(value: v.boolValue) : v
        case (let a as NSNumber, let v as String):
            if CFGetTypeID(a) == CFBooleanGetTypeID() { nouveau = NSNumber(value: ["true", "yes", "vrai", "oui", "1"].contains(v.lowercased())) }
            else if let x = Double(v.replacingOccurrences(of: ",", with: ".")) { nouveau = NSNumber(value: x) }
            else { return .failure(Refus(message: "“\(cle)” needs a number.")) }
        default:
            return .failure(Refus(message: "“\(cle)” can't be changed by script (it is a list or a group)."))
        }
        dico[cle] = nouveau
        guard let d2 = try? JSONSerialization.data(withJSONObject: dico),
              let r2 = try? JSONDecoder().decode(Reglages.self, from: d2) else {
            return .failure(Refus(message: "The value \(valeur) doesn't fit “\(cle)”."))
        }
        return .success(r2)
    }
}

@objc(EnkiCommandeNouveauFichier) final class EnkiCommandeNouveauFichier: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { NSNumber(value: Session.shared.couperEnregistreurs()) }
    }
}

@objc(EnkiCommandePause) final class EnkiCommandePause: CommandeEnki {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated {
            let p = (evaluatedArguments?["pause"] as? NSNumber)?.boolValue
            return NSNumber(value: Session.shared.pauseEnregistreurs(p))
        }
    }
}
