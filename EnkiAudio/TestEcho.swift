#if DEBUG
import Foundation
import AVFoundation
import CoreAudio
import Synchronization

/// Mesure de l'annulation d'écho d'Apple (14/11, avant de la brancher dans
/// Eko) : un moteur AVAudioEngine en traitement de voix, micro du MacBook,
/// haut-parleurs du MacBook. Une tonalité de 1 kHz à -40 dBFS sort des
/// haut-parleurs (un bip discret de 6 s pendant les tests du lancement) ;
/// on relève l'énergie à 1 kHz dans le micro traité, traitement en pause
/// puis actif. Deux cas : la tonalité passe par le moteur de voix (Apple
/// connaît alors ce qui sort), ou par un autre moteur (comme une sortie
/// Eko ordinaire aujourd'hui). Attendu dans le premier cas : au moins
/// 15 dB effacés ; le second dit si Eko peut garder ses propres sorties.
extension TestAudio {
    nonisolated final class BandeEssai: @unchecked Sendable {
        let energie = Mutex<(somme: Double, n: Int)>((0, 0))
        var z1: Float = 0, z2: Float = 0
        var b0: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
        /// Passe-bande de 1 kHz, Q 10 (100 Hz de large).
        func regler(fe: Double) {
            let w = 2 * Double.pi * 1000 / fe, alpha = sin(w) / 20, a0 = 1 + alpha
            b0 = Float(alpha / a0); b2 = Float(-alpha / a0); a1 = Float(-2 * cos(w) / a0); a2 = Float((1 - alpha) / a0)
        }
        func traiter(_ p: UnsafePointer<Float>, _ n: Int) {
            var s = 0.0
            for i in 0..<n {
                let x = p[i]
                let y = b0 * x + z1
                z1 = -a1 * y + z2
                z2 = b2 * x - a2 * y
                s += Double(y * y)
            }
            energie.withLock { $0.somme += s; $0.n += n }
        }
        func relever() -> Double {
            energie.withLock { e in defer { e = (0, 0) }; return e.n > 0 ? e.somme / Double(e.n) : 0 }
        }
    }

    nonisolated final class TonEssai: @unchecked Sendable {
        let active = Atomic<Bool>(false)
        var phase = 0.0
        /// -40 dBFS de crête.
        let amplitude: Float = 0.01
    }

