//
//  CommandesPilotage.swift
//  Eko
//
//  Ce que l'interface de pilotage sait faire (29/10). Chaque commande se
//  décrit elle-même (nom, paramètres, version d'apparition) : un client la
//  découvre avec « api.describe », sans documentation à tenir à côté. Un
//  plugin pourra ajouter les siennes avec ServeurPilotage.enregistrer.
//  Les noms sont en anglais : c'est l'interface que des développeurs du
//  monde entier liront.
//

import Foundation
import AppKit

/// Erreur rendue au client : un code stable pour le code, un message lisible.
nonisolated struct ErreurPilotage: Error, Sendable, Equatable {
    let code: String
    let message: String

    static func manque(_ nom: String) -> ErreurPilotage { .init(code: "missing_param", message: "Missing parameter “\(nom)”.") }
    static func introuvable(_ quoi: String) -> ErreurPilotage { .init(code: "not_found", message: "\(quoi) not found.") }
    static func invalide(_ message: String) -> ErreurPilotage { .init(code: "invalid_value", message: message) }
}

nonisolated struct ParametrePilotage: Sendable {
    let nom: String
    /// string, number, boolean, object, any.
    let type: String
    let requis: Bool
    let description: String

    var json: JSON { ["name": .texte(nom), "type": .texte(type), "required": .bool(requis), "description": .texte(description)] }
}

struct CommandePilotage {
    let nom: String
    let description: String
    var parametres: [ParametrePilotage] = []
    /// Version de l'API où la commande est apparue.
    var depuis = 1
    let executer: @MainActor (JSON) throws -> JSON

    var json: JSON {
        ["name": .texte(nom), "description": .texte(description), "since": .nombre(Double(depuis)),
         "params": .liste(parametres.map(\.json))]
    }
}

/// Les événements qu'un client peut suivre (« events.subscribe »).
nonisolated struct EvenementPilotage: Sendable {
    let nom: String
    let description: String
    var json: JSON { ["name": .texte(nom), "description": .texte(description)] }
}

enum CommandesPilotage {
    static let evenements: [EvenementPilotage] = [
        .init(nom: "session.state", description: "Window profile, running or not, starting, profiles running in the background. Sent on subscribe, then on every change."),
        .init(nom: "profiles.changed", description: "The list of profiles. Sent on subscribe, then when a profile is added, renamed or removed."),
        .init(nom: "blocks.changed", description: "Blocks of the window profile whose settings changed (from Eko, a script or another client), with their settings."),
        .init(nom: "recorders.state", description: "Recorders of the window profile: how many run, how many are paused. Sent on subscribe, then on every change."),
        .init(nom: "levels", description: "Output level of the window profile in dBFS, left and right, 10 times per second while it runs."),
    ]

