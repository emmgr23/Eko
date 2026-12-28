//
//  Transcription.swift
//  Eko
//
//  Module Transcription : le son traverse le module sans changer, et une
//  copie part vers la reconnaissance vocale d'Apple (SpeechAnalyzer, sur le
//  Mac, sans réseau). Le texte s'affiche dans le bloc et s'écrit dans un
//  fichier .txt à côté des enregistrements.
//

import AVFoundation
import Foundation
import Speech
import Observation

/// Côté temps réel : copie le son dans une file, sans rien changer.
nonisolated final class CopieTranscription: Traitement, @unchecked Sendable {
    /// 524 288 images (puissance de deux, exigée par la file) : 10,9 s de
    /// réserve à 48 kHz ; le fil principal relève toutes les 100 ms.
    let anneau = AnneauAudio(capacite: 524_288, canaux: 2)
    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        anneau.ecrire(g: g, d: d, images: n)
    }
}

/// Langues proposées ; « auto » suit la langue de l'interface.
enum LangueTranscription: String, Codable, CaseIterable, Identifiable {
    case auto, fr, en, es, de, it, pt
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .auto: L("Interface language", "Langue de l'interface")
        case .fr: "Français"
        case .en: "English"
        case .es: "Español"
        case .de: "Deutsch"
        case .it: "Italiano"
        case .pt: "Português"
        }
    }
    var locale: Locale {
        switch self {
        case .auto: .interface
        case .fr: Locale(identifier: "fr_FR")
        case .en: Locale(identifier: "en_US")
        case .es: Locale(identifier: "es_ES")
        case .de: Locale(identifier: "de_DE")
        case .it: Locale(identifier: "it_IT")
        case .pt: Locale(identifier: "pt_PT")
        }
    }
}

/// Ce qu'un moteur de transcription offre au module.
/// Un passage reconnu et son temps dans le son, en secondes.
struct SegmentTexte: Identifiable, Equatable {
    var id = UUID()
    var debut: Double
    var fin: Double
    var texte: String
}

protocol Transcripteur: AnyObject {
    var url: URL { get }
    /// Passages horodatés (morceaux de Whisper et Qwen, résultats d'Apple).
    var segments: [SegmentTexte] { get }
    var texte: String { get }
    var provisoire: String { get }
    var etat: String { get }
    func nourrir(_ tampon: AVAudioPCMBuffer)
    func terminer() async
}

/// Écrit le texte déjà reconnu à chaque nouveau morceau, pas seulement à
/// l'arrêt (28/10) : un plantage ou une coupure de courant ne perd plus
/// toute la session. Écriture atomique, quelques Ko : rien à craindre.
func ecrireTexteEnCours(_ texte: String, _ url: URL) {
    guard !texte.isEmpty else { return }
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? (texte + "\n").write(to: url, atomically: true, encoding: .utf8)
}

/// Une transcription en cours : reçoit le son, garde le texte, l'écrit.
final class Transcription: Transcripteur {
    let url: URL
    private(set) var segments: [SegmentTexte] = []
    private(set) var texte = ""
    private(set) var provisoire = ""
    private(set) var etat = L("Preparing…", "Préparation…")
    private var analyseur: SpeechAnalyzer?
    private var entree: AsyncStream<AnalyzerInput>.Continuation?
    private var format: AVAudioFormat?
    private var convertisseur: AVAudioConverter?
    private var resultats: Task<Void, Never>?
    private let journal = Journal.shared

    init(url: URL) { self.url = url }

