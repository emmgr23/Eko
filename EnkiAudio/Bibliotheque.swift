//
//  Bibliotheque.swift
//  Eko
//
//  Colonne de gauche : les modules à glisser sur le canevas, en deux
//  onglets (Audio, Vidéo) rangés par famille, avec une recherche qui
//  cherche partout, une largeur réglable, et rangeable d'un bouton.
//

import SwiftUI
import AppKit

extension Categorie {
    /// Symbole de la famille, pour la barre du haut de la bibliothèque.
    var symbole: String {
        switch self {
        case .sources: "waveform"
        case .effets: "slider.horizontal.3"
        case .mesure: "gauge.with.needle"
        case .routage: "arrow.triangle.merge"
        case .plugins: "puzzlepiece.extension"
        case .sorties: "speaker.wave.2"
        }
    }
}

enum LargeurBibliotheque {
    /// 236 points : les descriptions tiennent sur deux lignes.
    static let parDefaut: Double = 236
    /// En dessous de 200 points, les descriptions passent sur trois lignes.
    static let minimum: Double = 200
    /// Au-delà de 360 points, le canevas perd plus qu'il ne gagne.
    static let maximum: Double = 360
    /// Repliée : les icônes seules, 32 points plus 12 de marge de chaque côté.
    static let repliee: Double = 56
    /// Tirée sous 150 points, la colonne se replie ; au-dessus, elle s'ouvre.
    static let seuilRepli: Double = 150
}

/// Les rayons de la bibliothèque. Il y en avait deux (Audio, Vidéo, 29/10) ;
/// depuis le 24/11 Eko ne traite que le son, il n'en reste qu'un, et la
/// barre d'onglets ne s'affiche plus. Le mécanisme reste prêt pour un autre.
enum OngletBibliotheque: String, CaseIterable, Identifiable {
    case audio
    var id: String { rawValue }
    var nom: String { L("Audio", "Audio") }
    var symbole: String { "waveform" }
    /// Plus d'un onglet : alors seulement la barre se montre.
    static var plusieurs: Bool { allCases.count > 1 }
}

extension TypeModule {
    var onglet: OngletBibliotheque { .audio }
    /// Famille dans la bibliothèque.
    var famille: Categorie { categorie }
}

/// Familles montrées dans un onglet, dans l'ordre de la chaîne : une
/// famille sans module n'apparaît pas (pas de titre qui mène à du vide).
func famillesBibliotheque(_ o: OngletBibliotheque) -> [Categorie] {
    Categorie.allCases.filter { cat in
        cat == .plugins
            ? o == .audio
            : TypeModule.allCases.contains { $0 != .audioUnit && $0.onglet == o && $0.famille == cat }
    }
}

/// Derniers modules posés, du plus récent au plus ancien. Noté par
/// Session.ajouter, donc par la bibliothèque comme par la recherche du canevas.
enum ModulesRecents {
    static let cle = "modulesRecents"
    /// 12 gardés en tout : 5 montrés par onglet, la marge couvre l'autre onglet.
    static let gardes = 12
    /// 5 par onglet : au-delà, la section pousse les familles hors de la vue
    /// (5 lignes de 44 pt, 220 pt, un tiers de la colonne à 720 pt de haut).
    static let montres = 5

    static func noter(_ t: TypeModule) {
        guard t != .audioUnit else { return }
        var l = liste()
        l.removeAll { $0 == t }
        l.insert(t, at: 0)
        UserDefaults.standard.set(l.prefix(gardes).map(\.rawValue).joined(separator: ","), forKey: cle)
    }

    static func liste(_ brut: String? = nil) -> [TypeModule] {
        (brut ?? UserDefaults.standard.string(forKey: cle) ?? "")
            .split(separator: ",").compactMap { TypeModule(rawValue: String($0)) }
    }
}

