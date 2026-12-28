//
//  TestAudio.swift
//  Test automatique du moteur, muet : une tonalité est jouée dans BlackHole,
//  le routeur la relit et la renvoie vers l'enceinte avec un gain de 0.
//  On vérifie dans le journal que le son circule (rms reçu ≈ 0,0354) sans
//  coupure. Ne touche pas à la sortie son du système.
//

import CoreAudio
import Synchronization
import AudioToolbox
import AVFoundation
import Network
import AppKit
import ImageIO
import Carbon.HIToolbox

final class TestAudio {
    /// Vrai pendant un test qui touche aux cartes son, à la sortie du Mac ou
    /// au pilote : une session ne peut pas démarrer en même temps (Debug).
    static var materielEnCours = false
    /// L'utilisateur a appuyé sur Démarrer pendant les tests (28/10, 8 h 48 :
    /// 4 refus en 7 s, Start inutilisable une minute après chaque relance).
    /// Les tests matériel suivants sont sautés pour ce lancement, et la
    /// session démarre dès la fin du test en cours.
    static var utilisateurPrioritaire = false
    static var demarrageDemande = false
    /// Démarrage automatique repoussé après les tests du lancement.
    static var demarrageApresTests = false
    /// Profil marqué « démarrer à l'ouverture » qui n'est pas celui de la
    /// fenêtre : démarré en arrière-plan après les tests.
    static var arrierePlanApresTests: String?

    /// Lance un test matériel seulement si aucune session ne tourne. Le
    /// 25/10 à 21 h 10, le test du Pupitre (afplay à 200 % vers la carte
    /// Eko) a tourné pendant une session qui lisait cette même carte :
    /// le son a bouclé jusqu'à 0 dBFS (1,000000 mesuré) dans les enceintes.
    /// `enki` : le test passe par la carte Eko ; sinon, une carte
    /// Eko qui ne s'ouvre plus ne le saute pas (14/11 : le test d'écoute
    /// directe, micro et casque du MacBook seulement, était sauté pour elle).
    func materiel(_ nom: String, enki utiliseEnki: Bool = true, _ test: () async -> Void) async {
        let s = Session.shared
        guard !Self.utilisateurPrioritaire else {
            journal.log("\(nom) sauté : la session a été demandée par l'utilisateur")
            return
        }
        guard !s.enMarche && !s.demarrageEnCours else {
            journal.log("\(nom) sauté : une session est en marche, ce test toucherait à ses cartes son")
            return
        }
        // Service audio de macOS sans réponse : chaque appel attendrait 30 s
        // et le test resterait bloqué (vu le 27/10, écran en veille).
        let enki = Peripheriques.trouver(uid: Pilote.uid)
        var enkiMuette = false
        if let enki, utiliseEnki { enkiMuette = !(await DiagnosticAudio.repond(enki)) }
        let appel = await DiagnosticAudio.dureeAppel()
        if enkiMuette || appel == nil {
            journal.log("\(nom) sauté : le service audio de macOS ne répond plus. " + (await DiagnosticAudio.releve()))
            return
        }
        Self.materielEnCours = true
        await test()
        Self.materielEnCours = false
        if Self.demarrageDemande {
            Self.demarrageDemande = false
            journal.log("\(nom) terminé : démarrage demandé pendant le test, la session démarre")
            s.demarrer()
        }
    }

    /// Deux sorties sur deux cartes à horloges différentes, en silence (volume
    /// coupé avant les sorties) : compte coupures et rattrapages de chacune
    /// pendant 30 s. Aucune entrée lue, donc aucun rond.
    func testerDeuxSorties() async {
        let candidates = Peripheriques.tous().filter {
            Peripheriques.canaux($0, sortie: true) > 0 && !Peripheriques.nom($0).contains("BlackHole")
                && !Peripheriques.nom($0).contains("Multi-Output") && !Peripheriques.nom($0).contains("NoMachine")
        }
        guard candidates.count >= 2 else {
            journal.log("TEST 2 SORTIES : il faut deux cartes de sortie, trouvées : \(candidates.map(Peripheriques.nom))")
            return
        }
        var g = Graphe()
        let t = Noeud(type: .tonalite, x: 0, y: 0)
        var v = Noeud(type: .volume, x: 0, y: 0); v.reglages.muet = true
        var s1 = Noeud(type: .sortie, x: 0, y: 0); s1.reglages.peripheriqueUID = Peripheriques.uid(candidates[0])
        var s2 = Noeud(type: .sortie, x: 0, y: 0); s2.reglages.peripheriqueUID = Peripheriques.uid(candidates[1])
        g.noeuds = [t, v, s1, s2]
        _ = g.relier(t.id, v.id); _ = g.relier(v.id, s1.id); _ = g.relier(v.id, s2.id)

        let moteur = Moteur()
        do { journal.log("TEST 2 SORTIES : \(try moteur.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory())))") }
        catch { journal.log("TEST 2 SORTIES : ERREUR \(error)"); return }
        let noms = moteur.sorties.map { "\(Peripheriques.nom($0.peripherique)) (\(Int(Peripheriques.frequence($0.peripherique))) Hz)" }
        var cumul = Array(repeating: (coupures: 0, rattrapages: 0, jouees: 0), count: moteur.sorties.count)
        for seconde in 1...30 {
            try? await Task.sleep(for: .seconds(1))
            for (i, s) in moteur.sorties.enumerated() {
                cumul[i].coupures += s.coupures.exchange(0, ordering: .relaxed)
                cumul[i].rattrapages += s.rattrapages.exchange(0, ordering: .relaxed)
                cumul[i].jouees += s.imagesJouees.exchange(0, ordering: .relaxed)
            }
            if seconde % 10 == 0 {
                for (i, s) in moteur.sorties.enumerated() {
                    journal.log("TEST 2 SORTIES \(seconde) s, \(noms[i]) : jouées=\(cumul[i].jouees) tampon=\(s.anneau.remplissage) coupures=\(cumul[i].coupures) rattrapages=\(cumul[i].rattrapages)")
                }
            }
        }
        moteur.arreter()
        journal.log("TEST 2 SORTIES : terminé")
    }
    /// Test silencieux du moteur de graphe : tonalité 1 kHz à -20 dB →
    /// limiteur à -26 dB → enregistreur pendant 2 s, puis relecture du WAV.
    /// Attendu : environ 96 000 images (2 s à 48 kHz) et une crête de 0,0501
    /// (-26 dB). Aucune entrée lue, donc aucun rond ; le fichier est supprimé.
    /// Cycle complet sur une copie du profil en cours, qui est retrouvé
    /// intact à la fin : dupliquer, renommer, revenir, supprimer la copie.
    static func testerProfils() {
        let s = Session.shared, j = Journal.shared
        let depart = s.profilActif, graphe = s.graphe, nombre = s.profils.count
        s.dupliquerProfil()
        let copie = s.profilActif
        let copieOK = copie != depart && s.graphe == graphe && s.profils.count == nombre + 1
        s.renommerProfil("Test Eko")
        let renommeOK = s.profilActif == "Test Eko" && !s.profils.contains(copie)
        s.choisirProfil(depart)
        let retourOK = s.profilActif == depart && s.graphe == graphe
        s.choisirProfil("Test Eko")
        s.supprimerProfil()
        let finOK = s.profils.count == nombre && !s.profils.contains("Test Eko") && s.profilActif == depart && s.graphe == graphe
        let ok = copieOK && renommeOK && retourOK && finOK
        j.log("TEST PROFILS \(ok ? "OK" : "ÉCHEC") : copie \(copieOK), renommage \(renommeOK), retour \(retourOK), suppression \(finOK) ; profil « \(s.profilActif) », \(s.profils.count) profil(s)")
    }

    /// Deux tonalités (1 kHz et 440 Hz, -20 dB chacune) sur deux sources,
    /// donc deux fils, réunies par un mixeur vers un enregistreur. Deux sinus
    /// de fréquences différentes de 0,0707 efficaces chacun : 0,1 ensemble.
    func testerAiguillage() async {
        var g = Graphe()
        var a = Noeud(type: .tonalite, x: 0, y: 0); a.reglages.tonaliteHz = 1000; a.reglages.tonaliteDB = -20
        var b = Noeud(type: .tonalite, x: 0, y: 0); b.reglages.tonaliteHz = 440; b.reglages.tonaliteDB = -20
        let m = Noeud(type: .mixeur, x: 0, y: 0)
        let e = Noeud(type: .enregistreur, x: 0, y: 0)
        g.noeuds = [a, b, m, e]
        _ = g.relier(a.id, m.id, entree: 0)
        _ = g.relier(b.id, m.id, entree: 1)
        _ = g.relier(m.id, e.id)
        let moteur = Moteur()
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
        do { journal.log("TEST AIGUILLAGE : \(try moteur.demarrer(g, dossierEnregistrements: dossier))") }
        catch { journal.log("TEST AIGUILLAGE : ERREUR \(error)"); return }
        let url = moteur.enregistreurs.first?.url
        try? await Task.sleep(for: .seconds(2))
        moteur.arreter()
        guard let url, let r = Self.lireFichier(url) else { journal.log("TEST AIGUILLAGE : ÉCHEC, fichier illisible"); return }
        // Le rond 2 attend 1024 images d'amorce (21 ms) : la valeur efficace
        // sur 2 s perd au plus 0,5 % ; tolérance 0,003.
        let ok = abs(r.rms - 0.1) < 0.003 && r.crete <= 0.2001
        journal.log("TEST AIGUILLAGE \(ok ? "OK" : "ÉCHEC") : \(r.longueur) images, valeur efficace \(String(format: "%.4f", locale: .francais, r.rms)) (attendu 0,1000), crête \(String(format: "%.4f", locale: .francais, r.crete)) (au plus 0,2000)")
    }

