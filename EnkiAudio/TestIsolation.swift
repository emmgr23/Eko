//
//  TestIsolation.swift
//  Eko
//
//  Réduction de bruit de la voix par le modèle appris de macOS (Audio Unit
//  « AUSoundIsolation », sous-type 'vois') : présence, paramètres, et effet
//  mesuré sur une phrase de synthèse vocale mêlée à un bruit blanc.
//

#if DEBUG
import AVFoundation
import AudioToolbox

extension TestAudio {
    func testerIsolation() async {
        let d = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: VoixNette.sousType,
                                          componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let unite = try? AUAudioUnit(componentDescription: d, options: []) else {
            Journal.shared.log("TEST VOIX NETTE : AUSoundIsolation absent de ce Mac"); return
        }
        let params = (unite.parameterTree?.allParameters ?? []).map { "\($0.identifier) (\($0.address)) \($0.minValue)…\($0.maxValue) = \($0.value)" }
        // Phrase de synthèse, rendue en mémoire (rien n'est joué).
        let synthese = AVSpeechSynthesizer()
        let enonce = AVSpeechUtterance(string: "Bonjour, ceci est un essai de la réduction de bruit de la voix dans Eko.")
        enonce.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        var voix: [Float] = [], fe = 0.0
        await withCheckedContinuation { (fin: CheckedContinuation<Void, Never>) in
            var termine = false
            synthese.write(enonce) { b in
                guard let p = b as? AVAudioPCMBuffer else { return }
                if p.frameLength == 0 { if !termine { termine = true; fin.resume() }; return }
                fe = p.format.sampleRate
                let n = Int(p.frameLength)
                if let f = p.floatChannelData { voix += Array(UnsafeBufferPointer(start: f[0], count: n)) }
                else if let i = p.int16ChannelData { voix += UnsafeBufferPointer(start: i[0], count: n).map { Float($0) / 32768 } }
            }
        }
        guard fe > 0, !voix.isEmpty else { Journal.shared.log("TEST VOIX NETTE : pas de voix de synthèse"); return }
        // Voix, puis 2 s sans voix ; bruit blanc de ±0,05 partout.
        let longueur = voix.count + Int(2 * fe)
        var graine: UInt32 = 0x1234_5678
        func bruit() -> Float { graine ^= graine << 13; graine ^= graine >> 17; graine ^= graine << 5; return (Float(graine) / Float(UInt32.max) - 0.5) * 0.1 }
        let propre = (0..<longueur).map { $0 < voix.count ? voix[$0] : 0 }
        let bruite = propre.map { $0 + bruit() }
        func passer(_ intensite: Double) -> (bruit: Double, voix: Double, ms: Double, pret: Bool)? {
        let x: VoixNette
        do { x = try VoixNette(fe: fe) } catch { Journal.shared.log("TEST VOIX NETTE : ERREUR \(error)"); return nil }
        x.regler(intensite: intensite)
        let n = 512
        var sortie = [Float](repeating: 0, count: longueur)
        let g = UnsafeMutablePointer<Float>.allocate(capacity: n), dd = UnsafeMutablePointer<Float>.allocate(capacity: n)
        defer { g.deallocate(); dd.deallocate() }
        var k = 0
        let debut = ContinuousClock.now
        while k < longueur {
            let m = min(n, longueur - k)
            for i in 0..<m { g[i] = bruite[k + i]; dd[i] = bruite[k + i] }
            x.traiter(g, dd, m)
            for i in 0..<m { sortie[k + i] = g[i] }
            k += m
        }
        let calcul = ContinuousClock.now - debut
        func efficace(_ v: [Float], _ r: Range<Int>) -> Double { (v[r].reduce(0.0) { $0 + Double($1 * $1) } / Double(r.count)).squareRoot() }
        func db(_ a: Double, _ b: Double) -> Double { 20 * log10(max(a, 1e-9) / max(b, 1e-9)) }
        // Bruit seul : la dernière seconde (le modèle a eu 1 s pour s'adapter).
        let fin = (longueur - Int(fe))..<longueur
        let bruitAvant = efficace(bruite, fin), bruitApres = efficace(sortie, fin)
        // Voix : sa deuxième moitié, le retard du modèle compris.
        let zoneVoix = (voix.count / 2)..<voix.count
        let voixAvant = efficace(propre, zoneVoix), voixApres = efficace(sortie, zoneVoix)
        let ms = Double(calcul.components.attoseconds) / 1e15 + Double(calcul.components.seconds) * 1000
        return (db(bruitApres, bruitAvant), db(voixApres, voixAvant), ms, x.pret)
        }
        guard let fort = passer(1), let nul = passer(0) else { return }
        // Attendu : à 100 %, le bruit baissé d'au moins 20 dB et la voix
        // gardée à ± 3 dB ; à 0 %, le son passe tel quel (± 1 dB) ; moins de
        // 20 % du temps réel.
        let part = fort.ms / (Double(longueur) / fe * 1000) * 100
        let ok = fort.bruit < -20 && abs(fort.voix) < 3 && abs(nul.bruit) < 1 && abs(nul.voix) < 1 && part < 20
        Journal.shared.log(String(format: "TEST VOIX NETTE %@ : à 100 %%, bruit seul %.1f dB, voix %.1f dB ; à 0 %%, bruit %.1f dB, voix %.1f dB ; %.1f %% du temps réel à %.0f Hz ; paramètres : %@",
                                  ok ? "OK" : "ÉCHEC", fort.bruit, fort.voix, nul.bruit, nul.voix, part, fe, params.joined(separator: ", ")))
    }
}
#endif

