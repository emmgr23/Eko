//
//  TestMontage.swift
//  Eko
//
//  Test du Montage sur un vrai MP3 : sinus de 1 kHz, 3 s à 44,1 kHz, 192
//  kbit/s, fait par ffmpeg et LAME (Fixtures/sinus-1k-3s.mp3). Chaque
//  opération est mesurée, puis l'export dans les cinq formats est relu.
//

#if DEBUG
import Foundation

extension TestAudio {
    func testerMontage() async {
        let journal = Journal.shared
        let racine = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let mp3 = racine.appending(path: "Fixtures/sinus-1k-3s.mp3")
        let m = Montage()
        do { try m.ouvrirToutDeSuite(mp3) } catch {
            journal.log("TEST MONTAGE ÉCHEC : ouverture du MP3, \(error)")
            return
        }
        guard let origine = m.piste else { return }
        var bilan: [String] = []
        var ok = true
        func verifier(_ nom: String, _ condition: Bool, _ detail: String) {
            ok = ok && condition
            bilan.append("\(nom) \(condition ? "OK" : "ÉCHEC") (\(detail))")
        }
        let fe = Int(origine.fe)
        let crete0 = origine.crete(0..<origine.images)
        // Un MP3 de 3 s : 132 300 images. Core Audio retire le délai du
        // codeur (en-tête LAME) ; on tolère une trame MP3, 1152 images.
        verifier("Lecture MP3", origine.fe == 44_100 && abs(origine.images - 3 * fe) <= 1152,
                 "\(origine.origine), \(origine.images) images, crête \(String(format: "%.4f", crete0))")

        // Supprimer 1 s au milieu, annuler, rétablir, annuler.
        m.selection = fe..<(2 * fe)
        m.supprimer()
        let apres = m.piste!.images
        verifier("Supprimer 1 s", apres == origine.images - fe, "\(origine.images) → \(apres)")
        m.annuler()
        verifier("Annuler", m.piste!.g == origine.g && m.piste!.d == origine.d, "identique à l'échantillon près : \(m.piste!.g == origine.g)")
        m.retablir()
        verifier("Rétablir", m.piste!.images == apres, "\(m.piste!.images) images")
        m.annuler()

        // Normaliser tout à -1 dBFS.
        m.selection = nil
        m.normaliser()
        let creteN = m.piste!.crete(0..<m.piste!.images)
        verifier("Normaliser", abs(creteN - 0.8913) < 0.0005, "crête \(String(format: "%.4f", creteN)), attendu 0,8913")

        // Gain -6 dB.
        m.gain(-6)
        let creteG = m.piste!.crete(0..<m.piste!.images)
        verifier("Gain -6 dB", abs(creteG / creteN - 0.5012) < 0.001, "rapport \(String(format: "%.4f", creteG / creteN)), attendu 0,5012")

        // Fondu d'entrée sur 0,5 s : nul au départ, à moitié au milieu, plein à la fin.
        let demi = fe / 2
        m.selection = 0..<demi
        m.fondu(entree: true)
        let p = m.piste!
        let debutF = p.crete(0..<10)
        let milieu = p.crete((demi / 2 - 22)..<(demi / 2 + 22)) / creteG
        let finF = p.crete((demi - 44)..<demi) / creteG
        verifier("Fondu d'entrée", debutF < 0.0001 && abs(milieu - 0.5) < 0.02 && finF > 0.99,
                 "départ \(String(format: "%.5f", debutF)), milieu \(String(format: "%.3f", milieu)), fin \(String(format: "%.3f", finF))")

        // Silence puis annuler.
        m.selection = fe..<(fe + demi)
        m.silence()
        let muet = m.piste!.crete(fe..<(fe + demi))
        m.annuler()
        verifier("Silence", muet == 0 && m.piste!.crete(fe..<(fe + demi)) > 0, "crête \(muet) puis rendue")

        // Garder 0,5 s → 1,5 s.
        m.selection = demi..<(fe + demi)
        m.garder()
        verifier("Garder la sélection", m.piste!.images == fe, "\(m.piste!.images) images, attendu \(fe)")
        verifier("Pile d'annulations", m.annulations.count == 4, "\(m.annulations.count) étapes, attendu 4 (normaliser, gain, fondu, garder ; le silence a été annulé)")

        // Export dans chaque format, relu.
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-montage", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let reference = m.piste!
        let creteRef = reference.crete(0..<reference.images)
        let essais: [(FormatFichier, Int, Bool)] = [(.wav, 16, true), (.wav, 24, false), (.aiff, 32, false), (.alac, 24, false), (.flac, 24, false), (.aac, 24, false), (.mp3, 24, false)]
        for (format, bits, tramage) in essais {
            let u = dossier.appending(path: "Test \(format.nom) \(bits).\(format.extensionFichier)")
            let reussi = await m.exporter(vers: u, format: format, bits: bits, tramage: tramage)
            guard reussi, let relu = try? FichierMontage.lire(u) else { verifier("Export \(format.nom)", false, "illisible"); continue }
            let crete = relu.crete(0..<relu.images)
            // AAC compressé : crête à 3 % et une trame (1024) d'écart. PCM 16
            // bits tramé : ±2 pas de 1/32 768. Sans perte : exact à 1e-5.
            let toleranceCrete: Float = format.compresse ? 0.03 * creteRef : (bits == 16 ? 0.0001 : 0.00001)
            // MP3 : trames de 1152 images.
            let toleranceLongueur = format == .aac ? 1024 : (format == .mp3 ? 1152 : 0)
            verifier("Export \(format.nom)\(format == .wav || format == .aiff ? " \(bits)" : "")",
                     abs(relu.images - reference.images) <= toleranceLongueur && abs(crete - creteRef) <= toleranceCrete,
                     "\(relu.origine), \(relu.images) images, crête \(String(format: "%.4f", crete))")
            try? FileManager.default.removeItem(at: u)
        }

        // Tenue sur un long son : 10 min de stéréo à 48 kHz (230 Mo).
        let n = 10 * 60 * 48_000
        var long = Piste(g: [Float](repeating: 0, count: n), d: [Float](repeating: 0, count: n), fe: 48_000)
        for i in stride(from: 0, to: n, by: 97) { long.g[i] = 0.5; long.d[i] = -0.5 }
        var t0 = Date()
        _ = ApercuOnde(long)
        let tApercu = Date().timeIntervalSince(t0)
        t0 = Date()
        let inverse = long.appliquer(Operations.gain(long, 0..<n, dB: -3))
        let tGain = Date().timeIntervalSince(t0)
        t0 = Date()
        _ = long.appliquer(inverse)
        let tAnnuler = Date().timeIntervalSince(t0)
        bilan.append(String(format: "10 min : aperçu %.0f ms, gain sur tout %.0f ms, annuler %.0f ms", tApercu * 1000, tGain * 1000, tAnnuler * 1000))

        journal.log("TEST MONTAGE \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }
}
#endif