    /// Capture d'application, sur Eko lui-même : une tonalité de 1 kHz à
    /// -60 dBFS (inaudible) jouée vers la sortie du Mac est captée par une
    /// prise sur notre processus, coupée pour ne pas sortir, et enregistrée.
    /// Attendu : valeur efficace 0,001 / √2 = 0,000707.
    func testerCapture() async -> Bool {
        let cle = Bundle.main.object(forInfoDictionaryKey: "NSAudioCaptureUsageDescription") != nil
        journal.log("TEST CAPTURE : texte d'autorisation dans Info.plist : \(cle ? "présent" : "ABSENT")")
        let gen = Generateur(); gen.frequence.valeur = 1000; gen.amplitude.valeur = dbVersLineaire(-60)
        let fe = Moteur.feGenerateur
        let ton = UniteSortie { liste, n in
            guard let g = liste[0].mData?.assumingMemoryBound(to: Float.self) else { return }
            let d = liste.count > 1 ? (liste[1].mData?.assumingMemoryBound(to: Float.self) ?? g) : g
            gen.remplir(g, d, n, fe: fe)
        }
        do {
            try ton.preparer(peripherique: Peripheriques.sortieParDefaut(), format: FormatAudio.client(frequence: fe, canaux: 2))
            try ton.demarrer()
        } catch { journal.log("TEST CAPTURE : ERREUR tonalité \(error)"); return false }
        defer { ton.arreter() }
        // 0,5 s : le temps que Core Audio enregistre notre processus comme joueur.
        try? await Task.sleep(for: .milliseconds(500))
        var g = Graphe()
        var a = Noeud(type: .application, x: 0, y: 0)
        a.reglages.appBundle = Bundle.main.bundleIdentifier ?? ""
        a.reglages.appNom = "Eko"
        let e = Noeud(type: .enregistreur, x: 0, y: 0)
        g.noeuds = [a, e]
        _ = g.relier(a.id, e.id)
        let moteur = Moteur()
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
        do { journal.log("TEST CAPTURE : \(try moteur.demarrer(g, dossierEnregistrements: dossier))") }
        catch { journal.log("TEST CAPTURE : ERREUR \(error)"); return false }
        let url = moteur.enregistreurs.first?.url
        try? await Task.sleep(for: .seconds(2))
        if let s = moteur.sources.first, let c = moteur.captures.values.first {
            journal.log("TEST CAPTURE : appareil \(c.appareil), canaux d'entrée \(Peripheriques.canaux(c.appareil, sortie: false)), \(Int(Peripheriques.frequence(c.appareil))) Hz, tampons reçus \(s.tamponsRecus.load(ordering: .relaxed)), erreurs \(s.erreursEntree), dernier code \(s.dernierStatutEntree)")
        }
        moteur.arreter()
        guard let url, let r = Self.lireFichier(url) else { journal.log("TEST CAPTURE : ÉCHEC, fichier illisible"); return false }
        let ok = abs(r.rms - 0.000707) < 0.000707 * 0.15
        journal.log("TEST CAPTURE \(ok ? "OK" : "ÉCHEC") : \(r.longueur) images, valeur efficace \(String(format: "%.6f", locale: .francais, r.rms)) (attendu 0,000707 ± 15 %)"
                    + (r.rms < 0.00001 ? " ; silence : l'autorisation « Enregistrement audio » n'est sans doute pas encore donnée" : ""))
        return ok
    }

