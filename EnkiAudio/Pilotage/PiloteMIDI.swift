//
//  PiloteMIDI.swift
//  Eko
//
//  Contrôleur MIDI (14/11, point 5) : n'importe quel potard, fader, bouton
//  ou pad d'un contrôleur MIDI règle n'importe quel réglage d'un bloc. Un
//  potard (CC 0 à 127) parcourt la plage du réglage ; un bouton (note ou CC)
//  bascule un réglage oui/non. On associe en cliquant « Apprendre » puis en
//  touchant le contrôle.
//

import Foundation
import CoreMIDI
import Synchronization

/// Un message MIDI utile : canal 1 à 16, contrôle (CC) ou note, numéro, valeur.
nonisolated struct MessageMIDI: Equatable, Sendable {
    enum Sorte: String, Codable, Sendable { case cc, note }
    let canal: Int
    let sorte: Sorte
    let numero: Int
    /// 0 à 127 ; une note relâchée vaut 0.
    let valeur: Int

    /// Mot UMP de type 2 (voix de canal MIDI 1.0, 32 bits) :
    /// 0x2G SS D1 D2, statut 0xB0 CC, 0x90 note, 0x80 note relâchée.
    static func lire(_ mot: UInt32) -> MessageMIDI? {
        guard mot >> 28 == 0x2 else { return nil }
        let statut = Int((mot >> 16) & 0xFF), d1 = Int((mot >> 8) & 0x7F), d2 = Int(mot & 0x7F)
        let canal = (statut & 0x0F) + 1
        switch statut & 0xF0 {
        case 0xB0: return MessageMIDI(canal: canal, sorte: .cc, numero: d1, valeur: d2)
        case 0x90: return MessageMIDI(canal: canal, sorte: .note, numero: d1, valeur: d2)
        case 0x80: return MessageMIDI(canal: canal, sorte: .note, numero: d1, valeur: 0)
        default: return nil
        }
    }
}

/// Une association : un contrôle → un réglage d'un bloc d'un profil.
nonisolated struct AffectationMIDI: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var canal: Int
    var sorte: MessageMIDI.Sorte
    var numero: Int
    var profil: String
    var bloc: UUID
    var cle: String
    /// Plage parcourue par un potard (réglages numériques).
    var minimum: Double
    var maximum: Double

    var nomControle: String { sorte == .cc ? "CC \(numero) · canal \(canal)" : "Note \(numero) · canal \(canal)" }

    /// Nouveaux réglages après le message, ou nil s'il ne change rien.
    /// Booléen : bascule à l'appui (valeur > 63 : bouton enfoncé), rien au
    /// relâché. Nombre : la valeur 0 à 127 parcourt la plage, sur une note
    /// l'appui met le maximum et le relâché le minimum.
    /// Sur le fil principal : les réglages et leur lecture en JSON en dépendent.
    @MainActor func appliquer(_ m: MessageMIDI, a r: Reglages) -> Reglages? {
        guard let actuel = JSON.depuis(r)[cle] else { return nil }
        let valeur: Any
        switch actuel {
        case .bool(let b):
            guard m.valeur > 63 else { return nil }
            valeur = NSNumber(value: !b)
        case .nombre:
            let x = minimum + (maximum - minimum) * Double(m.valeur) / 127
            valeur = NSNumber(value: (x * 100).rounded() / 100)
        default:
            return nil
        }
        if case .success(let r2) = EnkiCommandeChanger.changer(r, cle: cle, valeur: valeur) { return r2 }
        return nil
    }

    /// Plage d'un réglage numérique connu (celle de son curseur), sinon 0 à 1.
    static func plage(_ cle: String) -> (Double, Double) {
        switch cle {
        case "gainDB": (-60, 24)
        case "porteSeuilDB": (-80, 0)
        case "portePlageDB": (3, 80)
        case "deesSeuilDB": (-60, 0)
        case "deesReductionDB": (1, 24)
        case "deesFrequence": (3_000, 12_000)
        case "retardMs": (0, 1_000)
        case "tonaliteDB": (-60, 0)
        default: (0, 1)
        }
    }
}

@MainActor @Observable
final class PiloteMIDI {
    static let shared = PiloteMIDI()

    private(set) var affectations: [AffectationMIDI] = []
    /// Réglage en attente d'un contrôle : le prochain message lui est associé.
    private(set) var apprentissage: (bloc: UUID, cle: String)?
    /// Sources MIDI branchées (noms), pour l'affichage.
    private(set) var sources: [String] = []
    private(set) var dernierMessage: String?

    @ObservationIgnored private var client = MIDIClientRef()
    @ObservationIgnored private var port = MIDIPortRef()
    @ObservationIgnored private var pret = false
    @ObservationIgnored private var enRoute = false
    /// Messages reçus par le fil MIDI, lus par le fil principal toutes les
    /// 20 ms : un potard tourné envoie jusqu'à 100 messages par seconde, seul
    /// le dernier de chaque contrôle compte.
    nonisolated final class Boite: Sendable {
        let messages = Mutex<[MessageMIDI]>([])
        /// Messages vus par le fil MIDI depuis le départ (pour les tests).
        let recus = Atomic<Int>(0)
    }
    @ObservationIgnored nonisolated let boite = Boite()
    @ObservationIgnored private var minuteur: Timer?

    private init() {
        if let d = UserDefaults.standard.data(forKey: "affectationsMIDI"), let a = try? JSONDecoder().decode([AffectationMIDI].self, from: d) {
            affectations = a
        }
    }

    private func garder() {
        if let d = try? JSONEncoder().encode(affectations) { UserDefaults.standard.set(d, forKey: "affectationsMIDI") }
    }

