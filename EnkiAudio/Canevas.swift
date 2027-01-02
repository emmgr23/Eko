//
//  Canevas.swift
//  Eko
//
//  Le canevas des modules. Une caméra (zoom et décalage) montre une partie
//  d'un plan sans bord ; elle ne perd jamais les modules de vue.
//
//  Souris : clic gauche maintenu dans le vide = sélection au lasso ; clic
//  droit maintenu = trait de coupe des câbles ; deux doigts = déplacer la
//  vue ; pincer ou ⌘ + molette = zoom, centré sur les modules.
//

import SwiftUI
import AppKit

enum Mesures {
    /// Bloc de 172 × 132 points : titre, résumé du réglage et zone animée de
    /// 44 points (la zone vide sous le résumé, remarquée le 25/10).
    static let bloc = CGSize(width: 172, height: 132)
    /// Pas de 12 points : la moitié du pas de la grille, assez fin pour placer
    /// librement, assez grossier pour aligner sans effort.
    static let aimant = 12.0
    static func aimanter(_ v: Double) -> Double { (v / aimant).rounded() * aimant }
    static let rayonPort: CGFloat = 6
    /// Zone de prise d'un rond : 28 points. À 12 points et à moitié hors du
    /// bloc, le clic tombait souvent sur le canevas et lançait le trait de
    /// coupe (vidéo du 25/10, 10:10).
    static let prisePort: CGFloat = 28

    static func taille(_ t: TypeModule) -> CGSize { bloc }

    /// Taille d'un bloc posé, agrandissement compris.
    /// Plus grande taille libre : 4 000 points, au-delà d'un écran 6K entier.
    static let tailleLibreMax: CGFloat = 4000

    /// Bloc à taille libre (largeur et hauteur séparées, sans agrandissement
    /// proportionnel) : la Transcription, pour lire et corriger un long texte.
    static func tailleLibre(_ t: TypeModule) -> Bool { t == .transcription }

    static func taille(_ n: Noeud) -> CGSize {
        if tailleLibre(n.type), n.reglages.largeurBloc > 0 || n.reglages.hauteurBloc > 0 {
            let l = min(tailleLibreMax, max(bloc.width, n.reglages.largeurBloc))
            let h = min(tailleLibreMax, max(bloc.height, n.reglages.hauteurBloc))
            return CGSize(width: l.rounded(), height: h.rounded())
        }
        let f = min(max(1, n.reglages.echelleBloc), n.type.echelleMax)
        return CGSize(width: (bloc.width * f).rounded(), height: (bloc.height - 44 + 44 * f).rounded())
    }
    /// Hauteur de la zone animée d'un bloc posé.
    static func hauteurVisuel(_ n: Noeud) -> CGFloat {
        let t = taille(n)
        return t.height - (bloc.height - 44)
    }

    static func cadre(_ n: Noeud) -> CGRect {
        let b = taille(n)
        return CGRect(x: n.x - b.width / 2, y: n.y - b.height / 2, width: b.width, height: b.height)
    }
    static func portSortie(_ n: Noeud) -> CGPoint { CGPoint(x: n.x + taille(n).width / 2, y: n.y) }
    /// Rond d'entrée k. Plusieurs ronds : 22 points d'écart, centrés sur le
    /// bloc (5 ronds tiennent sur 88 points des 132 du bloc).
    static func portEntree(_ n: Noeud, _ k: Int = 0) -> CGPoint {
        let c = n.type.nombreEntrees
        let decalage = c > 1 ? (CGFloat(k) - CGFloat(c - 1) / 2) * ecartRonds : 0
        return CGPoint(x: n.x - taille(n).width / 2, y: n.y + decalage)
    }
    static let ecartRonds: CGFloat = 22
}

// MARK: Caméra

/// Zoom et décalage de la vue du canevas. Trois repères :
/// le canevas (positions des modules), la vue (points dans la zone visible,
/// origine en haut à gauche) et la fenêtre (repère « fenetre » de SwiftUI).
@Observable final class Camera {
    static let shared = Camera()

    /// De 10 à 400 % (29/10, avant 40 à 200 %) : un canevas de streamer
    /// peut porter des dizaines d'écrans et de fenêtres. À 10 %, la vue
    /// couvre 10 fois sa largeur, environ 9 000 points dans la fenêtre par
    /// défaut ; à 400 %, on règle un aperçu vidéo au pixel près.
    static let zoomMin: CGFloat = 0.1
    static let zoomMax: CGFloat = 4
    /// Paliers des boutons et des raccourcis, comme dans Figma.
    static let paliers: [CGFloat] = [0.1, 0.25, 0.4, 0.5, 0.67, 0.8, 1, 1.25, 1.5, 2, 3, 4]

    var zoom: CGFloat = 1
    var decalage: CGSize = .zero
    /// Zone visible du canevas, repère « fenetre ».
    var cadre: CGRect = .zero
    /// Vue AppKit de référence posée sous la fenêtre principale, pour
    /// convertir les événements de la souris dans le repère « fenetre ».
    weak var repere: NSView?