    /// Chaque format d'enregistrement : 1 s de sinus à 1 kHz, amplitude 0,5,
    /// écrit puis relu. Attendu : 48 000 images et 0,354 efficaces (à 0,1 %
    /// près sans perte, 3 % en AAC, compressé).
    func testerFormats() async {
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
        let fe = 48_000.0, n = 48_000
        let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
        defer { g.deallocate(); d.deallocate() }
        for i in 0..<n { let v = Float(sin(2 * Double.pi * 1000 * Double(i) / fe)) * 0.5; g[i] = v; d[i] = v }
        var bilan: [String] = []
        var tousOK = true
        for f in FormatFichier.allCases {
            let e = EnregistreurExec(dossier: dossier, fe: fe, format: f, prefixe: "Test \(f.nom)")
            do { try e.demarrer() } catch { bilan.append("\(f.nom) ERREUR \(error)"); tousOK = false; continue }
            var i = 0
            while i < n { let k = min(512, n - i); e.ecrire(g + i, d + i, k); i += k }
            try? await Task.sleep(for: .milliseconds(200))
            e.arreter()
            let taille = (try? FileManager.default.attributesOfItem(atPath: e.url.path)[.size] as? Int) ?? 0
            // Forme d'onde de l'onglet Fichiers : 120 crêtes, toutes à 0,5.
            // AAC : compressé, ses crêtes bougent de quelques % et son début
            // (amorce du codeur) est plus faible ; on écarte le premier point.
            let onde = Enregistrements.formeOnde(e.url)
            let ecartOnde: Float = f.compresse ? 0.05 : 0.01
            let ondeOK = onde.count == 120 && onde.dropFirst(f.compresse ? 1 : 0).allSatisfy { abs($0 - 0.5) < ecartOnde }
            if !ondeOK {
                let fautes = onde.enumerated().filter { abs($0.element - 0.5) >= ecartOnde }.prefix(8).map { "\($0.offset):\(String(format: "%.3f", $0.element))" }
                journal.log("Forme d'onde \(f.nom) : \(onde.count) points, hors tolérance \(fautes.joined(separator: " "))")
            }
            guard let r = Self.lireFichier(e.url) else { bilan.append("\(f.nom) illisible"); tousOK = false; continue }
            let tolerance = f.compresse ? 0.03 : 0.001
            // L'AAC compte ses images par paquets de 1024, le MP3 par trames
            // de 1152 : jusqu'à un paquet d'écart.
            let ok = abs(r.rms - 0.3536) <= 0.3536 * tolerance && abs(Int(r.longueur) - n) <= (f == .aac ? 1024 : f == .mp3 ? 1152 : 0) && ondeOK
            tousOK = tousOK && ok
            bilan.append("\(f.nom) \(ok ? "OK" : "ÉCHEC") \(r.longueur) images, \(String(format: "%.4f", locale: .francais, r.rms)), \(taille / 1024) Ko, onde \(onde.count) points \(ondeOK ? "justes" : "FAUSSES")")
        }
        // MP3 de 60 s à débit variable : la forme d'onde d'un fichier de vraie
        // taille, et le temps qu'elle prend (lecture de secours possible).
        do {
            let e = EnregistreurExec(dossier: dossier, fe: fe, format: .mp3, prefixe: "Test MP3 long")
            if (try? e.demarrer()) != nil {
                for _ in 0..<60 {
                    var i = 0
                    while i < n { let k = min(4096, n - i); e.ecrire(g + i, d + i, k); i += k }
                    e.viderMaintenant()
                }
                e.arreter()
                let t0 = Date()
                let onde = Enregistrements.formeOnde(e.url)
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                let justes = onde.count == 120 && onde.dropFirst().allSatisfy { abs($0 - 0.5) < 0.05 }
                let r = Self.lireFichier(e.url)
                let ok = justes && r.map { abs(Int($0.longueur) - 60 * n) <= 1152 } == true
                tousOK = tousOK && ok
                bilan.append("MP3 60 s \(ok ? "OK" : "ÉCHEC") \(r?.longueur ?? -1) images, onde \(justes ? "juste" : "FAUSSE") en \(ms) ms")
            }
        }
        journal.log("TEST FORMATS \(tousOK ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
        let liste = await Enregistrements.listerEnFond()
        let profils = Set(liste.map(\.profil))
        journal.log("Enregistrements dans \((Enregistrements.dossier.path as NSString).abbreviatingWithTildeInPath) : \(liste.count), profils \(profils.sorted().joined(separator: ", ")), durée totale \(Int(liste.reduce(0) { $0 + $1.duree })) s")
    }

    /// Transcription : une phrase française dite par la synthèse vocale de
    /// macOS (rendue en mémoire, rien n'est joué), passée à la
    /// reconnaissance. Attendu : les mots « bonjour » et « test » reconnus.
    func testerTranscription() async {
        let phrase = "Bonjour, ceci est un test de transcription d'Eko."
        let synthese = AVSpeechSynthesizer()
        let enonce = AVSpeechUtterance(string: phrase)
        enonce.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        var tampons: [AVAudioPCMBuffer] = []
        await withCheckedContinuation { (fin: CheckedContinuation<Void, Never>) in
            var termine = false
            synthese.write(enonce) { b in
                guard let p = b as? AVAudioPCMBuffer else { return }
                if p.frameLength == 0 {
                    if !termine { termine = true; fin.resume() }
                } else {
                    tampons.append(p)
                }
            }
        }
        let duree = tampons.reduce(0.0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test/transcription.txt")
        let t = Transcription(url: url)
        do { try await t.demarrer(locale: Locale(identifier: "fr_FR")) }
        catch { journal.log("TEST TRANSCRIPTION : ERREUR \(error)"); return }
        for b in tampons { t.nourrir(b) }
        await t.terminer()
        try? FileManager.default.removeItem(at: url)
        let bas = t.texte.lowercased()
        let ok = bas.contains("bonjour") && bas.contains("test")
        await Transcriptions.shared.chargerLangues()
        let langues = Transcriptions.shared.langues
        journal.log("TEST TRANSCRIPTION, langues de macOS : \(langues.count) (Hijack en annonce 57), français \(langues.contains { $0.hasPrefix("fr") } ? "présent" : "ABSENT"), noms : \(langues.prefix(4).map(Transcriptions.nomLangue).joined(separator: ", "))…")
        journal.log("TEST TRANSCRIPTION \(ok ? "OK" : "ÉCHEC") : \(String(format: "%.1f", locale: .francais, duree)) s de voix de synthèse, texte reconnu « \(t.texte) »")
    }

    /// Diffusion : un faux serveur Icecast sur le Mac même (127.0.0.1) reçoit
    /// le flux d'une tonalité pendant 3 s. Attendu : la requête PUT avec
    /// l'identifiant, puis des paquets AAC ADTS à 48 kHz, environ 47 par seconde.
    func testerDiffusion() async {
        let recu = Mutex<Data>(Data())
        // Écoute limitée à 127.0.0.1 : rien n'est ouvert vers l'extérieur
        // (et le coupe-feu de macOS n'a rien à demander).
        let parametres = NWParameters.tcp
        parametres.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        guard let ecoute = try? NWListener(using: parametres) else { journal.log("TEST DIFFUSION : ERREUR écoute"); return }
        // Connexions acceptées, fermées à la fin : sans cela macOS les
        // réinitialise 60 s plus tard (vu dans le journal, SO_ERROR 54).
        let acceptees = Mutex<[NWConnection]>([])
        ecoute.newConnectionHandler = { c in
            acceptees.withLock { $0.append(c) }
            c.start(queue: .global())
            var entetesVus = false
            func lire() {
                c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { d, _, fin, _ in
                    if let d { recu.withLock { $0.append(d) } }
                    if !entetesVus, recu.withLock({ $0.range(of: Data("\r\n\r\n".utf8)) != nil }) {
                        entetesVus = true
                        c.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .contentProcessed { _ in })
                    }
                    if !fin { lire() }
                }
            }
            lire()
        }
        ecoute.start(queue: .global())
        // Le port choisi par macOS est connu une fois l'écoute prête.
        for _ in 0..<50 where ecoute.port == nil || ecoute.port?.rawValue == 0 { try? await Task.sleep(for: .milliseconds(20)) }
        guard let port = ecoute.port?.rawValue else { journal.log("TEST DIFFUSION : ERREUR port"); return }
        let session = Session.shared
        _ = session
        var g = Graphe()
        var t = Noeud(type: .tonalite, x: 0, y: 0); t.reglages.tonaliteDB = -20
        var d = Noeud(type: .diffusion, x: 0, y: 0)
        d.reglages.diffHote = "127.0.0.1"; d.reglages.diffPort = Int(port); d.reglages.diffPoint = "/enki"
        g.noeuds = [t, d]
        _ = g.relier(t.id, d.id)
        Trousseau.ecrire("essai", d.id.uuidString)
        defer { Trousseau.ecrire("", d.id.uuidString) }
        let moteur = Moteur()
        do { journal.log("TEST DIFFUSION : \(try moteur.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory())))") }
        catch { journal.log("TEST DIFFUSION : ERREUR \(error)"); return }
        try? await Task.sleep(for: .seconds(3))
        moteur.arreter()
        ecoute.cancel()
        acceptees.withLock { $0.forEach { $0.cancel() }; $0.removeAll() }
        let donnees = recu.withLock { $0 }
        guard let fin = donnees.range(of: Data("\r\n\r\n".utf8)) else { journal.log("TEST DIFFUSION ÉCHEC : rien reçu"); return }
        let entetes = String(data: donnees[..<fin.lowerBound], encoding: .utf8) ?? ""
        let corps = [UInt8](donnees[fin.upperBound...])
        // Paquets ADTS : mot de synchro 0xFFF, longueur sur 13 bits ; on saute de paquet en paquet.
        var i = 0, paquets = 0, frequenceOK = true
        while i + 7 <= corps.count, corps[i] == 0xFF, corps[i + 1] & 0xF0 == 0xF0 {
            let longueur = (Int(corps[i + 3] & 0x03) << 11) | (Int(corps[i + 4]) << 3) | (Int(corps[i + 5]) >> 5)
            if (corps[i + 2] >> 2) & 0x0F != 3 { frequenceOK = false }
            guard longueur > 7 else { break }
            i += longueur; paquets += 1
        }
        let auth = "Basic " + Data("source:essai".utf8).base64EncodedString()
        let ok = entetes.hasPrefix("PUT /enki ") && entetes.contains(auth) && frequenceOK && paquets >= 90 && i == corps.count
        journal.log("TEST DIFFUSION \(ok ? "OK" : "ÉCHEC") : requête « \(entetes.components(separatedBy: "\r\n").first ?? "") », identifiant \(entetes.contains(auth) ? "présent" : "ABSENT"), \(paquets) paquets AAC à 48 kHz en 3 s (\(corps.count) octets, \(i == corps.count ? "tous lus" : "reste illisible"))")
    }

    /// Scripts : un JavaScript et un script shell écrits dans un dossier
    /// temporaire, lancés comme le ferait une règle « fin d'un enregistrement ».
    /// Attendu : chacun renvoie le chemin du fichier reçu, lu dans le journal.
    func testerScripts() async {
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let js = dossier.appending(path: "essai.js"), sh = dossier.appending(path: "essai.sh")
        try? "function run(argv) { return 'JS-' + argv[0] }".write(to: js, atomically: true, encoding: .utf8)
        try? "echo \"SH-$1-$ENKI_EVENEMENT\"".write(to: sh, atomically: true, encoding: .utf8)
        let fichier = dossier.appending(path: "son.wav")
        Scripts.lancer(js, fichier: fichier, evenement: .enregistrement, profil: "Essai")
        Scripts.lancer(sh, fichier: fichier, evenement: .enregistrement, profil: "Essai")
        // 3 s : osascript démarre en moins d'une seconde.
        try? await Task.sleep(for: .seconds(3))
        let lignes = journal.today.suffix(40)
        let okJS = lignes.contains { $0.contains("JS-\(fichier.path)") }
        let okSH = lignes.contains { $0.contains("SH-\(fichier.path)-enregistrement") }
        journal.log("TEST SCRIPTS \(okJS && okSH ? "OK" : "ÉCHEC") : JavaScript \(okJS ? "a reçu le fichier" : "SANS RÉPONSE"), shell \(okSH ? "a reçu le fichier et l'événement" : "SANS RÉPONSE")")
        try? FileManager.default.removeItem(at: js); try? FileManager.default.removeItem(at: sh)
    }

    /// Réglages : raccourci clavier global, agent de lancement, scripts
    /// autorisés ou non, mises à jour, et latence sur la carte Eko.
    func testerReglages() async {
        var bilan: [String] = []
        var ok = true

        // 1. Raccourci clavier : ⌃⌥⌘F19, inscrit chez macOS, refusé en double
        //    (-9878, eventHotKeyExistsErr), puis un appui simulé envoyé à
        //    l'app doit arriver à notre gestionnaire.
        do {
            var ref: EventHotKeyRef?, ref2: EventHotKeyRef?
            let mods = UInt32(cmdKey | optionKey | controlKey)
            let id = EventHotKeyID(signature: 0x456E_6B69, id: ActionClavier.tsDirect.numero)
            let s1 = RegisterEventHotKey(80, mods, id, GetApplicationEventTarget(), 0, &ref)
            let s2 = RegisterEventHotKey(80, mods, id, GetApplicationEventTarget(), 0, &ref2)
            let avant = RaccourcisClavier.shared.recus[.tsDirect] ?? 0
            var evenement: EventRef?
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, EventAttributes(kEventAttributeNone), &evenement)
            var hk = id
            if let evenement {
                SetEventParameter(evenement, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  MemoryLayout<EventHotKeyID>.size, &hk)
                SendEventToEventTarget(evenement, GetApplicationEventTarget())
                ReleaseEvent(evenement)
            }
            let apres = RaccourcisClavier.shared.recus[.tsDirect] ?? 0
            if let ref { UnregisterEventHotKey(ref) }
            if let ref2 { UnregisterEventHotKey(ref2) }
            let bon = s1 == noErr && s2 == -9878 && apres == avant + 1
            ok = ok && bon
            bilan.append("raccourci ⌃⌥⌘F19 inscrit (\(s1)), doublon refusé (\(s2)), appui reçu \(apres - avant) fois")
        }

        // 2. Agent de lancement sous une étiquette d'essai, retiré ensuite.
        do {
            let e = "com.emm.EnkiAudio.essai"
            let code = AgentLancement.installer(etiquette: e, heures: [["Weekday": 0, "Hour": 3, "Minute": 0]])
            let charge = AgentLancement.charge(e)
            let lu = (NSDictionary(contentsOf: AgentLancement.url(e))?["StartCalendarInterval"] as? [Any])?.count ?? 0
            AgentLancement.desinstaller(etiquette: e)
            let retire = !AgentLancement.charge(e) && !FileManager.default.fileExists(atPath: AgentLancement.url(e).path)
            let bon = code == 0 && charge && lu == 1 && retire
            ok = ok && bon
            bilan.append("agent chargé par launchd (code \(code), \(lu) heure), retiré \(retire ? "oui" : "NON")")
        }

        // 3. Scripts : une règle d'arrêt, refusée puis lancée.
        do {
            let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
            let sh = dossier.appending(path: "garde.sh")
            try? "echo GARDE-$ENKI_EVENEMENT".write(to: sh, atomically: true, encoding: .utf8)
            let regle = RegleScript(actif: true, evenement: .arret, action: .script, cible: sh.path)
            let avant = Preferences.shared.scriptsAutorises
            Preferences.shared.scriptsAutorises = false
            let refuses = Scripts.declencher(.arret, regles: [regle])
            Preferences.shared.scriptsAutorises = true
            let lances = Scripts.declencher(.arret, regles: [regle])
            Preferences.shared.scriptsAutorises = avant
            try? await Task.sleep(for: .seconds(1))
            let sortie = journal.today.suffix(20).contains { $0.contains("GARDE-arret") }
            try? FileManager.default.removeItem(at: sh)
            let bon = refuses == 0 && lances == 1 && sortie
            ok = ok && bon
            bilan.append("scripts désactivés : \(refuses) lancé, autorisés : \(lances) lancé, sortie \(sortie ? "reçue" : "ABSENTE")")
        }

        // 4. Mises à jour : réponse de GitHub (200 si une version est publiée,
        //    404 sinon). Tout autre code est une erreur.
        do {
            let code = await MisesAJour.shared.verifier()
            let bon = code == 200 || code == 404
            ok = ok && bon
            bilan.append("GitHub a répondu \(code), état \(MisesAJour.shared.etat)")
        }

        // 5. Latence : tonalité à -60 dB vers la carte Eko (virtuelle,
        //    personne ne l'écoute), 2 s par réglage. L'écart de latence doit
        //    valoir l'écart de réserve, (2048 - 256) images.
        if let carte = Peripheriques.trouver(uid: Pilote.uid) {
            var mesures: [Latence: (ms: Double, coupures: Int, fe: Double, cible: Int)] = [:]
            for l in Latence.allCases {
                var g = Graphe()
                var t = Noeud(type: .tonalite, x: 0, y: 0); t.reglages.tonaliteDB = -60
                var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Pilote.uid
                g.noeuds = [t, s]
                _ = g.relier(t.id, s.id)
                let m = Moteur()
                m.latence = l
                do { _ = try m.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory())) }
                catch { bilan.append("latence \(l) : ERREUR \(error)"); ok = false; continue }
                // Coupures comptées après 1 s (14/11, 13 h 52 : une seule
                // coupure en 6 s au réglage par défaut, test en échec, sans
                // savoir si elle venait de l'amorce ; les sessions réelles du
                // jour, cadencées par une carte, n'en ont eu aucune).
                try? await Task.sleep(for: .seconds(1))
                let depart = m.sorties.first?.coupures.load(ordering: .relaxed) ?? 0
                try? await Task.sleep(for: .seconds(5))
                let coupures = (m.sorties.first?.coupures.load(ordering: .relaxed) ?? -1) - depart
                mesures[l] = (m.latenceMs, coupures, Peripheriques.frequence(carte), m.sorties.first?.cible ?? 0)
                m.arreter()
            }
            bilan.append("tampon de la carte \(Peripheriques.tailleTampon(carte)) images ; " + Latence.allCases.compactMap { l in
                mesures[l].map { String(format: "%@ %d images (réserve %d) %.1f ms, %d coupure(s) en 5 s après l'amorce", locale: .francais, "\(l)", l.cible, $0.cible, $0.ms, $0.coupures) }
            }.joined(separator: ", "))
            if let a = mesures[.minimale], let b = mesures[.sure] {
                let attendu = Double(b.cible - a.cible) / a.fe * 1000
                // Le réglage par défaut et le plus sûr ne doivent jamais couper ;
                // le minimal peut, c'est le prix annoncé dans les réglages.
                let defaut = mesures[.equilibree]?.coupures ?? -1
                let bon = abs((b.ms - a.ms) - attendu) < 1 && defaut == 0 && b.coupures == 0
                ok = ok && bon
                bilan.append(String(format: "latence minimale %.1f ms (%d coupure(s)), plus sûre %.1f ms (%d), écart %.1f ms, attendu %.1f",
                                    locale: .francais, a.ms, a.coupures, b.ms, b.coupures, b.ms - a.ms, attendu))
            }
        } else {
            bilan.append("latence non testée : carte Eko absente")
        }
        journal.log("TEST RÉGLAGES \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }

    /// Premier lot de la feuille de route :
    /// 1. « Tout le Mac sauf une app » : afplay joue un sinus à -60 dB ; la
    ///    capture de tout le Mac l'entend, puis ne l'entend plus une fois
    ///    afplay exclu.
    /// 2. Une sortie qui suit macOS ouvre bien la carte du système
    ///    (tonalité à -120 dB, inaudible).
    func testerLot1() async {
        var bilan: [String] = []
        var ok = true
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)

        // Sinus de 440 Hz, amplitude 0,5, 8 s, en WAV.
        let son = dossier.appending(path: "exclusion.wav")
        do {
            let fe = 48_000.0, n = 8 * 48_000
            let e = EnregistreurExec(dossier: dossier, fe: fe, format: .wav, prefixe: "exclusion-source")
            try e.demarrer()
            let g = UnsafeMutablePointer<Float>.allocate(capacity: 512), d = UnsafeMutablePointer<Float>.allocate(capacity: 512)
            defer { g.deallocate(); d.deallocate() }
            var i = 0
            while i < n {
                let k = min(512, n - i)
                for j in 0..<k { let v = Float(sin(2 * Double.pi * 440 * Double(i + j) / fe)) * 0.5; g[j] = v; d[j] = v }
                e.ecrire(g, d, k); i += k
            }
            try? await Task.sleep(for: .milliseconds(300))
            e.arreter()
            try? FileManager.default.removeItem(at: son)
            try FileManager.default.moveItem(at: e.url, to: son)
        } catch { journal.log("TEST LOT 1 : ERREUR fichier de test \(error)"); return }

        let lecteur = Process()
        lecteur.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        // -v 0,001 : -60 dB, inaudible dans une pièce.
        lecteur.arguments = ["-v", "0.001", son.path]
        do { try lecteur.run() } catch { journal.log("TEST LOT 1 : ERREUR afplay \(error)"); return }
        defer { lecteur.terminate(); try? FileManager.default.removeItem(at: son) }
        try? await Task.sleep(for: .milliseconds(700))
        let processus = Processus.tous().first { $0.pid == lecteur.processIdentifier }
        let bundle = processus?.bundle ?? "?"

        func capter(sauf exclues: [String]) async -> Double? {
            var g = Graphe()
            var s = Noeud(type: .systeme, x: 0, y: 0)
            s.reglages.couperOriginal = false
            s.reglages.appsExclues = exclues
            let e = Noeud(type: .enregistreur, x: 0, y: 0)
            g.noeuds = [s, e]
            _ = g.relier(s.id, e.id)
            let m = Moteur()
            do { journal.log("TEST LOT 1 : \(try m.demarrer(g, dossierEnregistrements: dossier))") }
            catch { journal.log("TEST LOT 1 : ERREUR capture \(error)"); return nil }
            let url = m.enregistreurs.first?.url
            try? await Task.sleep(for: .milliseconds(1500))
            m.arreter()
            return url.flatMap(Self.lireFichier)?.rms
        }
        // D'autres apps qui jouent (musique, vidéo) s'entendent dans « tout
        // le Mac » et faussent la mesure : le 26/10 à 7 h 48, 0,117 avec
        // afplay, 0,131 sans. On le dit au lieu de conclure à un échec.
        let autres = Processus.tous().filter { $0.joue && $0.pid != lecteur.processIdentifier }
        if processus == nil {
            ok = false
            bilan.append("afplay absent de la liste des processus audio de Core Audio")
        } else if !autres.isEmpty {
            bilan.append("exclusion non mesurée : \(autres.map { $0.bundle.isEmpty ? "pid \($0.pid)" : $0.bundle }.joined(separator: ", ")) joue du son en ce moment")
        } else if let avec = await capter(sauf: []), let sans = await capter(sauf: [bundle]) {
            // 0,5 × 0,001 / √2 = 0,000354 efficaces attendus avec afplay.
            let bon = avec > 0.0002 && sans < avec / 10
            ok = ok && bon
            bilan.append(String(format: "afplay (bundle « %@ ») entendu à %.6f efficaces, exclu : %.6f", locale: .francais, bundle, avec, sans)
                         + (bon ? "" : " (d'autres sons du Mac faussent peut-être la mesure)"))
        } else {
            ok = false
            bilan.append("capture impossible")
        }

        // Sortie qui suit macOS.
        do {
            var g = Graphe()
            var t = Noeud(type: .tonalite, x: 0, y: 0); t.reglages.tonaliteDB = -120
            var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Peripheriques.uidSysteme
            g.noeuds = [t, s]
            _ = g.relier(t.id, s.id)
            let m = Moteur()
            do {
                _ = try m.demarrer(g, dossierEnregistrements: dossier)
                let ouverte = m.cartesUtilisees[s.id]
                let voulue = Peripheriques.resoudre(Peripheriques.uidSysteme, sortie: true)
                m.arreter()
                let bon = ouverte != nil && ouverte == voulue
                ok = ok && bon
                bilan.append("sortie qui suit macOS ouverte sur \"\(ouverte.map(Peripheriques.nom) ?? "aucune")\"")
            } catch {
                ok = false
                bilan.append("sortie qui suit macOS : ERREUR \(error)")
            }
        }
        journal.log("TEST LOT 1 \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }

    /// Pupitre : afplay joue un sinus à -60 dB (0,000354 efficaces). Réglé
    /// à 200 % et envoyé vers la carte virtuelle Eko (inaudible), on
    /// enregistre l'entrée de cette carte : attendu 0,000707, puis 0,000177
    /// après passage à 50 % en direct. Le réglage d'essai est retiré ensuite.
    /// Puis le volume de la sortie du Mac est relu et réécrit à l'identique.
    func testerPupitre() async {
        var bilan: [String] = []
        var ok = true
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
        if Peripheriques.trouver(uid: Pilote.uid) != nil {
            let son = dossier.appending(path: "pupitre.wav")
            let e = EnregistreurExec(dossier: dossier, fe: 48_000, format: .wav, prefixe: "pupitre-source")
            do {
                try e.demarrer()
                let g = UnsafeMutablePointer<Float>.allocate(capacity: 512), d = UnsafeMutablePointer<Float>.allocate(capacity: 512)
                var i = 0
                // 20 s (10 s avant le 29/10) : avec l'égaliseur et l'écoute du
                // Studio, le test dure plus de 10 s ; afplay finissait avant.
                while i < 20 * 48_000 {
                    for j in 0..<512 { let v = Float(sin(2 * Double.pi * 440 * Double(i + j) / 48_000)) * 0.5; g[j] = v; d[j] = v }
                    e.ecrire(g, d, 512); i += 512
                }
                g.deallocate(); d.deallocate()
                try? await Task.sleep(for: .milliseconds(300))
                e.arreter()
                try? FileManager.default.removeItem(at: son)
                try FileManager.default.moveItem(at: e.url, to: son)
            } catch { journal.log("TEST PUPITRE : ERREUR fichier \(error)"); return }
            let lecteur = Process()
            lecteur.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
            lecteur.arguments = ["-v", "0.001", son.path]
            do { try lecteur.run() } catch { journal.log("TEST PUPITRE : ERREUR afplay \(error)"); return }
            try? await Task.sleep(for: .milliseconds(700))
            let bundle = Processus.tous().first { $0.pid == lecteur.processIdentifier }?.bundle ?? ""

            func ecouterCarte() async -> Double? {
                var g = Graphe()
                var en = Noeud(type: .entree, x: 0, y: 0); en.reglages.peripheriqueUID = Pilote.uid
                let r = Noeud(type: .enregistreur, x: 0, y: 0)
                g.noeuds = [en, r]
                _ = g.relier(en.id, r.id)
                let m = Moteur()
                guard (try? m.demarrer(g, dossierEnregistrements: dossier)) != nil else { return nil }
                let url = m.enregistreurs.first?.url
                // La dernière seconde seulement : l'amorce est du silence tant que
                // la chaîne du Pupitre redémarre (14/11, 19 h 04 : 0,000564 pour
                // 0,000707 sur le fichier entier, soit environ 0,5 s de silence au début).
                try? await Task.sleep(for: .milliseconds(1500))
                m.arreter()
                return url.flatMap { Self.lireFichier($0, fin: 1.0) }?.rms
            }
            Pupitre.modeTest = true
            Pupitre.shared.modifier(bundle, nom: "afplay (test)") { $0.volume = 2; $0.sortieUID = Pilote.uid }
            try? await Task.sleep(for: .milliseconds(500))
            let a200 = await ecouterCarte()
            Pupitre.shared.modifier(bundle, nom: "afplay (test)") { $0.volume = 0.5 }
            try? await Task.sleep(for: .milliseconds(300))
            let a50 = await ecouterCarte()
            // Question ouverte du Pupitre (29/10) : une app réglée ici, captée
            // en même temps par « Tout le Mac » dans le Studio, s'y entend-elle ?
            // Pupitre à 25 % pendant cette écoute : 0,000088 si le Studio
            // entend l'app réglée, 0,000354 s'il entend l'app d'origine.
            Pupitre.shared.modifier(bundle, nom: "afplay (test)") { $0.volume = 0.25 }
            let autresJouent = Processus.tous().filter { $0.joue && $0.pid != lecteur.processIdentifier && $0.pid != ProcessInfo.processInfo.processIdentifier }.map(\.bundle)
            var tout = Graphe()
            var sy = Noeud(type: .systeme, x: 0, y: 0); sy.reglages.couperOriginal = false
            let rs = Noeud(type: .enregistreur, x: 0, y: 0)
            tout.noeuds = [sy, rs]; _ = tout.relier(sy.id, rs.id)
            let studio = Moteur()
            var aStudio: Double?
            if (try? studio.demarrer(tout, dossierEnregistrements: dossier)) != nil {
                let url = studio.enregistreurs.first?.url
                try? await Task.sleep(for: .milliseconds(1500))
                studio.arreter()
                aStudio = url.flatMap { Self.lireFichier($0, fin: 1.0) }?.rms
            }
            // Effets par app : égaliseur à +6 dB sur toutes les bandes, le
            // sinus de 440 Hz doit sortir environ 2 fois plus fort (+6 dB).
            // 5/11 : 0,000074 mesuré pour 0,000354 attendus. Pour séparer la
            // relance du Pupitre (l'égaliseur ajouté rebâtit la chaîne) du
            // calcul de l'égaliseur : d'abord l'égaliseur à plat (0 dB, même
            // niveau qu'à 50 % attendu), puis +6 dB réglé sans relance.
            Pupitre.shared.modifier(bundle, nom: "afplay (test)") { $0.volume = 0.5; $0.egaliseur = Array(repeating: 0, count: 10) }
            // 1 s : l'égaliseur ajouté rebâtit la chaîne du Pupitre (0,5 s ne
            // suffisait pas : 0,000074 mesurés le 5/11 pendant la relance).
            try? await Task.sleep(for: .milliseconds(1000))
            let aPlat = await ecouterCarte()
            Pupitre.shared.modifier(bundle, nom: "afplay (test)") { $0.egaliseur = Array(repeating: 6, count: 10) }
            try? await Task.sleep(for: .milliseconds(500))
            let aEq = await ecouterCarte()
            bilan.append(String(format: "égaliseur à plat après relance : %.6f (attendu 0,000177)", locale: .francais, aPlat ?? -1))
            Pupitre.shared.remettre(bundle)
            Pupitre.modeTest = false
            lecteur.terminate()
            try? FileManager.default.removeItem(at: son)
            if let a200, let a50 {
                // ± 15 % : le début de l'enregistrement (amorce) pèse un peu.
                let bon = abs(a200 - 0.000707) < 0.000707 * 0.15 && abs(a50 - 0.000177) < 0.000177 * 0.15
                ok = ok && bon
                bilan.append(String(format: "afplay à 200 %% : %.6f (attendu 0,000707), à 50 %% en direct : %.6f (attendu 0,000177)", locale: .francais, a200, a50))
                // Égaliseur +6 dB : de 0,000177 à environ 0,000354 (± 30 %, les
                // bandes voisines se recouvrent).
                if let aEq {
                    let bonEq = abs(aEq - 0.000354) < 0.000354 * 0.3
                    ok = ok && bonEq
                    bilan.append(String(format: "à 50 %% avec l'égaliseur à +6 dB : %.6f (attendu environ 0,000354)", locale: .francais, aEq))
                } else { ok = false; bilan.append("égaliseur non mesuré") }
                // Constat, pas un critère : ce que le Studio entend de l'app réglée.
                bilan.append(String(format: "« Tout le Mac » dans le Studio, Pupitre à 25 %% : %.6f (0,000088 : l'app réglée ; 0,000354 : l'app d'origine ; 0 : rien)", locale: .francais, aStudio ?? -1)
                             + (autresJouent.isEmpty ? "" : ", autres sons : " + autresJouent.joined(separator: ", ")))
            } else {
                ok = false
                bilan.append("écoute de la carte Eko impossible")
            }
        } else {
            bilan.append("carte Eko absente, envoi non testé")
        }
        // Volume de la sortie du Mac : lu seulement (5/11). Avant, il était
        // réécrit tel quel ; lu à 2 % pendant une baisse passagère (31 % cinq
        // secondes après), il aurait pu laisser le Mac à 2 %. Un test ne
        // touche plus au volume d'emm.
        let sortie = Peripheriques.sortieParDefaut()
        if let v = VolumeCarte.lire(sortie, sortie: true) {
            bilan.append(String(format: "volume de « %@ » : %.0f %%, lu sans y toucher", locale: .francais, Peripheriques.nom(sortie), v * 100))
        } else {
            bilan.append("« \(Peripheriques.nom(sortie)) » n'a pas de volume réglable")
        }
        journal.log("TEST PUPITRE \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }

    /// Résolution de l'enregistreur :
    /// 1. 32 bits flottants : un sinus d'amplitude 1,5 (au-dessus de 0 dBFS)
    ///    se relit à 1,5, sans écrêtage.
    /// 2. 16 bits : un sinus à -100 dBFS, sous le dernier bit (-96 dBFS).
    ///    Sans tramage il disparaît (arrondi à zéro) ; avec, on le retrouve
    ///    par corrélation à son amplitude d'origine (0,00001).
    func testerResolutions() async {
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
        let fe = 48_000.0, n = 96_000
        func ecrire(_ amplitude: Float, bits: Int, tramage: Bool, format: FormatFichier = .wav) async -> URL? {
            let e = EnregistreurExec(dossier: dossier, fe: fe, format: format, prefixe: "Test \(bits) \(tramage)", bits: bits, tramage: tramage)
            do { try e.demarrer() } catch { journal.log("TEST RÉSOLUTIONS : ERREUR \(error)"); return nil }
            let g = UnsafeMutablePointer<Float>.allocate(capacity: 512), d = UnsafeMutablePointer<Float>.allocate(capacity: 512)
            defer { g.deallocate(); d.deallocate() }
            var i = 0
            while i < n {
                let k = min(512, n - i)
                for j in 0..<k { let v = Float(sin(2 * Double.pi * 1000 * Double(i + j) / fe)) * amplitude; g[j] = v; d[j] = v }
                e.ecrire(g, d, k); i += k
            }
            try? await Task.sleep(for: .milliseconds(300))
            e.arreter()
            return e.url
        }
        /// Amplitude du sinus de 1 kHz retrouvée par corrélation (canal gauche).
        func amplitude(_ url: URL) -> (Double, Float)? {
            var ref: ExtAudioFileRef?
            guard ExtAudioFileOpenURL(url as CFURL, &ref) == noErr, let f = ref else { return nil }
            defer { ExtAudioFileDispose(f); try? FileManager.default.removeItem(at: url) }
            var client = FormatAudio.client(frequence: fe, canaux: 2)
            ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client)
            let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
            defer { g.deallocate(); d.deallocate() }
            let liste = AudioBufferList.allocate(maximumBuffers: 2)
            defer { liste.unsafeMutablePointer.deallocate() }
            var lus = 0
            while lus < n {
                liste[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32((n - lus) * 4), mData: g + lus)
                liste[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32((n - lus) * 4), mData: d + lus)
                var k = UInt32(n - lus)
                guard ExtAudioFileRead(f, &k, liste.unsafeMutablePointer) == noErr, k > 0 else { break }
                lus += Int(k)
            }
            var s = 0.0, c = 0.0, crete: Float = 0
            for i in 0..<lus {
                let p = 2 * Double.pi * 1000 * Double(i) / fe
                s += Double(g[i]) * sin(p); c += Double(g[i]) * cos(p)
                crete = max(crete, abs(g[i]))
            }
            return (2 * (s * s + c * c).squareRoot() / Double(max(lus, 1)), crete)
        }
        var bilan: [String] = []
        var ok = true
        if let u = await ecrire(1.5, bits: 32, tramage: false), let (_, crete) = amplitude(u) {
            let bon = abs(crete - 1.5) < 0.01
            ok = ok && bon
            bilan.append(String(format: "WAV 32 bits : crête relue %.3f (attendu 1,500)", locale: .francais, crete))
        }
        if let u = await ecrire(1.5, bits: 32, tramage: false, format: .aiff), let (_, crete) = amplitude(u) {
            let bon = abs(crete - 1.5) < 0.01
            ok = ok && bon
            bilan.append(String(format: "AIFF-C 32 bits : %.3f", locale: .francais, crete))
        }
        let faible: Float = 0.00001   // -100 dBFS
        if let u = await ecrire(faible, bits: 16, tramage: false), let (a, _) = amplitude(u),
           let v = await ecrire(faible, bits: 16, tramage: true), let (b, _) = amplitude(v) {
            let bon = a < 0.000002 && abs(b - Double(faible)) < Double(faible) * 0.3
            ok = ok && bon
            bilan.append(String(format: "16 bits, sinus à -100 dBFS : sans tramage %.7f, avec tramage %.7f (attendu 0,0000100)", locale: .francais, a, b))
        }
        journal.log("TEST RÉSOLUTIONS \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }

    /// Longueur, crête et valeur efficace du canal gauche d'un fichier, qui est
    /// ensuite supprimé.
    /// fin : ne compter que les dernières secondes pour la valeur efficace
    /// (l'amorce d'une chaîne qui démarre est du silence).
    static func lireFichier(_ url: URL) -> (longueur: Int64, crete: Float, rms: Double)? { lireFichier(url, fin: nil) }

    static func lireFichier(_ url: URL, fin: Double?) -> (longueur: Int64, crete: Float, rms: Double)? {
        var ref: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &ref) == noErr, let f = ref else { return nil }
        defer { ExtAudioFileDispose(f); try? FileManager.default.removeItem(at: url) }
        var client = FormatAudio.client(frequence: Moteur.feGenerateur, canaux: 2)
        ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client)
        var longueur: Int64 = 0
        var taille = UInt32(MemoryLayout<Int64>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileLengthFrames, &taille, &longueur)
        let bloc = 4096
        let tg = UnsafeMutablePointer<Float>.allocate(capacity: bloc), td = UnsafeMutablePointer<Float>.allocate(capacity: bloc)
        defer { tg.deallocate(); td.deallocate() }
        var crete: Float = 0, somme = 0.0, total = 0
        var blocs: [(somme: Double, n: Int)] = []
        while true {
            let liste = AudioBufferList.allocate(maximumBuffers: 2)
            liste[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bloc * 4), mData: UnsafeMutableRawPointer(tg))
            liste[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bloc * 4), mData: UnsafeMutableRawPointer(td))
            var n = UInt32(bloc)
            ExtAudioFileRead(f, &n, liste.unsafeMutablePointer)
            liste.unsafeMutablePointer.deallocate()
            if n == 0 { break }
            var s = 0.0
            for i in 0..<Int(n) { crete = max(crete, abs(tg[i])); s += Double(tg[i] * tg[i]) }
            somme += s; total += Int(n); blocs.append((s, Int(n)))
        }
        if let fin {
            // Blocs de 4 096 images pris depuis la fin jusqu'à couvrir « fin » secondes.
            let voulu = Int(fin * Moteur.feGenerateur)
            var s = 0.0, n = 0
            for b in blocs.reversed() where n < voulu { s += b.somme; n += b.n }
            return (longueur, crete, n > 0 ? (s / Double(n)).squareRoot() : 0)
        }
        return (longueur, crete, total > 0 ? (somme / Double(total)).squareRoot() : 0)
    }

    /// Table de sons (13/11) : le MP3 de test (1 kHz, 3 s) sur la touche 1,
    /// vers un enregistreur. Appui à 0,3 s, second appui à 1,3 s (arrêt),
    /// fin à 1,8 s. Attendu : pendant le son, la crête du MP3 (à 5 % près) ;
    /// après l'arrêt, le silence.
    func testerTableSons() async {
        let racine = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let mp3 = racine.appending(path: "Fixtures/sinus-1k-3s.mp3")
        guard let ref = try? TableSons.decoder(mp3, fe: Moteur.feGenerateur) else { journal.log("TEST TABLE DE SONS : MP3 de test illisible"); return }
        let creteRef = ref.g[Int(Moteur.feGenerateur * 0.5)..<Int(Moteur.feGenerateur * 1.5)].map(abs).max() ?? 0
        var g = Graphe()
        var t = Noeud(type: .tableSons, x: 0, y: 0)
        t.reglages.sonsChemins[0] = mp3.path; t.reglages.sonsNoms[0] = "Test"
        let e = Noeud(type: .enregistreur, x: 0, y: 0)
        g.noeuds = [t, e]; _ = g.relier(t.id, e.id)
        let moteur = Moteur()
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
        do { _ = try moteur.demarrer(g, dossierEnregistrements: dossier) } catch { journal.log("TEST TABLE DE SONS : ERREUR \(error)"); return }
        let url = moteur.enregistreurs.first?.url
        try? await Task.sleep(for: .milliseconds(300))
        moteur.tableSons(t.id)?.appuyer(0)
        try? await Task.sleep(for: .milliseconds(200))
        let enCours = (moteur.tableSons(t.id)?.enLecture.load(ordering: .relaxed) ?? 0) & 1 != 0
        try? await Task.sleep(for: .milliseconds(800))
        moteur.tableSons(t.id)?.appuyer(0)
        try? await Task.sleep(for: .milliseconds(500))
        moteur.arreter()
        guard let url, let rec = try? TableSons.decoder(url, fe: Moteur.feGenerateur) else { journal.log("TEST TABLE DE SONS ÉCHEC : enregistrement illisible"); return }
        try? FileManager.default.removeItem(at: url)
        let fe = Moteur.feGenerateur, n = rec.g.count
        func crete(_ a: Double, _ b: Double) -> Float { rec.g[min(n, Int(a * fe))..<min(n, Int(b * fe))].map(abs).max() ?? 0 }
        let pendant = crete(0.7, 1.1), apres = crete(Double(n) / fe - 0.3, Double(n) / fe)
        let ok = enCours && abs(pendant - creteRef) <= creteRef * 0.05 && apres < 0.0001
        journal.log(String(format: "TEST TABLE DE SONS %@ : touche 1 allumée %@ ; crête pendant le son %.4f (MP3 %.4f) ; après l'arrêt %.6f (silence attendu) ; %.2f s enregistrées",
                           ok ? "OK" : "ÉCHEC", enCours ? "oui" : "non", pendant, creteRef, apres, Double(n) / fe))
    }

    func testerGraphe() async {
        var g = Graphe()
        var t = Noeud(type: .tonalite, x: 0, y: 0)
        t.reglages.tonaliteHz = 1000; t.reglages.tonaliteDB = -20
        var l = Noeud(type: .limiteur, x: 0, y: 0)
        l.reglages.plafondDB = -26
        let e = Noeud(type: .enregistreur, x: 0, y: 0)
        g.noeuds = [t, l, e]
        _ = g.relier(t.id, l.id)
        _ = g.relier(l.id, e.id)

        let moteur = Moteur()
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-test", directoryHint: .isDirectory)
        do {
            journal.log("TEST GRAPHE : \(try moteur.demarrer(g, dossierEnregistrements: dossier))")
        } catch {
            journal.log("TEST GRAPHE : ERREUR \(error)")
            return
        }
        let url = moteur.enregistreurs.first?.url
        try? await Task.sleep(for: .seconds(2))
        moteur.arreter()
        guard let url else { journal.log("TEST GRAPHE : aucun enregistreur"); return }

        var ref: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &ref) == noErr, let f = ref else {
            journal.log("TEST GRAPHE : ÉCHEC, fichier illisible \(url.path)")
            return
        }
        defer { ExtAudioFileDispose(f); try? FileManager.default.removeItem(at: url) }
        var client = FormatAudio.client(frequence: Moteur.feGenerateur, canaux: 2)
        ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client)
        var longueur: Int64 = 0
        var taille = UInt32(MemoryLayout<Int64>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileLengthFrames, &taille, &longueur)

