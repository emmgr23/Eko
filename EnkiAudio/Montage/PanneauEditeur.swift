//
//  PanneauEditeur.swift
//  Eko
//
//  Le panneau sous la barre d'outils de l'éditeur (28/10, 10 h 43) : Effets,
//  Analyse, Transcription, Marqueurs. Il occupe la place laissée par l'onde
//  réduite.
//

import Accelerate
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

enum OngletEditeur: String, CaseIterable, Identifiable {
    case effets, analyse, transcription, marqueurs
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .effets: L("Effects", "Effets")
        case .analyse: L("Analysis", "Analyse")
        case .transcription: L("Transcription", "Transcription")
        case .marqueurs: L("Markers", "Marqueurs")
        }
    }
    var symbole: String {
        switch self {
        case .effets: "wand.and.stars"
        case .analyse: "chart.bar.xaxis"
        case .transcription: "text.bubble"
        case .marqueurs: "flag"
        }
    }
}

struct PanneauEditeur: View {
    let montage: Montage
    @AppStorage("ongletEditeur") private var onglet = OngletEditeur.effets.rawValue
    @Namespace private var fond

    private var choisi: OngletEditeur { OngletEditeur(rawValue: onglet) ?? .effets }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(OngletEditeur.allCases) { o in
                    let actif = o == choisi
                    Button { withAnimation(.snappy(duration: 0.2)) { onglet = o.rawValue } } label: {
                        Label(o.nom, systemImage: o.symbole)
                            .font(.system(size: 12, weight: actif ? .semibold : .regular))
                            .foregroundStyle(actif ? Color.primary : Color.secondary)
                            .padding(.horizontal, 12).frame(height: 28)
                            .background {
                                if actif {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.primary.opacity(0.10))
                                        .matchedGeometryEffect(id: "fond", in: fond)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(3)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)

            Group {
                switch choisi {
                case .effets: OngletEffets(montage: montage)
                case .analyse: OngletAnalyse(montage: montage)
                case .transcription: OngletTranscription(montage: montage)
                case .marqueurs: OngletMarqueurs(montage: montage)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 16).padding(.bottom, 14)
        }
    }
}

// MARK: Effets

/// Les effets du Studio qui ont un sens sur un fichier.
private let effetsEditeur: [TypeModule] = [.voixNette, .denoise, .declick, .antiRonflement,
                                           .egaliseur, .egaliseurParam, .gravesAigus, .filtre,
                                           .compresseur, .limiteur, .boost, .stereo]

private struct OngletEffets: View {
    let montage: Montage
    @State private var type: TypeModule = .voixNette
    @State private var reglages: [TypeModule: Reglages] = [:]
    @State private var enCours = false
    @State private var bilan: String?
    @State private var ecoute = false