    func versCanevas(vue p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - decalage.width) / zoom, y: (p.y - decalage.height) / zoom)
    }
    func versVue(_ c: CGPoint) -> CGPoint {
        CGPoint(x: c.x * zoom + decalage.width, y: c.y * zoom + decalage.height)
    }
    func depuisFenetre(_ p: CGPoint) -> CGPoint {
        versCanevas(vue: CGPoint(x: p.x - cadre.minX, y: p.y - cadre.minY))
    }
    func versFenetre(_ c: CGPoint) -> CGPoint {
        let v = versVue(c)
        return CGPoint(x: v.x + cadre.minX, y: v.y + cadre.minY)
    }

    /// Rectangle qui englobe tous les modules, dans le repère du canevas.
    static func englobant(_ noeuds: [Noeud]) -> CGRect? {
        guard let premier = noeuds.first else { return nil }
        return noeuds.dropFirst().reduce(Mesures.cadre(premier)) { $0.union(Mesures.cadre($1)) }
    }

    /// Change le zoom en gardant le milieu des modules au milieu de la vue :
    /// on ne peut pas se perdre en zoomant (demande du 25/10, 11:53).
    func zoomer(_ z: CGFloat, noeuds: [Noeud]) {
        zoom = min(Self.zoomMax, max(Self.zoomMin, z))
        centrer(noeuds)
    }

    /// Zoom d'une souris à molette : 10 % par cran, en multipliant, si bien
    /// qu'un cran avant puis un cran arrière reviennent au même zoom. De 40 %
    /// à 200 %, il faut 17 crans.
    /// Zoom qui garde immobile le point du canevas sous le pointeur, comme
    /// dans Figma (29/10) : sur un très grand canevas, recentrer sur
    /// l'ensemble des modules empêchait d'approcher un coin précis.
    func zoomer(_ z: CGFloat, autour v: CGPoint) {
        let c = versCanevas(vue: v)
        zoom = min(Self.zoomMax, max(Self.zoomMin, z))
        decalage = CGSize(width: v.x - c.x * zoom, height: v.y - c.y * zoom)
    }

    static func zoomMolette(_ z: CGFloat, crans: CGFloat) -> CGFloat {
        min(zoomMax, max(zoomMin, z * pow(1.1, crans)))
    }

    func centrer(_ noeuds: [Noeud]) {
        guard let b = Self.englobant(noeuds) else { decalage = .zero; return }
        decalage = CGSize(width: cadre.width / 2 - b.midX * zoom, height: cadre.height / 2 - b.midY * zoom)
    }

    /// Tous les modules dans la vue avec 48 points de marge, sans dépasser
    /// 100 % : un petit graphe reste à taille réelle au lieu de grossir.
    func ajuster(_ noeuds: [Noeud]) {
        guard let b = Self.englobant(noeuds), cadre.width > 96, cadre.height > 96 else { centrer(noeuds); return }
        let z = min((cadre.width - 96) / b.width, (cadre.height - 96) / b.height, 1)
        zoomer(z, noeuds: noeuds)
    }

    func palier(plus: Bool, noeuds: [Noeud]) {
        // 0,01 de tolérance : 0,67 est arrondi, le zoom réel peut valoir 0,6667.
        let suivant = plus ? Self.paliers.first { $0 > zoom + 0.01 } : Self.paliers.last { $0 < zoom - 0.01 }
        // Autour du milieu de la vue (29/10) : on garde sous les yeux ce
        // qu'on regardait, même loin des autres modules.
        zoomer(suivant ?? zoom, autour: CGPoint(x: cadre.width / 2, y: cadre.height / 2))
    }

    /// Déplace la vue (deux doigts ou molette), sans bord (29/10) : le
    /// canevas est aussi grand qu'on veut. « Voir tous les modules » (⌘0)
    /// ramène tout dans la vue si l'on s'est éloigné.
    func defiler(dx: CGFloat, dy: CGFloat, noeuds: [Noeud]) {
        // Garde-fou de 10 millions de points : au-delà, les Double perdent
        // la précision du point (1e7 × 1e-9 ≈ 0,01 pt d'erreur).
        let borne: CGFloat = 1e7
        decalage = CGSize(width: min(borne, max(-borne, decalage.width + dx)),
                          height: min(borne, max(-borne, decalage.height + dy)))
    }
}

/// Vue AppKit invisible qui sert de repère pour convertir la position de la
/// souris dans le repère « fenetre ». Inversée : origine en haut à gauche.
struct RepereFenetre: NSViewRepresentable {
    final class Vue: NSView { override var isFlipped: Bool { true } }
    func makeNSView(context: Context) -> NSView {
        let v = Vue()
        Camera.shared.repere = v
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        if v.window != nil { Camera.shared.repere = v }
    }
}

// MARK: Glisser depuis la bibliothèque

/// Module en cours de glisser depuis la bibliothèque, repère « fenetre ».
@Observable final class GlisseBibliotheque {
    static let shared = GlisseBibliotheque()
    var noeud: Noeud?
    var point: CGPoint = .zero

    var surCanevas: Bool { Camera.shared.cadre.contains(point) }

    /// Centre du futur bloc dans le canevas, aimanté au pas de 12 points.
    var centreCanevas: CGPoint {
        let c = Camera.shared.depuisFenetre(point)
        return CGPoint(x: Mesures.aimanter(c.x), y: Mesures.aimanter(c.y))
    }
}

/// Le bloc qui suit la souris. Sur le canevas, il saute de case en case et
/// prend le zoom de la vue : au lâcher, le vrai bloc apparaît exactement à
/// sa place.
struct ApercuGlisse: View {
    private let g = GlisseBibliotheque.shared
    private let camera = Camera.shared
    var body: some View {
        if let n = g.noeud {
            let sur = g.surCanevas
            BlocVue(noeud: n, selectionne: true, etat: EtatVisuel(), enMarche: false, actif: false)
                .frame(width: Mesures.taille(n.type).width, height: Mesures.taille(n.type).height)
                .scaleEffect(sur ? camera.zoom : 1)
                // Hors du canevas, à moitié transparent : lâcher là n'ajoute rien.
                .opacity(sur ? 1 : 0.5)
                .position(sur ? camera.versFenetre(g.centreCanevas) : g.point)
                .allowsHitTesting(false)
        }
    }
}

