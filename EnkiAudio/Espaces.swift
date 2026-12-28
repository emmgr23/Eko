//
//  Espaces.swift
//  Eko
//
//  Les deux espaces de la fenêtre principale, choisis au centre de la barre
//  d'outils : le Studio (les modules et leurs câbles) et l'Éditeur (couper,
//  retoucher et convertir un fichier son).
//

import SwiftUI
import AppKit
import Observation

enum Espace: String, CaseIterable, Identifiable {
    case studio, editeur
    var id: Self { self }

    var nom: String {
        switch self {
        case .studio: "Studio"
        case .editeur: L("Editor", "Éditeur")
        }
    }

    var icone: String {
        switch self {
        case .studio: "point.3.connected.trianglepath.dotted"
        case .editeur: "waveform"
        }
    }

    var aide: String {
        switch self {
        case .studio: L("Modules and cables (⌘1)", "Les modules et leurs câbles (⌘1)")
        case .editeur: L("Cut, edit and convert a sound file (⌘2)", "Couper, retoucher et convertir un fichier son (⌘2)")
        }
    }
}

@Observable final class Espaces {
    static let shared = Espaces()
    var actif: Espace = .studio

    /// Ouvre un fichier dans l'Éditeur depuis n'importe où (onglet Fichiers…).
    func editer(_ u: URL) {
        actif = .editeur
        Montage.shared.demander(u)
    }
}

/// Le sélecteur de la barre d'outils : deux onglets dans une pastille de
/// verre, l'onglet actif sur un fond plus clair qui glisse de l'un à l'autre.
/// Dessiné ici plutôt qu'un Picker segmenté : la pastille de la barre
/// d'outils englobait la marge de centrage (vide de 54 pt après « Editor »,
/// capture du 25/10, 19 h 13) et les icônes n'apparaissaient pas.
struct SelecteurEspace: View {
    @Bindable private var espaces = Espaces.shared
    @Namespace private var fond
    @State private var survol: Espace?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Espace.allCases) { e in
                let actif = espaces.actif == e
                Button {
                    withAnimation(.snappy(duration: 0.28)) { espaces.actif = e }
                } label: {
                    Label(e.nom, systemImage: e.icone)
                        .labelStyle(.titleAndIcon)
                        .font(.system(size: 12.5, weight: actif ? .semibold : .medium))
                        .foregroundStyle(actif ? Color.primary : Color.secondary)
                        // 12 pt de chaque côté : la même respiration que le
                        // texte des boutons de la barre.
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background {
                            if actif {
                                Capsule().fill(Color.primary.opacity(0.13))
                                    .matchedGeometryEffect(id: "fond", in: fond)
                            } else if survol == e {
                                Capsule().fill(Color.primary.opacity(0.05))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { survol = $0 ? e : (survol == e ? nil : survol) }
                .help(e.aide)
                .accessibilityAddTraits(actif ? .isSelected : [])
            }
        }
        .padding(3)
        .glassEffect(.regular, in: Capsule())
        // ⌘1 et ⌘2, comme les onglets d'un navigateur.
        .background {
            Group {
                Button("") { withAnimation(.snappy(duration: 0.28)) { espaces.actif = .studio } }.keyboardShortcut("1")
                Button("") { withAnimation(.snappy(duration: 0.28)) { espaces.actif = .editeur } }.keyboardShortcut("2")
            }
            .opacity(0).allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Space", "Espace"))
    }
}

/// Repère AppKit posé sous une vue, pour mesurer sa place dans la fenêtre :
/// les éléments de barre d'outils ont chacun leur propre hôte SwiftUI, leurs
/// coordonnées « globales » ne sont pas celles de la fenêtre.
struct RepereCentre: NSViewRepresentable {
    let cle: String
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        RepereCentre.vues[cle] = WeakVue(v)
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}

    final class WeakVue { weak var vue: NSView?; init(_ v: NSView) { vue = v } }
    static var vues: [String: WeakVue] = [:]

    /// Centre horizontal dans la fenêtre, ou nil si la vue n'est pas affichée.
    static func centre(_ cle: String) -> CGFloat? {
        guard let v = vues[cle]?.vue, v.window != nil else { return nil }
        return v.convert(v.bounds, to: nil).midX
    }
}

extension Espaces {
    /// Écrit dans le journal où tombe le sélecteur par rapport au canevas.
    func mesurerCentrage() {
        // Le titre et son menu des profils, affichés à gauche de la barre.
        if let t = RepereCentre.centre("titre") {
            Journal.shared.log("Titre de la fenêtre affiché, centre à \(Int(t.rounded())) pt")
        } else {
            Journal.shared.log("Titre de la fenêtre absent de la barre")
        }
        guard let s = RepereCentre.centre("selecteur") else { return }
        let c = RepereCentre.centre("canevas")
        Journal.shared.log("Sélecteur d'espace : centre à \(Int(s.rounded())) pt" + (c.map { ", canevas centré à \(Int($0.rounded())) pt, écart \(Int((s - $0).rounded())) pt" } ?? " (Éditeur affiché)"))
    }
}