/// Recherche par pertinence, dans les deux onglets à la fois.
enum RechercheModules {
    static func plier(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Note d'un module pour un texte, plus petite = meilleure. Chaque mot
    /// tapé doit se trouver quelque part ; la note est celle du mot le moins
    /// bien trouvé. 0 : le nom commence par le mot ; 1 : un mot du nom
    /// commence par lui ; 2 : le nom le contient ; 3 : la famille ;
    /// 4 : la description. nil : un mot introuvable.
    static func note(_ texte: String, nom: String, famille: String, description: String) -> Int? {
        let mots = plier(texte).split(whereSeparator: { $0 == " " }).map(String.init)
        guard !mots.isEmpty else { return nil }
        let n = plier(nom), f = plier(famille), d = plier(description)
        let motsDuNom = n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        var pire = 0
        for m in mots {
            let note: Int? =
                n.hasPrefix(m) ? 0
                : motsDuNom.contains(where: { $0.hasPrefix(m) }) ? 1
                : n.contains(m) ? 2
                : f.contains(m) ? 3
                : d.contains(m) ? 4
                : nil
            guard let note else { return nil }
            pire = max(pire, note)
        }
        return pire
    }

    static func note(_ texte: String, _ t: TypeModule) -> Int? {
        note(texte, nom: t.nom, famille: "\(t.famille.nom) \(t.onglet.nom)", description: t.description)
    }

    static func note(_ texte: String, _ au: IdentiteAU) -> Int? {
        note(texte, nom: au.nom, famille: "\(au.marque) Audio Unit plugin", description: "")
    }

    /// Onglet à montrer pendant la frappe : celui du meilleur résultat. À
    /// égalité, on reste où l'on est, pour que l'onglet ne saute pas sans raison.
    static func ongletPrefere(actuel: OngletBibliotheque, meilleures: [OngletBibliotheque: Int]) -> OngletBibliotheque {
        guard let autre = OngletBibliotheque.allCases.first(where: { $0 != actuel }),
              let b = meilleures[autre] else { return actuel }
        if let a = meilleures[actuel], a <= b { return actuel }
        return autre
    }
}

/// État partagé entre la fenêtre et la colonne : cachée ou non, et la
/// demande de mettre le curseur dans la recherche (⌘F, même cachée).
@Observable final class EtatBibliotheque {
    static let shared = EtatBibliotheque()
    var cachee = UserDefaults.standard.bool(forKey: "bibliothequeCachee") {
        didSet { UserDefaults.standard.set(cachee, forKey: "bibliothequeCachee") }
    }
    var rechercheDemandee = false

    func basculer() {
        withAnimation(.snappy(duration: 0.25)) { cachee.toggle() }
        Journal.shared.log("Bibliothèque \(cachee ? "rangée" : "montrée")")
    }
}

struct Bibliotheque: View {
    @AppStorage("largeurBibliotheque") private var largeur = LargeurBibliotheque.parDefaut
    @AppStorage("ongletBibliotheque") private var ongletBrut = OngletBibliotheque.audio.rawValue
    @AppStorage(ModulesRecents.cle) private var recentsBrut = ""
    @State private var largeurAuDebut: Double?
    /// Famille visible en haut de la liste, allumée dans le sommaire.
    @State private var visible: Categorie?
    @State private var survolPoignee = false
    /// Texte de recherche : cherche dans les deux onglets.
    @State private var recherche: String
    /// Onglet d'avant la recherche, retrouvé quand on l'efface.
    @State private var ongletAvantRecherche: OngletBibliotheque?
    /// Pour les captures : onglet imposé sans toucher au réglage gardé.
    @State private var ongletCapture: OngletBibliotheque?
    @FocusState private var rechercheActive: Bool
    private let session = Session.shared
    private let etat = EtatBibliotheque.shared

    init(recherche: String = "", onglet: OngletBibliotheque? = nil) {
        _recherche = State(initialValue: recherche)
        _ongletCapture = State(initialValue: onglet)
    }

    private var repliee: Bool { largeur <= LargeurBibliotheque.repliee }

