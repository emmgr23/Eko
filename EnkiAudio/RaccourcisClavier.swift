//
//  RaccourcisClavier.swift
//  Eko
//
//  Raccourcis clavier globaux : ils marchent même quand Eko est en
//  arrière-plan. Inscrits auprès de macOS par RegisterEventHotKey, qui ne
//  demande aucune autorisation d'accessibilité.
//

import SwiftUI
import AppKit
import Carbon.HIToolbox
import Observation

enum ActionClavier: String, CaseIterable, Codable, Identifiable {
    // Nouvelle action : à ajouter à la fin, les numéros donnés à macOS ne changent pas.
    // (La capture, ajoutée le 15/11, est retirée le 24/11 avec la vidéo.)
    case ouvrir, session, profilSuivant, tsPause, tsReculer, tsAvancer, tsDirect
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .ouvrir: L("Bring Eko forward", "Afficher Eko")
        case .session: L("Start or stop the session", "Démarrer ou arrêter la session")
        case .profilSuivant: L("Next profile", "Profil suivant")
        case .tsPause: L("Pause or resume", "Pause ou reprise")
        case .tsReculer: L("Jump back 10 seconds", "Reculer de 10 secondes")
        case .tsAvancer: L("Jump forward 10 seconds", "Avancer de 10 secondes")
        case .tsDirect: L("Jump to live", "Revenir au direct")
        }
    }
    /// Pour le journal, qui reste en français quelle que soit la langue.
    var nomJournal: String {
        switch self {
        case .ouvrir: "Afficher Eko"
        case .session: "Démarrer ou arrêter la session"
        case .profilSuivant: "Profil suivant"
        case .tsPause: "Time Shift, pause ou reprise"
        case .tsReculer: "Time Shift, reculer de 10 s"
        case .tsAvancer: "Time Shift, avancer de 10 s"
        case .tsDirect: "Time Shift, retour au direct"
        }
    }
    var estTimeShift: Bool { [.tsPause, .tsReculer, .tsAvancer, .tsDirect].contains(self) }
    /// Numéro donné à macOS, retrouvé dans l'événement reçu.
    var numero: UInt32 { UInt32(Self.allCases.firstIndex(of: self)! + 1) }
}

/// Touche et modificateurs (au format Carbon), avec leur écriture lisible.
struct Combinaison: Codable, Equatable {
    var touche: UInt32
    var modificateurs: UInt32
    var affichage: String

    /// Depuis un appui reçu par AppKit.
    init?(_ e: NSEvent) {
        let m = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let fonction = Self.touchesFonction[e.keyCode] != nil
        // Sans ⌘, ⌥ ou ⌃, une touche ordinaire volerait la frappe à toutes
        // les apps : seules les touches de fonction en sont dispensées.
        guard fonction || !m.intersection([.command, .option, .control]).isEmpty else { return nil }
        touche = UInt32(e.keyCode)
        var c: UInt32 = 0
        if m.contains(.command) { c |= UInt32(cmdKey) }
        if m.contains(.option) { c |= UInt32(optionKey) }
        if m.contains(.control) { c |= UInt32(controlKey) }
        if m.contains(.shift) { c |= UInt32(shiftKey) }
        modificateurs = c
        var texte = ""
        if m.contains(.control) { texte += "⌃" }
        if m.contains(.option) { texte += "⌥" }
        if m.contains(.shift) { texte += "⇧" }
        if m.contains(.command) { texte += "⌘" }
        texte += Self.touchesFonction[e.keyCode] ?? Self.touchesNommees[e.keyCode]
            ?? (e.charactersIgnoringModifiers ?? "?").uppercased()
        affichage = texte
    }

    init(touche: UInt32, modificateurs: UInt32, affichage: String) {
        self.touche = touche; self.modificateurs = modificateurs; self.affichage = affichage
    }

    static let touchesFonction: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19",
    ]
    static let touchesNommees: [UInt16: String] = [
        49: "Espace", 36: "↩", 48: "⇥", 123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
    ]
}

@Observable
final class RaccourcisClavier {
    static let shared = RaccourcisClavier()
    /// « Eko » en quatre caractères : signature de nos raccourcis.
    private static let signature: OSType = 0x456E_6B69

    private(set) var combinaisons: [ActionClavier: Combinaison] = [:]
    /// Code de macOS par action quand l'inscription a échoué (déjà pris).
    private(set) var refus: [ActionClavier: OSStatus] = [:]
    @ObservationIgnored private var references: [ActionClavier: EventHotKeyRef] = [:]
    @ObservationIgnored private var gestionnaire: EventHandlerRef?
    /// Nombre de déclenchements reçus, pour les tests.
    @ObservationIgnored private(set) var recus: [ActionClavier: Int] = [:]

    private init() {
        if let data = UserDefaults.standard.data(forKey: "raccourcisClavier"),
           let lues = try? JSONDecoder().decode([String: Combinaison].self, from: data) {
            for (cle, c) in lues { if let a = ActionClavier(rawValue: cle) { combinaisons[a] = c } }
        }
    }