        let bloc = 4096
        let tg = UnsafeMutablePointer<Float>.allocate(capacity: bloc), td = UnsafeMutablePointer<Float>.allocate(capacity: bloc)
        defer { tg.deallocate(); td.deallocate() }
        var crete: Float = 0, somme = 0.0, total = 0
        while true {
            let liste = AudioBufferList.allocate(maximumBuffers: 2)
            liste[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bloc * 4), mData: UnsafeMutableRawPointer(tg))
            liste[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bloc * 4), mData: UnsafeMutableRawPointer(td))
            var n = UInt32(bloc)
            ExtAudioFileRead(f, &n, liste.unsafeMutablePointer)
            liste.unsafeMutablePointer.deallocate()
            if n == 0 { break }
            for i in 0..<Int(n) { crete = max(crete, abs(tg[i])); somme += Double(tg[i] * tg[i]) }
            total += Int(n)
        }
        let rms = total > 0 ? (somme / Double(total)).squareRoot() : 0
        let ok = abs(Double(longueur) - 96_000) < 4_800 && abs(Double(crete) - 0.0501) < 0.001
        journal.log("TEST GRAPHE \(ok ? "OK" : "ÉCHEC") : \(longueur) images (attendu ≈ 96 000 ± 4 800), crête \(String(format: "%.4f", locale: .francais, crete)) (attendu 0,0501), valeur efficace \(String(format: "%.4f", locale: .francais, rms)) ; fichier supprimé")
    }

    private let journal = Journal.shared
    private let routeur = Routeur()
    private var generateur: UniteSortie?

    /// 15 s : une quinzaine de relevés, assez pour voir dériver le tampon
    /// si les horloges des deux cartes diffèrent.
    private let duree = 15

    func lancer() async { await lancer(carte: "BlackHole") }

    /// Boucle sur une carte virtuelle : tonalité jouée sur sa sortie, relue sur
    /// son entrée, renvoyée muette vers les haut-parleurs. Attendu : valeur
    /// efficace reçue 0,0354 (0,05 / √2), sans coupure.
    func lancer(carte nom: String) async {
        journal.log("TEST MOTEUR : cartes son présentes :")
        for id in Peripheriques.tous() { journal.log("    \(Peripheriques.description(id))") }

        // La carte d'Eko par son identifiant : son nom a changé le 23/12
        // (Eko puis Eko), l'identifiant non.
        let parUID = nom == NomApp.nom ? Peripheriques.trouver(uid: Pilote.uid) : nil
        guard let bh = parUID ?? Peripheriques.trouver(contenant: nom) else {
            journal.log("TEST MOTEUR : carte « \(nom) » introuvable, test annulé")
            return
        }
        let destination = Peripheriques.trouver(contenant: "MacBook Pro Speakers") ?? Peripheriques.sortieParDefaut()
        guard destination != bh else {
            journal.log("TEST MOTEUR : la sortie par défaut est BlackHole, test annulé pour éviter une boucle")
            return
        }

        // Générateur d'abord, pour que BlackHole contienne déjà du son.
        let tonalite = Tonalite(frequenceEchantillonnage: Peripheriques.frequence(bh))
        let gen = UniteSortie { liste, n in tonalite.remplir(liste, n) }
        do {
            try gen.preparer(peripherique: bh, format: FormatAudio.client(frequence: Peripheriques.frequence(bh), canaux: 2))
            try gen.demarrer()
            generateur = gen
        } catch {
            journal.log("TEST MOTEUR : ERREUR générateur, \(error)")
            return
        }

        routeur.gain = 0   // muet : rien d'audible sur l'enceinte
        do {
            journal.log("TEST MOTEUR : \(try routeur.demarrer(source: bh, destination: destination).texte)")
        } catch {
            journal.log("TEST MOTEUR : ERREUR routeur, \(error)")
            gen.arreter()
            return
        }

        for s in 1...duree {
            try? await Task.sleep(for: .seconds(1))
            journal.log("TEST MOTEUR s\(s) : \(routeur.releverEtRemettre().texte)")
        }
        routeur.arreter()
        generateur?.arreter(); generateur = nil
        journal.log("TEST MOTEUR : terminé, tout est arrêté")
    }
}