    private var lienReglages: Binding<Reglages> {
        Binding(get: { reglages[type] ?? Reglages() }, set: { reglages[type] = $0 })
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            // La liste des effets.
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(effetsEditeur, id: \.self) { t in
                        Button { type = t; bilan = nil } label: {
                            HStack(spacing: 8) {
                                Icone(type: t, taille: 22)
                                Text(t.nom).font(.system(size: 12, weight: t == type ? .semibold : .regular)).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(t == type ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(width: 210)

            // Les réglages de l'effet choisi, les mêmes que dans le Studio.
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(type.nom).font(.headline)
                    ReglagesModule(noeud: Noeud(type: type, x: 0, y: 0, reglages: reglages[type] ?? Reglages()), local: lienReglages)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: 460)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            // Où, et les deux actions.
            VStack(alignment: .leading, spacing: 12) {
                Label(montage.selection.map { !$0.isEmpty } == true ? L("On the selection", "Sur la sélection") : L("On the whole sound", "Sur tout le son"),
                      systemImage: montage.selection.map { !$0.isEmpty } == true ? "selection.pin.in.out" : "waveform")
                    .font(.callout.weight(.medium))
                Text(cibleTexte).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button { ecouter() } label: { Label(ecoute ? L("Stop", "Arrêter") : L("Preview", "Écouter"), systemImage: ecoute ? "stop.fill" : "headphones") }
                        .controlSize(.large)
                        .help(L("Plays up to 10 s of the result, without changing the sound", "Joue jusqu'à 10 s du résultat, sans rien changer au son"))
                    Button { appliquer() } label: { Label(L("Apply", "Appliquer"), systemImage: "checkmark") }
                        .controlSize(.large).buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: [.command])
                }
                .disabled(enCours || montage.piste == nil)
                if enCours { ProgressView().controlSize(.small) }
                if let bilan { Text(bilan).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                Text(L("Undo with ⌘Z, like every edit.", "⌘Z annule, comme toute modification."))
                    .font(.caption).foregroundStyle(.tertiary)
            }
            .frame(width: 240, alignment: .leading)
            Spacer(minLength: 0)
        }
    }

    private var cibleTexte: String {
        guard let p = montage.piste else { return "" }
        let c = montage.cible
        return "\(Temps.texte(c.lowerBound, fe: p.fe)) → \(Temps.texte(c.upperBound, fe: p.fe)) · \(Temps.texte(c.count, fe: p.fe))"
    }

    /// Calcule l'effet sur une plage, hors du fil principal.
    private func calculer(_ plage: Range<Int>) async throws -> (g: [Float], d: [Float], decalage: Int)? {
        guard let p = montage.piste else { return nil }
        guard let t = try Moteur.traitementHorsLigne(type, reglages[type] ?? Reglages(), fe: p.fe) else { return nil }
        let g = Array(p.g[plage]), d = Array(p.d[plage]), fe = p.fe
        return await Task.detached(priority: .userInitiated) { EffetsHorsLigne.traiter(t, g: g, d: d, fe: fe) }.value
    }

    private func appliquer() {
        let plage = montage.cible
        guard !plage.isEmpty, let fe = montage.piste?.fe else { return }
        enCours = true; bilan = nil
        montage.lecteur.arreter(); ecoute = false
        let t0 = Date()
        Task {
            do {
                if let r = try await calculer(plage) {
                    montage.remplacer(type.nom, [(plage, r.g, r.d)])
                    bilan = String(format: L("Applied in %.1f s. Delay compensated: %.0f ms.", "Appliqué en %.1f s. Décalage compensé : %.0f ms."),
                                   Date().timeIntervalSince(t0), Double(r.decalage) / fe * 1000)
                    Journal.shared.log("Éditeur : effet « \(type.nom) » sur \(plage.count) images, décalage \(r.decalage) images, \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
                } else {
                    bilan = L("This effect is not available.", "Cet effet n'est pas disponible.")
                }
            } catch {
                bilan = error.localizedDescription
                Journal.shared.log("ERREUR éditeur : effet « \(type.nom) », \(error.localizedDescription)")
            }
            enCours = false
        }
    }

    /// 10 s au plus, depuis le début de la cible.
    private func ecouter() {
        if ecoute { montage.lecteur.arreter(); ecoute = false; return }
        guard let p = montage.piste else { return }
        let c = montage.cible
        let plage = c.lowerBound..<min(c.upperBound, c.lowerBound + Int(10 * p.fe))
        enCours = true
        Task {
            if let r = try? await calculer(plage) {
                var essai = p; essai.g = r.g; essai.d = r.d
                montage.lecteur.jouer(essai, de: 0, a: r.g.count)
                ecoute = true
                try? await Task.sleep(for: .seconds(Double(r.g.count) / p.fe))
                ecoute = false
            }
            enCours = false
        }
    }
}

// MARK: Analyse

private struct OngletAnalyse: View {
    let montage: Montage
    @State private var analyse: AnalyseSon?
    @State private var enCours = false
    @State private var bilan: String?

    /// Cibles des plateformes, en LUFS intégrés : YouTube et Spotify -14,
    /// Apple Podcasts -16, diffusion EBU R128 -23.
    private let cibles: [(String, Double)] = [("YouTube", -14), ("Spotify", -14), ("Apple Podcasts", -16), (L("Broadcast (EBU R128)", "Diffusion (EBU R128)"), -23)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let a = analyse {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    tuile(L("Loudness", "Loudness"), a.lufs.map { String(format: "%.1f LUFS", $0) } ?? "—", L("Integrated, BS.1770", "Intégrée, BS.1770"))
                    tuile(L("Peak", "Crête"), String(format: "%.1f dBFS", AnalyseSon.db(a.crete)), a.crete >= 0.891 ? L("Above -1 dBFS", "Au-dessus de -1 dBFS") : L("Headroom kept", "Marge gardée"))
                    tuile(L("Average level", "Niveau moyen"), String(format: "%.1f dBFS", AnalyseSon.db(a.rms)), "RMS")
                    tuile(L("Clipped samples", "Échantillons saturés"), "\(a.saturations)", a.saturations == 0 ? L("None", "Aucun") : L("Distortion likely", "Distorsion probable"))
                    tuile(L("Silences", "Silences"), "\(a.silences.count)", String(format: L("%.1f s in all (1 s or more)", "%.1f s en tout (1 s ou plus)"), dureeSilences(a)))
                    tuile(L("Duration", "Durée"), Temps.texte(montage.piste?.images ?? 0, fe: montage.piste?.fe ?? 1), "")
                }
                HStack(spacing: 8) {
                    Text(L("Adjust for", "Ajuster pour")).font(.callout).foregroundStyle(.secondary)
                    ForEach(cibles, id: \.0) { c in
                        Button("\(c.0) · \(Int(c.1))") { ajuster(c.1, nom: c.0) }.disabled(a.lufs == nil || enCours)
                    }
                    Divider().frame(height: 18)
                    Button(L("Shorten silences", "Raccourcir les silences")) { raccourcir(a) }
                        .disabled(a.silences.isEmpty || enCours)
                        .help(L("Each silence of 1 s or more is cut down to 0.5 s", "Chaque silence de 1 s ou plus est ramené à 0,5 s"))
                }
                .controlSize(.regular)
                if let bilan { Text(bilan).font(.caption).foregroundStyle(.secondary) }
            } else {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(L("Measuring…", "Mesure…")).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .task(id: montage.piste?.images) { await mesurer() }
        .onChange(of: montage.nomAnnuler) { _, _ in Task { await mesurer() } }
    }

    private func dureeSilences(_ a: AnalyseSon) -> Double {
        Double(a.silences.reduce(0) { $0 + $1.count }) / (montage.piste?.fe ?? 1)
    }

    private func tuile(_ titre: String, _ valeur: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titre).font(.caption).foregroundStyle(.secondary)
            Text(valeur).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(note).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func mesurer() async {
        guard let p = montage.piste else { analyse = nil; return }
        analyse = await Task.detached(priority: .userInitiated) { AnalyseSon.mesurer(p) }.value
    }

    /// Gain vers la cible, puis limiteur à -1 dBFS si la crête dépasse.
    private func ajuster(_ cible: Double, nom: String) {
        guard let p = montage.piste, let lufs = analyse?.lufs else { return }
        let gain = cible - lufs
        let k = Float(pow(10, gain / 20))
        enCours = true
        Task {
            var g = p.g, d = p.d
            vDSPMultiplier(&g, k); vDSPMultiplier(&d, k)
            let crete = Double(AnalyseSon.db(p.crete(0..<p.images))) + gain
            var limite = false
            if crete > -1 {
                var r = Reglages(); r.plafondDB = -1
                if let t = try? Moteur.traitementHorsLigne(.limiteur, r, fe: p.fe) {
                    let (gg, dd, fe) = (g, d, p.fe)
                    let s = await Task.detached { EffetsHorsLigne.traiter(t, g: gg, d: dd, fe: fe) }.value
                    g = s.g; d = s.d; limite = true
                }
            }
            montage.remplacer(L("Adjust for \(nom)", "Ajuster pour \(nom)"), [(0..<p.images, g, d)])
            bilan = String(format: L("Gain %+.1f dB%@.", "Gain %+.1f dB%@."), gain, limite ? L(", peaks limited to -1 dBFS", ", crêtes limitées à -1 dBFS") : "")
            Journal.shared.log("Éditeur : ajusté pour \(nom), \(String(format: "%.1f", lufs)) → \(cible) LUFS, gain \(String(format: "%+.1f", gain)) dB, limiteur \(limite ? "oui" : "non")")
            enCours = false
        }
    }

    /// Chaque silence de 1 s ou plus garde 0,5 s, coupé en son milieu.
    private func raccourcir(_ a: AnalyseSon) {
        guard let p = montage.piste else { return }
        let garder = Int(0.5 * p.fe)
        let morceaux = a.silences.compactMap { s -> (Range<Int>, [Float], [Float])? in
            guard s.count > garder else { return nil }
            let milieu = s.lowerBound + garder / 2
            let fin = s.upperBound - (garder - garder / 2)
            return (milieu..<fin, [], [])
        }
        let retire = Double(morceaux.reduce(0) { $0 + $1.0.count }) / p.fe
        montage.remplacer(L("Shorten silences", "Raccourcir les silences"), morceaux.map { (plage: $0.0, g: $0.1, d: $0.2) })
        bilan = String(format: L("%d silences shortened, %.1f s removed.", "%d silences raccourcis, %.1f s retirées."), morceaux.count, retire)
    }
}

private func vDSPMultiplier(_ x: inout [Float], _ k: Float) {
    var k = k
    let n = x.count
    x.withUnsafeMutableBufferPointer { vDSP_vsmul($0.baseAddress!, 1, &k, $0.baseAddress!, 1, vDSP_Length(n)) }
}

// MARK: Transcription

/// Sous-titres : morceaux de 12 mots au plus (deux lignes lisibles), le
/// temps de chaque passage partagé selon le nombre de lettres.
enum SousTitres {
    static let motsMax = 12

    static func decouper(_ segments: [SegmentTexte]) -> [SegmentTexte] {
        var r: [SegmentTexte] = []
        for s in segments {
            let mots = s.texte.split(separator: " ")
            guard mots.count > motsMax else { r.append(s); continue }
            let paquets = stride(from: 0, to: mots.count, by: motsMax).map { mots[$0..<min(mots.count, $0 + motsMax)].joined(separator: " ") }
            let total = Double(paquets.reduce(0) { $0 + $1.count })
            var t = s.debut
            for p in paquets {
                let d = (s.fin - s.debut) * Double(p.count) / max(1, total)
                r.append(SegmentTexte(debut: t, fin: t + d, texte: p))
                t += d
            }
        }
        return r
    }

    static func temps(_ s: Double, virgule: Bool = true) -> String {
        let ms = Int((max(0, s) * 1000).rounded())
        return String(format: "%02d:%02d:%02d%@%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, virgule ? "," : ".", ms % 1000)
    }

    static func srt(_ segments: [SegmentTexte]) -> String {
        decouper(segments).enumerated().map { i, s in "\(i + 1)\n\(temps(s.debut)) --> \(temps(s.fin))\n\(s.texte)\n" }.joined(separator: "\n")
    }

    /// Relit un .srt (numéro, temps, texte sur une ou plusieurs lignes).
    static func lire(_ texte: String) -> [SegmentTexte] {
        func secondes(_ t: Substring) -> Double? {
            let p = t.replacingOccurrences(of: ",", with: ".").split(separator: ":")
            guard p.count == 3, let h = Double(p[0]), let m = Double(p[1]), let s = Double(p[2]) else { return nil }
            return h * 3600 + m * 60 + s
        }
        return texte.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n\n").compactMap { bloc in
            let l = bloc.split(separator: "\n", omittingEmptySubsequences: true)
            guard let i = l.firstIndex(where: { $0.contains("-->") }) else { return nil }
            let t = l[i].components(separatedBy: "-->")
            guard t.count == 2, let a = secondes(Substring(t[0].trimmingCharacters(in: .whitespaces))),
                  let b = secondes(Substring(t[1].trimmingCharacters(in: .whitespaces))) else { return nil }
            return SegmentTexte(debut: a, fin: b, texte: l[(i + 1)...].joined(separator: " "))
        }
    }
}

private struct OngletTranscription: View {
    let montage: Montage
    @State private var segments: [SegmentTexte] = []
    @State private var source: String?
    @State private var moteur: MoteurTranscription = .qwen
    @State private var enCours = false
    @State private var etat: String?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                if segments.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "text.bubble").font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
                        Text(enCours ? (etat ?? L("Transcribing…", "Transcription…")) : L("No transcription for this sound yet.", "Pas encore de transcription pour ce son."))
                            .foregroundStyle(.secondary)
                        if enCours { ProgressView().controlSize(.small) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    if let source { Text(source).font(.caption).foregroundStyle(.secondary) }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach($segments) { $s in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Button(Temps.texte(Int(s.debut * (montage.piste?.fe ?? 1)), fe: montage.piste?.fe ?? 1)) { aller(s) }
                                        .buttonStyle(.plain).font(.caption.monospacedDigit()).foregroundStyle(Color.accentColor)
                                        .frame(width: 74, alignment: .leading)
                                        .help(L("Select this passage in the sound", "Sélectionner ce passage dans le son"))
                                    TextField("", text: $s.texte, axis: .vertical)
                                        .textFieldStyle(.plain).font(.system(size: 13))
                                        .accessibilityLabel(L("Text at \(Temps.texte(Int(s.debut * (montage.piste?.fe ?? 1)), fe: montage.piste?.fe ?? 1))",
                                                              "Texte à \(Temps.texte(Int(s.debut * (montage.piste?.fe ?? 1)), fe: montage.piste?.fe ?? 1))"))
                                }
                                .padding(.vertical, 4).padding(.horizontal, 8)
                                .background(estLu(s) ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 12) {
                Picker(L("Engine", "Moteur"), selection: $moteur) {
                    ForEach(MoteurTranscription.allCases) { Text($0.nom).tag($0) }
                }
                Button { transcrire() } label: { Label(segments.isEmpty ? L("Transcribe", "Transcrire") : L("Transcribe again", "Transcrire à nouveau"), systemImage: "waveform.and.mic") }
                    .controlSize(.large).buttonStyle(.borderedProminent)
                    .disabled(enCours || montage.piste == nil)
                Divider()
                Button { copier() } label: { Label(L("Copy the text", "Copier le texte"), systemImage: "doc.on.doc") }.disabled(segments.isEmpty)
                Button { enregistrer(srt: false) } label: { Label(L("Save text (.txt)…", "Enregistrer le texte (.txt)…"), systemImage: "doc.text") }.disabled(segments.isEmpty)
                Button { enregistrer(srt: true) } label: { Label(L("Export subtitles (.srt)…", "Exporter les sous-titres (.srt)…"), systemImage: "captions.bubble") }.disabled(segments.isEmpty)
                Text(L("Click a time to select the passage in the sound. Edit the text directly.", "Clique sur un temps pour sélectionner le passage dans le son. Corrige le texte directement."))
                    .font(.caption).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 250, alignment: .leading)
        }
        .task(id: montage.url) { chercher() }
    }