    /// Prépare la reconnaissance (et télécharge la langue si besoin).
    func demarrer(locale: Locale) async throws {
        guard SpeechTranscriber.isAvailable else {
            throw ErreurGraphe(description: L("Speech recognition is not available on this Mac", "La reconnaissance vocale n'est pas disponible sur ce Mac"))
        }
        guard let langue = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw ErreurGraphe(description: L("This language is not supported", "Cette langue n'est pas prise en charge"))
        }
        let transcripteur = SpeechTranscriber(locale: langue, preset: .timeIndexedProgressiveTranscription)
        if let demande = try await AssetInventory.assetInstallationRequest(supporting: [transcripteur]) {
            etat = L("Downloading the language…", "Téléchargement de la langue…")
            journal.log("Transcription : téléchargement du modèle \(langue.identifier)")
            try await demande.downloadAndInstall()
        }
        format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcripteur])
        let (sequence, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        entree = continuation
        let a = SpeechAnalyzer(modules: [transcripteur])
        try await a.start(inputSequence: sequence)
        analyseur = a
        etat = L("Listening", "À l'écoute")
        journal.log("Transcription prête : \(langue.identifier), format \(Int(format?.sampleRate ?? 0)) Hz")
        resultats = Task { [weak self] in
            do {
                for try await r in transcripteur.results {
                    let t = String(r.text.characters)
                    guard let self else { return }
                    if r.isFinal {
                        self.texte += (self.texte.isEmpty ? "" : " ") + t.trimmingCharacters(in: .whitespaces)
                        self.provisoire = ""
                        let debut = r.range.start.seconds, fin = r.range.end.seconds
                        if debut.isFinite, fin.isFinite { self.segments.append(SegmentTexte(debut: debut, fin: fin, texte: t.trimmingCharacters(in: .whitespaces))) }
                    } else {
                        self.provisoire = t
                    }
                }
            } catch {
                self?.journal.log("ERREUR transcription : \(error.localizedDescription)")
            }
        }
    }

    /// Un morceau de son (n'importe quel format PCM), converti au format
    /// demandé par la reconnaissance.
    func nourrir(_ tampon: AVAudioPCMBuffer) {
        guard let entree, let format else { return }
        if convertisseur == nil || convertisseur?.inputFormat != tampon.format {
            convertisseur = AVAudioConverter(from: tampon.format, to: format)
        }
        guard let c = convertisseur else { return }
        let capacite = AVAudioFrameCount(Double(tampon.frameLength) * format.sampleRate / tampon.format.sampleRate) + 1024
        guard let sortie = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacite) else { return }
        var donne = false
        var erreur: NSError?
        c.convert(to: sortie, error: &erreur) { _, statut in
            if donne { statut.pointee = .noDataNow; return nil }
            donne = true
            statut.pointee = .haveData
            return tampon
        }
        if sortie.frameLength > 0 { entree.yield(AnalyzerInput(buffer: sortie)) }
    }

    /// Fin : tout le son reçu est transcrit, puis le texte est écrit.
    func terminer() async {
        entree?.finish()
        entree = nil
        try? await analyseur?.finalizeAndFinishThroughEndOfInput()
        await resultats?.value
        if !provisoire.isEmpty { texte += (texte.isEmpty ? "" : " ") + provisoire; provisoire = "" }
        etat = L("Finished", "Terminé")
        guard !texte.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (texte + "\n").write(to: url, atomically: true, encoding: .utf8)
            journal.log("Transcription écrite : \(url.lastPathComponent), \(texte.split(separator: " ").count) mots")
            Scripts.declencher(.transcription, fichier: url)
        } catch {
            journal.log("ERREUR : transcription non écrite, \(error.localizedDescription)")
        }
    }
}

/// Relie les modules Transcription du moteur à leur reconnaissance : relève
/// la copie du son toutes les 100 ms et la passe à la reconnaissance.
@Observable
final class Transcriptions {
    static let shared = Transcriptions()

    // Document de chaque module (28/10, 10 h 20) : le texte reconnu y est
    // ajouté au fur et à mesure, et l'utilisateur peut le corriger à tout
    // moment ; c'est lui qui est écrit dans le fichier, pas le texte brut
    // du moteur. `consommes` : caractères du moteur déjà repris.
    private(set) var documents: [UUID: String] = [:]
    private var consommes: [UUID: Int] = [:]
    private var aEcrire: Set<UUID> = []

    /// Le texte du module, corrections comprises.
    func document(_ id: UUID) -> String { documents[id] ?? "" }
    /// Le texte en cours de reconnaissance, pas encore définitif.
    func provisoire(_ id: UUID) -> String { actives[id]?.provisoire ?? "" }

