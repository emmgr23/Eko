//
//  TranscriptionQwen.swift
//  Eko
//
//  Transcription par Qwen3-ASR, sur le Mac, avec MLX (paquet Python
//  qwen3-asr-mlx, licence MIT). Demande du 28/10 : Emm s'en sert dans
//  Nemeka et le trouve très bon. Eko reprend l'installation de Nemeka
//  (environnement Python et modèles déjà téléchargés), sans rien
//  retélécharger.
//
//  Différence avec Nemeka : Nemeka relance Python et recharge le modèle à
//  chaque dictée. Ici le son arrive en continu par morceaux de 8 à 25 s :
//  un seul processus Python garde le modèle chargé et reçoit les morceaux
//  un par un (une ligne JSON par morceau, une ligne JSON par réponse).
//

import AVFoundation
import Foundation
import Synchronization

/// Les deux modèles que Nemeka propose (conversions bf16 de mlx-community ;
/// les versions quantifiées ne se chargent pas avec ce paquet).
enum ModeleQwen: String, Codable, CaseIterable, Identifiable {
    case grand = "Qwen3-ASR-1.7B-bf16"
    case petit = "Qwen3-ASR-0.6B-bf16"
    var id: String { rawValue }
    var nom: String { self == .grand ? "Qwen3-ASR 1.7B" : "Qwen3-ASR 0.6B" }
    var taille: String { self == .grand ? L("≈ 3.5 GB", "≈ 3,5 Go") : L("≈ 1.3 GB", "≈ 1,3 Go") }
}

/// Où trouver Python et les modèles : le dossier de Nemeka (ou ses anciens
/// noms), réglable dans Nemeka par qwen-asr.json.
enum RuntimeQwen {
    struct Trouve {
        let base: URL
        let python: URL
        let modeles: [ModeleQwen: URL]
    }

    /// Noms du dossier de Nemeka, du plus récent au plus ancien (repris de
    /// AppFolders.legacyNames dans Nemeka).
    static let nomsNemeka = ["Nemeka", "Nemek", "Nizu", "Khepri", "Kortex"]

    static func chercher() -> Trouve? {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for nom in nomsNemeka {
            let dossier = support.appending(path: nom, directoryHint: .isDirectory)
            var base = dossier
            // Nemeka laisse choisir l'emplacement : il est écrit dans qwen-asr.json.
            if let d = try? Data(contentsOf: dossier.appending(path: "qwen-asr.json")),
               let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let chemin = j["baseDirectory"] as? String, !chemin.isEmpty {
                base = URL(fileURLWithPath: chemin, isDirectory: true)
            }
            let python = base.appending(path: "Runtime/qwen-asr/venv/bin/python3")
            guard fm.isExecutableFile(atPath: python.path) else { continue }
            var modeles: [ModeleQwen: URL] = [:]
            for m in ModeleQwen.allCases {
                let u = base.appending(path: "Models/ASR/Qwen3-ASR/\(m.rawValue)", directoryHint: .isDirectory)
                let contenu = (try? fm.contentsOfDirectory(atPath: u.path)) ?? []
                if contenu.contains("config.json") && contenu.contains(where: { $0.hasSuffix(".safetensors") }) { modeles[m] = u }
            }
            return Trouve(base: base, python: python, modeles: modeles)
        }
        return nil
    }

    /// Le petit serveur : charge le modèle une fois, puis transcrit chaque
    /// fichier reçu sur l'entrée standard. Jamais de réseau (HF_HUB_OFFLINE).
    static let script = """
    import sys, json, os, time
    os.environ.setdefault("HF_HUB_OFFLINE", "1")
    os.environ.setdefault("TRANSFORMERS_OFFLINE", "1")
    t0 = time.time()
    try:
        from qwen3_asr_mlx import Qwen3ASR
        modele = Qwen3ASR.from_pretrained(sys.argv[1])
    except Exception as e:
        print(json.dumps({"erreur": "chargement : " + str(e)}), flush=True)
        sys.exit(1)
    print(json.dumps({"pret": True, "charge": time.time() - t0}), flush=True)
    for ligne in sys.stdin:
        try:
            d = json.loads(ligne)
            t = time.time()
            if d.get("langue"):
                r = modele.transcribe(d["audio"], language=d["langue"])
            else:
                r = modele.transcribe(d["audio"])
            print(json.dumps({"texte": r.text, "langue": r.language, "calcul": time.time() - t}), flush=True)
        except Exception as e:
            print(json.dumps({"erreur": str(e)}), flush=True)
    """
}

/// Fin de la sortie d'erreur, écrite depuis le fil de lecture du tube.
nonisolated final class FinErreurs: @unchecked Sendable {
    private let verrou = Mutex("")
    func ajouter(_ t: String) { verrou.withLock { $0 = String(($0 + t).suffix(2000)) } }
    var texte: String { verrou.withLock { $0 } }
}