// MARK: Souris : clic droit, défilement, pincement

/// Ce que SwiftUI ne donne pas : le glisser au bouton droit, le défilement
/// à deux doigts et le pincement sur une vue sans ScrollView. Un moniteur
/// local d'événements, actif seulement au-dessus du canevas.
@Observable final class SourisCanevas {
    static let shared = SourisCanevas()
    /// Trait de coupe en cours, dans le repère du canevas.
    var trait: [CGPoint] = []
    /// Espace tapé au-dessus du canevas : le point sous la souris, dans le
    /// repère du canevas. Le canevas ouvre sa recherche et le remet à nil.
    var espace: CGPoint?
    /// Vrai pendant un glisser au bouton de la molette.
    @ObservationIgnored private var deplacement = false
    @ObservationIgnored private var moniteur: Any?

    func installer() {
        guard moniteur == nil else { return }
        moniteur = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .rightMouseDown, .rightMouseDragged, .rightMouseUp, .otherMouseDown, .otherMouseDragged, .otherMouseUp, .scrollWheel, .magnify]) { e in
            let garde = MainActor.assumeIsolated { SourisCanevas.shared.traiter(e) }
            return garde ? e : nil
        }
    }

    /// Vrai : l'événement continue son chemin ; faux : le canevas l'a pris.
    private func traiter(_ e: NSEvent) -> Bool {
        let camera = Camera.shared
        guard let repere = camera.repere, e.window === repere.window else { return true }
        let p = repere.convert(e.locationInWindow, from: nil)
        // Le pointeur dans la vue du canevas, pour zoomer autour de lui.
        let vue = CGPoint(x: p.x - camera.cadre.minX, y: p.y - camera.cadre.minY)
        let session = Session.shared
        let noeuds = session.graphe.noeuds

        switch e.type {
        case .keyDown:
            // Espace sans modificateur, souris sur le canevas, et pas en
            // train d'écrire dans un champ : la recherche des modules.
            guard e.keyCode == 49, !e.isARepeat,
                  e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  Espaces.shared.actif == .studio,
                  !(repere.window?.firstResponder is NSText),
                  let fenetre = repere.window else { return true }
            let q = repere.convert(fenetre.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            guard camera.cadre.contains(q) else { return true }
            espace = camera.depuisFenetre(q)
            return false
        case .rightMouseDown:
            guard camera.cadre.contains(p) else { return true }
            let c = camera.depuisFenetre(p)
            // Sur un module, le clic droit garde son menu contextuel.
            if noeuds.contains(where: { Mesures.cadre($0).contains(c) }) { return true }
            trait = [c]
            return false
        case .rightMouseDragged:
            guard !trait.isEmpty else { return true }
            trait.append(camera.depuisFenetre(p))
            return false
        case .rightMouseUp:
            guard !trait.isEmpty else { return true }
            let coupees = Set(session.graphe.liaisons.filter { l in
                guard let a = session.graphe.noeud(l.de), let b = session.graphe.noeud(l.vers) else { return false }
                return Geometrie.croise(trait, Geometrie.courbeCable(depart: Mesures.portSortie(a), arrivee: Mesures.portEntree(b, l.entree)))
            }.map(\.id))
            session.supprimerLiaisons(coupees)
            trait = []
            return false
        // Bouton de la molette (bouton 2) maintenu : la main fermée déplace
        // le canevas dans toutes les directions (demande du 25/10, 19 h 18).
        case .otherMouseDown:
            guard e.buttonNumber == 2, camera.cadre.contains(p) else { return true }
            deplacement = true
            NSCursor.closedHand.push()
            return false
        case .otherMouseDragged:
            guard deplacement else { return true }
            // deltaX et deltaY suivent la souris, y vers le bas comme le canevas.
            camera.defiler(dx: e.deltaX, dy: e.deltaY, noeuds: noeuds)
            return false
        case .otherMouseUp:
            guard deplacement else { return true }
            deplacement = false
            NSCursor.pop()
            return false
        case .scrollWheel:
            guard camera.cadre.contains(p) else { return true }
            if !e.hasPreciseScrollingDeltas {
                // Molette de souris (des crans, pas de défilement précis) :
                // elle zoome, molette vers le haut pour grossir (demande du
                // 25/10, 19 h 16). Le milieu des modules reste au milieu.
                // Sens physique de la molette, que le « défilement naturel »
                // de macOS soit actif ou non : vers le haut grossit toujours.
                let haut = e.scrollingDeltaY * (e.isDirectionInvertedFromDevice ? -1 : 1)
                guard haut != 0 else { return false }
                camera.zoomer(Camera.zoomMolette(camera.zoom, crans: haut > 0 ? 1 : -1), autour: vue)
            } else if e.modifierFlags.contains(.command) {
                // Trackpad avec ⌘ : 1 % de zoom par point de défilement.
                camera.zoomer(camera.zoom * (1 + e.scrollingDeltaY / 100), autour: vue)
            } else {
                // Trackpad à deux doigts : déplace le canevas.
                camera.defiler(dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, noeuds: noeuds)
            }
            return false
        case .magnify:
            guard camera.cadre.contains(p) else { return true }
            camera.zoomer(camera.zoom * (1 + e.magnification), autour: vue)
            return false
        default:
            return true
        }
    }
}

// MARK: Canevas

