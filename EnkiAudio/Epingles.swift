//
//  Epingles.swift
//  Eko
//
//  Réglages d'un bloc épinglés par-dessus les autres apps : une petite
//  fenêtre flottante, visible sur tous les bureaux et au-dessus d'un jeu en
//  plein écran, pour changer un réglage sans revenir dans Eko.
//

import SwiftUI
import AppKit

@MainActor
final class Epingles {
    static let shared = Epingles()
    private var fenetres: [UUID: NSPanel] = [:]

    func estEpingle(_ id: UUID) -> Bool { fenetres[id] != nil }

    func basculer(_ id: UUID) {
        if let f = fenetres[id] { f.close(); return }
        ouvrir(id)
    }

    func ouvrir(_ id: UUID) {
        if let f = fenetres[id] { f.orderFrontRegardless(); return }
        guard let n = Session.shared.graphe.noeud(id) else { return }
        // 300 × 420 : la largeur de l'inspecteur, assez haut pour la plupart
        // des blocs ; la fenêtre se redimensionne et défile au-delà.
        let f = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 420),
                        styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        f.title = n.nom
        f.level = .floating
        f.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        f.isFloatingPanel = true
        f.hidesOnDeactivate = false
        f.isReleasedWhenClosed = false
        f.contentView = NSHostingView(rootView: VueEpinglee(id: id))
        f.center()
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: f, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.fenetres[id] = nil }
        }
        fenetres[id] = f
        f.orderFrontRegardless()
        Journal.shared.log("Réglages de « \(n.nom) » épinglés")
    }

    /// Bloc supprimé : sa fenêtre aussi.
    func fermerAbsents() {
        for (id, f) in fenetres where Session.shared.graphe.noeud(id) == nil { f.close() }
    }
}

/// Le contenu d'une fenêtre épinglée : les réglages du bloc, relus à chaque
/// changement dans le profil.
private struct VueEpinglee: View {
    let id: UUID
    private let session = Session.shared

    var body: some View {
        if let n = session.graphe.noeud(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ReglagesModule(noeud: n)
                }
                .padding(16)
            }
            .defilementFin()
            .frame(minWidth: 260, minHeight: 160)
        } else {
            Text(L("This module no longer exists.", "Ce module n'existe plus."))
                .foregroundStyle(.secondary).padding(24)
                .onAppear { Epingles.shared.fermerAbsents() }
        }
    }
}
