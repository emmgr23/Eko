//
//  DiagnosticAudio.swift
//  Eko
//
//  Quand le service audio de macOS (coreaudiod) ne répond plus, chaque appel
//  attend 30 s puis échoue (MACH_SEND_TIMED_OUT, 0x10000004, vu le 27/10
//  écran en veille). Ce relevé dit combien de temps répond un appel simple,
//  depuis quand coreaudiod tourne, et ses dernières plaintes dans le journal
//  de macOS.
//

import Foundation
import CoreAudio

enum DiagnosticAudio {
    /// Durée d'un appel simple à coreaudiod (la sortie par défaut), en ms,
    /// mesurée hors du fil principal ; nil au-delà du délai.
    nonisolated static func dureeAppel(delai: Double = 3) async -> Double? {
        await withCheckedContinuation { (fin: CheckedContinuation<Double?, Never>) in
            let fait = Atomicite()
            DispatchQueue.global().async {
                let t = Date()
                _ = Peripheriques.sortieParDefaut()
                let ms = Date().timeIntervalSince(t) * 1000
                if fait.premier() { fin.resume(returning: ms) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + delai) {
                if fait.premier() { fin.resume(returning: nil) }
            }
        }
    }

    /// Essaie chaque carte de sortie en parallèle ; une carte qui ne répond
    /// pas en 4 s compte comme en panne (sinon chaque appel attend 30 s et
    /// « Démarrage… » dure des minutes, vu le 27/10).
    nonisolated static func eprouver(_ ids: [AudioDeviceID], delai: Double = 4) async -> [(AudioDeviceID, ErreurAudio)] {
        await withTaskGroup(of: (AudioDeviceID, ErreurAudio)?.self) { groupe in
            for id in ids {
                groupe.addTask {
                    await withCheckedContinuation { (fin: CheckedContinuation<(AudioDeviceID, ErreurAudio)?, Never>) in
                        let fait = Atomicite()
                        Thread.detachNewThread {
                            let e = UniteSortie.essayer(id)
                            if fait.premier() { fin.resume(returning: e.map { (id, $0) }) }
                        }
                        DispatchQueue.global().asyncAfter(deadline: .now() + delai) {
                            if fait.premier() {
                                fin.resume(returning: (id, ErreurAudio(etape: "pas de réponse en \(Int(delai)) s (service audio de macOS)", statut: 0)))
                            }
                        }
                    }
                }
            }
            var echecs: [(AudioDeviceID, ErreurAudio)] = []
            for await r in groupe { if let r { echecs.append(r) } }
            return echecs
        }
    }

    /// Une carte répond-elle ? On l'ouvre vraiment, en silence, comme au
    /// démarrage : le 27/10, sa fréquence se lisait encore alors que son
    /// ouverture attendait 30 s.
    nonisolated static func repond(_ id: AudioDeviceID, delai: Double = 4) async -> Bool {
        await eprouver([id], delai: delai).isEmpty
    }

    nonisolated static func executer(_ outil: String, _ arguments: [String]) -> String {
        let p = Process(), tube = Pipe()
        p.executableURL = URL(fileURLWithPath: outil)
        p.arguments = arguments
        p.standardOutput = tube; p.standardError = tube
        do { try p.run() } catch { return "\(error)" }
        let d = tube.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Une ligne pour le journal d'Eko.
    static func releve() async -> String {
        let appel = await dureeAppel()
        let enki = Peripheriques.trouver(uid: Pilote.uid)
        let enkiRepond = enki == nil ? nil : await repond(enki!)
        let infos = await Task.detached { () -> (String, String) in
            let pid = executer("/usr/bin/pgrep", ["-x", "coreaudiod"])
            // Le service qui fait tourner les pilotes de cartes (le nôtre compris).
            let pilotes = executer("/usr/bin/pgrep", ["-f", "Core-Audio-Driver-Service"]).components(separatedBy: "\n").filter { !$0.isEmpty }
            let age = pid.isEmpty ? "absent" : executer("/bin/ps", ["-o", "etime=", "-p", pid.components(separatedBy: "\n").first ?? pid])
            // Dernières erreurs de coreaudiod sur 20 min, 8 lignes au plus.
            let log = executer("/usr/bin/log", ["show", "--last", "20m", "--style", "compact",
                                                "--predicate", "process == \"coreaudiod\" AND messageType == error"])
            let lignes = log.components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix("Timestamp") }.suffix(8)
            return ("coreaudiod pid \(pid.isEmpty ? "?" : pid), lancé depuis \(age), \(pilotes.count) service(s) de pilotes", lignes.joined(separator: " | "))
        }.value
        return "Diagnostic audio : appel à coreaudiod " + (appel.map { String(format: "%.1f ms", $0) } ?? "SANS RÉPONSE en 3 s")
            + " ; carte Eko " + (enkiRepond.map { $0 ? "s'ouvre" : "ne s'ouvre pas en 4 s" } ?? "absente")
            + " ; \(infos.0) ; écrans : \(Session.etatEcrans()) ; erreurs récentes de coreaudiod : " + (infos.1.isEmpty ? "aucune" : infos.1)
    }
}

/// Un seul des deux chemins (réponse ou délai) reprend la suite.
nonisolated private final class Atomicite: @unchecked Sendable {
    private let verrou = NSLock()
    private var fait = false
    func premier() -> Bool { verrou.lock(); defer { verrou.unlock() }; if fait { return false }; fait = true; return true }
}