struct Canevas: View {
    @Bindable private var session = Session.shared
    private let camera = Camera.shared
    private let souris = SourisCanevas.shared
    /// Positions de départ des modules déplacés (un seul, ou toute la sélection).
    @State private var origines: [UUID: CGPoint] = [:]
    /// Vrai pendant un glisser avec ⌥ (copie), pour rendre le curseur.
    @State private var copieEnCours = false
    @State private var liaisonEnCours: (de: UUID, point: CGPoint)?
    /// Source du câble détaché depuis un rond d'entrée (rebranchement).
    @State private var detacheDe: UUID?
    /// Lasso en cours, dans le repère du canevas.
    @State private var lasso: CGRect?
    @State private var selectionAvantLasso: Set<UUID> = []
    @State private var ajuste = false
    /// Câble tiré à l'envers, depuis un rond d'entrée libre vers la souris.
    @State private var cableVers: (vers: UUID, rond: Int, point: CGPoint)?
    /// Petite fenêtre de recherche ouverte sur le canevas (29/10).
    @State private var insertion: DemandeInsertion?

    var body: some View {
        // Tout le contenu en calques posés sur la grille : seule la grille,
        // souple, donne sa taille au canevas. Dans un ZStack, le contenu
        // agrandi au zoom réclamait plus de place et poussait la
        // bibliothèque et l'inspecteur hors de la fenêtre (capture du 25/10).
        Grille(zoom: camera.zoom, decalage: camera.decalage)
            .contentShape(Rectangle())
            .onTapGesture { session.selectionnes = [] }
            .accessibilityAction(named: L("Deselect All", "Tout désélectionner")) { session.selectionnes = [] }
            .gesture(gesteLasso)
            .overlay(alignment: .topLeading) {
                contenu
                    .frame(width: max(1, camera.cadre.width / camera.zoom),
                           height: max(1, camera.cadre.height / camera.zoom), alignment: .topLeading)
                    .scaleEffect(camera.zoom, anchor: .topLeading)
                    .offset(camera.decalage)
            }
            .overlay(alignment: .topLeading) {
                if let l = lasso {
                    let a = camera.versVue(l.origin)
                    let b = camera.versVue(CGPoint(x: l.maxX, y: l.maxY))
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.08))
                        .overlay(Rectangle().strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1))
                        .frame(width: b.x - a.x, height: b.y - a.y)
                        .offset(x: a.x, y: a.y)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if session.graphe.noeuds.isEmpty {
                    Text(L("Drag a source, effects and an output from the library.", "Glisse une source, des effets et une sortie depuis la bibliothèque."))
                        .font(.callout).foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                }
            }
        .overlay(alignment: .bottomLeading) { CommandesZoom().padding(12) }
        .overlay(alignment: .topLeading) { fenetreInsertion }
        .clipped()
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("fenetre")) }) { cadre in
            camera.cadre = cadre
            // À la première ouverture, tous les modules dans la vue.
            if !ajuste, cadre.width > 0 {
                ajuste = true
                camera.ajuster(session.graphe.noeuds)
            }
        }
        .onAppear { souris.installer() }
        // Espace au-dessus du canevas : la recherche s'ouvre sous la souris.
        .onChange(of: souris.espace) { _, p in
            guard let p else { return }
            souris.espace = nil
            ouvrir(DemandeInsertion(point: p))
        }
        // Nouveau profil chargé : tous ses modules dans la vue.
        .onChange(of: session.chargements) { withAnimation(.snappy) { camera.ajuster(session.graphe.noeuds) } }
        .focusable()
        .focusEffectDisabled()
        .onDeleteCommand { session.supprimerSelection() }
    }

    /// Câbles, blocs et ronds, dans le repère du canevas ; la caméra les
    /// agrandit et les déplace d'un bloc.
    private var contenu: some View {
        ZStack(alignment: .topLeading) {
            ForEach(session.graphe.liaisons) { l in
                if let a = session.graphe.noeud(l.de), let b = session.graphe.noeud(l.vers) {
                    Cable(depart: Mesures.portSortie(a), arrivee: Mesures.portEntree(b, l.entree), actif: session.enMarche,
                          image: a.type.mediaSortie == .image, son: session.enMarche ? session.visuels[a.id] : nil)
                }
            }
            if let l = liaisonEnCours, let a = session.graphe.noeud(l.de) {
                Cable(depart: Mesures.portSortie(a), arrivee: l.point, actif: false, provisoire: true, image: a.type.mediaSortie == .image)
            }
            if let c = cableVers, let b = session.graphe.noeud(c.vers) {
                Cable(depart: c.point, arrivee: Mesures.portEntree(b, c.rond), actif: false, provisoire: true, image: b.type.mediaEntree(c.rond) == .image)
            }
            if souris.trait.count > 1 {
                Path { p in p.addLines(souris.trait) }
                    // 1,5 point à l'écran quel que soit le zoom.
                    .stroke(Color.red.opacity(0.85), style: StrokeStyle(lineWidth: 1.5 / camera.zoom, lineCap: .round, dash: [4 / camera.zoom, 4 / camera.zoom]))
                    .allowsHitTesting(false)
            }

            // Boucles calculées une fois par rendu, pas une fois par bloc.
            let boucles = session.boucles
            ForEach(session.graphe.noeuds) { n in
                BlocVue(noeud: n,
                        selectionne: session.selectionnes.contains(n.id),
                        etat: session.visuels[n.id] ?? EtatVisuel(),
                        enMarche: session.enMarche,
                        actif: session.actifs.contains(n.id),
                        panne: session.pannes[n.id],
                        anomalie: session.anomalie(n.id, boucles: boucles))
                    .frame(width: Mesures.taille(n).width, height: Mesures.taille(n).height)
                    .overlay(alignment: .bottomTrailing) {
                        // La Transcription garde sa poignée tout le temps, session
                        // en marche comprise (28/10, 10 h 35 : on la cherchait
                        // pendant que le texte arrive). Les autres : sélectionnés.
                        if n.type.redimensionnable && (Mesures.tailleLibre(n.type)
                            || (session.selectionnes.contains(n.id) && session.selectionnes.count == 1)) {
                            PoigneeTaille(noeud: n)
                        }
                    }
                    .position(x: n.x, y: n.y)
                    .gesture(deplacement(n))
                    .onTapGesture { cliquer(n.id) }
                    .accessibilityAddTraits(session.selectionnes.contains(n.id) ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { cliquer(n.id) }
                    .contextMenu {
                        if session.selectionnes.count > 1 && session.selectionnes.contains(n.id) {
                            Button(L("Delete \(session.selectionnes.count) modules", "Supprimer \(session.selectionnes.count) modules"), role: .destructive) {
                                session.supprimerSelection()
                            }
                        } else {
                            if n.type.aUneEntree && session.graphe.entreeDe(n.id) != nil {
                                Button(L("Remove input", "Retirer l'entrée")) { session.retirerEntree(n.id) }
                            }
                            Button(L("Rename…", "Renommer…")) {
                                session.selectionnes = [n.id]
                                session.demandeRenommage = n.id
                            }
                            Button(Epingles.shared.estEpingle(n.id) ? L("Unpin Settings", "Désépingler les réglages") : L("Pin Settings Above Other Apps", "Épingler les réglages au-dessus des apps")) {
                                Epingles.shared.basculer(n.id)
                            }
                            Divider()
                            Button(L("Delete", "Supprimer"), role: .destructive) { session.supprimer(n.id) }
                        }
                    }
            }

            // Ronds de connexion au-dessus de tout le reste.
            ForEach(session.graphe.noeuds) { n in
                ForEach(0..<n.type.nombreEntrees, id: \.self) { k in
                    PortVue(teinte: n.type.categorie.teinte, relie: session.graphe.entreeDe(n.id, rond: k) != nil,
                            petit: n.type.nombreEntrees > 1)
                        .position(Mesures.portEntree(n, k))
                        .gesture(
                            DragGesture(minimumDistance: 1, coordinateSpace: .named("canevas"))
                                .onChanged { tirerEntree(n.id, k, $0.location) }
                                .onEnded { v in
                                    if let de = detacheDe { lacherLiaison(depuis: de, en: v.location) }
                                    else if cableVers != nil { lacherVers(en: v.location) }
                                    detacheDe = nil
                                }
                        )
                        // Clic : un module à poser avant ce rond ; s'il est
                        // relié, entre sa source et lui.
                        .onTapGesture { cliquerEntree(n, k) }
                        .help(n.type.nombreEntrees > 1
                              ? n.type.nomEntree(k) + " · " + L("drag a cable here, grab it to replug, click to add a module", "tire un câble ici, saisis-le pour le rebrancher, clique pour poser un module")
                              : L("Grab the cable to plug it elsewhere, drop it in empty space to pick a module, or click to add one", "Saisis le câble pour le rebrancher ailleurs, lâche-le dans le vide pour choisir un module, ou clique pour en poser un"))
                }
                if n.type.aUneSortie {
                    PortVue(teinte: n.type.categorie.teinte, relie: !session.graphe.enfants(n.id).isEmpty)
                        .position(Mesures.portSortie(n))
                        .gesture(
                            DragGesture(minimumDistance: 1, coordinateSpace: .named("canevas"))
                                .onChanged { liaisonEnCours = (n.id, $0.location) }
                                .onEnded { lacherLiaison(depuis: n.id, en: $0.location) }
                        )
                        // Clic : un module à poser après celui-ci, 80 points à droite.
                        .onTapGesture {
                            let p = Mesures.portSortie(n)
                            liaisonEnCours = (n.id, CGPoint(x: p.x + Canevas.ecartInsertion, y: p.y))
                            ouvrir(DemandeInsertion(point: CGPoint(x: p.x + Canevas.ecartInsertion, y: p.y), depuis: n.id))
                        }
                        .help(L("Drag a cable to another module, or click to add one after it", "Tire un câble vers un autre module, ou clique pour en poser un après"))
                }
            }
        }
        .coordinateSpace(name: "canevas")
    }

    /// Clic : ce module seul ; Maj + clic : l'ajoute à la sélection ou l'en retire.
    private func cliquer(_ id: UUID) {
        if NSEvent.modifierFlags.contains(.shift) {
            if session.selectionnes.contains(id) { session.selectionnes.remove(id) } else { session.selectionnes.insert(id) }
        } else {
            session.selection = id
        }
    }

    /// Déplacer un module ; s'il fait partie de la sélection, toute la
    /// sélection suit.
    private func deplacement(_ n: Noeud) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("canevas"))
            .onChanged { v in
                if origines.isEmpty {
                    if !session.selectionnes.contains(n.id) { session.selection = n.id }
                    // ⌥ au début du glisser : on emporte une copie, l'original reste.
                    if NSEvent.modifierFlags.contains(.option) {
                        session.dupliquer(session.selectionnes)
                        NSCursor.dragCopy.push()
                        copieEnCours = true
                    }
                    for id in session.selectionnes {
                        if let m = session.graphe.noeud(id) { origines[id] = CGPoint(x: m.x, y: m.y) }
                    }
                }
                for (id, o) in origines {
                    session.deplacer(id, x: o.x + v.translation.width, y: o.y + v.translation.height)
                }
            }
            .onEnded { v in
                for (id, o) in origines {
                    session.deplacer(id, x: Mesures.aimanter(o.x + v.translation.width), y: Mesures.aimanter(o.y + v.translation.height))
                }
                if !origines.isEmpty { session.finDeplacement() }
                origines = [:]
                if copieEnCours { NSCursor.pop(); copieEnCours = false }
            }
    }

    /// Lasso : maintenir le clic gauche dans le vide. Tout module touché par
    /// le rectangle est sélectionné ; avec Maj, il s'ajoute à la sélection.
    private var gesteLasso: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { v in
                if lasso == nil {
                    selectionAvantLasso = NSEvent.modifierFlags.contains(.shift) ? session.selectionnes : []
                }
                let a = camera.versCanevas(vue: v.startLocation), b = camera.versCanevas(vue: v.location)
                let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
                lasso = r
                let touches = session.graphe.noeuds.filter { Mesures.cadre($0).intersects(r) }.map(\.id)
                session.selectionnes = selectionAvantLasso.union(touches)
            }
            .onEnded { _ in lasso = nil }
    }

    /// Saisir le rond d'entrée d'un bloc relié détache son câble, qui suit
    /// la souris : on le relâche sur un autre bloc, ou dans le vide pour le supprimer.
    private func tirerEntree(_ id: UUID, _ k: Int, _ point: CGPoint) {
        if detacheDe == nil && cableVers == nil {
            // Rond libre : on tire un câble à l'envers, vers une source.
            guard let l = session.graphe.entreeDe(id, rond: k) else {
                cableVers = (id, k, point)
                return
            }
            detacheDe = l.de
            session.retirerEntree(id, rond: k)
        }
        if let de = detacheDe { liaisonEnCours = (de, point) }
        if cableVers != nil { cableVers?.point = point }
    }

    /// Lâché sur un bloc : branché. Dans le vide : la recherche s'ouvre au
    /// bout du câble, qui reste tiré ; Échap ou un clic à côté le supprime.
    private func lacherLiaison(depuis id: UUID, en point: CGPoint) {
        // Cible : le bloc sous le pointeur, avec 16 points de marge autour.
        let cible = session.graphe.noeuds.first { n in
            n.id != id && Mesures.cadre(n).insetBy(dx: -16, dy: -16).contains(point)
        }
        guard let c = cible else {
            liaisonEnCours = (id, point)
            ouvrir(DemandeInsertion(point: point, depuis: id))
            return
        }
        liaisonEnCours = nil
        session.relier(id, c.id, entree: rond(de: c, pour: point))
        if let a = session.graphe.noeud(id) { SuitesModules.noter(a.type, c.type) }
    }

    /// Câble tiré depuis un rond d'entrée libre : lâché sur un bloc qui a
    /// une sortie, il le branche ; dans le vide, la recherche s'ouvre.
    private func lacherVers(en point: CGPoint) {
        guard let c = cableVers else { return }
        let source = session.graphe.noeuds.first { n in
            n.id != c.vers && n.type.aUneSortie && Mesures.cadre(n).insetBy(dx: -16, dy: -16).contains(point)
        }
        if let s = source {
            cableVers = nil
            session.relier(s.id, c.vers, entree: c.rond)
            if let b = session.graphe.noeud(c.vers) { SuitesModules.noter(s.type, b.type) }
        } else {
            ouvrir(DemandeInsertion(point: point, vers: c.vers, rond: c.rond))
        }
    }

    private func cliquerEntree(_ n: Noeud, _ k: Int) {
        let p = Mesures.portEntree(n, k)
        if let l = session.graphe.entreeDe(n.id, rond: k), let a = session.graphe.noeud(l.de) {
            // Relié : le nouveau bloc se pose entre les deux.
            let s = Mesures.portSortie(a)
            ouvrir(DemandeInsertion(point: CGPoint(x: (s.x + p.x) / 2, y: (s.y + p.y) / 2), depuis: a.id, vers: n.id, rond: k))
        } else {
            let q = CGPoint(x: p.x - Canevas.ecartInsertion, y: p.y)
            cableVers = (n.id, k, q)
            ouvrir(DemandeInsertion(point: q, vers: n.id, rond: k))
        }
    }

    // MARK: Recherche sur le canevas

    /// 80 points entre un rond et le bloc posé d'un clic : un câble court
    /// mais lisible (les blocs rangés sont à 68 points l'un de l'autre).
    static let ecartInsertion: CGFloat = 80

    private func ouvrir(_ d: DemandeInsertion) {
        insertion = d
        Journal.shared.log("Recherche sur le canevas ouverte\(d.depuis != nil ? " après un module" : "")\(d.vers != nil ? " avant un module" : "")")
    }

    private func fermer() {
        insertion = nil
        liaisonEnCours = nil
        cableVers = nil
    }

    private func titreInsertion(_ d: DemandeInsertion) -> String? {
        let a = d.depuis.flatMap { session.graphe.noeud($0)?.nom }
        let b = d.vers.flatMap { session.graphe.noeud($0)?.nom }
        switch (a, b) {
        case let (a?, b?): return L("BETWEEN \(a.uppercased()) AND \(b.uppercased())", "ENTRE \(a.uppercased()) ET \(b.uppercased())")
        case let (a?, nil): return L("AFTER \(a.uppercased())", "APRÈS \(a.uppercased())")
        case let (nil, b?): return L("BEFORE \(b.uppercased())", "AVANT \(b.uppercased())")
        default: return L("SUGGESTIONS", "SUGGESTIONS")
        }
    }

    @ViewBuilder private var fenetreInsertion: some View {
        if let d = insertion {
            let apres = d.depuis.flatMap { session.graphe.noeud($0)?.type }
            let avant = d.vers.flatMap { session.graphe.noeud($0) }.map { ($0.type, d.rond) }
            let suites = SuitesModules.avecGraphe(session.graphe)
            let recents = ModulesRecents.liste()
            // Fenêtre à droite du point, ou à gauche quand le bloc se pose
            // avant un rond ; jamais hors de la vue (12 points de marge).
            let v = camera.versVue(d.point)
            let largeur = FenetreInsertion.largeur
            let x0 = d.vers != nil && d.depuis == nil ? v.x - largeur - 14 : v.x + 14
            let x = min(max(12, x0), max(12, camera.cadre.width - largeur - 12))
            // 380 points : la fenêtre pleine (champ, titre, 8 lignes, aide).
            let y = min(max(12, v.y - 24), max(12, camera.cadre.height - 380))
            ZStack(alignment: .topLeading) {
                // Un clic à côté annule, comme Échap.
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { fermer() }
                    .frame(width: camera.cadre.width, height: camera.cadre.height)
                FenetreInsertion(titre: titreInsertion(d),
                                 candidats: { t in
                                     Insertion.candidats(texte: t, apres: apres, avant: avant, suites: suites,
                                                         recents: recents, plugins: CatalogueAU.installes)
                                 },
                                 choisir: { poser($0, d) },
                                 annuler: { fermer() })
                    .id(d.point.x * 7919 + d.point.y)
                    .offset(x: x, y: y)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .topLeading)))
            }
        }
    }

    /// Pose le module choisi et le branche : après, avant, ou entre les deux.
    private func poser(_ c: CandidatInsertion, _ d: DemandeInsertion) {
        fermer()
        session.inserer(c.type, au: c.au, demande: d)
    }
}

