//
//  DocumentMontage.swift
//  Eko
//
//  Le fichier ouvert dans le Montage : sélection, vue, annuler et rétablir,
//  écoute et export.
//

import Foundation
import AVFoundation
import Observation

@Observable final class Montage {
    static let shared = Montage()

    struct Etape {
        var nom: String
        var modifications: [Modification]
        var octets: Int { modifications.reduce(0) { $0 + $1.octets } }
    }

    private(set) var url: URL?
    private(set) var piste: Piste?
    private(set) var apercu = ApercuOnde()
    /// Sélection en images ; nil : rien de sélectionné.
    var selection: Range<Int>?
    /// Marqueurs posés (28/10) : position en images et nom. Ils ne bougent
    /// pas avec les coupes ; ceux qui dépassent la fin sont ramenés dessus.
    struct Marqueur: Identifiable, Equatable { var id = UUID(); var position: Int; var nom: String }
    var marqueurs: [Marqueur] = []

    func ajouterMarqueur() {
        guard let p = piste else { return }
        let pos = min(p.images, selection.map { $0.lowerBound } ?? tete)
        marqueurs.append(Marqueur(position: pos, nom: L("Marker \(marqueurs.count + 1)", "Marqueur \(marqueurs.count + 1)")))
        marqueurs.sort { $0.position < $1.position }
    }
    /// Curseur : où la lecture commence sans sélection.
    var tete = 0
    /// Plage d'images affichée dans la fenêtre (zoom).
    var vue: Range<Int> = 0..<1
    private(set) var chargement = false
    private(set) var exportEnCours = false
    private(set) var dernierExport: URL?
    var erreur: String?
    private(set) var annulations: [Etape] = []
    private(set) var retablissements: [Etape] = []
    let lecteur = LecteurMontage()

    /// 1 Go de retours en arrière au plus : environ 35 min de stéréo à
    /// 48 kHz. Au delà, les plus anciens sont oubliés (on en garde toujours un).
    private let memoireAnnulations = 1 << 30

    var modifie: Bool { !annulations.isEmpty }

    /// « MP3 · 44,1 kHz · stéréo · 0:03.000 », sous le titre de la fenêtre.
    var sousTitre: String {
        guard let p = piste else { return L("Open a sound file", "Ouvre un fichier son") }
        let khz = (p.fe / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(.interface))
        let canaux = p.canauxOrigine == 1 ? "mono" : p.canauxOrigine == 2 ? L("stereo", "stéréo") : L("\(p.canauxOrigine) channels", "\(p.canauxOrigine) canaux")
        return "\(p.origine) · \(khz) kHz · \(canaux) · \(Temps.texte(p.images, fe: p.fe))" + (modifie ? L(" · edited", " · modifié") : "")
    }
    var nom: String { url?.deletingPathExtension().lastPathComponent ?? "" }

    // MARK: Ouvrir

    /// Fichier demandé alors qu'un montage modifié est ouvert : la fenêtre
    /// demande confirmation avant de le remplacer.
    var enAttente: URL?

    /// Ouvre, ou demande confirmation si des modifications seraient perdues.
    func demander(_ u: URL) {
        if modifie && u != url { enAttente = u } else if u != url || piste == nil { ouvrir(u) }
    }