    private func estLu(_ s: SegmentTexte) -> Bool {
        guard montage.lecteur.enLecture, let fe = montage.piste?.fe else { return false }
        let t = Double(montage.lecteur.position) / fe
        return t >= s.debut && t < s.fin
    }

    private func aller(_ s: SegmentTexte) {
        guard let p = montage.piste else { return }
        let a = min(p.images, Int(s.debut * p.fe)), b = min(p.images, Int(s.fin * p.fe))
        montage.selection = a..<max(a + 1, b)
        montage.tete = a
    }

    /// Une transcription déjà faite pour ce son : un .srt ou un .txt du même
    /// nom, à côté du son ou dans le dossier des transcriptions.
    private func chercher() {
        segments = []; source = nil
        guard let u = montage.url else { return }
        let nom = u.deletingPathExtension().lastPathComponent
        let dossiers = [u.deletingLastPathComponent(), Preferences.dossierTexteParDefaut]
        for d in dossiers {
            let srt = d.appending(path: nom + ".srt")
            if let t = try? String(contentsOf: srt, encoding: .utf8) {
                let s = SousTitres.lire(t)
                if !s.isEmpty { segments = s; source = L("Opened from \(srt.lastPathComponent)", "Ouvert depuis \(srt.lastPathComponent)"); return }
            }
        }
        for d in dossiers {
            let txt = d.appending(path: nom + ".txt")
            if let t = try? String(contentsOf: txt, encoding: .utf8), !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                segments = [SegmentTexte(debut: 0, fin: montage.piste?.duree ?? 0, texte: t.trimmingCharacters(in: .whitespacesAndNewlines))]
                source = L("Opened from \(txt.lastPathComponent) (no timing: transcribe again for subtitles)",
                           "Ouvert depuis \(txt.lastPathComponent) (sans temps : transcris à nouveau pour des sous-titres)")
                return
            }
        }
    }