/// Le processus Python, ses tubes, et la lecture ligne par ligne.
final class ServeurQwen {
    private let processus = Process()
    private let entree = Pipe()
    private let sortie = Pipe()
    private let erreurs = Pipe()
    /// Lignes reçues pas encore lues, morceau de ligne en cours, et la
    /// lecture qui attend (une seule à la fois : un morceau après l'autre).
    private var lignes: [String] = []
    private var morceau = ""
    private var attente: CheckedContinuation<String?, Never>?
    private var ferme = false
    /// Les 2 000 derniers caractères écrits sur la sortie d'erreur, pour le journal.
    private let fin = FinErreurs()

    init(python: URL, modele: URL) throws {
        let dossier = NomApp.support.appending(path: "Qwen", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let script = dossier.appending(path: "enki_qwen.py")
        try RuntimeQwen.script.write(to: script, atomically: true, encoding: .utf8)
        processus.executableURL = python
        processus.arguments = [script.path, modele.path]
        processus.standardInput = entree
        processus.standardOutput = sortie
        processus.standardError = erreurs
        sortie.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            let t = String(decoding: d, as: UTF8.self)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.recevoir(t, fin: d.isEmpty) } }
        }
        erreurs.fileHandleForReading.readabilityHandler = { [fin] h in
            let t = String(decoding: h.availableData, as: UTF8.self)
            fin.ajouter(t)
        }
        try processus.run()
    }

    var erreursRecentes: String { fin.texte }

    private func recevoir(_ t: String, fin: Bool) {
        if fin { ferme = true; sortie.fileHandleForReading.readabilityHandler = nil }
        morceau += t
        while let i = morceau.firstIndex(of: "\n") {
            lignes.append(String(morceau[..<i]))
            morceau = String(morceau[morceau.index(after: i)...])
        }
        if let a = attente {
            if !lignes.isEmpty { attente = nil; a.resume(returning: lignes.removeFirst()) }
            else if ferme { attente = nil; a.resume(returning: nil) }
        }
    }

    private func ligne() async -> String? {
        if !lignes.isEmpty { return lignes.removeFirst() }
        if ferme { return nil }
        return await withCheckedContinuation { attente = $0 }
    }

    /// La prochaine réponse du serveur, ou nil s'il s'est arrêté.
    func lire() async -> [String: Any]? {
        while true {
            guard let l = await ligne() else { return nil }
            if let d = l.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return j }
            // Une ligne qui n'est pas du JSON (un avertissement imprimé par
            // une bibliothèque) : on passe à la suivante.
        }
    }

    func envoyer(_ d: [String: Any]) {
        guard processus.isRunning, let data = try? JSONSerialization.data(withJSONObject: d) else { return }
        entree.fileHandleForWriting.write(data + Data([0x0A]))
    }

    func arreter() {
        erreurs.fileHandleForReading.readabilityHandler = nil
        sortie.fileHandleForReading.readabilityHandler = nil
        if let a = attente { attente = nil; a.resume(returning: nil) }
        if processus.isRunning { processus.terminate() }
    }
    deinit { arreter() }
}

/// Une transcription par Qwen3-ASR : même découpage que Whisper (16 kHz
/// mono, morceaux de 8 à 25 s coupés dans le passage le plus calme).
final class TranscriptionQwen: Transcripteur {
    let url: URL
    private(set) var texte = ""
    private(set) var provisoire = ""
    private(set) var etat = L("Loading the model…", "Chargement du modèle…")
    private var serveur: ServeurQwen?
    private var langue: String?
    private var decoupeur = DecoupeurVoix()
    private(set) var segments: [SegmentTexte] = []
    /// Début du prochain morceau dans le son, en secondes (les morceaux se
    /// suivent sans trou ni recouvrement).
    private var position = 0.0
    private var occupe = false
    private var enAttente: [[Float]] = []
    private let format16k = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private var convertisseur: AVAudioConverter?
    private let dossierMorceaux = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-qwen-\(UUID().uuidString)")
    private var numero = 0
    private let journal = Journal.shared

    init(url: URL) { self.url = url }