#if DEBUG
extension TestAudio {
    /// Sources spéciales (29/10). D'abord la liste des processus audio du
    /// Mac (bundle, programme), pour vérifier les repères ; puis « Contenu
    /// énoncé » : `say` parle vers la carte Eko (rien ne s'entend),
    /// la source doit le capter.
    func testerSourcesSpeciales() async {
        let tous = Processus.tous()
        journal.log("Processus audio du Mac (\(tous.count)) : " + tous.map { "\($0.bundle.isEmpty ? "-" : $0.bundle) [\($0.nom)]\($0.joue ? " joue" : "")" }.joined(separator: " ; "))
        for s in SourceSpeciale.allCases {
            let p = Processus.pour(bundle: s.rawValue)
            if !p.isEmpty { journal.log("Source spéciale « \(s.nom) » : \(p.map { $0.bundle.isEmpty ? $0.nom : $0.bundle }.joined(separator: ", "))") }
        }
        guard Peripheriques.trouver(uid: Pilote.uid) != nil else { journal.log("TEST SOURCES SPÉCIALES : carte Eko absente"); return }
        let parole = Process()
        parole.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        parole.arguments = ["-a", "Eko", "Ceci est un essai de la source contenu énoncé, qui doit durer quelques secondes pour la mesure."]
        do { try parole.run() } catch { journal.log("TEST SOURCES SPÉCIALES : ERREUR say \(error)"); return }
        defer { if parole.isRunning { parole.terminate() } }
        try? await Task.sleep(for: .milliseconds(600))
        let vus = Processus.pour(bundle: SourceSpeciale.contenuEnonce.rawValue)
        var g = Graphe()
        var a = Noeud(type: .application, x: 0, y: 0)
        a.reglages.appBundle = SourceSpeciale.contenuEnonce.rawValue; a.reglages.couperOriginal = false
        let e = Noeud(type: .enregistreur, x: 0, y: 0)
        g.noeuds = [a, e]; _ = g.relier(a.id, e.id)
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-speciales", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let m = Moteur()
        do { _ = try m.demarrer(g, dossierEnregistrements: dossier) } catch { journal.log("TEST SOURCES SPÉCIALES ÉCHEC : capture \(error)"); return }
        let url = m.enregistreurs.first?.url
        // 3,5 s au lieu de 1,5 (14/11, 10 h 45 : 0,0002 efficace, presque
        // rien, alors que le 13/11 la même phrase donnait 0,1485 ; le fil
        // principal venait d'être bloqué 1,74 s, et la voix de synthèse a pu
        // commencer après la fin du relevé). La phrase dure environ 5 s.
        try? await Task.sleep(for: .milliseconds(3500))
        m.arreter()
        let rms = url.flatMap(Self.lireFichier)?.rms ?? -1
        if let url { try? FileManager.default.removeItem(at: url) }
        // Une voix captée : au-dessus de 0,001 efficace (-60 dBFS).
        // Effets sonores : systemsoundserverd est toujours dans la liste.
        let effets = Processus.pour(bundle: SourceSpeciale.effetsSonores.rawValue)
        // Effets sonores : systemsoundserverd n'est dans la liste des
        // processus audio que s'il a joué une alerte depuis le démarrage du
        // Mac (absent le 14/11 à 10 h 55, présent la veille) ; il est noté,
        // pas exigé.
        let ok = !vus.isEmpty && rms > 0.001
        journal.log(String(format: "TEST SOURCES SPÉCIALES %@ : « Contenu énoncé » capte %@, voix enregistrée à %.4f efficace (attendu plus de 0,001) ; « Effets sonores » trouve %@",
                           ok ? "OK" : "ÉCHEC", vus.isEmpty ? "aucun processus" : vus.map { $0.bundle.isEmpty ? $0.nom : $0.bundle }.joined(separator: ", "), rms,
                           effets.isEmpty ? "aucun processus" : effets.map(\.bundle).joined(separator: ", ")))
    }
}
#endif

