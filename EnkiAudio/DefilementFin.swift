//
//  DefilementFin.swift
//  Eko
//
//  Barre de défilement fine, sans piste ni fond, dessinée par l'app à la
//  place de celle de macOS (qui garde une piste sombre de 15 pt quand
//  « Afficher les barres de défilement » est sur Toujours ou qu'une souris
//  est branchée). Elle n'apparaît que pendant le défilement ou quand le
//  pointeur s'approche du bord droit, puis s'efface.
//

import SwiftUI

extension View {
    /// À poser directement sur un ScrollView vertical. `retrait` éloigne la
    /// barre du bord droit quand une poignée de largeur l'occupe déjà.
    func defilementFin(retrait: CGFloat = 3) -> some View { modifier(DefilementFin(retrait: retrait)) }
}

private struct DefilementFin: ViewModifier {
    private struct Mesure: Equatable {
        var decalage: CGFloat = 0
        var contenu: CGFloat = 0
        var cadre: CGFloat = 0
    }

    @State private var mesure = Mesure()
    @State private var position = ScrollPosition(edge: .top)
    @State private var visible = false
    @State private var survol = false
    /// Décalage au début d'un glissé de la poignée, nil hors glissé.
    @State private var depart: CGFloat?
    @State private var masquage: Task<Void, Never>?

    /// 3 pt au repos, 6 pt sous le pointeur : assez fin pour ne rien cacher,
    /// assez large pour être attrapé à la souris.
    private let finesse: CGFloat = 3
    private let largeur: CGFloat = 6
    /// Marge haute et basse.
    private let marge: CGFloat = 4
    let retrait: CGFloat
    /// 28 pt minimum : en dessous, la poignée devient difficile à saisir
    /// dans une longue liste (journal de 5000 lignes).
    private let hauteurMin: CGFloat = 28
    /// 1,2 s de présence après le dernier mouvement, comme les barres
    /// superposées de macOS.
    private let delai: Duration = .milliseconds(1200)

    func body(content: Content) -> some View {
        content
            .scrollIndicators(.never)
            .scrollPosition($position)
            .onScrollGeometryChange(for: Mesure.self) { g in
                Mesure(decalage: g.contentOffset.y + g.contentInsets.top,
                       contenu: g.contentSize.height,
                       cadre: g.containerSize.height)
            } action: { ancien, neuf in
                mesure = neuf
                if abs(ancien.decalage - neuf.decalage) > 0.5 { montrer() }
            }
            .overlay(alignment: .topTrailing) { barre }
    }

    @ViewBuilder private var barre: some View {
        let piste = mesure.cadre - 2 * marge
        let course = mesure.contenu - mesure.cadre
        if course > 1, piste > hauteurMin {
            let hauteur = max(piste * mesure.cadre / mesure.contenu, hauteurMin)
            let libre = piste - hauteur
            let ratio = min(max(mesure.decalage / course, 0), 1)
            let actif = survol || depart != nil
            Capsule()
                .fill(Color.primary.opacity(actif ? 0.36 : 0.2))
                .frame(width: actif ? largeur : finesse, height: hauteur)
                .frame(width: 14, alignment: .trailing)
                .contentShape(Rectangle())
                .padding(.trailing, retrait)
                .offset(y: marge + libre * ratio)
                .opacity(visible || actif ? 1 : 0)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            if depart == nil { depart = mesure.decalage }
                            guard libre > 0, let d = depart else { return }
                            let y = d + g.translation.height * course / libre
                            position.scrollTo(y: min(max(y, 0), course))
                        }
                        .onEnded { _ in depart = nil; montrer() }
                )
                .frame(maxHeight: .infinity, alignment: .top)
                .frame(width: 17 + retrait, alignment: .trailing)
                .onHover { dedans in
                    survol = dedans
                    if !dedans { montrer() }
                }
                .animation(.easeOut(duration: 0.18), value: actif)
                .animation(.easeOut(duration: 0.25), value: visible)
        }
    }

    private func montrer() {
        visible = true
        masquage?.cancel()
        masquage = Task {
            try? await Task.sleep(for: delai)
            if !Task.isCancelled { visible = false }
        }
    }
}