extension Canevas {
    /// Rond visé sur un module à plusieurs entrées : lâché près du bord gauche,
    /// le rond le plus proche ; lâché sur le corps du bloc, le premier rond libre.
    func rond(de n: Noeud, pour p: CGPoint) -> Int {
        let c = n.type.nombreEntrees
        guard c > 1 else { return 0 }
        let plusProche = (0..<c).min { abs(Mesures.portEntree(n, $0).y - p.y) < abs(Mesures.portEntree(n, $1).y - p.y) } ?? 0
        // 24 points : la zone de prise d'un rond, un peu élargie.
        if abs(p.x - Mesures.portEntree(n).x) < 24 { return plusProche }
        return (0..<c).first { Session.shared.graphe.entreeDe(n.id, rond: $0) == nil } ?? plusProche
    }
}

/// Grille de points dessinée dans le repère de la vue, au pas du zoom.
struct Grille: View {
    let zoom: CGFloat
    let decalage: CGSize
    var body: some View {
        Canvas { ctx, taille in
            // Pas de 24 points à 100 % ; doublé tant qu'il descend sous 12
            // points à l'écran, sinon la grille devient une trame grise.
            var pas = 24 * zoom
            while pas < 12 { pas *= 2 }
            let couleur = Color.secondary.opacity(0.35)
            let x0 = decalage.width.truncatingRemainder(dividingBy: pas)
            let y0 = decalage.height.truncatingRemainder(dividingBy: pas)
            var y = y0 < 0 ? y0 + pas : y0
            while y < taille.height {
                var x = x0 < 0 ? x0 + pas : x0
                while x < taille.width {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)), with: .color(couleur))
                    x += pas
                }
                y += pas
            }
        }
    }
}

