//
//  Enregistrements.swift
//  Eko
//
//  Onglet Enregistrements de l'inspecteur : les fichiers de Musique ›
//  Eko, groupés par profil, à écouter, ouvrir, partager ou jeter.
//

import SwiftUI
import AppKit
import AVFoundation
import CoreMedia
import AudioToolbox

nonisolated struct Enregistrement: Identifiable, Hashable, Sendable {
    let url: URL
    let profil: String
    let date: Date
    let duree: Double
    let octets: Int
    var id: URL { url }
}

enum Enregistrements {
    /// Dossiers choisis dans les réglages (Musique et Films › Eko par défaut).
    nonisolated static var dossier: URL { Preferences.dossier("dossierAudio", defaut: .musicDirectory) }
    /// Les vidéos vont dans Films › Eko.
    nonisolated static var dossierVideo: URL { Preferences.dossier("dossierVideo", defaut: .moviesDirectory) }
    static let extensionsVideo: Set<String> = ["mov", "mp4"]
    /// Les captures d'image vont dans Images › Eko (3/11).
    nonisolated static var dossierImages: URL { Preferences.dossier("dossierImages", defaut: .picturesDirectory) }

    /// Vignette (au plus 320×180, prise à 1 s ou au milieu d'une vidéo plus
    /// courte) et durée d'une vidéo, lues par AVFoundation.
    nonisolated static func vignette(_ url: URL) async -> (CGImage?, Double) {
        let a = AVURLAsset(url: url)
        let duree = (try? await a.load(.duration).seconds) ?? 0
        let g = AVAssetImageGenerator(asset: a)
        g.maximumSize = CGSize(width: 320, height: 180)
        g.appliesPreferredTrackTransform = true
        let image = try? await g.image(at: CMTime(seconds: min(1, duree / 2), preferredTimescale: 600)).image
        return (image, duree)
    }

    /// Les fichiers audio du dossier, du plus récent au plus ancien. Le profil
    /// est le début du nom, avant la date « aaaa-mm-jj hh.mm.ss ».
    static func lister() -> [Enregistrement] { lister(dossiers: [dossier, dossierVideo], autres: L("Other", "Autres")) }

    /// La même liste, lue hors du fil principal : elle ouvre chaque fichier
    /// pour sa durée (29/10 : 1,46 s de fil principal bloqué au lancement).
    /// L'onglet Enregistrements passe par elle.
    static func listerEnFond() async -> [Enregistrement] {
        let dossiers = [dossier, dossierVideo], autres = L("Other", "Autres")
        return await Task.detached(priority: .userInitiated) { lister(dossiers: dossiers, autres: autres) }.value
    }