#if DEBUG
extension TestAudio {
    /// Étiquettes : un fichier de 1 s par format (WAV, AIFF, FLAC, Apple
    /// Lossless, AAC), étiquettes écrites puis relues, longueur inchangée.
    func testerEtiquettes() async {
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-tags-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dossier) }
        let voulu = Etiquettes(titre: "Essai é", artiste: "Emm", album: "Eko", commentaire: "Banc du 27/10")
        var bilan: [String] = []
        var ok = true
        for format in FormatFichier.allCases {
            let e = EnregistreurExec(dossier: dossier, fe: 48_000, format: format, prefixe: "tags \(format.nom)")
            do { try e.demarrer() } catch { bilan.append("\(format.nom) : création impossible"); ok = false; continue }
            let n = 480
            let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
            for b in 0..<100 { for i in 0..<n { let v = 0.3 * sin(Float(b * n + i) * 0.0577); g[i] = v; d[i] = v }; e.ecrire(g, d, n) }
            g.deallocate(); d.deallocate()
            e.arreter()
            let url = e.url
            let avant = (try? FichierMontage.lire(url))?.images ?? -1
            // Deux écritures de suite : la seconde remplace la première.
            let premier = Etiquettes(titre: "Premier titre plus long", artiste: "X", album: "", commentaire: "à remplacer")
            let e1 = await premier.ecrire(url)
            let erreur = await voulu.ecrire(url) ?? e1
            let lu = Etiquettes.lire(url)
            let apres = (try? FichierMontage.lire(url))?.images ?? -2
            let bon = erreur == nil && lu == voulu && avant == apres
            ok = ok && bon
            // Ce que macOS lui-même en lit (AVFoundation, comme Musique ou le
            // Finder), pour information.
            let commun = (try? await AVURLAsset(url: url).load(.commonMetadata)) ?? []
            var titreMac = "—"
            for m in commun where m.commonKey == .commonKeyTitle { titreMac = (try? await m.load(.stringValue)) ?? "?" }
            bilan.append("\(format.nom) [titre lu par macOS : \(titreMac)] " + (bon ? "juste" : "FAUX (\(erreur ?? "relu « \(lu.titre) / \(lu.artiste) / \(lu.album) / \(lu.commentaire) »"), \(avant) → \(apres) images)"))
        }
        Journal.shared.log("TEST ÉTIQUETTES \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }
}
#endif