    private func transcrire() {
        guard let p = montage.piste else { return }
        enCours = true; etat = L("Loading the model…", "Chargement du modèle…")
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-editeur-\(UUID().uuidString).txt")
        let locale = Locale.current
        let t0 = Date()
        Task {
            let t: any Transcripteur
            do {
                switch moteur {
                case .qwen:
                    let q = TranscriptionQwen(url: temp); try await q.demarrer(modele: .grand, locale: locale); t = q
                case .whisper:
                    #if canImport(WhisperKit)
                    let w = TranscriptionWhisper(url: temp); try await w.demarrer(modele: .turbo, locale: locale); t = w
                    #else
                    let a = Transcription(url: temp); try await a.demarrer(locale: locale); t = a
                    #endif
                case .apple:
                    let a = Transcription(url: temp); try await a.demarrer(locale: locale); t = a
                }
            } catch {
                etat = error.localizedDescription; enCours = false
                Journal.shared.log("ERREUR éditeur : transcription impossible, \(error)")
                return
            }
            etat = L("Transcribing…", "Transcription…")
            // Le son, en mono, par tampons d'une seconde.
            guard let format = AVAudioFormat(standardFormatWithSampleRate: p.fe, channels: 1) else { return }
            let pas = Int(p.fe)
            var i = 0
            while i < p.images {
                let n = min(pas, p.images - i)
                guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { break }
                b.frameLength = AVAudioFrameCount(n)
                let m = b.floatChannelData![0]
                for k in 0..<n { m[k] = (p.g[i + k] + p.d[i + k]) * 0.5 }
                t.nourrir(b)
                i += n
                if i % (pas * 30) == 0 { await Task.yield() }
            }
            await t.terminer()
            try? FileManager.default.removeItem(at: temp)
            segments = t.segments.isEmpty && !t.texte.isEmpty ? [SegmentTexte(debut: 0, fin: p.duree, texte: t.texte)] : t.segments
            source = String(format: L("Transcribed with %@ in %.0f s", "Transcrit avec %@ en %.0f s"), moteur.nom, Date().timeIntervalSince(t0))
            Journal.shared.log("Éditeur : transcription \(moteur.nom) de \(String(format: "%.1f", p.duree)) s en \(String(format: "%.1f", Date().timeIntervalSince(t0))) s, \(segments.count) passages")
            enCours = false
        }
    }