    nonisolated static func lister(dossiers: [URL], autres: String) -> [Enregistrement] {
        let cles: [URLResourceKey] = [.fileSizeKey, .creationDateKey]
        var fichiers = dossiers.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: cles)) ?? [] }
        // Le registre (28/10) : les fichiers nommés ou rangés par le bloc
        // lui-même, avec leur vrai profil.
        let registre = Dictionary(RegistreEnregistrements.entrees().map { ($0.chemin, $0) }, uniquingKeysWith: { _, b in b })
        let presents = Set(fichiers.map(\.path))
        fichiers += registre.keys.filter { !presents.contains($0) && FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
        return fichiers.filter { ["wav", "aif", "aiff", "m4a", "flac", "mp3", "mov", "mp4"].contains($0.pathExtension.lowercased()) }
            .map { u in
                let v = try? u.resourceValues(forKeys: Set(cles))
                let base = u.deletingPathExtension().lastPathComponent
                var profil = autres, date = v?.creationDate ?? .distantPast
                if let r = registre[u.path] { profil = r.profil; date = r.date }
                else if let a = analyser(base) { profil = a.profil; date = a.date }
                return Enregistrement(url: u, profil: profil, date: date, duree: duree(u), octets: v?.fileSize ?? 0)
            }
            .sorted { $0.date > $1.date }
    }

    /// « Film 2026-10-25 13.30.12 » → profil « Film », date du 25/10 à 13:30:12.
    nonisolated static func analyser(_ nom: String) -> (profil: String, date: Date)? {
        let motif = /^(.*) (\d{4}-\d{2}-\d{2} \d{2}\.\d{2}\.\d{2})$/
        let lecteur = DateFormatter(); lecteur.dateFormat = "yyyy-MM-dd HH.mm.ss"
        guard let m = nom.wholeMatch(of: motif), let d = lecteur.date(from: String(m.2)) else { return nil }
        return (String(m.1), d)
    }

    /// Forme d'onde réduite : `points` crêtes, chacune lue sur 2048 images
    /// prises à intervalle régulier. On ne lit pas tout : un fichier de 13 h
    /// ferait 2 milliards d'images ; ainsi, 200 lectures courtes suffisent.
    nonisolated static func formeOnde(_ url: URL, points: Int = 120) -> [Float] {
        var ref: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &ref) == noErr, let f = ref else { return [] }
        defer { ExtAudioFileDispose(f) }
        var source = AudioStreamBasicDescription(), ts = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileDataFormat, &ts, &source)
        // Lu en stéréo, crête des deux canaux : en mono, Core Audio additionne
        // gauche et droite pour l'AAC (crête × 1,41) mais pas pour le PCM.
        var client = FormatAudio.client(frequence: source.mSampleRate > 0 ? source.mSampleRate : 48_000, canaux: 2)
        ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client)
        var total: Int64 = 0, tt = UInt32(MemoryLayout<Int64>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileLengthFrames, &tt, &total)
        guard total > 0 else { return [] }
        let morceau = 2048
        let tampon = UnsafeMutablePointer<Float>.allocate(capacity: morceau)
        let droite = UnsafeMutablePointer<Float>.allocate(capacity: morceau)
        defer { tampon.deallocate(); droite.deallocate() }
        let liste = AudioBufferList.allocate(maximumBuffers: 2)
        defer { liste.unsafeMutablePointer.deallocate() }
        func lire() -> Int {
            liste[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(morceau * 4), mData: UnsafeMutableRawPointer(tampon))
            liste[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(morceau * 4), mData: UnsafeMutableRawPointer(droite))
            var n = UInt32(morceau)
            ExtAudioFileRead(f, &n, liste.unsafeMutablePointer)
            return Int(n)
        }
        var resultat: [Float] = []
        // MP3 : après un saut, le décodeur d'Apple rend d'abord du silence,
        // le temps de reconstituer sa réserve de bits (mesuré le 28/10 :
        // 2 × 2048 images à zéro, le son revient dans le troisième morceau).
        // On saute 6144 images plus tôt (3 morceaux) et on les jette : coût
        // fixe de 480 lectures, quelle que soit la durée du fichier.
        let amorce: Int64 = source.mFormatID == kAudioFormatMPEGLayer3 ? Int64(3 * morceau) : 0
        var sautRate = false
        for k in 0..<points where !sautRate {
            let position = Int64(Double(k) / Double(points) * Double(total))
            let depart = max(0, position - amorce)
            var n = ExtAudioFileSeek(f, depart) == noErr ? lire() : 0
            var jete = Int64(n)
            while n > 0 && depart + jete <= position { n = lire(); jete += Int64(n) }
            // Un saut qui ne rend rien avant la fin du fichier : lecture de
            // secours, d'un bout à l'autre.
            if n == 0 && position < total - Int64(morceau) { sautRate = true; break }
            var c: Float = 0
            for i in 0..<n { c = max(c, abs(tampon[i]), abs(droite[i])) }
            resultat.append(c)
        }
        guard sautRate else { return resultat }
        // Secours : tout le fichier lu d'un bout à l'autre, chaque morceau
        // rangé dans son point.
        resultat = [Float](repeating: 0, count: points)
        guard ExtAudioFileSeek(f, 0) == noErr else { return [] }
        var lu: Int64 = 0
        while true {
            let n = lire()
            if n == 0 { break }
            for i in 0..<n {
                let k = min(points - 1, Int((lu + Int64(i)) * Int64(points) / total))
                resultat[k] = max(resultat[k], abs(tampon[i]), abs(droite[i]))
            }
            lu += Int64(n)
        }
        return resultat
    }

    /// Durée lue dans l'en-tête du fichier, sans le décoder.
    nonisolated static func duree(_ url: URL) -> Double {
        var ref: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &ref) == noErr, let f = ref else { return 0 }
        defer { ExtAudioFileDispose(f) }
        var images: Int64 = 0, t = UInt32(MemoryLayout<Int64>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileLengthFrames, &t, &images)
        var format = AudioStreamBasicDescription(), tf = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileDataFormat, &tf, &format)
        return format.mSampleRate > 0 ? Double(images) / format.mSampleRate : 0
    }
}