    func modifierDocument(_ id: UUID, _ texte: String) {
        guard documents[id] != texte else { return }
        documents[id] = texte
        ecrireDocument(id)
    }

    /// Reprend ce que le moteur a reconnu depuis la dernière fois.
    private func reprendre(_ id: UUID) {
        guard let t = actives[id] else { return }
        let brut = t.texte
        let deja = consommes[id] ?? 0
        guard brut.count > deja else { return }
        let nouveau = String(brut.dropFirst(deja)).trimmingCharacters(in: .whitespaces)
        consommes[id] = brut.count
        guard !nouveau.isEmpty else { return }
        let doc = documents[id] ?? ""
        let sep = doc.isEmpty || doc.hasSuffix(" ") || doc.hasSuffix("\n") ? "" : " "
        documents[id] = doc + sep + nouveau
        aEcrire.insert(id)
    }

    private func ecrireDocument(_ id: UUID) {
        aEcrire.remove(id)
        guard let url = actives[id]?.url else { return }
        ecrireTexteEnCours(documents[id] ?? "", url)
    }
    /// Toutes les langues de la reconnaissance de macOS, lues une fois.
    private(set) var langues: [String] = []

    func chargerLangues() async {
        guard langues.isEmpty else { return }
        let l = await SpeechTranscriber.supportedLocales.map(\.identifier)
        langues = l.sorted { Self.nomLangue($0).localizedStandardCompare(Self.nomLangue($1)) == .orderedAscending }
    }

    /// « Français (France) », dans la langue de l'interface.
    static func nomLangue(_ id: String) -> String {
        Locale.interface.localizedString(forIdentifier: id)?.capitalized(with: .interface) ?? id
    }
    private(set) var actives: [UUID: any Transcripteur] = [:]
    private var copies: [UUID: (CopieTranscription, Double)] = [:]
    private var minuteur: Timer?
    private let tg = UnsafeMutablePointer<Float>.allocate(capacity: 48_000)
    private let td = UnsafeMutablePointer<Float>.allocate(capacity: 48_000)

    // MARK: Orateurs (28/10)

    /// Nom de l'orateur de chaque module (vide : aucun).
    private var orateurs: [UUID: String] = [:]
    private var profilConversation = ""
    private var debutConversation = Date()
    private(set) var conversation: URL?
    private var derniereConversation = ""
    private var tick = 0

    /// Avant ouvrir : le premier module d'une nouvelle session remet la
    /// conversation à zéro.
    func noterOrateur(_ id: UUID, _ nom: String, profil: String) {
        if copies.isEmpty { orateurs = [:]; conversation = nil; derniereConversation = ""; debutConversation = .now }
        profilConversation = profil
        let n = nom.trimmingCharacters(in: .whitespaces)
        orateurs[id] = n.isEmpty ? nil : n
    }

    /// À partir de deux modules avec un orateur : un fichier commun, chaque
    /// passage avec son heure dans la session et son orateur, dans l'ordre.
    static func conversation(_ passages: [(orateur: String, segment: SegmentTexte)]) -> String {
        passages.sorted { $0.segment.debut < $1.segment.debut }.map { p in
            let s = Int(p.segment.debut.rounded(.down))
            return String(format: "[%d:%02d:%02d] ", s / 3600, s / 60 % 60, s % 60) + p.orateur + " : " + p.segment.texte.trimmingCharacters(in: .whitespaces)
        }.joined(separator: "\n") + "\n"
    }

    private func ecrireConversation() {
        let nommes = orateurs.compactMap { id, nom in actives[id].map { (nom, $0) } }
        guard nommes.count >= 2 else { return }
        let texte = Self.conversation(nommes.flatMap { nom, t in t.segments.map { (orateur: nom, segment: $0) } })
        guard texte != derniereConversation else { return }
        if conversation == nil, let premier = nommes.first?.1.url {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
            conversation = premier.deletingLastPathComponent()
                .appending(path: "\(profilConversation) \(f.string(from: debutConversation)) · \(L("conversation", "conversation")).txt")
        }
        guard let u = conversation else { return }
        derniereConversation = texte
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? texte.write(to: u, atomically: true, encoding: .utf8)
    }

