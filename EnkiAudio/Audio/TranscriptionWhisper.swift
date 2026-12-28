//
//  TranscriptionWhisper.swift
//  Eko
//
//  Transcription par Whisper (OpenAI), sur le Mac, avec WhisperKit (licence
//  MIT, Argmax). Plusieurs modèles au choix, du plus léger au plus précis,
//  téléchargés une fois depuis Hugging Face (argmaxinc/whisperkit-coreml)
//  puis gardés dans Application Support › Eko › Whisper.
//

import AVFoundation
import Foundation
import Observation
#if canImport(WhisperKit)
import WhisperKit
#endif

/// Le moteur de reconnaissance d'un module Transcription.
enum MoteurTranscription: String, Codable, CaseIterable, Identifiable {
    case apple, whisper, qwen
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .apple: L("Apple (built in)", "Apple (intégré)")
        case .whisper: "Whisper"
        case .qwen: "Qwen3"
        }
    }
}

/// Les modèles proposés. Tailles approchées : 2 octets par paramètre
/// (Core ML en 16 bits), 39 millions de paramètres pour tiny, 1,55 milliard
/// pour large-v3.
enum ModeleWhisper: String, Codable, CaseIterable, Identifiable {
    case tiny = "openai_whisper-tiny"
    case base = "openai_whisper-base"
    case small = "openai_whisper-small"
    case medium = "openai_whisper-medium"
    case turbo = "openai_whisper-large-v3-v20240930_turbo"
    case large = "openai_whisper-large-v3"
    var id: String { rawValue }

    var nom: String {
        switch self {
        case .tiny: "Tiny"
        case .base: "Base"
        case .small: "Small"
        case .medium: "Medium"
        case .turbo: "Large v3 Turbo"
        case .large: "Large v3"
        }
    }

    var taille: String {
        switch self {
        case .tiny: L("≈ 80 MB", "≈ 80 Mo")
        case .base: L("≈ 150 MB", "≈ 150 Mo")
        case .small: L("≈ 490 MB", "≈ 490 Mo")
        case .medium: L("≈ 1.5 GB", "≈ 1,5 Go")
        case .turbo: L("≈ 1.6 GB", "≈ 1,6 Go")
        case .large: L("≈ 3.1 GB", "≈ 3,1 Go")
        }
    }

    var detail: String {
        switch self {
        case .tiny: L("Fastest, rough", "Le plus rapide, approximatif")
        case .base: L("Fast, fair", "Rapide, correct")
        case .small: L("Good balance", "Bon équilibre")
        case .medium: L("Accurate, slower", "Précis, plus lent")
        case .turbo: L("Nearly Large v3, much faster", "Presque Large v3, bien plus rapide")
        case .large: L("The most accurate, the slowest", "Le plus précis, le plus lent")
        }
    }
}

#if canImport(WhisperKit)
/// Téléchargement et place des modèles sur le disque.
@Observable
final class ModelesWhisper {
    static let shared = ModelesWhisper()
    /// Progression d'un téléchargement en cours, de 0 à 1.
    private(set) var progression: [ModeleWhisper: Double] = [:]
    private(set) var erreurs: [ModeleWhisper: String] = [:]
    private(set) var installes: Set<ModeleWhisper> = []

    let dossier: URL = NomApp.support.appending(path: "Whisper", directoryHint: .isDirectory)

    private init() { rafraichir() }

    /// Dossier du modèle, s'il est complet (le téléchargement a abouti).
    func dossierModele(_ m: ModeleWhisper) -> URL? {
        guard let chemin = UserDefaults.standard.string(forKey: "whisper." + m.rawValue),
              FileManager.default.fileExists(atPath: chemin) else { return nil }
        return URL(fileURLWithPath: chemin)
    }

    func rafraichir() { installes = Set(ModeleWhisper.allCases.filter { dossierModele($0) != nil }) }

    func telecharger(_ m: ModeleWhisper) {
        guard progression[m] == nil else { return }
        progression[m] = 0
        erreurs[m] = nil
        Journal.shared.log("Whisper : téléchargement du modèle \(m.nom) (\(m.taille))")
        let base = dossier
        Task {
            do {
                try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                let url = try await WhisperKit.download(variant: m.rawValue, downloadBase: base) { p in
                    let f = p.fractionCompleted
                    // Un relevé arrivé après la fin ne doit pas rouvrir la
                    // progression (vu le 27/10 : barre figée à 100 %).
                    Task { @MainActor in
                        let s = ModelesWhisper.shared
                        if s.progression[m] != nil { s.progression[m] = f }
                    }
                }
                UserDefaults.standard.set(url.path, forKey: "whisper." + m.rawValue)
                progression[m] = nil
                rafraichir()
                Journal.shared.log("Whisper : modèle \(m.nom) installé dans \(url.path)")
            } catch {
                progression[m] = nil
                erreurs[m] = error.localizedDescription
                Journal.shared.log("ERREUR Whisper : modèle \(m.nom) non téléchargé, \(error.localizedDescription)")
            }
        }
    }