    func installer() {
        guard gestionnaire == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let statut = InstallEventHandler(GetApplicationEventTarget(), { _, evenement, _ in
            var id = EventHotKeyID()
            let s = GetEventParameter(evenement, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                      nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard s == noErr else { return s }
            // Les événements Carbon arrivent sur le fil principal.
            MainActor.assumeIsolated { RaccourcisClavier.shared.recevoir(id.id) }
            return noErr
        }, 1, &type, nil, &gestionnaire)
        if statut != noErr { Journal.shared.log("ERREUR raccourcis clavier : gestionnaire non installé, code \(statut)") }
        inscrireTout()
    }

    func combinaison(_ a: ActionClavier) -> Combinaison? { combinaisons[a] }

    /// Nouvelle combinaison pour une action (nil : aucune). Une combinaison
    /// déjà donnée à une autre action lui est retirée.
    func definir(_ a: ActionClavier, _ c: Combinaison?) {
        if let c { for (autre, x) in combinaisons where autre != a && x.touche == c.touche && x.modificateurs == c.modificateurs {
            combinaisons[autre] = nil; desinscrire(autre)
        } }
        combinaisons[a] = c
        desinscrire(a)
        if c != nil { inscrire(a) }
        let dict = Dictionary(uniqueKeysWithValues: combinaisons.map { ($0.key.rawValue, $0.value) })
        UserDefaults.standard.set(try? JSONEncoder().encode(dict), forKey: "raccourcisClavier")
        Journal.shared.log("Raccourci clavier « \(a.nomJournal) » : \(c?.affichage ?? "aucun")" + (refus[a].map { ", refusé par macOS (code \($0))" } ?? ""))
    }

    /// Pendant la saisie d'une combinaison, les nôtres sont suspendues :
    /// sinon macOS les intercepterait avant le champ.
    func suspendre(_ oui: Bool) {
        if oui { for a in references.keys { desinscrire(a) } } else { inscrireTout() }
    }

    private func inscrireTout() { for a in combinaisons.keys { desinscrire(a); inscrire(a) } }

    /// Code de RegisterEventHotKey (0 si inscrit).
    @discardableResult
    func inscrire(_ a: ActionClavier) -> OSStatus {
        guard let c = combinaisons[a] else { return noErr }
        var ref: EventHotKeyRef?
        let s = RegisterEventHotKey(c.touche, c.modificateurs, EventHotKeyID(signature: Self.signature, id: a.numero),
                                    GetApplicationEventTarget(), 0, &ref)
        if s == noErr, let ref { references[a] = ref; refus[a] = nil } else { refus[a] = s }
        return s
    }

    private func desinscrire(_ a: ActionClavier) {
        if let r = references.removeValue(forKey: a) { UnregisterEventHotKey(r) }
        refus[a] = nil
    }

    private func recevoir(_ numero: UInt32) {
        guard let a = ActionClavier.allCases.first(where: { $0.numero == numero }) else { return }
        recus[a, default: 0] += 1
        executer(a)
    }

    func executer(_ a: ActionClavier) {
        let session = Session.shared
        Journal.shared.log("Raccourci clavier : \(a.nomJournal)")
        switch a {
        case .ouvrir: Ouvreur.ouvrirFenetre()
        case .session: session.enMarche ? session.arreter() : session.demarrer()
        case .profilSuivant:
            guard let i = session.profils.firstIndex(of: session.profilActif), session.profils.count > 1 else { return }
            session.choisirProfil(session.profils[(i + 1) % session.profils.count])
        case .tsPause, .tsReculer, .tsAvancer, .tsDirect:
            // Comme Audio Hijack : sur tous les blocs Time Shift en marche.
            let commande: Session.CommandeTimeShift = switch a {
            case .tsPause: .pause
            case .tsReculer: .reculer
            case .tsAvancer: .avancer
            default: .direct
            }
            for n in session.graphe.noeuds where n.type == .timeShift { session.timeShift(n.id, commande) }
        }
    }
}

// MARK: Champ de saisie d'un raccourci

struct ChampRaccourci: View {
    let action: ActionClavier
    private let raccourcis = RaccourcisClavier.shared
    @State private var ecoute = false
    @State private var moniteur: Any?
    @State private var refuse = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: basculer) {
                // Chiffres et symboles en chasse fixe seulement pour une
                // combinaison : le texte d'invite garde la police du système.
                Text(texte)
                    .font(raccourcis.combinaison(action) != nil && !ecoute ? .callout.monospaced() : .callout)
                    .lineLimit(1)
                    .foregroundStyle(ecoute ? Color.accentColor : (raccourcis.combinaison(action) == nil ? .secondary : .primary))
                    .frame(width: 150)
            }
            .buttonStyle(.bordered)
            .help(L("Click, then press the shortcut. Esc cancels, Delete clears.",
                    "Clique, puis tape le raccourci. Échap annule, Effacement le retire."))
            if raccourcis.combinaison(action) != nil && !ecoute {
                Button { raccourcis.definir(action, nil) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help(L("Remove", "Retirer"))
                .accessibilityLabel(L("Remove", "Retirer"))
            } else {
                Image(systemName: "xmark.circle.fill").hidden()
            }
        }
        .onDisappear(perform: arreter)
    }

    private var texte: String {
        if ecoute { return refuse ? L("Add ⌘, ⌥ or ⌃", "Ajoute ⌘, ⌥ ou ⌃") : L("Type shortcut…", "Tape-le…") }
        if let s = raccourcis.refus[action] { return L("Taken (\(s))", "Déjà pris (\(s))") }
        return raccourcis.combinaison(action)?.affichage ?? L("Record Shortcut", "Enregistrer")
    }

    private func basculer() { ecoute ? arreter() : commencer() }

    private func commencer() {
        ecoute = true; refuse = false
        raccourcis.suspendre(true)
        moniteur = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            switch e.keyCode {
            case 53: arreter()                                         // Échap
            case 51, 117: raccourcis.definir(action, nil); arreter()   // Effacement
            default:
                if let c = Combinaison(e) { raccourcis.definir(action, c); arreter() } else { refuse = true }
            }
            return nil
        }
    }

    private func arreter() {
        if let moniteur { NSEvent.removeMonitor(moniteur) }
        moniteur = nil
        if ecoute { raccourcis.suspendre(false) }
        ecoute = false
    }
}