/// Zoom en bas à gauche du canevas : moins, pourcentage (clic : 100 %),
/// plus, et « tout voir » qui recentre sur les modules.
private struct CommandesZoom: View {
    private let camera = Camera.shared
    private let session = Session.shared

    var body: some View {
        HStack(spacing: 2) {
            bouton("minus", L("Zoom out", "Dézoomer"), "-") { camera.palier(plus: false, noeuds: session.graphe.noeuds) }
            Button { anime { camera.zoomer(1, autour: CGPoint(x: camera.cadre.width / 2, y: camera.cadre.height / 2)) } } label: {
                Text("\(Int((camera.zoom * 100).rounded())) %")
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .frame(width: 44, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Back to 100 %", "Revenir à 100 %"))
            bouton("plus", L("Zoom in", "Zoomer"), "=") { camera.palier(plus: true, noeuds: session.graphe.noeuds) }
            Divider().frame(height: 14).padding(.horizontal, 2)
            bouton("arrow.down.right.and.arrow.up.left", L("Show all modules", "Voir tous les modules"), "0") { camera.ajuster(session.graphe.noeuds) }
            bouton("rectangle.3.group", L("Arrange the modules following the signal", "Ranger les modules selon le sens du signal"), "r") {
                session.ranger()
                camera.ajuster(session.graphe.noeuds)
            }
        }
        .padding(.horizontal, 4)
        .modifier(FondCapsule())
    }

    private func bouton(_ symbole: String, _ aide: String, _ touche: KeyEquivalent, action: @escaping () -> Void) -> some View {
        Button { anime(action) } label: {
            Image(systemName: symbole)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(touche, modifiers: .command)
        .help("\(aide) (⌘\(touche == "=" ? "+" : String(touche.character).uppercased()))")
        .accessibilityLabel(aide)
    }

    private func anime(_ action: () -> Void) {
        withAnimation(.snappy(duration: 0.25)) { action() }
    }
}

/// Capsule en verre, ou en matériau si le verre est coupé dans les réglages.
private struct FondCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if Apparence.shared.verre {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
        }
    }
}

/// Poignée d'agrandissement, dans le coin du bloc sélectionné. On tire :
/// le coin en haut à gauche reste en place. Double-clic : taille de départ.
private struct PoigneeTaille: View {
    let noeud: Noeud
    private let session = Session.shared
    @State private var depart: (echelle: Double, gauche: Double, haut: Double, largeur: Double)?
    @State private var departLibre: (gauche: Double, haut: Double, largeur: Double, hauteur: Double)?