    func ouvrir(_ u: URL) {
        lecteur.arreter()
        chargement = true
        erreur = nil
        let t0 = Date()
        Task {
            do {
                let p = try await Task.detached { try FichierMontage.lire(u) }.value
                let a = await Task.detached { ApercuOnde(p) }.value
                installer(p, apercu: a, url: u)
                Journal.shared.log("Montage : ouvert « \(u.lastPathComponent) », \(p.origine), \(Int(p.fe)) Hz, \(p.canauxOrigine) canal(aux), \(p.images) images (\(String(format: "%.2f", p.duree)) s) en \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
            } catch let e as ErreurMontage {
                erreur = e.message
                Journal.shared.log("Montage : \(e.errorDescription ?? "erreur")")
            } catch {
                erreur = error.localizedDescription
            }
            chargement = false
        }
    }

    /// Ouverture immédiate, pour les tests et les captures.
    func ouvrirToutDeSuite(_ u: URL) throws {
        let p = try FichierMontage.lire(u)
        installer(p, apercu: ApercuOnde(p), url: u)
    }

    private func installer(_ p: Piste, apercu a: ApercuOnde, url u: URL) {
        piste = p
        apercu = a
        url = u
        selection = nil
        tete = 0
        vue = 0..<max(1, p.images)
        annulations = []
        retablissements = []
        dernierExport = nil
    }

    func fermer() {
        lecteur.arreter()
        piste = nil; url = nil; selection = nil; annulations = []; retablissements = []; erreur = nil; marqueurs = []
    }

    // MARK: Modifier

    /// Plage visée : la sélection, ou tout le son.
    var cible: Range<Int> {
        guard let p = piste else { return 0..<0 }
        if let s = selection, !s.isEmpty { return s }
        return 0..<p.images
    }

    func supprimer() {
        guard let s = selection, !s.isEmpty, let p = piste, s.count < p.images else { return }
        executer(L("Delete", "Supprimer"), Operations.supprimer(p, s))
        selection = nil
        tete = s.lowerBound
    }

    func garder() {
        guard let s = selection, !s.isEmpty, let p = piste else { return }
        executer(L("Trim", "Garder la sélection"), Operations.garder(p, s))
        selection = nil
        tete = 0
        if let n = piste?.images { vue = 0..<max(1, n) }
    }

    func silence() {
        guard let p = piste, let s = selection, !s.isEmpty else { return }
        executer(L("Silence", "Silence"), Operations.silence(p, s))
    }

    func gain(_ dB: Double) {
        guard let p = piste, dB != 0 else { return }
        executer(L("Gain", "Gain") + String(format: " %+.1f dB", dB), Operations.gain(p, cible, dB: dB))
    }

    func normaliser() {
        guard let p = piste, let m = Operations.normaliser(p, cible) else { return }
        executer(L("Normalize", "Normaliser"), m)
    }

    func fondu(entree: Bool) {
        guard let p = piste, let s = selection, s.count > 1 else { return }
        executer(entree ? L("Fade in", "Fondu d'entrée") : L("Fade out", "Fondu de sortie"), Operations.fondu(p, s, entree: entree))
    }

    /// Remplace des plages par un son déjà calculé (effets, ajustements de
    /// l'éditeur). Plusieurs plages : de la dernière à la première, pour que
    /// les positions restent justes. Annulable comme le reste.
    func remplacer(_ nom: String, _ morceaux: [(plage: Range<Int>, g: [Float], d: [Float])]) {
        let m = morceaux.sorted { $0.plage.lowerBound > $1.plage.lowerBound }
            .map { Modification(debut: $0.plage.lowerBound, longueur: $0.plage.count, g: $0.g, d: $0.d) }
        guard !m.isEmpty else { return }
        executer(nom, m)
        if let p = piste { selection = selection.map { $0.clamped(to: 0..<p.images) }; tete = min(tete, p.images) }
    }

    func toutSelectionner() {
        guard let p = piste else { return }
        selection = 0..<p.images
    }

    private func executer(_ nom: String, _ m: [Modification]) {
        guard var p = piste else { return }
        lecteur.arreter()
        let t0 = Date()
        let inverse = p.appliquer(m)
        appliquer(p, nom: nom)
        annulations.append(Etape(nom: nom, modifications: inverse))
        retablissements = []
        var total = annulations.reduce(0) { $0 + $1.octets }
        while total > memoireAnnulations && annulations.count > 1 {
            total -= annulations.removeFirst().octets
        }
        Journal.shared.log("Montage : \(nom) sur \(m.reduce(0) { $0 + max($1.longueur, $1.g.count) }) images, son de \(p.images) images, \(annulations.count) retour(s) possible(s), \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
    }

    private func appliquer(_ p: Piste, nom: String) {
        // Tout le son était visible : il le reste, plus long ou plus court.
        let toutVisible = vue.lowerBound == 0 && vue.upperBound >= (piste?.images ?? 0)
        piste = p
        apercu = ApercuOnde(p)
        let n = max(1, p.images)
        if toutVisible {
            vue = 0..<n
        } else {
            let largeur = min(vue.count, n), haut = min(vue.upperBound, n)
            vue = (haut - largeur)..<haut
        }
        if let s = selection { selection = s.lowerBound >= p.images ? nil : s.clamped(to: 0..<p.images) }
        tete = min(tete, p.images)
        for i in marqueurs.indices { marqueurs[i].position = min(marqueurs[i].position, p.images) }
    }

    var nomAnnuler: String? { annulations.last?.nom }
    var nomRetablir: String? { retablissements.last?.nom }

    func annuler() {
        guard var p = piste, let e = annulations.popLast() else { return }
        lecteur.arreter()
        let inverse = p.appliquer(e.modifications)
        appliquer(p, nom: e.nom)
        retablissements.append(Etape(nom: e.nom, modifications: inverse))
        Journal.shared.log("Montage : annulé « \(e.nom) », son de \(p.images) images")
    }

    func retablir() {
        guard var p = piste, let e = retablissements.popLast() else { return }
        lecteur.arreter()
        let inverse = p.appliquer(e.modifications)
        appliquer(p, nom: e.nom)
        annulations.append(Etape(nom: e.nom, modifications: inverse))
        Journal.shared.log("Montage : rétabli « \(e.nom) », son de \(p.images) images")
    }

    // MARK: Vue

    /// 100 images à l'écran au plus près : au delà, chaque échantillon
    /// occuperait plus de 10 points sur une fenêtre de 1000.
    private let vueMin = 100

    func zoomer(_ facteur: Double, autour centre: Int? = nil) {
        guard let p = piste else { return }
        let largeur = min(p.images, max(vueMin, Int(Double(vue.count) / facteur)))
        let c = centre ?? (vue.lowerBound + vue.count / 2)
        // Le point sous le curseur reste au même endroit de l'écran.
        let part = vue.count > 0 ? Double(c - vue.lowerBound) / Double(vue.count) : 0.5
        montrer(debut: c - Int(part * Double(largeur)), largeur: largeur)
    }

    func ajuster() {
        guard let p = piste else { return }
        vue = 0..<max(1, p.images)
    }

    func zoomSelection() {
        guard let s = selection, !s.isEmpty else { return }
        // 5 % de marge de chaque côté, pour voir les bords de la sélection.
        let marge = s.count / 20
        montrer(debut: s.lowerBound - marge, largeur: max(vueMin, s.count + 2 * marge))
    }

    func defiler(de images: Int) {
        montrer(debut: vue.lowerBound + images, largeur: vue.count)
    }

    func centrer(sur c: Int) {
        montrer(debut: c - vue.count / 2, largeur: vue.count)
    }

    private func montrer(debut: Int, largeur: Int) {
        guard let p = piste else { return }
        let l = min(max(1, largeur), max(1, p.images))
        let d = min(max(0, debut), max(0, p.images - l))
        vue = d..<(d + l)
    }

    // MARK: Écouter

    func basculerLecture() {
        guard let p = piste else { return }
        if lecteur.enLecture { lecteur.arreter(); return }
        if let s = selection, !s.isEmpty {
            lecteur.jouer(p, de: s.lowerBound, a: s.upperBound)
        } else {
            lecteur.jouer(p, de: tete >= p.images ? 0 : tete, a: p.images)
        }
    }

    // MARK: Exporter

    func exporter(vers u: URL, format: FormatFichier, bits: Int, tramage: Bool, qualiteMP3: QualiteMP3 = .v2) async -> Bool {
        guard let p = piste else { return false }
        exportEnCours = true
        defer { exportEnCours = false }
        let t0 = Date()
        do {
            try await Task.detached { try FichierMontage.ecrire(p, vers: u, format: format, bits: bits, tramage: tramage, qualiteMP3: qualiteMP3) }.value
            dernierExport = u
            let octets = (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0
            Journal.shared.log("Montage : exporté « \(u.lastPathComponent) » en \(format.nom)\(format == .wav || format == .aiff ? " \(bits) bits" : "")\(format == .mp3 ? " \(qualiteMP3)" : ""), \(octets / 1024) Ko, en \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
            return true
        } catch let e as ErreurMontage {
            erreur = e.message
            Journal.shared.log("Montage : \(e.errorDescription ?? "erreur d'export")")
        } catch {
            erreur = error.localizedDescription
        }
        return false
    }
}

// MARK: Lecture

/// Écoute du montage par AVAudioEngine, sur la sortie par défaut du Mac.
/// Le son est envoyé par morceaux de 2 s, trois d'avance : on ne recopie
/// jamais tout le fichier d'un coup.
@Observable final class LecteurMontage {
    private(set) var enLecture = false
    /// Image en cours de lecture, mise à jour 30 fois par seconde.
    private(set) var position = 0

    @ObservationIgnored private let moteur = AVAudioEngine()
    @ObservationIgnored private let joueur = AVAudioPlayerNode()
    @ObservationIgnored private var feBranche: Double = 0
    @ObservationIgnored private var piste: Piste?
    @ObservationIgnored private var depart = 0
    @ObservationIgnored private var fin = 0
    @ObservationIgnored private var prochain = 0
    @ObservationIgnored private var enAttente = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var suivi: Task<Void, Never>?

    private let morceau = 2.0
    private let avance = 3

    init() { moteur.attach(joueur) }

    func jouer(_ p: Piste, de a: Int, a b: Int) {
        arreter()
        guard b > a else { return }
        piste = p; depart = a; fin = b; prochain = a; enAttente = 0
        generation += 1
        do {
            if feBranche != p.fe {
                moteur.disconnectNodeOutput(joueur)
                try moteur.connectNode(joueur, to: moteur.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: p.fe, channels: 2))
                feBranche = p.fe
            }
            try moteur.start()
            for _ in 0..<avance { planifier() }
            try joueur.playAudio()
        } catch {
            Journal.shared.log("Montage : lecture impossible, \(error.localizedDescription)")
            return
        }
        enLecture = true
        position = a
        let g = generation
        suivi = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self, self.generation == g else { return }
                self.relever()
            }
        }
    }

    private func planifier() {
        guard let p = piste, prochain < fin,
              let format = AVAudioFormat(standardFormatWithSampleRate: p.fe, channels: 2) else { return }
        let n = min(Int(morceau * p.fe), fin - prochain)
        guard let t = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)),
              let canaux = t.floatChannelData else { return }
        t.frameLength = AVAudioFrameCount(n)
        let debut = prochain
        p.g.withUnsafeBufferPointer { canaux[0].update(from: $0.baseAddress! + debut, count: n) }
        p.d.withUnsafeBufferPointer { canaux[1].update(from: $0.baseAddress! + debut, count: n) }
        prochain += n
        enAttente += 1
        let g = generation
        joueur.scheduleBuffer(t, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in self?.morceauJoue(g) }
        }
    }

    private func morceauJoue(_ g: Int) {
        guard g == generation else { return }
        enAttente -= 1
        planifier()
        if enAttente == 0 { position = fin; arreter() }
    }

    private func relever() {
        guard let p = piste, let t = joueur.lastRenderTime, let pt = joueur.playerTime(forNodeTime: t) else { return }
        position = min(fin, depart + Int(Double(pt.sampleTime) * p.fe / pt.sampleRate))
    }

    func arreter() {
        generation += 1
        suivi?.cancel(); suivi = nil
        if enLecture || joueur.isPlaying { joueur.stop() }
        if moteur.isRunning { moteur.pause() }
        enLecture = false
    }
}