    func demarrer() {
        guard !pret, !enRoute else { return }
        enRoute = true
        let boite = self.boite
        // Client et port créés à côté (audit du 17/11) : sur le fil principal,
        // CoreMIDI le bloquait plus de 0,5 s au lancement (BLOCAGE dans
        // PiloteMIDI.demarrer, 3 photos de 50 ms après 400 ms).
        Task.detached(priority: .userInitiated) {
            var client = MIDIClientRef(), port = MIDIPortRef()
            let statut = MIDIClientCreateWithBlock("Eko" as CFString, &client) { notif in
                // Un contrôleur branché après le lancement est relié aussitôt.
                if notif.pointee.messageID == .msgSetupChanged {
                    DispatchQueue.main.async { MainActor.assumeIsolated { PiloteMIDI.shared.relier() } }
                }
            }
            var s2: OSStatus = noErr
            if statut == noErr {
                s2 = MIDIInputPortCreateWithProtocol(client, "Eko entrée" as CFString, ._1_0, &port) { liste, _ in
                    var nouveaux: [MessageMIDI] = []
                    for paquet in liste.unsafeSequence() {
                        let n = Int(paquet.pointee.wordCount)
                        withUnsafeBytes(of: paquet.pointee.words) { brut in
                            let mots = brut.bindMemory(to: UInt32.self)
                            for k in 0..<min(n, mots.count) { if let m = MessageMIDI.lire(mots[k]) { nouveaux.append(m) } }
                        }
                    }
                    guard !nouveaux.isEmpty else { return }
                    _ = boite.recus.add(nouveaux.count, ordering: .relaxed)
                    boite.messages.withLock { $0.append(contentsOf: nouveaux) }
                }
            }
            let c = client, p = port, s1 = statut, s2f = s2
            await MainActor.run {
                let m = PiloteMIDI.shared
                m.enRoute = false
                guard s1 == noErr else { Journal.shared.log("MIDI : client refusé (\(s1))"); return }
                guard s2f == noErr else { Journal.shared.log("MIDI : port d'entrée refusé (\(s2f))"); return }
                m.client = c; m.port = p; m.pret = true
                m.relier()
                let t = Timer(timeInterval: 0.02, repeats: true) { _ in MainActor.assumeIsolated { PiloteMIDI.shared.traiter() } }
                RunLoop.main.add(t, forMode: .common)
                m.minuteur = t
            }
        }
    }

    /// Relie toutes les sources MIDI du Mac au port d'entrée.
    func relier() {
        guard pret else { return }
        var noms: [String] = []
        for i in 0..<MIDIGetNumberOfSources() {
            let src = MIDIGetSource(i)
            MIDIPortConnectSource(port, src, nil)
            var nom: Unmanaged<CFString>?
            if MIDIObjectGetStringProperty(src, kMIDIPropertyDisplayName, &nom) == noErr, let n = nom?.takeRetainedValue() { noms.append(n as String) }
        }
        if noms != sources {
            sources = noms
            Journal.shared.log("MIDI : \(noms.count) source(s)" + (noms.isEmpty ? "" : " : " + noms.joined(separator: ", ")))
        }
    }

    func apprendre(bloc: UUID, cle: String) { apprentissage = (bloc, cle) }
    func annulerApprentissage() { apprentissage = nil }

    func supprimer(_ a: AffectationMIDI) {
        affectations.removeAll { $0.id == a.id }
        garder()
    }

    func changerPlage(_ a: AffectationMIDI, minimum: Double, maximum: Double) {
        guard let i = affectations.firstIndex(where: { $0.id == a.id }) else { return }
        affectations[i].minimum = minimum; affectations[i].maximum = maximum
        garder()
    }

    func affectations(bloc: UUID) -> [AffectationMIDI] { affectations.filter { $0.bloc == bloc } }

    private func traiter() {
        let lot = boite.messages.withLock { b -> [MessageMIDI] in defer { b = [] }; return b }
        guard !lot.isEmpty else { return }
        let s = Session.shared
        // Dernier message de chaque contrôle, sauf les boutons : chaque appui compte.
        var derniers: [String: MessageMIDI] = [:]
        var appuis: [MessageMIDI] = []
        for m in lot {
            if m.sorte == .note || m.valeur == 0 || m.valeur == 127 { appuis.append(m) } else { derniers["\(m.canal)-\(m.sorte)-\(m.numero)"] = m }
        }
        let aTraiter = appuis + derniers.values
        if let m = aTraiter.last {
            dernierMessage = (m.sorte == .cc ? "CC \(m.numero)" : "Note \(m.numero)") + " · canal \(m.canal) = \(m.valeur)"
        }
        for m in aTraiter {
            if let (bloc, cle) = apprentissage, m.sorte == .cc || m.valeur > 0 {
                apprentissage = nil
                affectations.removeAll { $0.canal == m.canal && $0.sorte == m.sorte && $0.numero == m.numero && $0.profil == s.profilActif }
                let (mi, ma) = AffectationMIDI.plage(cle)
                let a = AffectationMIDI(canal: m.canal, sorte: m.sorte, numero: m.numero, profil: s.profilActif, bloc: bloc, cle: cle, minimum: mi, maximum: ma)
                affectations.append(a)
                garder()
                Journal.shared.log("MIDI : \(a.nomControle) associé à « \(s.graphe.noeud(bloc)?.nom ?? "?") » \(cle)")
                continue
            }
            for a in affectations where a.canal == m.canal && a.sorte == m.sorte && a.numero == m.numero && a.profil == s.profilActif {
                guard let n = s.graphe.noeud(a.bloc), let r2 = a.appliquer(m, a: n.reglages) else { continue }
                s.modifier(n.id) { $0 = r2 }
            }
        }
    }
}