    @MainActor static var toutes: [CommandePilotage] {
        [
            CommandePilotage(nom: "api.describe", description: "Lists every command and event, with their parameters.") { _ in
                let s = ServeurPilotage.shared
                return ["version": .nombre(Double(ServeurPilotage.version)),
                        "commands": .liste(s.commandes.values.sorted { $0.nom < $1.nom }.map(\.json)),
                        "events": .liste(evenements.map(\.json)),
                        "media": .liste(Media.connues.map { .texte($0.rawValue) })]
            },
            CommandePilotage(nom: "api.echo", description: "Sends back its parameters. For testing a connection.") { p in p },

            CommandePilotage(nom: "events.subscribe", description: "Follows events. Patterns: an exact name, a prefix ending with “*”, or “*” for all.",
                             parametres: [.init(nom: "events", type: "array", requis: true, description: "Event names or patterns, e.g. [\"session.*\"].")]) { _ in
                // Traitée par le serveur, qui connaît le client ; ici pour api.describe.
                .nul
            },
            CommandePilotage(nom: "events.unsubscribe", description: "Stops following events. Without “events”, stops all.",
                             parametres: [.init(nom: "events", type: "array", requis: false, description: "Patterns given to events.subscribe.")]) { _ in .nul },

            CommandePilotage(nom: "session.state", description: "State of the window profile and of the profiles running in the background.") { _ in etatSession() },
            CommandePilotage(nom: "session.start", description: "Starts the window profile, or another profile in the background.",
                             parametres: [.init(nom: "profile", type: "string", requis: false, description: "Profile name. Default: the window profile.")]) { p in
                let s = Session.shared
                if let nom = try profil(p, requis: false) {
                    if nom == s.profilActif { if !s.enMarche { s.demarrer() } } else { s.demarrerArrierePlan(nom) }
                } else if !s.enMarche { s.demarrer() }
                return etatSession()
            },
            CommandePilotage(nom: "session.stop", description: "Stops the window profile, or a profile running in the background.",
                             parametres: [.init(nom: "profile", type: "string", requis: false, description: "Profile name. Default: the window profile.")]) { p in
                let s = Session.shared
                if let nom = try profil(p, requis: false), nom != s.profilActif { s.arreterArrierePlan(nom) } else { s.arreter() }
                return etatSession()
            },
            CommandePilotage(nom: "session.toggle", description: "Starts the window profile if stopped, stops it if running.") { _ in
                Session.shared.basculer()
                return etatSession()
            },

            CommandePilotage(nom: "profiles.list", description: "Every profile, with whether it runs and where.") { _ in listeProfils() },
            CommandePilotage(nom: "profiles.open", description: "Opens a profile in the window.",
                             parametres: [.init(nom: "name", type: "string", requis: true, description: "Profile name.")]) { p in
                guard let nom = try profil(p, cle: "name", requis: true) else { throw ErreurPilotage.manque("name") }
                Session.shared.choisirProfil(nom)
                return etatSession()
            },

            CommandePilotage(nom: "blocks.list", description: "The blocks of the window profile: id, name, type, inputs and output.") { _ in
                .liste(Session.shared.graphe.noeuds.map(bloc))
            },
            CommandePilotage(nom: "blocks.settings", description: "Every setting of a block, as JSON.",
                             parametres: [.init(nom: "block", type: "string", requis: true, description: "Block id or name.")]) { p in
                JSON.depuis(try noeud(p).reglages)
            },
            CommandePilotage(nom: "blocks.set", description: "Changes one setting of a block, live. Numbers, booleans and texts.",
                             parametres: [.init(nom: "block", type: "string", requis: true, description: "Block id or name."),
                                          .init(nom: "key", type: "string", requis: true, description: "Setting name, as given by blocks.settings."),
                                          .init(nom: "value", type: "any", requis: true, description: "New value.")]) { p in
                let n = try noeud(p)
                guard let cle = p["key"]?.texte else { throw ErreurPilotage.manque("key") }
                guard let valeur = p["value"], valeur != .nul else { throw ErreurPilotage.manque("value") }
                switch EnkiCommandeChanger.changer(n.reglages, cle: cle, valeur: valeur.foundation) {
                case .success(let r):
                    Session.shared.modifier(n.id) { $0 = r }
                    Journal.shared.log("Pilotage : « \(n.nom) » \(cle) = \(valeur.chaine)")
                    return JSON.depuis(r)[cle] ?? .nul
                case .failure(let e):
                    throw ErreurPilotage.invalide(e.message)
                }
            },
            CommandePilotage(nom: "blocks.level", description: "Level in dBFS, left and right, of a block or of the window profile. -120 is silence.",
                             parametres: [.init(nom: "block", type: "string", requis: false, description: "Block id or name. Default: the whole profile.")]) { p in
                let s = Session.shared
                let (g, d) = p["block"] == nil ? s.niveauProfil(s.profilActif) : s.niveauBloc(try noeud(p).id)
                return ["left": .nombre(dB(g)), "right": .nombre(dB(d))]
            },

            CommandePilotage(nom: "recorders.split", description: "Every recorder of the window profile starts a new file. Returns how many did.") { _ in
                .nombre(Double(Session.shared.couperEnregistreurs()))
            },
            CommandePilotage(nom: "recorders.pause", description: "Pauses or resumes the recorders. Without “paused”, toggles.",
                             parametres: [.init(nom: "paused", type: "boolean", requis: false, description: "true to pause, false to resume.")]) { p in
                .nombre(Double(Session.shared.pauseEnregistreurs(p["paused"]?.bool)))
            },

            CommandePilotage(nom: "recorders.state", description: "How many recorders of the window profile run, and how many are paused.") { _ in
                etatEnregistreurs()
            },
            CommandePilotage(nom: "sounds.play", description: "Plays a sound of a Sound Board block, or stops it if it is playing. The session must be running.",
                             parametres: [.init(nom: "block", type: "string", requis: false, description: "Sound Board block id or name; the first Sound Board if empty."),
                                          .init(nom: "sound", type: "number", requis: true, description: "1 to 8, or the sound's name in text.")]) { p in
                let g = Session.shared.graphe
                let n: Noeud
                if let b = p["block"]?.texte, !b.isEmpty { n = try noeud(p, type: .tableSons) }
                else if let premier = g.noeuds.first(where: { $0.type == .tableSons }) { n = premier }
                else { throw ErreurPilotage.introuvable("Sound Board block") }
                let k: Int
                if let v = p["sound"]?.nombre, v >= 1, v <= Double(TableSons.nombre) { k = Int(v) - 1 }
                else if let t = p["sound"]?.texte, let i = n.reglages.sonsNoms.firstIndex(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { k = i }
                else { throw ErreurPilotage.manque("sound") }
                guard Session.shared.jouerSon(n.id, k) else { throw ErreurPilotage.invalide("The session is stopped, or “\(n.nom)” is not connected to an output.") }
                return ["sound": .nombre(Double(k + 1))]
            },
            CommandePilotage(nom: "modules.types", description: "Every module type of this version: identifier, name, family, inputs and output.") { _ in
                .liste(TypeModule.allCases.map { t in
                    ["type": .texte(t.rawValue), "name": .texte(t.nom), "family": .texte(t.famille.cleAPI), "tab": .texte(t.onglet.rawValue),
                     "inputs": .liste((0..<t.nombreEntrees).map { .texte(t.mediaEntree($0).rawValue) }),
                     "output": t.mediaSortie.map { .texte($0.rawValue) } ?? .nul]
                })
            },
        ]
    }

    // MARK: Aides

    /// dBFS au dixième, -120 pour le silence (sous le bruit d'un fichier 24 bits).
    static func dB(_ v: Float) -> Double { v > 1e-6 ? (20 * log10(Double(v)) * 10).rounded() / 10 : -120 }

    @MainActor static func etatSession() -> JSON {
        let s = Session.shared
        return ["profile": .texte(s.profilActif), "running": .bool(s.enMarche), "starting": .bool(s.demarrageEnCours),
                "background": .liste(s.enArrierePlan.keys.sorted().map { .texte($0) })]
    }

    @MainActor static func etatEnregistreurs() -> JSON {
        let (actifs, enPause) = Session.shared.etatEnregistreurs()
        return ["active": .nombre(Double(actifs)), "paused": .nombre(Double(enPause))]
    }

    @MainActor static func listeProfils() -> JSON {
        let s = Session.shared
        return .liste(s.profils.map { nom in
            let ouvert = nom == s.profilActif
            return ["name": .texte(nom), "window": .bool(ouvert),
                    "running": .bool(ouvert ? s.enMarche : s.enArrierePlan[nom] != nil)]
        })
    }

    @MainActor static func bloc(_ n: Noeud) -> JSON {
        ["id": .texte(n.id.uuidString), "name": .texte(n.nom), "type": .texte(n.type.rawValue),
         "inputs": .liste((0..<n.type.nombreEntrees).map { .texte(n.type.mediaEntree($0).rawValue) }),
         "output": n.type.mediaSortie.map { .texte($0.rawValue) } ?? .nul]
    }

    /// Profil nommé dans les paramètres, sans tenir compte des majuscules.
    @MainActor static func profil(_ p: JSON, cle: String = "profile", requis: Bool) throws -> String? {
        guard let nom = p[cle]?.texte, !nom.isEmpty else {
            if requis { throw ErreurPilotage.manque(cle) }
            return nil
        }
        guard let trouve = Session.shared.profils.first(where: { $0.caseInsensitiveCompare(nom) == .orderedSame }) else {
            throw ErreurPilotage.introuvable("Profile “\(nom)”")
        }
        return trouve
    }

    /// Bloc désigné par son identifiant, son nom, ou le nom de son type.
    @MainActor static func noeud(_ p: JSON) throws -> Noeud {
        guard let cle = p["block"]?.texte, !cle.isEmpty else { throw ErreurPilotage.manque("block") }
        let g = Session.shared.graphe
        if let id = UUID(uuidString: cle), let n = g.noeud(id) { return n }
        if let n = g.noeuds.first(where: { $0.nom.caseInsensitiveCompare(cle) == .orderedSame })
            ?? g.noeuds.first(where: { $0.type.nom.caseInsensitiveCompare(cle) == .orderedSame }) { return n }
        throw ErreurPilotage.introuvable("Block “\(cle)”")
    }

    @MainActor static func noeud(_ p: JSON, type: TypeModule) throws -> Noeud {
        let n = try noeud(p)
        guard n.type == type else { throw ErreurPilotage.invalide("“\(n.nom)” is not a \(type.nom) block.") }
        return n
    }

    /// « session.* » suit session.state ; « * » suit tout ; sinon le nom exact.
    nonisolated static func correspond(_ motif: String, _ evenement: String) -> Bool {
        if motif == "*" { return true }
        if motif.hasSuffix("*") { return evenement.hasPrefix(String(motif.dropLast())) }
        return motif == evenement
    }
}

extension Categorie {
    /// Identifiant stable pour l'interface de pilotage, indépendant de la langue.
    var cleAPI: String {
        switch self {
        case .sources: "sources"
        case .effets: "effects"
        case .mesure: "metering"
        case .routage: "routing"
        case .plugins: "plugins"
        case .sorties: "outputs"
        }
    }
}