    func supprimer(_ m: ModeleWhisper) {
        if let u = dossierModele(m) { try? FileManager.default.removeItem(at: u) }
        UserDefaults.standard.removeObject(forKey: "whisper." + m.rawValue)
        rafraichir()
        Journal.shared.log("Whisper : modèle \(m.nom) supprimé")
    }
}

/// Une transcription par Whisper. Le son est ramené à 16 kHz mono (le format
/// de Whisper), puis découpé en morceaux de 8 à 25 s, coupés dans le passage
/// le plus calme, pour ne pas trancher un mot.
final class TranscriptionWhisper: Transcripteur {
    let url: URL
    private(set) var texte = ""
    private(set) var provisoire = ""
    private(set) var etat = L("Loading the model…", "Chargement du modèle…")
    private var kit: WhisperKit?
    private var langue: String?
    private var decoupeur = DecoupeurVoix()
    private(set) var segments: [SegmentTexte] = []
    /// Début du prochain morceau dans le son, en secondes (les morceaux se
    /// suivent sans trou ni recouvrement).
    private var position = 0.0
    private var occupe = false
    private var enAttente: [[Float]] = []
    private var format16k = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private var convertisseur: AVAudioConverter?
    private let journal = Journal.shared

    init(url: URL) { self.url = url }

    func demarrer(modele: ModeleWhisper, locale: Locale) async throws {
        guard let dossier = ModelesWhisper.shared.dossierModele(modele) else {
            throw ErreurGraphe(description: L("Download the Whisper model \(modele.nom) first (Transcription inspector)",
                                              "Télécharge d'abord le modèle Whisper \(modele.nom) (inspecteur du module Transcription)"))
        }
        langue = locale.language.languageCode?.identifier
        let t0 = Date()
        let config = WhisperKitConfig(modelFolder: dossier.path, download: false)
        kit = try await WhisperKit(config)
        etat = L("Listening", "À l'écoute")
        journal.log(String(format: "Transcription Whisper prête : modèle %@, langue %@, chargé en %.1f s", modele.nom, langue ?? "auto", Date().timeIntervalSince(t0)))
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

    private func lancerSuivant() {
        guard !occupe, let kit, !enAttente.isEmpty else { return }
        let morceau = enAttente.removeFirst()
        let debutMorceau = position
        position += Double(morceau.count) / 16_000
        occupe = true
        provisoire = "…"
        var options = DecodingOptions()
        options.task = .transcribe
        options.language = langue
        options.detectLanguage = langue == nil
        Task {
            let t0 = Date()
            do {
                let r = try await kit.transcribe(audioArray: morceau, decodeOptions: options)
                let t = r.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty {
                    texte += (texte.isEmpty ? "" : " ") + t
                    segments.append(SegmentTexte(debut: debutMorceau, fin: debutMorceau + Double(morceau.count) / 16_000, texte: t))
                }
                let duree = Double(morceau.count) / 16_000
                journal.log(String(format: "Whisper : %.1f s de son transcrits en %.1f s", duree, Date().timeIntervalSince(t0)))
            } catch {
                journal.log("ERREUR Whisper : \(error.localizedDescription)")
            }
            occupe = false
            provisoire = ""
            lancerSuivant()
        }
    }

    func terminer() async {
        decouper(final: true)
        // Attend la fin des morceaux en cours (vérifié toutes les 100 ms).
        while occupe || !enAttente.isEmpty {
            if !occupe { lancerSuivant() }
            try? await Task.sleep(for: .milliseconds(100))
            if kit == nil { break }
        }
        etat = L("Finished", "Terminé")
        guard !texte.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (texte + "\n").write(to: url, atomically: true, encoding: .utf8)
            journal.log("Transcription Whisper écrite : \(url.lastPathComponent), \(texte.split(separator: " ").count) mots")
            Scripts.declencher(.transcription, fichier: url)
        } catch {
            journal.log("ERREUR : transcription non écrite, \(error.localizedDescription)")
        }
    }
}
#endif