#if DEBUG
extension TestAudio {
    /// Capture d'une app quand la sortie du Mac est la carte Eko
    /// (29/10, 14 h 26 : silence et reste de son au démarrage). La sortie du
    /// Mac passe sur Eko 3 s, afplay joue un sinus à -60 dB, le module
    /// Application le capte : attendu 0,000354 efficace, comme au TEST LOT 1.
    func testerCaptureSortieEnki() async {
        guard let enki = Peripheriques.trouver(uid: Pilote.uid) else { journal.log("TEST CAPTURE SORTIE ENKI : carte absente"); return }
        let avant = Peripheriques.sortieParDefaut()
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-capture-enki", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        // Sinus de 440 Hz à 0,5 de crête, 4 s.
        let son = dossier.appending(path: "sinus.wav")
        let fe = 48_000.0
        let g = (0..<Int(4 * fe)).map { Float(sin(2 * Double.pi * 440 * Double($0) / fe)) * 0.5 }
        do { try FichierMontage.ecrire(Piste(g: g, d: g, fe: fe), vers: son, format: .wav, bits: 24, tramage: false) } catch {
            journal.log("TEST CAPTURE SORTIE ENKI : fichier de test \(error)"); return
        }
        Peripheriques.definirSortieParDefaut(enki)
        defer { Peripheriques.definirSortieParDefaut(avant); try? FileManager.default.removeItem(at: dossier) }
        try? await Task.sleep(for: .milliseconds(300))
        let lecteur = Process()
        lecteur.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        lecteur.arguments = ["-v", "0.001", son.path]
        do { try lecteur.run() } catch { journal.log("TEST CAPTURE SORTIE ENKI : afplay \(error)"); return }
        defer { if lecteur.isRunning { lecteur.terminate() } }
        try? await Task.sleep(for: .milliseconds(500))
        let bundle = Processus.tous().first { $0.pid == lecteur.processIdentifier }?.bundle ?? ""
        var h = Graphe()
        var a = Noeud(type: .application, x: 0, y: 0); a.reglages.appBundle = bundle; a.reglages.couperOriginal = false
        let e = Noeud(type: .enregistreur, x: 0, y: 0)
        h.noeuds = [a, e]; _ = h.relier(a.id, e.id)
        Pupitre.modeTest = true
        defer { Pupitre.modeTest = false }
        let m = Moteur()
        do { _ = try m.demarrer(h, dossierEnregistrements: dossier) } catch { journal.log("TEST CAPTURE SORTIE ENKI ÉCHEC : \(error)"); return }
        let canaux = m.captures.values.first.map { Peripheriques.canaux($0.appareil, sortie: false) } ?? -1
        let url = m.enregistreurs.first?.url
        try? await Task.sleep(for: .milliseconds(1500))
        m.arreter()
        let rms = url.flatMap(Self.lireFichier)?.rms ?? -1
        // 0,5 × 0,001 / √2 = 0,000354 ; ± 20 %.
        let ok = canaux == 2 && abs(rms - 0.000354) < 0.00007
        journal.log(String(format: "TEST CAPTURE SORTIE ENKI %@ : sortie du Mac « %@ », agrégat de capture à %d canaux d'entrée (attendu 2), afplay capté à %.6f efficace (attendu 0,000354)",
                           ok ? "OK" : "ÉCHEC", Peripheriques.nom(enki), canaux, rms))
    }
}
#endif


