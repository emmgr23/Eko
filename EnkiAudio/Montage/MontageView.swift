//
//  MontageView.swift
//  Eko
//
//  L'Éditeur (deuxième espace de la fenêtre principale) : ouvrir un son (MP3, WAV, AIFF, M4A, FLAC…),
//  le découper, le retoucher, l'écouter et l'exporter dans un autre format.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MontageView: View {
    @Bindable var montage: Montage = .shared
    @State private var exportOuvert = false
    @State private var gainOuvert = false
    @State private var gainDB = 0.0
    @State private var depotCible = false
    @State private var bandeau: URL?
    /// Hauteur de l'onde choisie à la main en tirant la séparation au dessus
    /// des onglets (28/10, 12 h 50). 0 = automatique (30 % de la place libre).
    @AppStorage("montageHauteurOnde") private var ondeChoisie = 0.0
    /// Hauteur de l'onde au début du glissement en cours.
    @State private var ondeAuDebut: CGFloat?

    var body: some View {
        Group {
            if let p = montage.piste {
                editeur(p)
            } else {
                vide
            }
        }
        .frame(minWidth: 940, minHeight: 440)
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar { barreOutils }
        .dropDestination(for: URL.self) { urls, _ in
            guard let u = urls.first(where: { FichierMontage.extensions.contains($0.pathExtension.lowercased()) }) else { return false }
            montage.demander(u)
            return true
        } isTargeted: { depotCible = $0 }
        .sheet(isPresented: $exportOuvert) {
            FeuilleExport(montage: montage) { u in montrerBandeau(u) }
        }
        .alert(Espace.editeur.nom, isPresented: Binding(get: { montage.erreur != nil }, set: { if !$0 { montage.erreur = nil } })) {
            Button("OK", role: .cancel) { montage.erreur = nil }
        } message: { Text(montage.erreur ?? "") }
        .confirmationDialog(L("Replace the current montage?", "Remplacer le montage en cours ?"),
                            isPresented: Binding(get: { montage.enAttente != nil }, set: { if !$0 { montage.enAttente = nil } })) {
            Button(L("Open “\(montage.enAttente?.lastPathComponent ?? "")”", "Ouvrir « \(montage.enAttente?.lastPathComponent ?? "") »"), role: .destructive) {
                if let u = montage.enAttente { montage.ouvrir(u) }
                montage.enAttente = nil
            }
            Button(L("Cancel", "Annuler"), role: .cancel) { montage.enAttente = nil }
        } message: {
            Text(L("Changes that were not exported will be lost.", "Les modifications non exportées seront perdues."))
        }
        .overlay(alignment: .bottom) { bandeauExport }
    }


    // MARK: Barre d'outils

    @ToolbarContentBuilder private var barreOutils: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { choisirFichier() } label: { Label(L("Open…", "Ouvrir…"), systemImage: "folder") }
                .keyboardShortcut("o")
                .help(L("Open a sound file", "Ouvrir un fichier son"))
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { montage.annuler() } label: { Label(L("Undo", "Annuler"), systemImage: "arrow.uturn.backward") }
                .keyboardShortcut("z")
                .disabled(montage.nomAnnuler == nil)
                .help(montage.nomAnnuler.map { L("Undo \($0)", "Annuler : \($0)") } ?? L("Undo", "Annuler"))
            Button { montage.retablir() } label: { Label(L("Redo", "Rétablir"), systemImage: "arrow.uturn.forward") }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(montage.nomRetablir == nil)
                .help(montage.nomRetablir.map { L("Redo \($0)", "Rétablir : \($0)") } ?? L("Redo", "Rétablir"))
            Button { exportOuvert = true } label: {
                Label(L("Export…", "Exporter…"), systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon).padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("e")
            .disabled(montage.piste == nil || montage.exportEnCours)
            .help(L("Save a copy in WAV, AIFF, Apple Lossless, FLAC or AAC", "Enregistrer une copie en WAV, AIFF, Apple Lossless, FLAC ou AAC"))
        }
    }

    private func choisirFichier() {
        let panneau = NSOpenPanel()
        panneau.allowedContentTypes = [.audio]
        panneau.allowsMultipleSelection = false
        panneau.message = L("Choose a sound to edit. The original file is never changed.", "Choisis un son à monter. Le fichier d'origine n'est jamais modifié.")
        if panneau.runModal() == .OK, let u = panneau.url { montage.demander(u) }
    }

    // MARK: État vide

    private var vide: some View {
        VStack(spacing: 18) {
            if montage.chargement {
                ProgressView().controlSize(.large)
                Text(L("Opening…", "Ouverture…")).foregroundStyle(.secondary)
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.secondary)
                    .frame(width: 72, height: 72)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                VStack(spacing: 6) {
                    Text(L("Open a sound to edit", "Ouvre un son à monter")).font(.title3.weight(.semibold))
                    Text(L("Drop a file here or choose one. MP3, WAV, AIFF, M4A, FLAC, CAF.",
                           "Glisse un fichier ici ou choisis-le. MP3, WAV, AIFF, M4A, FLAC, CAF."))
                        .foregroundStyle(.secondary)
                }
                Button(L("Choose a File…", "Choisir un fichier…")) { choisirFichier() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                Text(L("The original is never changed: you export a copy.", "L'original n'est jamais modifié : tu exportes une copie."))
                    .font(.callout).foregroundStyle(.tertiary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(depotCible ? Color.accentColor : Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: depotCible ? 2 : 1, dash: [6, 5]))
                .background(depotCible ? Color.accentColor.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(20)
        }
        .animation(.easeOut(duration: 0.15), value: depotCible)
    }

    // MARK: Éditeur

    // Proportions demandées le 28/10, 10 h 23 : l'onde 70 % plus basse
    // qu'avant (elle prenait toute la hauteur libre), la vue d'ensemble 20 %
    // plus haute (34 → 41 points), des outils plus grands et titrés.
    static let parOnde = 0.30
    static let hauteurEnsemble: CGFloat = 41
    /// Règle 24, vue d'ensemble 41 + 2 × 10 de marge, barre du bas 86, 3 traits.
    static let margeHaut: CGFloat = 14
    static let hauteurFixe: CGFloat = 14 + 24 + 41 + 20 + 86 + 3

    private func editeur(_ p: Piste) -> some View {
        GeometryReader { g in
            // L'onde : 30 % de la place qu'elle prenait, 140 points au moins
            // pour rester lisible dans une petite fenêtre.
            let libre = g.size.height - Self.hauteurFixe
            // Le panneau du bas garde 180 points au moins (onglets 36 + une
            // ligne de réglages), l'onde 80 (assez pour voir la forme).
            let ondeMax = max(Self.ondeMin, libre - Self.panneauMin)
            let auto = max(140, libre * Self.parOnde)
            let onde = min(ondeMax, max(Self.ondeMin, ondeChoisie > 0 ? CGFloat(ondeChoisie) : auto))
            VStack(spacing: 0) {
                // 14 points sous la barre de la fenêtre : la règle ne colle
                // plus aux boutons du haut (remarque du 28/10, 10 h 38).
                Color.clear.frame(height: Self.margeHaut)
                VStack(spacing: 0) {
                    RegleTemps(montage: montage)
                        .frame(height: 24)
                    OndeMontage(montage: montage)
                        .frame(height: onde)
                }
                .background(Color.primary.opacity(0.025))
                Divider()
                ApercuGlobal(montage: montage)
                    .frame(height: Self.hauteurEnsemble)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                Divider()
                barreBas(p)
                separation(onde: onde, ondeMax: ondeMax)
                PanneauEditeur(montage: montage)
            }
        }
    }

    static let ondeMin: CGFloat = 80
    static let panneauMin: CGFloat = 180

    /// Le trait au dessus des onglets se tire vers le haut ou le bas :
    /// l'onde grandit ou rétrécit, le panneau prend le reste. La zone de prise
    /// fait 9 points (4 de chaque côté du trait d'un point), le trait reste fin.
    /// Double clic : retour à la hauteur automatique.
    private func separation(onde: CGFloat, ondeMax: CGFloat) -> some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(height: 9)
                    .contentShape(Rectangle())
                    .pointerStyle(.rowResize)
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { v in
                                let debut = ondeAuDebut ?? onde
                                ondeAuDebut = debut
                                ondeChoisie = Double(min(ondeMax, max(Self.ondeMin, debut + v.translation.height)))
                            }
                            .onEnded { _ in ondeAuDebut = nil }
                    )
                    .onTapGesture(count: 2) { ondeChoisie = 0 }
                    .accessibilityElement()
                    .accessibilityLabel(L("Waveform height", "Hauteur de la forme d'onde"))
                    .accessibilityValue("\(Int(onde)) points")
                    .accessibilityAdjustableAction { sens in
                        // 40 points par geste, dans les mêmes bornes que le glissement.
                        ondeChoisie = Double(min(ondeMax, max(Self.ondeMin, onde + (sens == .increment ? 40 : -40))))
                    }
                    .accessibilityAction(named: L("Original Height", "Hauteur d'origine")) { ondeChoisie = 0 }
                    .help(L("Drag to resize, double-click to reset", "Tire pour redimensionner, double clic pour revenir à la taille d'origine"))
            }
            .zIndex(1)
    }

    private func barreBas(_ p: Piste) -> some View {
        let sel = montage.selection.flatMap { $0.isEmpty ? nil : $0 }
        let lecture = montage.lecteur.enLecture
        return HStack(spacing: 14) {
            Button { montage.basculerLecture() } label: {
                Image(systemName: lecture ? "stop.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .foregroundStyle(.white)
                    .background(Color.accentColor, in: Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            .help(lecture ? L("Stop (Space)", "Arrêter (Espace)") : L("Play the selection, or from the cursor (Space)", "Écouter la sélection, ou depuis le curseur (Espace)"))
            .accessibilityLabel(lecture ? L("Stop (Space)", "Arrêter (Espace)") : L("Play the selection, or from the cursor (Space)", "Écouter la sélection, ou depuis le curseur (Espace)"))

            VStack(alignment: .leading, spacing: 1) {
                Text(Temps.texte(lecture ? montage.lecteur.position : (sel?.lowerBound ?? montage.tete), fe: p.fe))
                    .font(.system(size: 17, weight: .medium, design: .rounded)).monospacedDigit()
                Group {
                    if let s = sel {
                        Text("\(Temps.texte(s.lowerBound, fe: p.fe)) → \(Temps.texte(s.upperBound, fe: p.fe)) · \(Temps.texte(s.count, fe: p.fe))")
                    } else {
                        Text(L("No selection, drag across the sound", "Pas de sélection, glisse sur le son"))
                    }
                }
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            .frame(minWidth: 170, alignment: .leading)

            Spacer(minLength: 8)

            GroupeOutils {
                Outil(L("Delete selection (⌫)", "Supprimer la sélection (⌫)"), L("Delete", "Supprimer"), "scissors", actif: sel != nil && sel!.count < p.images) { montage.supprimer() }
                    .keyboardShortcut(.delete, modifiers: [])
                Outil(L("Keep only the selection", "Garder seulement la sélection"), L("Keep", "Garder"), "crop", actif: sel != nil) { montage.garder() }
                Outil(L("Silence the selection", "Rendre la sélection muette"), L("Silence", "Silence"), "speaker.slash", actif: sel != nil) { montage.silence() }
            }
            GroupeOutils {
                Outil(L("Fade in over the selection", "Fondu d'entrée sur la sélection"), L("Fade in", "Fondu ent."), "chart.line.uptrend.xyaxis", actif: sel != nil) { montage.fondu(entree: true) }
                Outil(L("Fade out over the selection", "Fondu de sortie sur la sélection"), L("Fade out", "Fondu sort."), "chart.line.downtrend.xyaxis", actif: sel != nil) { montage.fondu(entree: false) }
                Outil(sel == nil ? L("Gain on the whole sound", "Gain sur tout le son") : L("Gain on the selection", "Gain sur la sélection"), "Gain", "slider.vertical.3", actif: true) { gainDB = 0; gainOuvert = true }
                    .popover(isPresented: $gainOuvert, arrowEdge: .top) { reglageGain }
                Outil(sel == nil ? L("Normalize the whole sound to -1 dB", "Normaliser tout le son à -1 dB") : L("Normalize the selection to -1 dB", "Normaliser la sélection à -1 dB"), L("Normalize", "Normaliser"), "arrow.up.and.down", actif: true) { montage.normaliser() }
            }
            GroupeOutils {
                Outil(L("Zoom out (⌘-)", "Dézoomer (⌘-)"), L("Zoom out", "Dézoomer"), "minus.magnifyingglass", actif: true) { montage.zoomer(0.5) }
                    .keyboardShortcut("-")
                Outil(L("Zoom in (⌘+)", "Zoomer (⌘+)"), L("Zoom in", "Zoomer"), "plus.magnifyingglass", actif: true) { montage.zoomer(2) }
                    .keyboardShortcut("+")
                Outil(L("Zoom to the selection", "Zoomer sur la sélection"), L("Fit sel.", "Sur sél."), "rectangle.dashed", actif: sel != nil) { montage.zoomSelection() }
                Outil(L("Show the whole sound (⌘0)", "Voir tout le son (⌘0)"), L("Whole", "Tout voir"), "arrow.left.and.right", actif: true) { montage.ajuster() }
                    .keyboardShortcut("0")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // Raccourcis sans bouton visible : tout sélectionner, désélectionner.
        .background {
            Group {
                Button("") { montage.toutSelectionner() }.keyboardShortcut("a")
                Button("") { montage.selection = nil }.keyboardShortcut(.escape, modifiers: [])
                Button("") { montage.ajouterMarqueur() }.keyboardShortcut("m", modifiers: [])
            }
            .opacity(0).allowsHitTesting(false)
            // Raccourcis seulement : VoiceOver passe par les vrais boutons.
            .accessibilityHidden(true)
        }
    }

    private var reglageGain: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(montage.selection == nil ? L("Gain on the whole sound", "Gain sur tout le son") : L("Gain on the selection", "Gain sur la sélection"))
                    .font(.headline)
                Spacer()
                Text(String(format: "%+.1f dB", gainDB)).monospacedDigit().foregroundStyle(.secondary)
            }
            // ±24 dB par pas de 0,5 : de quasi muet à 16 fois plus fort.
            Slider(value: $gainDB, in: -24...24, step: 0.5)
                .accessibilityLabel(L("Gain", "Gain"))
                .accessibilityValue(String(format: "%+.1f dB", gainDB))
            HStack {
                Button(L("Cancel", "Annuler")) { gainOuvert = false }
                Spacer()
                Button(L("Apply", "Appliquer")) { montage.gain(gainDB); gainOuvert = false }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(gainDB == 0)
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    // MARK: Bandeau d'export

    private func montrerBandeau(_ u: URL) {
        withAnimation(.snappy) { bandeau = u }
        Task {
            try? await Task.sleep(for: .seconds(6))
            if bandeau == u { withAnimation(.snappy) { bandeau = nil } }
        }
    }

    @ViewBuilder private var bandeauExport: some View {
        if let u = bandeau {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(L("Exported “\(u.lastPathComponent)”", "Exporté « \(u.lastPathComponent) »")).lineLimit(1).truncationMode(.middle)
                Button(L("Show in Finder", "Afficher dans le Finder")) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                    .buttonStyle(.link)
            }
            .font(.callout)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .padding(.bottom, 74)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: Outils

private struct GroupeOutils<Contenu: View>: View {
    @ViewBuilder let contenu: Contenu
    var body: some View {
        HStack(spacing: 2) { contenu }
            .padding(3)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct Outil: View {
    let aide: String
    let titre: String
    let icone: String
    let actif: Bool
    let action: () -> Void
    @State private var survol = false

    init(_ aide: String, _ titre: String, _ icone: String, actif: Bool, action: @escaping () -> Void) {
        self.aide = aide; self.titre = titre; self.icone = icone; self.actif = actif; self.action = action
    }

    // Icône 16 points (13 avant) et son titre dessous : 58 × 46 points par
    // outil, la largeur de « Normaliser » en 10 points.
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icone)
                    .font(.system(size: 16))
                    .frame(height: 20)
                Text(titre)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
                .frame(width: 58, height: 46)
                .background(survol && actif ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(actif ? Color.primary : Color.secondary.opacity(0.5))
        .disabled(!actif)
        .onHover { survol = $0 }
        .help(aide)
        .accessibilityLabel(aide)
    }
}

// MARK: Temps

enum Temps {
    /// « 1:05.250 », ou « 1:02:05.250 » au delà d'une heure.
    static func texte(_ images: Int, fe: Double) -> String {
        let t = fe > 0 ? Double(max(0, images)) / fe : 0
        let ms = Int((t * 1000).rounded())
        let h = ms / 3_600_000, m = ms / 60_000 % 60, s = ms / 1000 % 60, r = ms % 1000
        return h > 0 ? String(format: "%d:%02d:%02d.%03d", h, m, s, r) : String(format: "%d:%02d.%03d", m, s, r)
    }
}

// MARK: Règle

private struct RegleTemps: View {
    let montage: Montage

    var body: some View {
        GeometryReader { g in
            Canvas { ctx, taille in
                guard let p = montage.piste, montage.vue.count > 0 else { return }
                let v = montage.vue
                let parSeconde = taille.width / (Double(v.count) / p.fe)
                // Le plus petit pas qui laisse 80 points entre deux étiquettes.
                let pas = [0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600]
                    .first { $0 * parSeconde >= 80 } ?? 3600
                let debut = Double(v.lowerBound) / p.fe, fin = Double(v.upperBound) / p.fe
                var t = (debut / pas).rounded(.down) * pas
                while t <= fin {
                    let x = (t - debut) * parSeconde
                    ctx.fill(Path(CGRect(x: x, y: taille.height - 8, width: 1, height: 8)), with: .color(.primary.opacity(0.3)))
                    // Quatre graduations intermédiaires.
                    for k in 1..<5 {
                        let xm = x + Double(k) * pas / 5 * parSeconde
                        ctx.fill(Path(CGRect(x: xm, y: taille.height - 4, width: 1, height: 4)), with: .color(.primary.opacity(0.15)))
                    }
                    let etiquette = Text(Self.format(t, pas: pas)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                    ctx.draw(etiquette, at: CGPoint(x: x + 4, y: 9), anchor: .leading)
                    t += pas
                }
                ctx.fill(Path(CGRect(x: 0, y: taille.height - 0.5, width: taille.width, height: 0.5)), with: .color(.primary.opacity(0.1)))
            }
            .contentShape(Rectangle())
            .onTapGesture { pt in
                guard montage.piste != nil else { return }
                let v = montage.vue
                montage.selection = nil
                montage.tete = v.lowerBound + Int(Double(v.count) * pt.x / max(1, g.size.width))
            }
            .accessibilityElement()
            .accessibilityLabel(L("Timeline", "Règle de temps"))
            .accessibilityAction(named: L("Go to the Start of the View", "Aller au début de la vue")) {
                montage.selection = nil; montage.tete = montage.vue.lowerBound
            }
        }
    }

    /// « 1:05 », « 1:05.5 », « 0:00.25 » : autant de décimales que le pas.
    static func format(_ t: Double, pas: Double) -> String {
        let decimales = pas >= 1 ? 0 : pas >= 0.1 ? 1 : pas >= 0.01 ? 2 : 3
        let m = Int(t) / 60, s = t - Double(m * 60)
        let largeur = decimales == 0 ? 2 : 3 + decimales
        return String(format: "%d:%0\(largeur).\(decimales)f", m, s)
    }
}

// MARK: Onde

private struct OndeMontage: View {
    let montage: Montage
    @State private var ancre: Int?
    @State private var largeurZoom: Int?
    @State private var surOnde = false
    @State private var pointeurX: CGFloat = 0
    @State private var moniteur: Any?
    @State private var moniteurBouton: Any?
    @State private var deplacement = false
    @State private var largeur: CGFloat = 1

    var body: some View {
        GeometryReader { g in
            Canvas { ctx, taille in dessiner(&ctx, taille) }
                .contentShape(Rectangle())
                .gesture(selectionner(g.size.width))
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { e in
                            if largeurZoom == nil { largeurZoom = montage.vue.count }
                            if let l = largeurZoom { montage.zoomer(Double(montage.vue.count) / (Double(l) / e.magnification)) }
                        }
                        .onEnded { _ in largeurZoom = nil }
                )
                .onContinuousHover { phase in
                    if case .active(let pt) = phase { surOnde = true; pointeurX = pt.x } else { surOnde = false }
                }
                .onAppear { largeur = g.size.width; installerMolette() }
                .onChange(of: g.size.width) { _, l in largeur = l }
                .onDisappear {
                    for m in [moniteur, moniteurBouton].compactMap({ $0 }) { NSEvent.removeMonitor(m) }
                    moniteur = nil; moniteurBouton = nil
                }
        }
    }

    private func image(_ x: CGFloat, _ w: CGFloat) -> Int {
        let v = montage.vue
        let i = v.lowerBound + Int((Double(v.count) * Double(x) / Double(max(1, w))).rounded())
        return min(max(0, i), montage.piste?.images ?? 0)
    }

    /// Glisser : sélectionner. Clic : placer le curseur. Maj-clic : étendre
    /// la sélection jusqu'au point cliqué.
    private func selectionner(_ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { e in
                if ancre == nil {
                    let point = image(e.startLocation.x, w)
                    if NSEvent.modifierFlags.contains(.shift) {
                        let s = montage.selection ?? (montage.tete..<montage.tete)
                        // L'ancre est le bord le plus éloigné du clic.
                        ancre = abs(point - s.lowerBound) > abs(point - s.upperBound) ? s.lowerBound : s.upperBound
                    } else {
                        ancre = point
                    }
                }
                guard let a = ancre else { return }
                let b = image(e.location.x, w)
                if abs(e.translation.width) > 3 || NSEvent.modifierFlags.contains(.shift) {
                    montage.selection = min(a, b)..<max(a, b)
                }
            }
            .onEnded { e in
                if abs(e.translation.width) <= 3 && !NSEvent.modifierFlags.contains(.shift) {
                    montage.selection = nil
                    montage.tete = image(e.startLocation.x, w)
                }
                ancre = nil
            }
    }

    /// Au dessus de l'onde : la molette de la souris zoome autour du
    /// pointeur, le glisser à deux doigts du trackpad fait défiler.
    private func installerMolette() {
        installerBoutonMolette()
        guard moniteur == nil else { return }
        moniteur = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            // Vrai : l'onde a pris l'événement.
            let pris = MainActor.assumeIsolated { () -> Bool in
                guard surOnde, montage.piste != nil else { return false }
                let v = montage.vue
                if !e.hasPreciseScrollingDeltas || e.modifierFlags.contains(.command) {
                    // Molette de souris, ou ⌘ au trackpad : zoom autour du
                    // pointeur, 15 % par cran (dix crans font un zoom de 4),
                    // comme dans le Studio.
                    // Sens physique : vers le haut grossit, défilement naturel ou non.
                    let haut = e.scrollingDeltaY * (e.isDirectionInvertedFromDevice ? -1 : 1)
                    guard haut != 0 else { return true }
                    montage.zoomer(haut > 0 ? 1.15 : 1 / 1.15, autour: image(pointeurX, largeur))
                } else {
                    // Trackpad : un point de défilement déplace la vue d'un
                    // point d'écran.
                    let parPoint = Double(v.count) / Double(max(1, largeur))
                    let delta = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? -e.scrollingDeltaX : -e.scrollingDeltaY
                    montage.defiler(de: Int(delta * parPoint))
                }
                return true
            }
            return pris ? nil : e
        }
    }

    /// Bouton de la molette maintenu : la main fermée fait glisser l'onde,
    /// comme dans le Studio.
    private func installerBoutonMolette() {
        guard moniteurBouton == nil else { return }
        moniteurBouton = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .otherMouseDragged, .otherMouseUp]) { e in
            let pris = MainActor.assumeIsolated { () -> Bool in
                switch e.type {
                case .otherMouseDown:
                    guard e.buttonNumber == 2, surOnde, montage.piste != nil else { return false }
                    deplacement = true
                    NSCursor.closedHand.push()
                    return true
                case .otherMouseDragged:
                    guard deplacement else { return false }
                    let parPoint = Double(montage.vue.count) / Double(max(1, largeur))
                    montage.defiler(de: Int(-e.deltaX * parPoint))
                    return true
                case .otherMouseUp:
                    guard deplacement else { return false }
                    deplacement = false
                    NSCursor.pop()
                    return true
                default:
                    return false
                }
            }
            return pris ? nil : e
        }
    }

    private func dessiner(_ ctx: inout GraphicsContext, _ taille: CGSize) {
        guard let p = montage.piste, montage.vue.count > 0 else { return }
        let v = montage.vue
        let w = taille.width, h = taille.height
        let milieu = h / 2
        // 92 % de la hauteur pour une crête à 0 dB : un peu d'air au bord.
        let echelle = milieu * 0.92
        func x(_ i: Int) -> CGFloat { CGFloat(Double(i - v.lowerBound) / Double(v.count)) * w }

        // Sélection.
        var rectSel: CGRect?
        if let s = montage.selection, !s.isEmpty {
            let r = CGRect(x: x(s.lowerBound), y: 0, width: max(1, x(s.upperBound) - x(s.lowerBound)), height: h)
            rectSel = r
            ctx.fill(Path(r), with: .color(.accentColor.opacity(0.14)))
            ctx.fill(Path(CGRect(x: r.minX, y: 0, width: 1, height: h)), with: .color(.accentColor.opacity(0.7)))
            ctx.fill(Path(CGRect(x: r.maxX - 1, y: 0, width: 1, height: h)), with: .color(.accentColor.opacity(0.7)))
        }

        // Ligne du zéro et repères à -6 dB (la moitié).
        ctx.fill(Path(CGRect(x: 0, y: milieu - 0.25, width: w, height: 0.5)), with: .color(.primary.opacity(0.15)))
        for y in [milieu - echelle / 2, milieu + echelle / 2] {
            ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: 0.5)), with: .color(.primary.opacity(0.05)))
        }

        // L'onde : une barre par point d'écran, du minimum au maximum.
        var onde = Path()
        let colonnes = Int(w.rounded(.up))
        for c in 0..<colonnes {
            let a = v.lowerBound + Int(Double(c) / Double(w) * Double(v.count))
            let b = v.lowerBound + Int(Double(c + 1) / Double(w) * Double(v.count))
            let (lo, hi) = montage.apercu.plage(p, a, b)
            let haut = milieu - CGFloat(min(1, hi)) * echelle
            let bas = milieu - CGFloat(max(-1, lo)) * echelle
            onde.addRect(CGRect(x: CGFloat(c), y: haut, width: 1, height: max(1, bas - haut)))
        }
        ctx.fill(onde, with: .color(.primary.opacity(0.55)))
        if let r = rectSel {
            var c = ctx
            c.clip(to: Path(r))
            c.fill(onde, with: .color(.accentColor))
        }

        // Marqueurs : un trait orange et un petit drapeau en haut.
        for m in montage.marqueurs where v.contains(m.position) {
            let px = x(m.position)
            ctx.fill(Path(CGRect(x: px - 0.5, y: 0, width: 1, height: h)), with: .color(.orange.opacity(0.8)))
            ctx.fill(Path(CGRect(x: px, y: 0, width: 7, height: 6)), with: .color(.orange))
        }

        // Curseur, ou position de lecture.
        if montage.lecteur.enLecture {
            let px = x(montage.lecteur.position)
            ctx.fill(Path(CGRect(x: px - 0.75, y: 0, width: 1.5, height: h)), with: .color(.accentColor))
        } else if montage.selection == nil || montage.selection!.isEmpty {
            let px = x(montage.tete)
            ctx.fill(Path(CGRect(x: px - 0.5, y: 0, width: 1, height: h)), with: .color(.primary.opacity(0.7)))
        }
    }
}

// MARK: Vue d'ensemble

/// Tout le son en petit, avec le cadre de la partie visible : un clic ou un
/// glissé y déplace la vue quand on a zoomé.
private struct ApercuGlobal: View {
    let montage: Montage

    var body: some View {
        GeometryReader { g in
            Canvas { ctx, taille in
                guard let p = montage.piste, p.images > 0 else { return }
                let w = taille.width, h = taille.height, milieu = h / 2
                var onde = Path()
                for c in 0..<Int(w.rounded(.up)) {
                    let a = Int(Double(c) / Double(w) * Double(p.images))
                    let b = Int(Double(c + 1) / Double(w) * Double(p.images))
                    let (lo, hi) = montage.apercu.plage(p, a, b)
                    let haut = milieu - CGFloat(min(1, hi)) * milieu, bas = milieu - CGFloat(max(-1, lo)) * milieu
                    onde.addRect(CGRect(x: CGFloat(c), y: haut, width: 1, height: max(1, bas - haut)))
                }
                ctx.fill(onde, with: .color(.primary.opacity(0.3)))
                let v = montage.vue
                if v.count < p.images {
                    let r = CGRect(x: Double(v.lowerBound) / Double(p.images) * w, y: 0,
                                   width: max(4, Double(v.count) / Double(p.images) * w), height: h)
                    let forme = RoundedRectangle(cornerRadius: 4, style: .continuous).path(in: r)
                    ctx.fill(forme, with: .color(.accentColor.opacity(0.12)))
                    ctx.stroke(forme, with: .color(.accentColor.opacity(0.8)), lineWidth: 1)
                }
            }
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { e in
                    guard let p = montage.piste else { return }
                    montage.centrer(sur: Int(Double(e.location.x) / Double(max(1, g.size.width)) * Double(p.images)))
                }
            )
        }
    }
}

// MARK: Export

private struct FeuilleExport: View {
    let montage: Montage
    let fini: (URL) -> Void
    @Environment(\.dismiss) private var fermer
    @AppStorage("montageFormat") private var formatBrut = FormatFichier.wav.rawValue
    @AppStorage("montageBits") private var bits = 24
    @AppStorage("montageTramage") private var tramage = true
    @AppStorage("montageQualiteMP3") private var qualiteBrute = QualiteMP3.v2.rawValue

    private var format: FormatFichier { FormatFichier(rawValue: formatBrut) ?? .wav }
    private var pcm: Bool { format == .wav || format == .aiff }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Export", "Exporter")).font(.title3.weight(.semibold))
                Text(L("A new file is created; “\(montage.url?.lastPathComponent ?? "")” stays as it is.",
                       "Un nouveau fichier est créé ; « \(montage.url?.lastPathComponent ?? "") » reste tel quel."))
                    .font(.callout).foregroundStyle(.secondary)
            }

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text(L("Format", "Format")).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Picker(L("Format", "Format"), selection: $formatBrut) {
                            ForEach(FormatFichier.allCases) { Text($0.nom).tag($0.rawValue) }
                        }
                        .labelsHidden().fixedSize()
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if format == .mp3 {
                    GridRow {
                        Text(L("Quality", "Qualité")).foregroundStyle(.secondary)
                        Picker(L("Quality", "Qualité"), selection: $qualiteBrute) {
                            ForEach(QualiteMP3.allCases) { Text($0.nom).tag($0.rawValue) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                if pcm {
                    GridRow {
                        Text(L("Resolution", "Résolution")).foregroundStyle(.secondary)
                        Picker(L("Resolution", "Résolution"), selection: $bits) {
                            Text("16 bits").tag(16)
                            Text("24 bits").tag(24)
                            Text(L("32-bit float", "32 bits flottant")).tag(32)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                    if bits == 16 {
                        GridRow {
                            Text("")
                            Toggle(L("Dither (recommended in 16-bit)", "Tramage (conseillé en 16 bits)"), isOn: $tramage)
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button(L("Cancel", "Annuler")) { fermer() }.keyboardShortcut(.cancelAction)
                Button(L("Export…", "Exporter…")) { choisirEtExporter() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(montage.exportEnCours)
            }
        }
        .padding(22)
        .frame(width: 440)
    }

    private var detail: String {
        switch format {
        case .wav, .aiff: L("Uncompressed, read by every audio app", "Sans compression, lu par toutes les apps audio")
        case .alac: L("Lossless, about half the size, Apple's format", "Sans perte, environ moitié moins lourd, format d'Apple")
        case .flac: L("Lossless, about half the size, open format", "Sans perte, environ moitié moins lourd, format libre")
        case .aac: L("256 kbit/s, compressed, very light", "256 kbit/s, compressé, très léger")
        case .mp3: L("Compressed, plays everywhere, encoded by LAME", "Compressé, se lit partout, encodé par LAME")
        }
    }

    private func choisirEtExporter() {
        let panneau = NSSavePanel()
        panneau.nameFieldStringValue = "\(montage.nom) (\(L("edit", "montage"))).\(format.extensionFichier)"
        panneau.directoryURL = montage.url?.deletingLastPathComponent()
        if let type = UTType(filenameExtension: format.extensionFichier) { panneau.allowedContentTypes = [type] }
        guard panneau.runModal() == .OK, let u = panneau.url else { return }
        let f = format, b = pcm ? bits : 24, t = tramage, q = QualiteMP3(rawValue: qualiteBrute) ?? .v2
        Task {
            if await montage.exporter(vers: u, format: f, bits: b, tramage: t, qualiteMP3: q) {
                fermer()
                fini(u)
            }
        }
    }
}