    func testerAnnulationEcho(horsFil: Bool = true) async {
        let nomTest = horsFil ? "TEST ANNULATION D'ÉCHO" : "TEST ANNULATION D'ÉCHO (fil principal)"
        let journal = Journal.shared
        guard let micro = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "MacBook Pro Microphone" }),
              let hp = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "MacBook Pro Speakers" }) else {
            journal.log("TEST ANNULATION D'ÉCHO : micro ou haut-parleurs du MacBook absents"); return
        }
        // Le vrai moteur d'Eko (MoteurVoix), pas une copie (14/11, 15 h 02 et
        // 15 h 09 : la copie de ce test ne recevait plus rien du micro, alors
        // que MoteurVoix marchait dans le test suivant).
        var notes: [String] = []
        let v: MoteurVoix
        // Mis en route hors du fil principal, comme dans une session : 2,8 à
        // 7,2 s de fil principal bloqué le 14/11 (BLOCAGE dans MoteurVoix.init),
        // et Xcode signalait une attente du fil principal sur un fil moins prioritaire.
        do {
            v = horsFil ? try await Task.detached(priority: .userInitiated) { try MoteurVoix(micro: micro, hautParleurs: hp) }.value
                        : try MoteurVoix(micro: micro, hautParleurs: hp)
        } catch { journal.log("TEST ANNULATION D'ÉCHO ÉCHEC : traitement de voix refusé (\(error))"); return }
        notes.append(v.formatAnnonce)
        let bande = BandeEssai(); bande.regler(fe: v.feMicro)
        v.surMicro = { l, n in if let p = l.first?.mData?.assumingMemoryBound(to: Float.self) { bande.traiter(p, n) } }
        let ton = TonEssai()
        let feSortie = 44_100.0
        v.feSortie = feSortie
        v.surSortie = { l, n in
            let on = ton.active.load(ordering: .relaxed)
            for i in 0..<n {
                let x = on ? ton.amplitude * Float(sin(ton.phase)) : 0
                ton.phase += 2 * .pi * 1000 / feSortie
                for b in l { b.mData?.assumingMemoryBound(to: Float.self)[i] = x }
            }
        }
        do { if horsFil { try await Task.detached(priority: .userInitiated) { try v.demarrer() }.value } else { try v.demarrer() } } catch { journal.log("TEST ANNULATION D'ÉCHO ÉCHEC : moteur de voix refusé (\(error))"); return }
        defer { v.arreter() }

        func db(_ e: Double) -> Double { 10 * log10(max(e, 1e-14)) }
        /// Énergie à 1 kHz dans le micro, traitement en pause puis actif.
        func mesurer() async -> (pause: Double, actif: Double) {
            v.enPause = true
            try? await Task.sleep(for: .milliseconds(500)); _ = bande.relever()
            try? await Task.sleep(for: .milliseconds(1500)); let p = bande.relever()
            v.enPause = false
            // 1,5 s pour que l'annulation s'adapte à la pièce.
            try? await Task.sleep(for: .milliseconds(1500)); _ = bande.relever()
            try? await Task.sleep(for: .milliseconds(1500)); let a = bande.relever()
            return (p, a)
        }
        try? await Task.sleep(for: .seconds(1))
        _ = bande.relever()
        try? await Task.sleep(for: .milliseconds(1000))
        let fond = bande.relever()
        // Cas 1 : la tonalité passe par le moteur de voix.
        ton.active.store(true, ordering: .relaxed)
        let cas1 = await mesurer()
        // Mode hybride : après 1,5 s en pause, le traitement reprend-il tout
        // de suite (la pièce gardée en mémoire), ou doit-il réapprendre ?
        // Relevé des 300 premières ms après la reprise.
        v.enPause = true
        try? await Task.sleep(for: .milliseconds(1500))
        _ = bande.relever()
        v.enPause = false
        try? await Task.sleep(for: .milliseconds(300))
        let reprise = bande.relever()
        ton.active.store(false, ordering: .relaxed)
        // Cas 2 : la tonalité passe par un autre moteur, sans traitement.
        let autre = AVAudioEngine()
        // Même choix de carte que le moteur de voix (voir AncienneAPIVoix).
        try? (AncienneAPIVoix() as any ChoixCarteVoix).choisir(hp, sur: autre.outputNode)
        let ton2 = TonEssai()
        let fe2 = autre.outputNode.outputFormat(forBus: 0).sampleRate
        let f2 = AVAudioFormat(standardFormatWithSampleRate: fe2, channels: 1)!
        let source2 = AVAudioSourceNode(format: f2) { _, _, n, liste in
            let l = UnsafeMutableAudioBufferListPointer(liste)
            guard let p = l.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            for i in 0..<Int(n) { p[i] = ton2.amplitude * Float(sin(ton2.phase)); ton2.phase += 2 * .pi * 1000 / fe2 }
            return noErr
        }
        autre.attach(source2)
        do { try autre.connectNode(source2, to: autre.mainMixerNode, format: f2) } catch { notes.append("second moteur : liaison refusée (\(error))") }
        var cas2: (pause: Double, actif: Double)?
        if (try? autre.start()) != nil {
            cas2 = await mesurer()
            autre.stop()
        } else { notes.append("second moteur refusé") }
        let efface1 = db(cas1.pause) - db(cas1.actif)
        let efface2 = cas2.map { db($0.pause) - db($0.actif) }
        // 10 dB : trois mesures le 14/11 (14 h 39, 14 h 48, 14 h 54) ont donné
        // 22,2, 15,1 et 13,5 dB par le moteur de voix, 12,4, 28,2 et 14,4 dB
        // par un autre moteur ; l'annulation varie d'un essai à l'autre.
        // Ou la tonalité tombée à 6 dB du bruit de la pièce : on ne peut pas
        // mesurer plus bas (15 h 15 : 9 dB effacés, mais -59,6 dB pour un
        // fond à -64,4 dB, quelqu'un parlait ou bougeait).
        let auFond = db(cas1.actif) - db(fond) < 6
        let ok = efface1 >= 10 || auFond
        // Mesurable seulement si la tonalité sans traitement dépasse le bruit
        // de la pièce de 15 dB : 14/11 à 19 h 05, haut-parleurs à 2 % (-62 dB
        // dans macOS), tonalité à 11,6 dB du fond, mesure sans valeur
        // (16,3 dB de plus avec le traitement, inexpliqué) ; à 15 h 22, à 31 %,
        // 18,2 dB au-dessus du fond et 12,7 dB effacés.
        let audible = db(cas1.pause) - db(fond) >= 15
        let volume = VolumeCarte.lire(hp, sortie: true).map { String(format: "%.0f %%", $0 * 100) } ?? "?"
        let etat = !audible ? "NON MESURÉ (tonalité à moins de 15 dB du bruit de la pièce, haut-parleurs à \(volume))" : (ok ? "OK" : "ÉCHEC")
        journal.log(String(format: "%@ %@ : micro %.0f Hz ; haut-parleurs à %@ ; fond %.1f dB ; tonalité par le moteur de voix : %.1f dB sans traitement, %.1f dB avec, %.1f dB effacés (attendu au moins 10, ou le bruit de la pièce atteint)%@, %.1f dB effacés dans les 300 ms après une pause de 1,5 s ; par un autre moteur : %@%@",
                           nomTest, etat, v.feMicro, volume, db(fond), db(cas1.pause), db(cas1.actif), efface1, auFond ? " (bruit de la pièce atteint)" : "", db(cas1.pause) - db(reprise),
                           cas2.map { String(format: "%.1f dB sans, %.1f dB avec, %.1f dB effacés", db($0.pause), db($0.actif), efface2 ?? 0) } ?? "non mesuré",
                           notes.isEmpty ? "" : " ; " + notes.joined(separator: " ; ")))
    }
}
#endif