#if DEBUG
extension TestAudio {
    /// Plugins (29/10) : la liste des effets installés, et la vérification
    /// par auval d'AULowpass d'Apple (attendue réussie).
    /// Interface de pilotage (29/10) : un vrai client WebSocket sur
    /// 127.0.0.1, sans rien démarrer ni changer.
    /// Contrôleur MIDI (14/11) : une source MIDI virtuelle « Eko essai »
    /// envoie un CC 119 et une note sur le canal 16 ; attendu : la source vue
    /// et reliée, les deux messages reçus et lus, et sur un bloc Volume de
    /// test (hors du profil) : CC 127 → +24 dB, CC 0 → -60 dB, CC 64 →
    /// -17,67 dB, une note appuyée bascule « Couper le son ».
    func testerMIDI() async {
        let midi = PiloteMIDI.shared
        midi.demarrer()
        var client = MIDIClientRef(), source = MIDIEndpointRef()
        guard MIDIClientCreateWithBlock("Eko essai" as CFString, &client, nil) == noErr,
              MIDISourceCreateWithProtocol(client, "Eko essai" as CFString, ._1_0, &source) == noErr else {
            journal.log("TEST MIDI ÉCHEC : source virtuelle refusée"); return
        }
        defer { MIDIEndpointDispose(source); MIDIClientDispose(client) }
        for _ in 0..<40 where !midi.sources.contains("Eko essai") { try? await Task.sleep(for: .milliseconds(50)); midi.relier() }
        let vue = midi.sources.contains("Eko essai")
        let avant = midi.boite.recus.load(ordering: .relaxed)
        // Canal 16 (0x0F), CC 119 à 100, puis note 60 appuyée à 90.
        for mot: UInt32 in [0x20BF_7764, 0x209F_3C5A] {
            var liste = MIDIEventList()
            var w = mot
            let p = MIDIEventListInit(&liste, ._1_0)
            _ = MIDIEventListAdd(&liste, MemoryLayout<MIDIEventList>.size, p, 0, 1, &w)
            MIDIReceivedEventList(source, &liste)
        }
        for _ in 0..<40 where midi.boite.recus.load(ordering: .relaxed) - avant < 2 { try? await Task.sleep(for: .milliseconds(25)) }
        let recus = midi.boite.recus.load(ordering: .relaxed) - avant
        let lus = [MessageMIDI.lire(0x20BF_7764), MessageMIDI.lire(0x209F_3C5A)]
        let lecture = lus[0] == MessageMIDI(canal: 16, sorte: .cc, numero: 119, valeur: 100) && lus[1] == MessageMIDI(canal: 16, sorte: .note, numero: 60, valeur: 90)
        let v = Noeud(type: .volume, x: 0, y: 0)
        let a = AffectationMIDI(canal: 16, sorte: .cc, numero: 119, profil: "", bloc: v.id, cle: "gainDB", minimum: -60, maximum: 24)
        func gain(_ x: Int) -> Double { a.appliquer(MessageMIDI(canal: 16, sorte: .cc, numero: 119, valeur: x), a: v.reglages)?.gainDB ?? .nan }
        let (g127, g0, g64) = (gain(127), gain(0), gain(64))
        let b = AffectationMIDI(canal: 16, sorte: .note, numero: 60, profil: "", bloc: v.id, cle: "muet", minimum: 0, maximum: 1)
        let coupe = b.appliquer(MessageMIDI(canal: 16, sorte: .note, numero: 60, valeur: 90), a: v.reglages)?.muet == true
        let relache = b.appliquer(MessageMIDI(canal: 16, sorte: .note, numero: 60, valeur: 0), a: v.reglages) == nil
        let plage = abs(g127 - 24) < 0.01 && abs(g0 + 60) < 0.01 && abs(g64 + 17.67) < 0.01
        let ok = vue && recus >= 2 && lecture && plage && coupe && relache
        journal.log(String(format: "TEST MIDI %@ : source virtuelle vue %@ ; messages reçus %d (attendu 2) ; lecture %@ ; CC 127 → %.2f dB, 0 → %.2f dB, 64 → %.2f dB (attendu 24, -60, -17,67) ; note appuyée coupe %@, relâchée sans effet %@",
                           ok ? "OK" : "ÉCHEC", vue ? "oui" : "non", recus, lecture ? "juste" : "FAUSSE", g127, g0, g64, coupe ? "oui" : "non", relache ? "oui" : "non"))
    }