    var body: some View {
        Canvas { ctx, t in
            // Trois traits en diagonale, comme le coin d'une fenêtre.
            for k in 0..<3 {
                let d = CGFloat(k) * 4 + 3
                var p = Path()
                p.move(to: CGPoint(x: t.width - d, y: t.height - 2))
                p.addLine(to: CGPoint(x: t.width - 2, y: t.height - d))
                ctx.stroke(p, with: .color(.secondary), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            }
        }
        .frame(width: 16, height: 16)
        // Pendant qu'on tire : la taille exacte au-dessus de la poignée,
        // lisible à tout zoom (contre-échelle de la caméra).
        .overlay(alignment: .bottomTrailing) {
            if depart != nil || departLibre != nil, let n = session.graphe.noeud(noeud.id) {
                let t = Mesures.taille(n)
                Text("\(Int(t.width)) × \(Int(t.height))")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color.accentColor, in: Capsule())
                    .fixedSize()
                    .scaleEffect(1 / Camera.shared.zoom, anchor: .bottomTrailing)
                    .offset(y: -22 / Camera.shared.zoom)
                    .allowsHitTesting(false)
            }
        }
        // 6 points de marge : 28 points de prise, assez pour l'attraper au
        // zoom de 48 % (13 pixels à l'écran au lieu de 10).
        .padding(6)
        .contentShape(Rectangle())
        .pointerStyle(.frameResize(position: .bottomTrailing))
        .help(L("Drag to enlarge. Double-click: original size.", "Tirer pour agrandir. Double-clic : taille de départ."))
        .onTapGesture(count: 2) {
            if Mesures.tailleLibre(noeud.type) { libre(0, 0, relacher: true) } else { redimensionner(1, relacher: true) }
        }
        .accessibilityElement()
        .accessibilityLabel(L("Size of “\(noeud.nom)”", "Taille de « \(noeud.nom) »"))
        .accessibilityAction(named: L("Original Size", "Taille de départ")) {
            if Mesures.tailleLibre(noeud.type) { libre(0, 0, relacher: true) } else { redimensionner(1, relacher: true) }
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .named("canevas"))
                .onChanged { v in
                    let n = session.graphe.noeud(noeud.id) ?? noeud
                    if Mesures.tailleLibre(n.type) {
                        // Largeur et hauteur suivent le pointeur, coin haut gauche fixe.
                        if departLibre == nil {
                            let c = Mesures.cadre(n)
                            departLibre = (Double(c.minX), Double(c.minY), Double(c.width), Double(c.height))
                        }
                        guard let d = departLibre else { return }
                        libre(d.largeur + v.translation.width, d.hauteur + v.translation.height, relacher: false)
                        return
                    }
                    if depart == nil {
                        let c = Mesures.cadre(n)
                        depart = (min(max(1, n.reglages.echelleBloc), n.type.echelleMax), Double(c.minX), Double(c.minY), Double(c.width))
                    }
                    guard let d = depart else { return }
                    // L'agrandissement suit la largeur tirée.
                    redimensionner(d.echelle * (d.largeur + v.translation.width) / d.largeur, relacher: false)
                }
                .onEnded { _ in
                    if let n = session.graphe.noeud(noeud.id), Mesures.tailleLibre(n.type) {
                        libre(n.reglages.largeurBloc, n.reglages.hauteurBloc, relacher: true)
                        departLibre = nil
                        return
                    }
                    redimensionner(session.graphe.noeud(noeud.id)?.reglages.echelleBloc ?? 1, relacher: true)
                    depart = nil
                }
        )
    }