    private var onglet: OngletBibliotheque {
        get { ongletCapture ?? OngletBibliotheque(rawValue: ongletBrut) ?? .audio }
        nonmutating set {
            if ongletCapture != nil { ongletCapture = newValue } else { ongletBrut = newValue.rawValue }
        }
    }
    private var lienOnglet: Binding<OngletBibliotheque> { Binding(get: { onglet }, set: { onglet = $0 }) }
    private var familles: [Categorie] { famillesBibliotheque(onglet) }
    private var recents: [TypeModule] {
        Array(ModulesRecents.liste(recentsBrut).filter { $0.onglet == onglet }.prefix(ModulesRecents.montres))
    }
    private var enRecherche: Bool { !recherche.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollViewReader { lecteur in
            VStack(spacing: 0) {
                if repliee {
                    if OngletBibliotheque.plusieurs {
                        ongletsReplies
                        Divider()
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        ChampRecherche(texte: $recherche, actif: $rechercheActive)
                        if OngletBibliotheque.plusieurs {
                            TitresOnglets(choisi: lienOnglet, nombres: enRecherche ? nombres : nil)
                        }
                        if !enRecherche && familles.count > 1 {
                            SommaireFamilles(familles: familles, active: visible.flatMap { familles.contains($0) ? $0 : nil } ?? familles.first) { f in
                                withAnimation(.snappy) { lecteur.scrollTo(RepereBibliotheque.famille(f), anchor: .top) }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 10)
                    Divider()
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: repliee ? 10 : 18) {
                        if repliee || !enRecherche {
                            if !repliee && recents.isEmpty {
                                Text(L("Drag a module onto the canvas, or double-click it.", "Glisse un module sur le canevas, ou double-clique dessus."))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !repliee && !recents.isEmpty {
                                sectionRecents.id(RepereBibliotheque.recents)
                            }
                            ForEach(familles) { f in
                                section(f).id(RepereBibliotheque.famille(f))
                            }
                        } else {
                            resultats
                        }
                    }
                    .scrollTargetLayout()
                    .padding(repliee ? 12 : 14)
                }
                // Un onglet neuf repart du haut de sa liste.
                .id(onglet)
                // 10 pt : la poignée de largeur occupe les 8 derniers points.
                .defilementFin(retrait: 10)
                .onScrollTargetVisibilityChange(idType: RepereBibliotheque.self, threshold: 0.3) { ids in
                    if let f = familles.first(where: { ids.contains(.famille($0)) }) { visible = f }
                }
            }
        }
        .frame(width: largeur)
        .overlay(alignment: .trailing) { poignee }
        .onAppear {
            if visible == nil { visible = familles.first }
            if enRecherche { onglet = ongletDuMeilleur() }
            prendreDemande()
        }
        .onChange(of: etat.rechercheDemandee) { prendreDemande() }
        .onChange(of: onglet) { visible = familles.first }
        .onChange(of: recherche) { ancien, neuf in
            let avant = !ancien.trimmingCharacters(in: .whitespaces).isEmpty
            if enRecherche {
                if !avant { ongletAvantRecherche = onglet }
                // L'onglet suit la frappe : s'allume celui du meilleur résultat.
                let o = ongletDuMeilleur()
                if o != onglet { withAnimation(.snappy(duration: 0.2)) { onglet = o } }
            } else if avant, let o = ongletAvantRecherche {
                withAnimation(.snappy(duration: 0.2)) { onglet = o }
                ongletAvantRecherche = nil
            }
        }
    }

    /// ⌘F depuis la fenêtre : la colonne se rouvre et prend le curseur.
    private func prendreDemande() {
        guard etat.rechercheDemandee else { return }
        etat.rechercheDemandee = false
        if repliee { withAnimation(.snappy) { largeur = LargeurBibliotheque.parDefaut } }
        Task { @MainActor in rechercheActive = true }
    }

    // MARK: Recherche

    private func trouves(_ o: OngletBibliotheque) -> [(Int, TypeModule)] {
        TypeModule.allCases.enumerated()
            .compactMap { i, t -> (Int, Int, TypeModule)? in
                guard t != .audioUnit, t.onglet == o, let n = RechercheModules.note(recherche, t) else { return nil }
                return (n, i, t)
            }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
            .map { ($0.0, $0.2) }
    }

    private func pluginsTrouves(_ o: OngletBibliotheque) -> [(Int, IdentiteAU)] {
        guard o == .audio else { return [] }
        return CatalogueAU.installes.compactMap { au in RechercheModules.note(recherche, au).map { ($0, au) } }
            .sorted { $0.0 < $1.0 }
    }

    private var nombres: [OngletBibliotheque: Int] {
        Dictionary(uniqueKeysWithValues: OngletBibliotheque.allCases.map { ($0, trouves($0).count + pluginsTrouves($0).count) })
    }

    private func ongletDuMeilleur() -> OngletBibliotheque {
        var meilleures: [OngletBibliotheque: Int] = [:]
        for o in OngletBibliotheque.allCases {
            let notes = trouves(o).map(\.0) + pluginsTrouves(o).map(\.0)
            if let m = notes.min() { meilleures[o] = m }
        }
        return RechercheModules.ongletPrefere(actuel: onglet, meilleures: meilleures)
    }

    @ViewBuilder private var resultats: some View {
        let liste = trouves(onglet), aus = pluginsTrouves(onglet)
        // Modules et plugins mêlés par pertinence ; à égalité, les modules d'abord.
        let tout: [(Int, Int, TypeModule?, IdentiteAU?)] =
            (liste.enumerated().map { ($0.element.0, $0.offset, $0.element.1, nil) }
             + aus.enumerated().map { ($0.element.0, 1000 + $0.offset, nil, $0.element.1) })
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        VStack(alignment: .leading, spacing: 6) {
            if tout.isEmpty {
                let ailleurs = nombres.filter { $0.key != onglet }.values.reduce(0, +)
                Text(ailleurs > 0
                     ? L("Nothing here. See the other tab.", "Rien ici. Regarde dans l'autre onglet.")
                     : L("No module matches “\(recherche)”.", "Aucun module ne correspond à « \(recherche) »."))
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
            ForEach(tout, id: \.1) { _, _, type, au in
                if let type { ligne(type) } else if let au { ligneAU(au) }
            }
        }
    }

    // MARK: Listes

    private var sectionRecents: some View {
        VStack(alignment: .leading, spacing: 6) {
            titreSection(L("Recent", "Récents"))
            ForEach(recents) { ligne($0) }
        }
    }

    private func titreSection(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.system(size: 10, weight: .semibold)).tracking(0.8)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private func section(_ cat: Categorie) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if repliee {
                if cat != familles.first { Divider().padding(.bottom, 4) }
            } else {
                titreSection(cat.nom)
            }
            if cat == .plugins {
                // Les effets installés sur ce Mac, d'Apple et d'ailleurs.
                ForEach(CatalogueAU.installes) { ligneAU($0) }
            } else {
                ForEach(TypeModule.allCases.filter { $0 != .audioUnit && $0.onglet == onglet && $0.famille == cat }) { ligne($0) }
            }
        }
    }

    private func ligne(_ type: TypeModule) -> some View {
        LigneBibliotheque(type: type, repliee: repliee)
            .gesture(glisser(type))
            .onTapGesture(count: 2) { ajouterAuCentre(type) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(L("Adds this module to the canvas", "Ajoute ce module au canevas"))
            .accessibilityAction { ajouterAuCentre(type) }
    }

    private func ligneAU(_ au: IdentiteAU) -> some View {
        LigneAU(au: au, repliee: repliee)
            .gesture(glisser(.audioUnit, au: au))
            .onTapGesture(count: 2) { ajouterAuCentre(.audioUnit, au: au) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(L("Adds this plug-in to the canvas", "Ajoute ce plugin au canevas"))
            .accessibilityAction { ajouterAuCentre(.audioUnit, au: au) }
    }

    /// Colonne repliée : les deux onglets en icônes, l'un sous l'autre.
    private var ongletsReplies: some View {
        VStack(spacing: 4) {
            ForEach(OngletBibliotheque.allCases) { o in
                Button { withAnimation(.snappy(duration: 0.2)) { onglet = o } } label: {
                    Image(systemName: o.symbole)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(o == onglet ? Color.primary : Color.secondary)
                        .frame(width: 32, height: 26)
                        .background(o == onglet ? Color.primary.opacity(0.08) : .clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(o.nom)
                .accessibilityLabel(o.nom)
                .accessibilityAddTraits(o == onglet ? .isSelected : [])
            }
        }
        .padding(.vertical, 10)
    }

    /// Bord droit : tirer pour élargir ou rétrécir, double-clic pour replier
    /// ou rouvrir. 8 points de prise, assez pour l'attraper sans viser.
    private var poignee: some View {
        Rectangle()
            .fill(Color.accentColor.opacity(survolPoignee || largeurAuDebut != nil ? 0.5 : 0))
            .frame(width: 2)
            .frame(width: 8)
            .contentShape(Rectangle())
            .offset(x: 4)
            .onHover { dedans in
                survolPoignee = dedans
                if dedans { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { v in
                        let depart = largeurAuDebut ?? largeur
                        largeurAuDebut = depart
                        let l = depart + v.translation.width
                        largeur = l < LargeurBibliotheque.seuilRepli
                            ? LargeurBibliotheque.repliee
                            : min(LargeurBibliotheque.maximum, max(LargeurBibliotheque.minimum, l))
                    }
                    .onEnded { _ in largeurAuDebut = nil }
            )
            .onTapGesture(count: 2) {
                withAnimation(.snappy) {
                    largeur = repliee ? LargeurBibliotheque.parDefaut : LargeurBibliotheque.repliee
                }
            }
            .animation(.easeOut(duration: 0.12), value: survolPoignee)
            .help(L("Drag to resize, double-click to collapse", "Tire pour redimensionner, double-clic pour replier"))
            .accessibilityElement()
            .accessibilityLabel(L("Library width", "Largeur de la bibliothèque"))
            .accessibilityAction(named: repliee ? L("Expand", "Déplier") : L("Collapse", "Replier")) {
                withAnimation(.snappy) { largeur = repliee ? LargeurBibliotheque.parDefaut : LargeurBibliotheque.repliee }
            }
    }

    /// Glisser maison plutôt que le glisser système : au lâcher, macOS fondait
    /// son image figée par-dessus le bloc posé pendant 0,2 s, décalée d'une
    /// vingtaine de points (vidéo du 25/10, 11:30, images 0,6 à 0,8 s).
    /// Ici l'aperçu est le bloc lui-même, posé à la case exacte où il sera.
    private func glisser(_ type: TypeModule, au: IdentiteAU? = nil) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("fenetre"))
            .onChanged { v in
                let g = GlisseBibliotheque.shared
                if g.noeud == nil { g.noeud = session.nouveauNoeud(type, x: 0, y: 0, au: au) }
                g.point = v.location
            }
            .onEnded { v in
                let g = GlisseBibliotheque.shared
                g.point = v.location
                var sansAnimation = Transaction()
                sansAnimation.disablesAnimations = true
                withTransaction(sansAnimation) {
                    if g.surCanevas {
                        let c = g.centreCanevas
                        session.ajouter(type, x: c.x, y: c.y, au: au)
                    }
                    g.noeud = nil
                }
            }
    }

    /// Ajout au milieu de la vue, en cascade : chaque nouveau module se
    /// décale de 24 points pour ne pas recouvrir le précédent.
    private func ajouterAuCentre(_ type: TypeModule, au: IdentiteAU? = nil) {
        let camera = Camera.shared
        let centre = camera.versCanevas(vue: CGPoint(x: camera.cadre.width / 2, y: camera.cadre.height / 2))
        let k = Double(session.graphe.noeuds.count % 8) * 24
        session.ajouter(type, x: Mesures.aimanter(centre.x + k), y: Mesures.aimanter(centre.y + k), au: au)
    }
}

/// Champ de recherche, Échap pour l'effacer (⌘F est porté par la fenêtre).
private struct ChampRecherche: View {
    @Binding var texte: String
    var actif: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.secondary)
            TextField(L("Search modules", "Chercher un module"), text: $texte)
                .textFieldStyle(.plain)
                .font(.callout)
                .focused(actif)
                .onKeyPress(.escape) { texte = ""; actif.wrappedValue = false; return .handled }
            if !texte.isEmpty {
                Button { texte = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L("Clear", "Effacer"))
                .accessibilityLabel(L("Clear", "Effacer"))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

enum RepereBibliotheque: Hashable {
    case recents
    case famille(Categorie)
}

/// Niveau 1 : Audio et Vidéo en titres, sans pilule. L'onglet choisi est
/// en texte plein, souligné d'un trait de 2 pt qui glisse de l'un à l'autre.
/// Pendant une recherche, chaque titre dit combien de modules il contient.
struct TitresOnglets: View {
    @Binding var choisi: OngletBibliotheque
    var nombres: [OngletBibliotheque: Int]?
    @Namespace private var espace

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            ForEach(OngletBibliotheque.allCases) { o in
                let actif = o == choisi
                let vide = (nombres?[o] ?? 1) == 0
                Button { withAnimation(.snappy(duration: 0.22)) { choisi = o } } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(o.nom)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(actif ? Color.primary : Color.secondary)
                            if let n = nombres?[o] {
                                Text("\(n)")
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                    .contentTransition(.numericText())
                            }
                        }
                        ZStack {
                            if actif {
                                Capsule().fill(Color.primary)
                                    .matchedGeometryEffect(id: "trait", in: espace)
                            }
                        }
                        .frame(height: 2)
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                    .opacity(vide && !actif ? 0.45 : 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(nombres?[o].map { "\(o.nom), \($0)" } ?? o.nom)
                .accessibilityAddTraits(actif ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .animation(.snappy(duration: 0.2), value: nombres)
    }
}

/// Niveau 2 : le sommaire des familles, en petit texte gris ; celle qu'on a
/// sous les yeux passe en texte plein. Un clic fait défiler jusqu'à elle,
/// le défilement à la main change la famille allumée. Trop large, la
/// rangée défile de côté, avec un fondu de 18 pt sur le bord droit.
struct SommaireFamilles: View {
    let familles: [Categorie]
    let active: Categorie?
    let aller: (Categorie) -> Void

    var body: some View {
        ScrollViewReader { lecteur in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(familles) { f in
                        Button { aller(f) } label: {
                            Text(f.nom)
                                .font(.system(size: 11.5, weight: f == active ? .semibold : .medium))
                                .foregroundStyle(f == active ? Color.primary : Color.secondary)
                                .fixedSize()
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(f)
                        .accessibilityAddTraits(f == active ? .isSelected : [])
                    }
                }
                .padding(.trailing, 18)
            }
            .mask {
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                }
            }
            .onChange(of: active) { _, a in
                if let a { withAnimation(.snappy) { lecteur.scrollTo(a, anchor: .center) } }
            }
            .animation(.snappy(duration: 0.18), value: active)
        }
    }
}

private struct LigneBibliotheque: View {
    let type: TypeModule
    let repliee: Bool
    @State private var survol = false

    var body: some View {
        HStack(spacing: 10) {
            Icone(type: type, taille: repliee ? 32 : 28)
            if !repliee {
                VStack(alignment: .leading, spacing: 1) {
                    Text(type.nom).font(.callout.weight(.medium))
                    Text(type.description).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, repliee ? 0 : 8)
        .padding(.vertical, repliee ? 2 : 6)
        .frame(maxWidth: .infinity, alignment: repliee ? .center : .leading)
        .background(survol ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { survol = $0 }
        .help(repliee ? "\(type.nom) · \(type.description)" : type.description)
    }
}

/// Un plugin Audio Unit dans la bibliothèque : son nom et sa marque.
private struct LigneAU: View {
    let au: IdentiteAU
    let repliee: Bool
    @State private var survol = false

    var body: some View {
        HStack(spacing: 10) {
            Icone(type: .audioUnit, taille: repliee ? 32 : 28)
            if !repliee {
                VStack(alignment: .leading, spacing: 1) {
                    Text(au.nom).font(.callout.weight(.medium)).lineLimit(1)
                    Text(au.marque).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, repliee ? 0 : 8)
        .padding(.vertical, repliee ? 2 : 6)
        .frame(maxWidth: .infinity, alignment: repliee ? .center : .leading)
        .background(survol ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { survol = $0 }
        .help("\(au.nom) · \(au.marque)")
    }
}

struct Icone: View {
    let type: TypeModule
    let taille: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: taille * 0.28, style: .continuous)
                .fill(type.categorie.teinte.opacity(0.16))
            Image(systemName: type.symbole)
                .font(.system(size: taille * 0.5, weight: .medium))
                .foregroundStyle(type.categorie.teinte)
        }
        .frame(width: taille, height: taille)
    }
}