    /// Compatibilité OBS (14/11) : comme un client d'OBS (le plugin OBS de
    /// la Stream Deck) : sous-protocole obswebsocket.json, Hello, Identify,
    /// puis GetVersion, GetSceneList, GetInputList, une requête inconnue et
    /// un lot de deux. Le serveur est ouvert le temps du test s'il était éteint.
    func testerCompatOBS() async {
        let obs = CompatOBS.shared
        let etaitActif = obs.actif
        if !etaitActif { obs.demarrer() }
        defer { if !etaitActif && !Preferences.shared.compatOBS { obs.arreter() } }
        for _ in 0..<40 where !obs.actif { try? await Task.sleep(for: .milliseconds(50)) }
        guard obs.actif else { journal.log("TEST COMPATIBILITÉ OBS non fait : \(obs.erreur ?? "serveur pas à l'écoute")"); return }
        let tache = URLSession.shared.webSocketTask(with: URL(string: "ws://127.0.0.1:\(CompatOBS.port)")!, protocols: ["obswebsocket.json"])
        tache.resume()
        final class Boite: @unchecked Sendable { let m = Mutex<[JSON]>([]) }
        let boite = Boite()
        let lecteur = Task {
            while !Task.isCancelled, let m = try? await tache.receive() {
                let j: JSON? = switch m {
                case .string(let t): JSON.lire(Data(t.utf8))
                case .data(let d): JSON.lire(d)
                @unknown default: nil
                }
                if let j { boite.m.withLock { $0.append(j) } }
            }
        }
        func lire(op: Int) async -> JSON? {
            for _ in 0..<100 {
                if let j = boite.m.withLock({ b -> JSON? in
                    guard let i = b.firstIndex(where: { $0["op"]?.nombre == Double(op) }) else { return nil }
                    return b.remove(at: i) }) { return j }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return nil
        }
        var n = 0
        func demander(_ type: String, _ donnees: JSON = [:]) async -> JSON? {
            n += 1
            let m: JSON = ["op": 6, "d": ["requestType": .texte(type), "requestId": .texte("t\(n)"), "requestData": donnees]]
            try? await tache.send(.string(m.chaine))
            return await lire(op: 7)?["d"]
        }
        var cas: [String] = []
        // Le bilan se lit à la fin dans « cas » : un « ok » changé par une
        // fonction imbriquée faisait dire à Swift que « ÉCHEC » ne pouvait
        // jamais s'afficher (« Will never be executed », 15/11).
        func noter(_ nom: String, _ juste: Bool, _ detail: String = "") { cas.append("\(nom) \(juste ? "OK" : "FAUX")\(detail)") }
        let hello = await lire(op: 0)
        noter("Hello", hello?["d"]?["rpcVersion"]?.nombre == 1)
        try? await tache.send(.string((["op": 1, "d": ["rpcVersion": 1]] as JSON).chaine))
        noter("Identified", await lire(op: 2)?["d"]?["negotiatedRpcVersion"]?.nombre == 1)
        let v = await demander("GetVersion")
        noter("GetVersion", v?["requestStatus"]?["code"]?.nombre == 100 && v?["responseData"]?["rpcVersion"]?.nombre == 1)
        let scenes = await demander("GetSceneList")
        let noms = scenes?["responseData"]?["scenes"]?.liste?.compactMap { $0["sceneName"]?.texte } ?? []
        noter("GetSceneList", Set(noms) == Set(Session.shared.profils) && scenes?["responseData"]?["currentProgramSceneName"]?.texte == Session.shared.profilActif,
              " (\(noms.count) profils)")
        let entrees = await demander("GetInputList")
        let nb = entrees?["responseData"]?["inputs"]?.liste?.count ?? -1
        noter("GetInputList", nb == Session.shared.graphe.noeuds.filter { $0.type == .volume }.count, " (\(nb) blocs Volume)")
        let inconnue = await demander("TriggerHotkeyByName")
        noter("requête inconnue", inconnue?["requestStatus"]?["code"]?.nombre == 204)
        let lot: JSON = ["op": 8, "d": ["requestId": "lot", "requests": .liste([["requestType": "GetStreamStatus"], ["requestType": "GetRecordStatus"]])]]
        try? await tache.send(.string(lot.chaine))
        let resultats = await lire(op: 9)?["d"]?["results"]?.liste ?? []
        noter("lot de 2", resultats.count == 2 && resultats.allSatisfy { $0["requestStatus"]?["code"]?.nombre == 100 }
              && resultats.first?["responseData"]?["outputActive"]?.bool == Session.shared.enMarche)
        let ok = !cas.contains { $0.contains(" FAUX") }
        journal.log("TEST COMPATIBILITÉ OBS \(ok ? "OK" : "ÉCHEC") : " + cas.joined(separator: " ; "))
        lecteur.cancel()
        tache.cancel(with: .normalClosure, reason: nil)
    }

    func testerPilotage() async {
        let serveur = ServeurPilotage.shared
        for _ in 0..<40 where !serveur.actif { try? await Task.sleep(for: .milliseconds(50)) }
        guard serveur.actif else { journal.log("TEST PILOTAGE ÉCHEC : serveur pas à l'écoute (\(serveur.erreur ?? "?"))"); return }
        let tache = URLSession.shared.webSocketTask(with: URL(string: "ws://127.0.0.1:\(ServeurPilotage.port)")!)
        tache.resume()
        defer { tache.cancel(with: .normalClosure, reason: nil) }
        // Les messages reçus vont dans une boîte, lue avec une limite de 2 s :
        // un test ne doit jamais rester bloqué (receive() ignore l'annulation,
        // l'essai du 29/10 à 20 h 21 est resté suspendu dessus).
        final class Boite: @unchecked Sendable { let m = Mutex<[JSON]>([]) }
        let boite = Boite()
        let lecteur = Task {
            while !Task.isCancelled, let m = try? await tache.receive() {
                let j: JSON? = switch m {
                case .string(let t): JSON.lire(Data(t.utf8))
                case .data(let d): JSON.lire(d)
                @unknown default: nil
                }
                if let j { boite.m.withLock { $0.append(j) } }
            }
        }
        defer { lecteur.cancel() }
        func lire() async -> JSON? {
            // 100 fois 20 ms : 2 s au plus.
            for _ in 0..<100 {
                if let j = boite.m.withLock({ b -> JSON? in b.isEmpty ? Optional<JSON>.none : b.removeFirst() }) { return j }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return nil
        }
        var n = 0
        func demander(_ commande: String, _ params: JSON = [:]) async -> JSON? {
            n += 1
            let m: JSON = ["op": "request", "id": .nombre(Double(n)), "command": .texte(commande), "params": params]
            try? await tache.send(.string(m.chaine))
            // Les événements peuvent arriver avant la réponse : on les passe.
            for _ in 0..<10 {
                guard let r = await lire() else { return nil }
                if r["op"]?.texte == "response" { return r }
            }
            return nil
        }
        var cas: [String] = []
        let bonjour = await lire()
        cas.append("bonjour \(bonjour?["op"]?.texte == "hello" && bonjour?["version"]?.nombre == 1 ? "OK" : "FAUX")")
        let debut = Date()
        let description = await demander("api.describe")
        let rtt = Date().timeIntervalSince(debut) * 1000
        let nombre = description?["result"]?["commands"]?.liste?.count ?? 0
        cas.append("api.describe \(nombre >= 17 ? "OK" : "FAUX") (\(nombre) commandes, \(String(format: "%.1f", rtt)) ms)")
        let etat = await demander("session.state")
        cas.append("session.state \(etat?["result"]?["profile"]?.texte == Session.shared.profilActif ? "OK" : "FAUX")")
        let profils = await demander("profiles.list")
        cas.append("profiles.list \(profils?["result"]?.liste?.count == Session.shared.profils.count ? "OK" : "FAUX")")
        let blocs = await demander("blocks.list")
        cas.append("blocks.list \(blocs?["result"]?.liste?.count == Session.shared.graphe.noeuds.count ? "OK" : "FAUX")")
        let inconnue = await demander("rien.du.tout")
        cas.append("commande inconnue \(inconnue?["error"]?["code"]?.texte == "unknown_command" ? "OK" : "FAUX")")
        let echo = await demander("api.echo", ["a": 1, "b": "é"])
        cas.append("écho \(echo?["result"] == ["a": 1, "b": "é"] ? "OK" : "FAUX")")
        if let premier = Session.shared.graphe.noeuds.first {
            let refus = await demander("blocks.set", ["block": .texte(premier.id.uuidString), "key": "cleQuiNExistePas", "value": 1])
            cas.append("réglage inconnu refusé \(refus?["error"]?["code"]?.texte == "invalid_value" ? "OK" : "FAUX")")
        }
        try? await tache.send(.string((["op": "request", "id": 99, "command": "events.subscribe", "params": ["events": ["session.*"]]] as JSON).chaine))
        var evenement = false, reponse = false
        for _ in 0..<4 {
            guard let m = await lire() else { break }
            if m["op"]?.texte == "event", m["event"]?.texte == "session.state" { evenement = true }
            if m["op"]?.texte == "response", m["id"]?.nombre == 99 { reponse = true }
            if evenement && reponse { break }
        }
        cas.append("abonnement et état initial \(evenement && reponse ? "OK" : "FAUX")")
        // Stream Deck (29/10) : un réglage changé par un autre client arrive en
        // événement ; l'état des enregistreurs arrive à l'abonnement. Le titre
        // du premier bloc est changé puis remis tel quel.
        if let premier = Session.shared.graphe.noeuds.first {
            // « Essai pilotage » resté d'un essai interrompu le 29/10 à 20 h 21 :
            // le titre d'origine était vide (le bloc affichait son type).
            let ancien = premier.reglages.titre.hasPrefix("Essai pilotage") ? "" : premier.reglages.titre
            // Toujours une valeur neuve : la même que l'actuelle ne changerait rien.
            let essai = "Essai pilotage \(Int.random(in: 1000...9999))"
            defer { Session.shared.modifier(premier.id) { $0.titre = ancien } }
            try? await tache.send(.string((["op": "request", "id": 100, "command": "events.subscribe",
                                             "params": ["events": ["blocks.changed", "recorders.state"]]] as JSON).chaine))
            var etatEnr = false
            for _ in 0..<4 {
                guard let m = await lire() else { break }
                if m["event"]?.texte == "recorders.state", m["data"]?["paused"] != nil { etatEnr = true }
                if m["id"]?.nombre == 100 { if etatEnr { break } }
            }
            cas.append("état des enregistreurs \(etatEnr ? "OK" : "FAUX")")
            let t0 = Date()
            Session.shared.modifier(premier.id) { $0.titre = essai }
            var vu = false
            for _ in 0..<6 {
                guard let m = await lire() else { break }
                if m["event"]?.texte == "blocks.changed",
                   m["data"]?["blocks"]?.liste?.contains(where: { $0["id"]?.texte == premier.id.uuidString && $0["settings"]?["titre"]?.texte == essai }) == true {
                    vu = true; break
                }
            }
            cas.append("réglage changé annoncé \(vu ? "OK" : "FAUX") (\(Int(Date().timeIntervalSince(t0) * 1000)) ms)")
        }
        let ok = !cas.contains { $0.contains("FAUX") }
        journal.log("TEST PILOTAGE \(ok ? "OK" : "ÉCHEC") : " + cas.joined(separator: " ; "))
    }

    func testerPlugins() async {
        let p = Plugins.shared
        guard let f = p.fiches.first(where: { $0.identite.nom.contains("AULowpass") }) else {
            journal.log("TEST PLUGINS ÉCHEC : AULowpass absent de la liste (\(p.fiches.count) plugins)"); return
        }
        p.verifier(f)
        for _ in 0..<120 {
            if p.verifications[f.cle] != .enCours { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        let v = p.verifications[f.cle] ?? .aucune
        let ok = v == .ok && p.visibles.contains(f.identite)
        journal.log("TEST PLUGINS \(ok ? "OK" : "ÉCHEC") : \(p.fiches.count) effets (\(p.fiches.filter { !$0.apple }.count) d'autres éditeurs), AULowpass \(f.v3 ? "AUv3" : "AUv2") \(f.version) : \(v), dans la bibliothèque \(p.visibles.contains(f.identite))")
    }
}
#endif