    func demarrer(modele: ModeleQwen, locale: Locale) async throws {
        guard let r = RuntimeQwen.chercher() else {
            throw ErreurGraphe(description: L("Qwen3-ASR is not installed: install it in Nemeka (Settings › Speech to Text › Local)",
                                              "Qwen3-ASR n'est pas installé : installe-le dans Nemeka (Réglages › Speech to Text › Local)"))
        }
        guard let dossier = r.modeles[modele] else {
            throw ErreurGraphe(description: L("The model \(modele.nom) is not downloaded in Nemeka", "Le modèle \(modele.nom) n'est pas téléchargé dans Nemeka"))
        }
        langue = locale.language.languageCode?.identifier
        try FileManager.default.createDirectory(at: dossierMorceaux, withIntermediateDirectories: true)
        let t0 = Date()
        let s = try ServeurQwen(python: r.python, modele: dossier)
        serveur = s
        guard let reponse = await s.lire(), reponse["pret"] as? Bool == true else {
            let e = s.erreursRecentes.split(separator: "\n").suffix(3).joined(separator: " | ")
            s.arreter(); serveur = nil
            throw ErreurGraphe(description: "Qwen3-ASR : " + e)
        }
        etat = L("Listening", "À l'écoute")
        journal.log(String(format: "Transcription Qwen prête : modèle %@, langue %@, chargé en %.1f s (Python de %@)",
                           modele.nom, langue ?? "auto", Date().timeIntervalSince(t0), r.base.path))
        lancerSuivant()
    }

    func nourrir(_ b: AVAudioPCMBuffer) {
        if convertisseur == nil || convertisseur?.inputFormat != b.format {
            convertisseur = AVAudioConverter(from: b.format, to: format16k)
        }
        guard let c = convertisseur,
              let sortie = AVAudioPCMBuffer(pcmFormat: format16k, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 16_000 / b.format.sampleRate) + 1024)
        else { return }
        var donne = false
        var erreur: NSError?
        c.convert(to: sortie, error: &erreur) { _, statut in
            if donne { statut.pointee = .noDataNow; return nil }
            donne = true; statut.pointee = .haveData
            return b
        }
        if let p = sortie.floatChannelData?[0] { decoupeur.ajouter(p, Int(sortie.frameLength)) }
        decouper(final: false)
    }

    /// Découpage : voir DecoupeurVoix (8 à 25 s, coupé dans un calme).
    private func decouper(final: Bool) {
        while let m = decoupeur.prendre(final: final) {
            enAttente.append(m)
            if final { break }
        }
        lancerSuivant()
    }

    /// Écrit le morceau en WAV 16 kHz mono : le paquet lit un fichier.
    private func ecrire(_ morceau: [Float]) -> URL? {
        numero += 1
        let u = dossierMorceaux.appending(path: "morceau-\(numero).wav")
        guard let f = try? AVAudioFile(forWriting: u, settings: format16k.settings),
              let b = AVAudioPCMBuffer(pcmFormat: format16k, frameCapacity: AVAudioFrameCount(morceau.count)) else { return nil }
        b.frameLength = AVAudioFrameCount(morceau.count)
        morceau.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: morceau.count) }
        do { try f.write(from: b) } catch { return nil }
        return u
    }

    private func lancerSuivant() {
        guard !occupe, let serveur, !enAttente.isEmpty else { return }
        let morceau = enAttente.removeFirst()
        let debutMorceau = position
        position += Double(morceau.count) / 16_000
        guard let fichier = ecrire(morceau) else { journal.log("ERREUR Qwen : morceau non écrit"); return }
        occupe = true
        provisoire = "…"
        var demande: [String: Any] = ["audio": fichier.path]
        if let langue { demande["langue"] = langue }
        serveur.envoyer(demande)
        Task {
            let t0 = Date()
            let r = await serveur.lire()
            try? FileManager.default.removeItem(at: fichier)
            let duree = Double(morceau.count) / 16_000
            if let t = (r?["texte"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                if !t.isEmpty {
                    texte += (texte.isEmpty ? "" : " ") + t
                    segments.append(SegmentTexte(debut: debutMorceau, fin: debutMorceau + Double(morceau.count) / 16_000, texte: t))
                }
                journal.log(String(format: "Qwen : %.1f s de son transcrits en %.1f s", duree, Date().timeIntervalSince(t0)))
            } else {
                let e = (r?["erreur"] as? String) ?? serveur.erreursRecentes.split(separator: "\n").suffix(2).joined(separator: " | ")
                journal.log("ERREUR Qwen : \(e)")
                if r == nil { self.serveur = nil }   // le processus s'est arrêté
            }
            occupe = false
            provisoire = ""
            lancerSuivant()
        }
    }

    func terminer() async {
        decouper(final: true)
        // Attend la fin des morceaux en cours (vérifié toutes les 100 ms).
        while serveur != nil && (occupe || !enAttente.isEmpty) {
            if !occupe { lancerSuivant() }
            try? await Task.sleep(for: .milliseconds(100))
        }
        serveur?.arreter(); serveur = nil
        try? FileManager.default.removeItem(at: dossierMorceaux)
        etat = L("Finished", "Terminé")
        guard !texte.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (texte + "\n").write(to: url, atomically: true, encoding: .utf8)
            journal.log("Transcription Qwen écrite : \(url.lastPathComponent), \(texte.split(separator: " ").count) mots")
            Scripts.declencher(.transcription, fichier: url)
        } catch {
            journal.log("ERREUR : transcription non écrite, \(error.localizedDescription)")
        }
    }
}