/// Lecture d'un enregistrement dans l'onglet : un seul à la fois.
@Observable final class Ecoute: NSObject, AVAudioPlayerDelegate {
    static let shared = Ecoute()
    private(set) var enCours: URL?
    /// Position de lecture, en secondes, relevée 20 fois par seconde.
    private(set) var position: Double = 0
    private var lecteur: AVAudioPlayer?
    private var minuteur: Timer?

    func basculer(_ url: URL) {
        if enCours == url { arreter(); return }
        lire(url, depuis: 0)
    }

    /// Lecture à partir d'une fraction du fichier (clic sur la forme d'onde).
    func lire(_ url: URL, depuis fraction: Double) {
        if enCours != url {
            arreter()
            guard let l = try? AVAudioPlayer(contentsOf: url) else { return }
            l.delegate = self
            lecteur = l
            enCours = url
        }
        guard let l = lecteur else { return }
        l.currentTime = max(0, min(1, fraction)) * l.duration
        l.play()
        position = l.currentTime
        if minuteur == nil {
            let t = Timer(timeInterval: 0.05, repeats: true) { _ in
                MainActor.assumeIsolated { Ecoute.shared.position = Ecoute.shared.lecteur?.currentTime ?? 0 }
            }
            RunLoop.main.add(t, forMode: .common)
            minuteur = t
        }
    }

    func arreter() {
        lecteur?.stop(); lecteur = nil; enCours = nil; position = 0
        minuteur?.invalidate(); minuteur = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.arreter() }
    }
}

struct ListeEnregistrements: View {
    @State private var liste: [Enregistrement] = []
    private let session = Session.shared
    private let ecoute = Ecoute.shared