#if DEBUG && canImport(WhisperKit)
extension TestAudio {
    /// Whisper de bout en bout : le modèle Tiny (le plus petit) téléchargé
    /// s'il manque, puis une phrase française de synthèse transcrite.
    /// Attendu : « bonjour » et « test » reconnus.
    func testerWhisper(_ modele: ModeleWhisper = .tiny) async {
        let modeles = ModelesWhisper.shared
        // Une fois : départ à froid (modèle supprimé puis retéléchargé), pour
        // mesurer le premier chargement (bloqué plus de 4 min le 27/10).
        if !UserDefaults.standard.bool(forKey: "testWhisperFroid2") {
            UserDefaults.standard.set(true, forKey: "testWhisperFroid2")
            modeles.supprimer(.tiny)
        }
        if !modeles.installes.contains(modele) {
            modeles.telecharger(modele)
            let t0 = Date()
            // 30 min au plus : Large v3 pèse environ 3 Go.
            while modeles.progression[modele] != nil && Date().timeIntervalSince(t0) < 1800 { try? await Task.sleep(for: .milliseconds(500)) }
            guard modeles.installes.contains(modele) else {
                Journal.shared.log("TEST WHISPER : modèle \(modele.nom) non téléchargé (\(modeles.erreurs[modele] ?? "délai dépassé"))"); return
            }
            Journal.shared.log(String(format: "TEST WHISPER : modèle %@ téléchargé en %.0f s", modele.nom, Date().timeIntervalSince(t0)))
        }
        let synthese = AVSpeechSynthesizer()
        let enonce = AVSpeechUtterance(string: "Bonjour, ceci est un test de transcription d'Eko avec Whisper.")
        enonce.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        var tampons: [AVAudioPCMBuffer] = []
        await withCheckedContinuation { (fin: CheckedContinuation<Void, Never>) in
            var termine = false
            synthese.write(enonce) { b in
                guard let p = b as? AVAudioPCMBuffer else { return }
                if p.frameLength == 0 { if !termine { termine = true; fin.resume() } } else { tampons.append(p) }
            }
        }
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test/whisper.txt")
        let t = TranscriptionWhisper(url: url)
        let t0 = Date()
        do { try await t.demarrer(modele: modele, locale: Locale(identifier: "fr_FR")) }
        catch { Journal.shared.log("TEST WHISPER : ERREUR \(error)"); return }
        let charge = Date().timeIntervalSince(t0)
        let t1 = Date()
        for b in tampons { t.nourrir(b) }
        await t.terminer()
        let texte = t.texte
        try? FileManager.default.removeItem(at: url)
        let bas = texte.lowercased()
        let ok = bas.contains("bonjour") && bas.contains("test")
        let duree = tampons.reduce(0.0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
        Journal.shared.log(String(format: "TEST WHISPER %@ : modèle %@ chargé en %.1f s, %.1f s de voix transcrits en %.1f s, texte « %@ »",
                                  ok ? "OK" : "ÉCHEC", modele.nom, charge, duree, Date().timeIntervalSince(t1), texte))
    }
}
#endif

#if DEBUG
extension TestAudio {
    /// Qwen3-ASR (28/10) : même phrase de synthèse que pour Whisper, par le
    /// processus Python de Nemeka. Sauté si Nemeka n'a pas installé Qwen.
    func testerQwen(_ modele: ModeleQwen = .grand) async {
        guard let r = RuntimeQwen.chercher() else {
            Journal.shared.log("TEST QWEN sauté : pas d'installation Qwen3-ASR de Nemeka trouvée"); return
        }
        guard r.modeles[modele] != nil else {
            Journal.shared.log("TEST QWEN sauté : modèle \(modele.nom) absent de \(r.base.path) (présents : \(r.modeles.keys.map(\.nom).joined(separator: ", ")))"); return
        }
        let synthese = AVSpeechSynthesizer()
        let enonce = AVSpeechUtterance(string: "Bonjour, ceci est un test de transcription d'Eko avec Qwen.")
        enonce.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        var tampons: [AVAudioPCMBuffer] = []
        await withCheckedContinuation { (fin: CheckedContinuation<Void, Never>) in
            var termine = false
            synthese.write(enonce) { b in
                guard let p = b as? AVAudioPCMBuffer else { return }
                if p.frameLength == 0 { if !termine { termine = true; fin.resume() } } else { tampons.append(p) }
            }
        }
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test/qwen.txt")
        let t = TranscriptionQwen(url: url)
        let t0 = Date()
        do { try await t.demarrer(modele: modele, locale: Locale(identifier: "fr_FR")) }
        catch { Journal.shared.log("TEST QWEN : ERREUR \(error)"); return }
        let charge = Date().timeIntervalSince(t0)
        let t1 = Date()
        for b in tampons { t.nourrir(b) }
        await t.terminer()
        let texte = t.texte
        try? FileManager.default.removeItem(at: url)
        let bas = texte.lowercased()
        let ok = bas.contains("bonjour") && bas.contains("test")
        let duree = tampons.reduce(0.0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
        Journal.shared.log(String(format: "TEST QWEN %@ : modèle %@ chargé en %.1f s, %.1f s de voix transcrits en %.1f s, texte « %@ »",
                                  ok ? "OK" : "ÉCHEC", modele.nom, charge, duree, Date().timeIntervalSince(t1), texte))
    }
}
#endif

#if DEBUG
extension TestAudio {
    /// Ralentissement du 28/10, 10 h 28 : fil principal bloqué ~15 s par
    /// morceau de 25 s pendant une transcription Qwen de musique. Mesure le
    /// coût du découpage seul : 25 s de bruit (jamais de silence) donnés par
    /// tampons de 100 ms, comme le relevé du module.
    func testerCoutDecoupage() {
        let fe = 44_100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: fe, channels: 1) else { return }
        let t = TranscriptionQwen(url: URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test/cout.txt"))
        var graine: UInt32 = 1
        let n = Int(fe / 10)
        let t0 = Date()
        var pire = 0.0
        for _ in 0..<240 {
            guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return }
            b.frameLength = AVAudioFrameCount(n)
            let p = b.floatChannelData![0]
            for i in 0..<n { graine = graine &* 1664525 &+ 1013904223; p[i] = (Float(graine >> 8) / Float(1 << 24) - 0.5) * 0.3 }
            let a = Date()
            t.nourrir(b)
            pire = max(pire, Date().timeIntervalSince(a))
        }
        Journal.shared.log(String(format: "TEST DÉCOUPAGE : 24 s de son en 240 tampons, %.2f s de calcul en tout, pire tampon %.0f ms (le fil principal doit rester sous 16 ms)",
                                  Date().timeIntervalSince(t0), pire * 1000))
    }
}
#endif