    /// Taille libre : 0 × 0 remet la taille de départ. Arrondie au point.
    private func libre(_ l: Double, _ h: Double, relacher: Bool) {
        let n = session.graphe.noeud(noeud.id) ?? noeud
        let c = Mesures.cadre(n)
        let gauche = departLibre?.gauche ?? Double(c.minX), haut = departLibre?.haut ?? Double(c.minY)
        var m = n
        m.reglages.largeurBloc = l == 0 ? 0 : min(Double(Mesures.tailleLibreMax), max(Double(Mesures.bloc.width), l)).rounded()
        m.reglages.hauteurBloc = h == 0 ? 0 : min(Double(Mesures.tailleLibreMax), max(Double(Mesures.bloc.height), h)).rounded()
        if l == 0 && h == 0 { m.reglages.echelleBloc = 1 }
        let t = Mesures.taille(m)
        session.redimensionnerLibre(n.id, largeur: m.reglages.largeurBloc, hauteur: m.reglages.hauteurBloc,
                                    x: gauche + Double(t.width) / 2, y: haut + Double(t.height) / 2, fin: relacher)
    }

    private func redimensionner(_ e: Double, relacher: Bool) {
        let n = session.graphe.noeud(noeud.id) ?? noeud
        // Au lâcher, la largeur s'arrondit au point (29/10, avant au dixième
        // d'agrandissement : 23 points d'un cran sur un bloc vidéo).
        var f = min(max(1, e), n.type.echelleMax)
        if relacher {
            let base = Double(Mesures.taille(n.type).width)
            f = min(n.type.echelleMax, max(1, (f * base).rounded() / base))
        }
        let c = Mesures.cadre(n)
        let gauche = depart?.gauche ?? Double(c.minX), haut = depart?.haut ?? Double(c.minY)
        var m = n
        m.reglages.echelleBloc = f
        let t = Mesures.taille(m)
        session.redimensionner(n.id, echelle: f, x: gauche + Double(t.width) / 2, y: haut + Double(t.height) / 2, fin: relacher)
    }
}