    private var groupes: [(String, [Enregistrement])] {
        let parProfil = Dictionary(grouping: liste, by: \.profil)
        return parProfil.keys.sorted { a, b in
            (parProfil[a]?.first?.date ?? .distantPast) > (parProfil[b]?.first?.date ?? .distantPast)
        }.map { ($0, parProfil[$0] ?? []) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L("\(liste.count) recordings", "\(liste.count) enregistrements")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button {
                    try? FileManager.default.createDirectory(at: Enregistrements.dossier, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(Enregistrements.dossier)
                } label: { Label(L("Folder", "Dossier"), systemImage: "folder") }
                .buttonStyle(.borderless)
                .help(L("Open Music › Eko in the Finder", "Ouvrir Musique › Eko dans le Finder"))
            }
            if liste.isEmpty {
                Text(L("No recording yet. Add a Recorder module to the canvas, then start the session.",
                       "Aucun enregistrement pour l'instant. Ajoute un module Enregistreur au canevas, puis démarre la session."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(groupes, id: \.0) { profil, elements in
                VStack(alignment: .leading, spacing: 4) {
                    Text(profil.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.8).foregroundStyle(.secondary)
                    ForEach(elements) { e in
                        Ligne(e: e, joue: ecoute.enCours == e.url, basculer: { ecoute.basculer(e.url) }, jeter: { jeter(e) },
                              rafraichir: { Task { liste = await Enregistrements.listerEnFond() } })
                    }
                }
            }
        }
        .task { liste = await Enregistrements.listerEnFond() }
        // Session arrêtée : le fichier qui vient d'être fermé apparaît.
        .onChange(of: session.enMarche) { Task { liste = await Enregistrements.listerEnFond() } }
    }

    /// À la corbeille, pas effacé : on peut le récupérer dans le Finder.
    private func jeter(_ e: Enregistrement) {
        if ecoute.enCours == e.url { ecoute.arreter() }
        NSWorkspace.shared.recycle([e.url]) { _, _ in
            Task { @MainActor in liste = await Enregistrements.listerEnFond() }
        }
    }

    private struct Ligne: View {
        let e: Enregistrement
        let joue: Bool
        let basculer: () -> Void
        let jeter: () -> Void
        let rafraichir: () -> Void
        @State private var survol = false
        @State private var onde: [Float] = []
        @State private var vignette: CGImage?
        @State private var dureeVideo: Double = 0
        @State private var fiche = false
        @Environment(\.openWindow) private var ouvrirFenetre

        /// Vidéo : vignette et durée ; un clic l'ouvre dans le lecteur par défaut.
        private var ligneVideo: some View {
            Button { NSWorkspace.shared.open(e.url) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.8))
                        if let vignette {
                            Image(decorative: vignette, scale: 2).resizable().aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.9))
                    }
                    .frame(width: 96, height: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(temps(dureeVideo)).font(.callout).monospacedDigit()
                        Text("\(e.url.pathExtension.uppercased()) · \(ByteCountFormatter.string(fromByteCount: Int64(e.octets), countStyle: .file))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Open the video", "Ouvrir la vidéo"))
            .accessibilityLabel(L("Open the video", "Ouvrir la vidéo") + ", " + temps(dureeVideo))
        }
        private let ecoute = Ecoute.shared

        private func temps(_ t: Double) -> String {
            let d = Int(t.rounded())
            return d >= 3600 ? String(format: "%d:%02d:%02d", d / 3600, d / 60 % 60, d % 60) : String(format: "%d:%02d", d / 60, d % 60)
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(e.url.deletingPathExtension().lastPathComponent).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    if survol {
                        ShareLink(item: e.url) { Image(systemName: "square.and.arrow.up") }
                            .buttonStyle(.borderless)
                            .help(L("Share", "Partager"))
                    }
                }
                if Enregistrements.extensionsVideo.contains(e.url.pathExtension.lowercased()) {
                    ligneVideo
                } else {
                HStack(spacing: 8) {
                    Button(action: basculer) {
                        Image(systemName: joue ? "stop.fill" : "play.fill").font(.system(size: 11)).frame(width: 16)
                    }
                    .buttonStyle(.plain)
                    .help(joue ? L("Stop", "Arrêter") : L("Listen", "Écouter"))
                    Text(temps(joue ? ecoute.position : 0)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    // Forme d'onde : un clic lit à partir de cet endroit.
                    GeometryReader { g in
                        let fraction = joue && e.duree > 0 ? ecoute.position / e.duree : 0
                        Canvas { ctx, t in
                            let n = max(1, onde.count)
                            let pas = t.width / CGFloat(n)
                            for (i, v) in onde.enumerated() {
                                let h = max(1, CGFloat(min(1, v)) * t.height)
                                let r = CGRect(x: CGFloat(i) * pas, y: (t.height - h) / 2, width: max(1, pas * 0.7), height: h)
                                let lu = CGFloat(i) / CGFloat(n) < fraction
                                ctx.fill(Path(r), with: .color(lu ? Color.accentColor : Color.primary.opacity(0.75)))
                            }
                            ctx.fill(Path(CGRect(x: 0, y: t.height / 2 - 0.5, width: t.width, height: 1)), with: .color(.primary.opacity(0.2)))
                            if joue {
                                ctx.fill(Path(CGRect(x: t.width * fraction - 0.75, y: 0, width: 1.5, height: t.height)), with: .color(.accentColor))
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { p in ecoute.lire(e.url, depuis: Double(p.x / max(1, g.size.width))) }
                        .accessibilityElement()
                        .accessibilityLabel(L("Waveform", "Forme d'onde"))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { ecoute.lire(e.url, depuis: 0) }
                        .accessibilityHint(L("Plays from the start", "Lit depuis le début"))
                    }
                    .frame(height: 22)
                    Text(temps(e.duree)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                }
            }
            .padding(10)
            .background(joue ? Color.accentColor.opacity(0.18) : Color.primary.opacity(survol ? 0.08 : 0.05),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
            .onHover { survol = $0 }
            .draggable(e.url)
            .sheet(isPresented: $fiche, onDismiss: rafraichir) { FicheEnregistrement(url: e.url) }
            .task(id: e.url) {
                let u = e.url
                if Enregistrements.extensionsVideo.contains(u.pathExtension.lowercased()) {
                    (vignette, dureeVideo) = await Enregistrements.vignette(u)
                } else {
                    onde = await Task.detached { Enregistrements.formeOnde(u) }.value
                }
            }
            .contextMenu {
                if !Enregistrements.extensionsVideo.contains(e.url.pathExtension.lowercased()) {
                    Button(L("Open in Editor", "Ouvrir dans l'Éditeur")) {
                        Espaces.shared.editer(e.url)
                        ouvrirFenetre(id: "principale")
                    }
                }
                if let chemin = Preferences.shared.editeurAudio, !Enregistrements.extensionsVideo.contains(e.url.pathExtension.lowercased()) {
                    Button(L("Edit in \(Preferences.shared.nomEditeur ?? "")", "Modifier dans \(Preferences.shared.nomEditeur ?? "")")) {
                        NSWorkspace.shared.open([e.url], withApplicationAt: URL(fileURLWithPath: chemin), configuration: NSWorkspace.OpenConfiguration())
                    }
                    Divider()
                }
                if !Enregistrements.extensionsVideo.contains(e.url.pathExtension.lowercased()) {
                    Button(L("Name and Tags…", "Nom et étiquettes…")) { fiche = true }
                }
                Button(L("Show in Finder", "Afficher dans le Finder")) { NSWorkspace.shared.activateFileViewerSelecting([e.url]) }
                Menu(L("Open With", "Ouvrir avec")) {
                    // Les apps capables d'ouvrir ce fichier (éditeurs audio, Musique, QuickTime…).
                    ForEach(NSWorkspace.shared.urlsForApplications(toOpen: e.url).prefix(8), id: \.self) { app in
                        Button(FileManager.default.displayName(atPath: app.path)) {
                            NSWorkspace.shared.open([e.url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                        }
                    }
                }
                ShareLink(item: e.url) { Text(L("Share…", "Partager…")) }
                Button(L("Add to Music", "Ajouter à Musique")) {
                    if let musique = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") {
                        NSWorkspace.shared.open([e.url], withApplicationAt: musique, configuration: NSWorkspace.OpenConfiguration())
                    }
                }
                Divider()
                Button(L("Move to Trash", "Mettre à la corbeille"), role: .destructive, action: jeter)
            }
        }
    }
}

/// Nom du fichier et étiquettes d'un enregistrement (titre, artiste, album,
/// commentaire), écrits dans le fichier lui-même.
struct FicheEnregistrement: View {
    let url: URL
    @State private var nom = ""
    @State private var e = Etiquettes()
    @State private var message: String?
    @State private var enCours = false
    @Environment(\.dismiss) private var fermer

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Name and Tags", "Nom et étiquettes")).font(.headline)
            Form {
                TextField(L("File name", "Nom du fichier"), text: $nom)
                TextField(L("Title", "Titre"), text: $e.titre)
                TextField(L("Artist", "Artiste"), text: $e.artiste)
                TextField(L("Album", "Album"), text: $e.album)
                TextField(L("Comment", "Commentaire"), text: $e.commentaire, axis: .vertical).lineLimit(2...4)
            }
            .formStyle(.columns)
            if let message { Text(message).font(.caption).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button(L("Cancel", "Annuler")) { fermer() }.keyboardShortcut(.cancelAction)
                Button(L("Save", "Enregistrer")) { Task { await enregistrer() } }
                    .keyboardShortcut(.defaultAction).disabled(enCours || nom.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            nom = url.deletingPathExtension().lastPathComponent
            e = Etiquettes.lire(url)
        }
    }

    private func enregistrer() async {
        enCours = true
        defer { enCours = false }
        if Ecoute.shared.enCours == url { Ecoute.shared.arreter() }
        if let erreur = await e.ecrire(url) {
            message = L("Tags not written: ", "Étiquettes non écrites : ") + erreur
            Journal.shared.log("Étiquettes de « \(url.lastPathComponent) » non écrites : \(erreur)")
            return
        }
        let propre = nom.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces)
        if propre != url.deletingPathExtension().lastPathComponent {
            let vers = url.deletingLastPathComponent().appending(path: propre + "." + url.pathExtension)
            guard !FileManager.default.fileExists(atPath: vers.path) else {
                message = L("A file with this name already exists.", "Un fichier porte déjà ce nom."); return
            }
            do { try FileManager.default.moveItem(at: url, to: vers) } catch { message = error.localizedDescription; return }
        }
        Journal.shared.log("Enregistrement « \(propre) » : étiquettes écrites")
        fermer()
    }
}