    func ouvrir(_ id: UUID, copie: CopieTranscription, fe: Double, locale: Locale, url: URL,
                moteur: MoteurTranscription = .apple, modele: ModeleWhisper = .turbo, modeleQwen: ModeleQwen = .grand) {
        copies[id] = (copie, fe)
        // Nouvelle session, nouveau fichier : document vide.
        documents[id] = ""; consommes[id] = 0
        if moteur == .qwen {
            let t = TranscriptionQwen(url: url)
            actives[id] = t
            Task {
                do { try await t.demarrer(modele: modeleQwen, locale: locale) }
                catch { Journal.shared.log("ERREUR transcription Qwen : \(error)") }
            }
            demarrerMinuteur()
            return
        }
        #if canImport(WhisperKit)
        let whisper = moteur == .whisper
        #else
        let whisper = false
        if moteur == .whisper { Journal.shared.log("Transcription : Whisper n'est pas inclus dans cette version, reconnaissance d'Apple à la place") }
        #endif
        if whisper {
            #if canImport(WhisperKit)
            let t = TranscriptionWhisper(url: url)
            actives[id] = t
            Task {
                do { try await t.demarrer(modele: modele, locale: locale) }
                catch { Journal.shared.log("ERREUR transcription Whisper : \(error)") }
            }
            #endif
        } else {
            let t = Transcription(url: url)
            actives[id] = t
            Task {
                do { try await t.demarrer(locale: locale) }
                catch { Journal.shared.log("ERREUR transcription : \(error)") }
            }
        }
        demarrerMinuteur()
    }

    private func demarrerMinuteur() {
        if minuteur == nil {
            let m = Timer(timeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { Transcriptions.shared.relever() } }
            RunLoop.main.add(m, forMode: .common)
            minuteur = m
        }
    }

    private func relever() {
        for id in copies.keys { reprendre(id) }
        for id in aEcrire { ecrireDocument(id) }
        // Le fichier commun une fois par seconde (10 relevés de 100 ms).
        tick += 1
        if tick % 10 == 0 { ecrireConversation() }
        for (id, (copie, fe)) in copies {
            guard let t = actives[id], let format = AVAudioFormat(standardFormatWithSampleRate: fe, channels: 1) else { continue }
            while true {
                // 48 000 images au plus par relevé : 1 s à 48 kHz.
                let n = copie.anneau.lire(g: tg, d: td, images: 48_000)
                if n == 0 { break }
                guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)),
                      let m = b.floatChannelData?[0] else { break }
                // Un seul canal : la moyenne de gauche et droite.
                for i in 0..<n { m[i] = (tg[i] + td[i]) * 0.5 }
                b.frameLength = AVAudioFrameCount(n)
                t.nourrir(b)
            }
        }
    }

    func fermerTout() {
        relever()
        minuteur?.invalidate(); minuteur = nil
        let aFinir = Array(actives)
        copies = [:]
        Task {
            for (id, t) in aFinir {
                await t.terminer()
                // Le dernier morceau, reconnu pendant terminer, puis le
                // document (corrections comprises) par-dessus le fichier
                // que le moteur vient d'écrire avec son texte brut.
                reprendre(id)
                ecrireDocument(id)
            }
            ecrireConversation()
            if let c = conversation { Journal.shared.log("Transcription : conversation écrite dans « \(c.lastPathComponent) »") }
        }
    }

    /// Le fichier texte du module, en cours ou de la dernière session.
    func fichier(_ id: UUID) -> URL? { actives[id]?.url }

    func texte(_ id: UUID) -> String? {
        guard let t = actives[id] else { return nil }
        let tout = ((documents[id] ?? t.texte) + " " + t.provisoire).trimmingCharacters(in: .whitespaces)
        return tout.isEmpty ? t.etat : tout
    }
}