    private var texte: String { segments.map(\.texte).joined(separator: "\n") }

    private func copier() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(texte, forType: .string)
    }

    private func enregistrer(srt: Bool) {
        let p = NSSavePanel()
        p.allowedContentTypes = [srt ? UTType(filenameExtension: "srt") ?? .plainText : .plainText]
        p.canCreateDirectories = true
        let nom = montage.url?.deletingPathExtension().lastPathComponent ?? "Transcription"
        p.nameFieldStringValue = nom + (srt ? ".srt" : ".txt")
        p.directoryURL = montage.url?.deletingLastPathComponent()
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            try (srt ? SousTitres.srt(segments) : texte + "\n").write(to: u, atomically: true, encoding: .utf8)
            Journal.shared.log("Éditeur : \(srt ? "sous-titres" : "texte") enregistré dans \(u.path)")
        } catch {
            Journal.shared.log("ERREUR éditeur : \(u.path) non écrit, \(error.localizedDescription)")
        }
    }
}

// MARK: Marqueurs

private struct OngletMarqueurs: View {
    @Bindable var montage: Montage
    @State private var bilan: String?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                if montage.marqueurs.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "flag").font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
                        Text(L("Press M to drop a marker at the cursor.", "Appuie sur M pour poser un marqueur au curseur.")).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach($montage.marqueurs) { $m in
                                HStack(spacing: 10) {
                                    Image(systemName: "flag.fill").foregroundStyle(.orange).font(.caption)
                                    Button(Temps.texte(m.position, fe: montage.piste?.fe ?? 1)) { montage.selection = nil; montage.tete = m.position }
                                        .buttonStyle(.plain).font(.caption.monospacedDigit()).foregroundStyle(Color.accentColor)
                                        .frame(width: 74, alignment: .leading)
                                    TextField("", text: $m.nom).textFieldStyle(.plain)
                                        .accessibilityLabel(L("Marker name", "Nom du marqueur"))
                                    Button { montage.marqueurs.removeAll { $0.id == m.id } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                                        .buttonStyle(.plain).help(L("Remove", "Retirer"))
                                        .accessibilityLabel(L("Remove the marker “\(m.nom)”", "Retirer le marqueur « \(m.nom) »"))
                                }
                                .padding(.vertical, 5).padding(.horizontal, 8)
                                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                Button { montage.ajouterMarqueur() } label: { Label(L("Add at cursor (M)", "Ajouter au curseur (M)"), systemImage: "flag.badge.plus") }
                    .controlSize(.large).buttonStyle(.borderedProminent).disabled(montage.piste == nil)
                Divider()
                Button { copierChapitres() } label: { Label(L("Copy YouTube chapters", "Copier les chapitres YouTube"), systemImage: "list.bullet.rectangle") }
                Button { exporterCue() } label: { Label(L("Export cue sheet (.cue)…", "Exporter une feuille .cue…"), systemImage: "doc.plaintext") }
                Button { scinder() } label: { Label(L("Split into files…", "Scinder en fichiers…"), systemImage: "scissors") }
                if let bilan { Text(bilan).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            .disabled(montage.marqueurs.isEmpty && false)
            .frame(width: 250, alignment: .leading)
        }
    }

    /// Les morceaux entre marqueurs : du début au premier, puis de marqueur
    /// en marqueur, jusqu'à la fin.
    private var morceaux: [(nom: String, plage: Range<Int>)] {
        guard let p = montage.piste else { return [] }
        let tri = montage.marqueurs.sorted { $0.position < $1.position }.filter { $0.position < p.images }
        var bornes: [(String, Int)] = tri.first?.position == 0 ? [] : [(L("Start", "Début"), 0)]
        bornes += tri.map { ($0.nom, $0.position) }
        return bornes.enumerated().map { i, b in (b.0, b.1..<(i + 1 < bornes.count ? bornes[i + 1].1 : p.images)) }.filter { !$0.plage.isEmpty }
    }

    /// Format YouTube : « 0:00 Titre », le premier à 0:00 obligatoirement.
    private func copierChapitres() {
        guard let fe = montage.piste?.fe else { return }
        let lignes = morceaux.map { m -> String in
            let s = m.plage.lowerBound / Int(fe)
            let t = s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
            return "\(t) \(m.nom)"
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lignes.joined(separator: "\n"), forType: .string)
        bilan = L("\(lignes.count) chapters copied. Paste them in the video description.", "\(lignes.count) chapitres copiés. Colle-les dans la description de la vidéo.")
    }

    /// Feuille .cue : temps en minutes:secondes:images (75 par seconde).
    private func exporterCue() {
        guard let p = montage.piste, let u = montage.url else { return }
        var t = "FILE \"\(u.lastPathComponent)\" WAVE\n"
        for (i, m) in morceaux.enumerated() {
            let im = Int(Double(m.plage.lowerBound) / p.fe * 75)
            t += String(format: "  TRACK %02d AUDIO\n    TITLE \"%@\"\n    INDEX 01 %02d:%02d:%02d\n", i + 1, m.nom, im / 75 / 60, im / 75 % 60, im % 75)
        }
        let s = NSSavePanel()
        s.nameFieldStringValue = u.deletingPathExtension().lastPathComponent + ".cue"
        s.directoryURL = u.deletingLastPathComponent()
        guard s.runModal() == .OK, let v = s.url else { return }
        do { try t.write(to: v, atomically: true, encoding: .utf8); bilan = L("Cue sheet saved.", "Feuille .cue enregistrée.") }
        catch { bilan = error.localizedDescription }
    }

    /// Un WAV 24 bits par morceau, dans le dossier choisi.
    private func scinder() {
        guard let p = montage.piste else { return }
        let o = NSOpenPanel()
        o.canChooseFiles = false; o.canChooseDirectories = true; o.canCreateDirectories = true
        o.prompt = L("Split here", "Scinder ici")
        guard o.runModal() == .OK, let dossier = o.url else { return }
        let base = montage.url?.deletingPathExtension().lastPathComponent ?? "Eko"
        var ecrits = 0
        for (i, m) in morceaux.enumerated() {
            var q = p; q.g = Array(p.g[m.plage]); q.d = Array(p.d[m.plage])
            let propre = m.nom.replacingOccurrences(of: "/", with: "-")
            let u = dossier.appending(path: String(format: "%@ %02d %@.wav", base, i + 1, propre))
            do { try FichierMontage.ecrire(q, vers: u, format: .wav, bits: 24, tramage: false); ecrits += 1 }
            catch { Journal.shared.log("ERREUR éditeur : \(u.lastPathComponent) non écrit, \(error.localizedDescription)") }
        }
        bilan = L("\(ecrits) files written.", "\(ecrits) fichiers écrits.")
        Journal.shared.log("Éditeur : scindé en \(ecrits) fichiers dans \(dossier.path)")
    }
}
