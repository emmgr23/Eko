//
//  ReglagesVST3.swift
//  Eko
//
//  Inspecteur du bloc VST3 (14/11) : choisir un fichier .vst3 (ceux des
//  dossiers de plugins du Mac, ou n'importe lequel), l'effet du fichier,
//  puis régler ses paramètres, de 0 à 1 comme l'hôte VST3 les donne.
//

import SwiftUI
import UniformTypeIdentifiers

struct ReglagesVST3: View {
    let noeud: Noeud
    private let session = Session.shared
    @State private var erreur: String?
    @State private var noms: [String] = []

    private func choisir(_ url: URL) {
        let (effets, e) = TraitementVST3.lister(url.path)
        guard let premier = effets.first else { erreur = e ?? L("No effect in this file.", "Aucun effet dans ce fichier."); return }
        erreur = nil
        session.modifier(noeud.id) { r in
            r.vst3Chemin = url.path; r.vst3Index = premier.0; r.vst3Nom = premier.1; r.vst3Valeurs = []
        }
        Journal.shared.log("VST3 choisi : « \(premier.1) » de \(premier.2) (\(url.lastPathComponent), \(effets.count) effet(s))")
    }

    var body: some View {
        let r = noeud.reglages
        VStack(alignment: .leading, spacing: 8) {
            Menu(r.vst3Nom.isEmpty ? L("Choose a plug-in", "Choisir un plugin") : r.vst3Nom) {
                let installes = TraitementVST3.installes()
                if installes.isEmpty { Text(L("No VST3 plug-in installed", "Aucun plugin VST3 installé")) }
                ForEach(installes, id: \.self) { u in Button(u.deletingPathExtension().lastPathComponent) { choisir(u) } }
                Divider()
                Button(L("Other file…", "Autre fichier…")) {
                    let p = NSOpenPanel()
                    p.allowedContentTypes = [UTType(filenameExtension: "vst3") ?? .bundle]
                    p.treatsFilePackagesAsDirectories = false
                    if p.runModal() == .OK, let u = p.url { choisir(u) }
                }
            }
            if let erreur { Text(erreur).font(.caption).foregroundStyle(.red) }
            if session.enMarche, let v = session.vst3(noeud.id) {
                ForEach(0..<min(v.nombreParametres, 32), id: \.self) { k in
                    LigneParametreVST3(noeud: noeud, plugin: v, index: k, nom: k < noms.count ? noms[k] : "\(k + 1)")
                }
                .onAppear { noms = (0..<v.nombreParametres).map { v.nomParametre($0) } }
                if v.nombreParametres > 32 {
                    Text(L("The first 32 parameters are shown.", "Les 32 premiers paramètres sont montrés.")).font(.caption).foregroundStyle(.secondary)
                }
            } else if !r.vst3Chemin.isEmpty {
                Text(L("Start the session to set its parameters.", "Démarre la session pour régler ses paramètres."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(L("VST3 is a trademark of Steinberg Media Technologies GmbH. Hosting made with the VST 3 SDK (MIT license).",
                   "VST3 est une marque de Steinberg Media Technologies GmbH. Hôte fait avec le kit VST 3 (licence MIT)."))
                .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Un paramètre du plugin : nom, valeur de 0 à 1, curseur.
private struct LigneParametreVST3: View {
    let noeud: Noeud
    let plugin: TraitementVST3
    let index: Int
    let nom: String
    private let session = Session.shared

    private var valeur: Double {
        let valeurs = session.graphe.noeud(noeud.id)?.reglages.vst3Valeurs ?? []
        return index < valeurs.count ? valeurs[index] : plugin.valeur(index)
    }

    private func poser(_ x: Double) {
        let n = plugin.nombreParametres, p = plugin
        session.modifier(noeud.id) { r in
            if r.vst3Valeurs.count < n { r.vst3Valeurs += (r.vst3Valeurs.count..<n).map { p.valeur($0) } }
            r.vst3Valeurs[index] = x
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(nom).font(.caption)
                Spacer()
                Text(String(format: "%.2f", valeur)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { valeur }, set: { poser($0) }), in: 0...1).controlSize(.small).labelsHidden()
        }
    }
}
