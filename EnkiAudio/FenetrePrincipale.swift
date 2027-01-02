//
//  FenetrePrincipale.swift
//  Eko
//
//  Fenêtre principale : bibliothèque de modules à gauche, canevas au centre,
//  inspecteur à droite, barre d'état en bas.
//

import SwiftUI
import AppKit
import AudioToolbox
import UniformTypeIdentifiers

extension Categorie {
    /// Teinte discrète par famille, pour reconnaître un module d'un coup d'œil.
    var teinte: Color {
        switch self {
        case .sources: .teal
        case .effets: .indigo
        case .mesure: .orange
        case .routage: .pink
        case .plugins: .purple
        case .sorties: .blue
        }
    }
}

struct FenetrePrincipale: View {
    @Bindable private var session = Session.shared
    private let apparence = Apparence.shared
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var ouvrirFenetre
    /// Vrai pour la capture de débogage hors écran : ne touche pas au Dock.
    var pourCapture = false
    /// Saisie d'un nom de profil (nouveau ou renommer) dans une alerte.
    @State private var saisie: SaisieProfil?
    @State private var nomSaisi = ""
    @State private var confirmerSuppression = false
    /// Liste des profils ouverte depuis le titre de la fenêtre.
    @State private var listeProfils = false
    @State private var journalCopie = false
    private let espaces = Espaces.shared
    private let montage = Montage.shared
    private let bibliotheque = EtatBibliotheque.shared
    @AppStorage("largeurBibliotheque") private var largeurBibliotheque = LargeurBibliotheque.parDefaut
    @AppStorage("largeurInspecteur") private var largeurInspecteur = ColonneInspecteur.parDefaut

    @ToolbarContentBuilder
    private var barreOutils: some ToolbarContent {
        if espaces.actif == .studio {
            ToolbarItem(placement: .navigation) {
                // ⌃⌘S : le raccourci de macOS pour une barre latérale.
                Button { bibliotheque.basculer() } label: {
                    Label(bibliotheque.cachee ? L("Show library", "Montrer la bibliothèque") : L("Hide library", "Ranger la bibliothèque"),
                          systemImage: "sidebar.left")
                }
                .keyboardShortcut("s", modifiers: [.control, .command])
                .help(bibliotheque.cachee ? L("Show the module library (⌃⌘S)", "Montrer la bibliothèque des modules (⌃⌘S)")
                                          : L("Hide the module library (⌃⌘S)", "Ranger la bibliothèque des modules (⌃⌘S)"))
            }
        }
        ToolbarItem(placement: .navigation) { titreFenetre.background(RepereCentre(cle: "titre")) }
            .sharedBackgroundVisibility(.hidden)
        if session.piloteInstalle && !session.piloteAJour {
            ToolbarItem(placement: .automatic) {
                Button { openSettings(); NSApp.activate() } label: {
                    HStack(spacing: 6) {
                        Circle().fill(Color.orange).frame(width: 7, height: 7)
                        Text(L("Driver update", "Pilote à mettre à jour"))
                    }
                    .padding(.horizontal, 4)
                }
                .help(L("A newer Eko driver is ready. Click to install it.",
                        "Une version plus récente du pilote Eko est prête. Clique pour l'installer."))
            }
        }
        if !session.piloteInstalle {
            ToolbarItem(placement: .automatic) {
                Button { openSettings(); NSApp.activate() } label: {
                    HStack(spacing: 6) {
                        PointPulsant()
                        Text(L("Driver missing", "Pilote manquant"))
                    }
                    .padding(.horizontal, 4)
                }
                .help(L("The Eko driver is not installed. Click to install it.",
                        "Le pilote Eko n'est pas installé. Clique pour l'installer."))
            }
        }
        // Au centre du canevas, pas de la fenêtre : la bibliothèque et
        // l'inspecteur n'ont pas la même largeur (236 et 290 pt au départ).
        // Une marge du côté le plus étroit, égale à l'écart, décale le
        // centre de la moitié de l'écart, là où tombe celui du canevas.
        ToolbarItem(placement: .principal) {
            let ecart = espaces.actif == .studio ? (bibliotheque.cachee ? 0 : largeurBibliotheque) - largeurInspecteur : 0
            SelecteurEspace()
                .background(RepereCentre(cle: "selecteur"))
                .padding(.leading, max(0, ecart))
                .padding(.trailing, max(0, -ecart))
        }
        // Sans le fond de verre partagé : la marge de centrage reste
        // transparente, la pastille ne couvre que les deux onglets.
        .sharedBackgroundVisibility(.hidden)
        // Les demandes de fonctions (30/10) : une idée, un vote.
        ToolbarItem(placement: .primaryAction) {
            Button { ouvrirFenetre(id: "demandes") } label: {
                Label(L("Requests", "Demandes"), systemImage: "lightbulb")
            }
            .help(L("Feature requests: ask for what you need, vote for what others asked",
                    "Demandes de fonctions : demande ce qu'il te manque, vote pour celles des autres"))
        }
        // Provisoire, pour les tests : un clic copie le journal Live.
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button(L("Open the log window", "Ouvrir la fenêtre du journal")) {
                    ouvrirFenetre(id: "journal")
                }
                Button(L("Show today's log file in Finder", "Montrer le fichier du jour dans le Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([Journal.shared.fileURL])
                }
            } label: {
                Label(journalCopie ? L("Copied", "Copié") : L("Log", "Journal"),
                      systemImage: journalCopie ? "checkmark" : "doc.on.clipboard")
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 4)
            } primaryAction: {
                guard Journal.copier(Journal.shared.live) else { return }
                // Copié, donc vidé (31/10) : la copie suivante ne redonne
                // pas les mêmes lignes. Tout reste dans Aujourd'hui.
                Journal.shared.effacerLive()
                journalCopie = true
                Task { try? await Task.sleep(for: .seconds(1.5)); journalCopie = false }
            }
            .help(L("Click to copy the live log, which then starts again empty (everything stays in Today). The arrow opens it or shows its file.",
                    "Clic : copie le journal en direct, qui repart ensuite à zéro (tout reste dans Aujourd'hui). La flèche l'ouvre ou montre son fichier."))
        }
        if espaces.actif == .studio {
        ToolbarItem(placement: .primaryAction) {
            // Auto (29/10) : le profil d'une carte branchée démarre seul.
            Toggle(isOn: Binding(get: { Preferences.shared.demarrerAuBranchement && Preferences.shared.profilParCarte },
                                 set: { v in
                                     Preferences.shared.demarrerAuBranchement = v
                                     if v { Preferences.shared.profilParCarte = true }
                                 })) {
                Text(L("Auto", "Auto")).padding(.horizontal, 2)
            }
            .toggleStyle(.button)
            .help(L("Auto: when you plug in a device, its profile opens and starts by itself.",
                    "Auto : quand tu branches une carte, son profil s'ouvre et démarre tout seul."))
            .accessibilityLabel(L("Start automatically when a device is plugged in", "Démarrer tout seul au branchement d'une carte"))
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                session.basculer()
            } label: {
                if session.demarrageEnCours {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(L("Starting…", "Démarrage…"))
                    }
                    .padding(.horizontal, 4)
                } else {
                    Label(session.enMarche ? L("Stop", "Arrêter") : L("Start", "Démarrer"),
                          systemImage: session.enMarche ? "stop.fill" : "play.fill")
                        .labelStyle(.titleAndIcon)
                        .padding(.horizontal, 4)
                }
            }
            .disabled(session.demarrageEnCours)
            .buttonStyle(.borderedProminent)
            .tint(session.enMarche ? .red : .accentColor)
            .help(L("Start or stop the session", "Démarrer ou arrêter la session"))
        }
        }
    }

    enum SaisieProfil { case nouveau, renommer }

    var body: some View {
        VStack(spacing: 0) {
            switch espaces.actif {
            case .studio:
                HStack(spacing: 0) {
                    // Rangeable d'un bouton (29/10) : le canevas prend la place.
                    if !bibliotheque.cachee {
                        Bibliotheque()
                            .transition(.move(edge: .leading).combined(with: .opacity))
                        Divider()
                    }
                    Canevas()
                        .background(RepereCentre(cle: "canevas"))
                    Divider()
                    ColonneInspecteur()
                }
                .transition(.opacity)
            case .editeur:
                MontageView(montage: montage)
                    .transition(.opacity)
            }
            Divider()
            BarreEtat()
        }
        .background {
            // ⌘F : la recherche des modules, même la colonne rangée.
            if espaces.actif == .studio {
                Button("") {
                    if bibliotheque.cachee { bibliotheque.basculer() }
                    bibliotheque.rechercheDemandee = true
                }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .coordinateSpace(name: "fenetre")
        .background(RepereFenetre())
        .overlay { ApercuGlisse() }
        .frame(minWidth: 1000, minHeight: 560)
        // Opacité réglable par-dessus le fond translucide (0 % : bureau visible).
        .background(Color(nsColor: .windowBackgroundColor).opacity(apparence.opacite))
        // Fond de fenêtre translucide, épaisseur du flou réglable en 5 paliers.
        .containerBackground(apparence.materiau, for: .window)
        .preferredColorScheme(apparence.theme.schema)
        // Titre et sous-titre natifs : la pilule personnalisée de la barre
        // d'outils manquait de marge intérieure (capture du 25/10).
        // Le titre est le profil en cours, comme le nom d'un document : un
        // clic dessus ouvre le menu des profils, à l'endroit où l'on regarde
        // déjà pour savoir sur quoi l'on travaille (demande du 25/10, 13:17).
        .navigationTitle(espaces.actif == .studio ? session.profilActif : (montage.piste == nil ? Espace.editeur.nom : montage.nom))
        .navigationSubtitle(espaces.actif == .studio ? sousTitre : montage.sousTitre)
        // Le titre natif disparaissait derrière le sélecteur d'espace placé au
        // centre, et avec lui le menu des profils (remarque du 25/10, 21 h 56) :
        // titre et menu sont maintenant un élément à part, à gauche.
        .toolbar(removing: .title)
        // Barre d'outils à part (5/11) : dans le corps, l'expression était
        // trop longue pour le vérificateur de types de l'éditeur de Xcode.
        .toolbar { barreOutils }
        // Mesure (29/10) : deux LENTEURs de 0,5 et 0,67 s à l'ouverture de
        // la fenêtre, cause inconnue. Le temps entre la demande d'ouverture
        // et l'affichage dit si c'est elle.
        .onAppear {
            if let d = Ouvreur.demande {
                Journal.shared.log(String(format: "Fenêtre principale affichée %.0f ms après la demande", Date().timeIntervalSince(d) * 1000))
                Ouvreur.demande = nil
            }
        }
        .onChange(of: espaces.actif) { _, e in
            Journal.shared.log("Espace : \(e == .studio ? "Studio" : "Éditeur")")
            Task { try? await Task.sleep(for: .milliseconds(400)); espaces.mesurerCentrage() }
        }
        .task { if !pourCapture { try? await Task.sleep(for: .seconds(2)); espaces.mesurerCentrage() } }
        .alert(saisie == .nouveau ? L("New profile", "Nouveau profil") : L("Rename profile", "Renommer le profil"),
               isPresented: Binding(get: { saisie != nil }, set: { if !$0 { saisie = nil } })) {
            TextField(L("Name", "Nom"), text: $nomSaisi)
            Button(saisie == .nouveau ? L("Create", "Créer") : L("Rename", "Renommer")) {
                if saisie == .nouveau { session.nouveauProfil(nomSaisi) } else { session.renommerProfil(nomSaisi) }
                saisie = nil
            }
            .keyboardShortcut(.defaultAction)
            Button(L("Cancel", "Annuler"), role: .cancel) { saisie = nil }
        } message: {
            Text(saisie == .nouveau
                 ? L("A profile is a whole canvas: its modules, cables and settings.", "Un profil est un canevas entier : ses modules, ses câbles et ses réglages.")
                 : L("The new name of “\(session.profilActif)”.", "Le nouveau nom de « \(session.profilActif) »."))
        }
        .confirmationDialog(L("Delete the profile “\(session.profilActif)”?", "Supprimer le profil « \(session.profilActif) » ?"),
                            isPresented: $confirmerSuppression) {
            Button(L("Delete", "Supprimer"), role: .destructive) { session.supprimerProfil() }
        } message: {
            Text(L("Its modules and settings are deleted. This cannot be undone.", "Ses modules et réglages sont effacés. On ne peut pas revenir en arrière."))
        }
        .onAppear {
            guard !pourCapture else { return }
            PolitiqueApp.regler(.regular, cause: "fenêtre affichée")
            // La fenêtre naît après l'activation demandée par l'ouvreur :
            // on la rend clé au tour suivant (13/11, fenêtre grisée).
            DispatchQueue.main.async {
                if !NSApp.isActive { NSApp.activate() }
                PolitiqueApp.verifier("fenêtre affichée")
            }
            // La tuile du Dock naît ici (Eko vit dans la barre des menus
            // jusque-là) : l'icône donnée au lancement s'y perdait (28/10,
            // 9 h 45, politique 1 = accessoire au moment du lancement).
            DispatchQueue.main.async { IconeDock.appliquer() }
            Ouvreur.action = ouvrirFenetre
        }
        // Sans icône dans la barre des menus, l'icône du Dock reste : c'est
        // alors le seul moyen de rouvrir Eko.
        // Après 300 ms, et seulement si la fenêtre n'est vraiment plus
        // visible : SwiftUI peut faire disparaître puis réapparaître la vue
        // sans que la fenêtre se ferme, et l'app quittait le Dock fenêtre
        // ouverte (13/11).
        .onDisappear {
            guard !pourCapture else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Preferences.shared.appliquerPolitique() }
        }
    }

    /// Profils : un canevas par usage (film, musique, réunion…), choisi ici.
    /// Nom du profil (Studio) ou du fichier (Éditeur), avec son sous-titre ;
    /// dans le Studio, un clic ouvre le menu des profils.
    @ViewBuilder private var titreFenetre: some View {
        if espaces.actif == .studio {
            Button { listeProfils.toggle() } label: {
                EtiquetteTitre(titre: session.profilActif, sousTitre: sousTitre, menu: true)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .popover(isPresented: $listeProfils, arrowEdge: .bottom) {
                ListeProfils(fermer: { listeProfils = false },
                             nouveau: { nomSaisi = ""; saisie = .nouveau },
                             renommer: { nomSaisi = session.profilActif; saisie = .renommer },
                             supprimer: { confirmerSuppression = true })
            }
            .help(L("Profiles: open, start several at once, create, rename", "Profils : ouvrir, en faire tourner plusieurs, créer, renommer"))
        } else {
            EtiquetteTitre(titre: montage.piste == nil ? Espace.editeur.nom : montage.nom, sousTitre: montage.sousTitre, menu: false)
                .fixedSize()
        }
    }

    private var sousTitre: String {
        let n = session.graphe.noeuds.count
        let fond = session.enArrierePlan.count
        let arriere = fond == 0 ? "" : " · " + L("\(fond) in background", "\(fond) en arrière-plan")
        return "Eko · " + (session.enMarche ? L("Running · \(n) modules", "En marche · \(n) modules") : "\(n) modules") + arriere
    }
}

struct Cable: View {
    let depart: CGPoint
    let arrivee: CGPoint
    let actif: Bool
    var provisoire = false
    /// Câble d'image (vidéo) : couleur de la famille Vidéo, plus épais.
    var image = false
    /// Le son qui entre dans ce câble : l'état du module de départ (niveaux et
    /// historique de 48 crêtes, une toutes les 50 ms). Nil : pas de son à montrer.
    var son: EtatVisuel? = nil
    /// Part tracée, de 0 à 1 : le câble qui se dessine du départ vers
    /// l'arrivée (vidéo de présentation, 01/01). 1 partout ailleurs.
    var trace: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var calme

    var body: some View {
        TimelineView(.animation(paused: !actif)) { contexte in
            let t = contexte.date.timeIntervalSinceReferenceDate
            // Les tirets avancent de 24 points par seconde quand le son passe.
            let phase = actif ? -CGFloat(t * 24).truncatingRemainder(dividingBy: 12) : 0
            let couleur = image ? Color.mint : Color.accentColor
            // Force du son de 0 à 1 : la crête du module de départ, sur 48 dB
            // (-48 dBFS ne se voit pas, 0 dBFS remplit l'onde).
            let force = son.map { Self.force(max($0.g, $0.d)) } ?? 0
            ZStack {
                courbe.trimmedPath(from: 0, to: trace)
                    .stroke(actif || provisoire ? couleur.opacity(1 - 0.45 * force) : (image ? Color.mint.opacity(0.5) : Color.secondary.opacity(0.45)),
                            style: StrokeStyle(lineWidth: image ? 3 : 2, lineCap: .round,
                                               dash: actif || provisoire ? [6, 6] : [], dashPhase: phase))
                // LE SON QUI PASSE (01/01/2027, emm : « que les fils puissent être
                // aussi comme des égaliseurs quand la musique passe entre chaque
                // module [...] que ça soit organique, vivant »). L'onde suit
                // l'historique du module de départ, étalé le long du câble : le
                // plus récent au départ, le plus ancien à l'arrivée. Un coup de
                // son part du bloc et voyage jusqu'au suivant en 2,4 s.
                if actif, !calme, let son, force > 0.01 {
                    let onde = Self.onde(depart, arrivee, historique: son.historique, instant: t).trimmedPath(from: 0, to: trace)
                    onde
                        .stroke(couleur.opacity(0.28 * force), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                        .blur(radius: 5)
                    onde
                        .stroke(couleur.opacity(0.3 + 0.6 * force), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var courbe: Path {
        Path { p in
            let (c1, c2) = Self.controles(depart, arrivee)
            p.move(to: depart)
            p.addCurve(to: arrivee, control1: c1, control2: c2)
        }
    }

    static func controles(_ a: CGPoint, _ b: CGPoint) -> (CGPoint, CGPoint) { Geometrie.controles(a, b) }

    /// Le relief de l'onde : 36 dB de plage, au carré, pour que le rythme se
    /// voie (le 01/01, sur 48 dB sans carré, une voix de -26 à -3 dBFS donnait
    /// une onde presque égale partout ; ici de 0,08 à 0,81).
    nonisolated static func relief(_ v: Float) -> CGFloat {
        guard v > 0 else { return 0 }
        let x = min(1, max(0, (20 * log10(Double(v)) + 36) / 36))
        return CGFloat(x * x)
    }

    /// Une crête linéaire ramenée de 0 à 1 sur 48 dB.
    nonisolated static func force(_ v: Float) -> CGFloat {
        guard v > 0 else { return 0 }
        return CGFloat(min(1, max(0, (20 * log10(Double(v)) + 48) / 48)))
    }

    /// L'onde le long du câble. Un point tous les 2 points de longueur (au
    /// moins 48) ; chacun écarté de la courbe, perpendiculairement, de
    /// l'enveloppe du son à cet endroit (6 points au plus) multipliée par une
    /// vibration douce qui avance vers l'arrivée : longueur d'onde 26 points,
    /// 1,8 Hz (le 01/01, 16 points plus une harmonique de 7 faisaient des
    /// dents de scie). Nulle aux deux bouts : le câble reste accroché aux ronds.
    static func onde(_ a: CGPoint, _ b: CGPoint, historique h: [Float], instant t: Double) -> Path {
        let (c1, c2) = Geometrie.controles(a, b)
        func point(_ u: CGFloat) -> CGPoint {
            let v = 1 - u
            return CGPoint(x: v * v * v * a.x + 3 * v * v * u * c1.x + 3 * v * u * u * c2.x + u * u * u * b.x,
                           y: v * v * v * a.y + 3 * v * v * u * c1.y + 3 * v * u * u * c2.y + u * u * u * b.y)
        }
        // Longueur approchée par la corde et le polygone de contrôle.
        let longueur = (hypot(b.x - a.x, b.y - a.y) + hypot(c1.x - a.x, c1.y - a.y) + hypot(c2.x - c1.x, c2.y - c1.y) + hypot(b.x - c2.x, b.y - c2.y)) / 2
        let n = max(48, Int(longueur / 2))
        return Path { p in
            var precedent = a
            for i in 0...n {
                let u = CGFloat(i) / CGFloat(n)
                let c = point(u)
                let suivant = point(min(1, u + 1 / CGFloat(n)))
                // Normale à la courbe en ce point.
                var dx = suivant.x - precedent.x, dy = suivant.y - precedent.y
                let l = max(0.001, hypot(dx, dy)); dx /= l; dy /= l
                precedent = c
                // Enveloppe : le relevé de l'historique à cet endroit du câble,
                // interpolé entre deux relevés voisins.
                var env: CGFloat = 0
                if !h.isEmpty {
                    let x = (1 - u) * CGFloat(h.count - 1)
                    let k = Int(x), f = x - CGFloat(k)
                    let v0 = relief(h[k]), v1 = relief(h[min(h.count - 1, k + 1)])
                    env = v0 + (v1 - v0) * f
                }
                let s = u * longueur
                let vibration = sin(2 * .pi * (s / 26 - 1.8 * t))
                let ecart = 6 * env * sin(.pi * u) * CGFloat(vibration)
                let q = CGPoint(x: c.x - dy * ecart, y: c.y + dx * ecart)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
        }
    }
}

struct BlocVue: View {
    let noeud: Noeud
    let selectionne: Bool
    let etat: EtatVisuel
    let enMarche: Bool
    let actif: Bool
    /// Raison de la panne de ce module (carte qui ne répond pas), ou nil.
    var panne: String? = nil
    /// Défaut qui empêche le profil de tourner (boucle, son resté au
    /// maximum) : cadre rouge et raison, jusqu'à la correction.
    var anomalie: Session.Anomalie? = nil
    private var coupee: Bool { anomalie != nil }
    private var boucle: Bool { anomalie?.boucle == true }

    /// Le son traverse ce module.
    private var vivant: Bool { enMarche && actif }

    /// Carte choisie mais introuvable (débranchée, éteinte) : même test que la
    /// ligne « Carte absente » du bloc, donc les deux changent ensemble.
    private var carteAbsente: Bool {
        guard noeud.type == .entree || noeud.type == .sortie else { return false }
        let uid = noeud.reglages.peripheriqueUID
        return !uid.isEmpty && Peripheriques.nomReglage(uid, sortie: noeud.type == .sortie) == nil
    }

    /// Un problème à voir sans sélectionner le bloc (demande du 28/10, 8 h 27).
    private var probleme: Bool { panne != nil || carteAbsente || coupee || sansCarte }

    /// Entrée sans carte choisie pendant la session (29/10) : elle ne tourne
    /// pas. Hors session, son titre « Aucune carte » suffit.
    private var sansCarte: Bool { enMarche && noeud.type == .entree && noeud.reglages.peripheriqueUID.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Icone(type: noeud.type, taille: 24)
                Text(noeud.nom).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                // Témoin : rouge pour une sortie coupée (aucun son ne part),
                // vert quand le son traverse le module.
                Circle()
                    .fill(coupee ? Color.red : (vivant ? Color.green : Color.primary.opacity(0.18)))
                    .frame(width: 6, height: 6)
                    .shadow(color: coupee ? .red.opacity(0.8) : (vivant ? .green.opacity(0.8) : .clear), radius: 3)
            }
            ResumeInteractif(noeud: noeud)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let anomalie {
                HStack(spacing: 5) {
                    Image(systemName: boucle ? "arrow.triangle.2.circlepath" : "speaker.slash.fill")
                    Text(boucle ? L("Loop", "Boucle") : L("Stayed at maximum", "Restée au maximum")).lineLimit(1)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.red)
                .help(anomalie.detail)
            } else if let panne {
                Label(L("Not responding", "Ne répond pas"), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.red)
                    .help(panne)
            }
            Spacer(minLength: 0)
            VisuelModule(noeud: noeud, etat: etat, vivant: vivant, id: noeud.id)
        }
        .padding(10)
        .modifier(FondBloc(verre: Apparence.shared.verre))
        .overlay(
            // Rouge pour un module en panne ou dont la carte est absente
            // (demandes du 27/10, 13 h 23 et du 28/10, 8 h 27), même non
            // sélectionné : c'est l'information la plus urgente.
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(probleme ? Color.red : (selectionne ? Color.accentColor : .clear), lineWidth: 2)
        )
        .overlay(
            // Sélectionné ET en problème : la sélection reste visible par un
            // anneau bleu 3 points à l'extérieur du rouge.
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(probleme && selectionne ? Color.accentColor : .clear, lineWidth: 2)
                .padding(-3)
        )
        // Pendant la marche, un module hors circuit (relié à aucune sortie)
        // s'estompe ; pas un module en problème, qu'on doit voir.
        .opacity(enMarche && !actif && !probleme ? 0.5 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// La ligne sous le titre d'un bloc. Pour les modules à choix (carte son,
/// mode, type de filtre), c'est un menu : on choisit sans passer par
/// l'inspecteur. Pour les autres, le résumé du réglage.
private struct ResumeInteractif: View {
    let noeud: Noeud
    private let session = Session.shared

    var body: some View {
        switch noeud.type {
        case .entree:
            HStack(spacing: 10) {
                menu(session.choixCartes(sortie: false).map { ($0.uid, $0.nom) }, choisi: noeud.reglages.peripheriqueUID) { uid in
                    session.modifier(noeud.id) { $0.peripheriqueUID = uid }
                }
                // Carte Eko : la disposition des canaux se choisit sur
                // le bloc même, plus seulement dans les Réglages (demande du
                // 28/10, 8 h 41).
                if ChoixDisposition.estEnki(noeud.reglages.peripheriqueUID), let d = session.dispositionEnki {
                    menu(DispositionFilm.allCases.map { ($0.rawValue, "\($0.rawValue)  \($0.detail)") }, choisi: d.rawValue, texte: d.rawValue) { v in
                        if let n = DispositionFilm(rawValue: v) { session.choisirDisposition(n) }
                    }
                }
            }
        case .sortie:
            menu(session.choixCartes(sortie: true).map { ($0.uid, $0.nom) }, choisi: noeud.reglages.peripheriqueUID) { uid in
                session.modifier(noeud.id) { $0.peripheriqueUID = uid }
            }
        case .application:
            let r = noeud.reglages
            let fermee: [(String, String)] = !r.appBundle.isEmpty && !ListeApps.shared.contient(r.appBundle) && SourceSpeciale.depuis(r.appBundle) == nil
                ? [(r.appBundle, r.appNom + " " + L("(closed)", "(fermée)"))] : []
            let speciales = SourceSpeciale.allCases.map { ($0.rawValue, $0.nom) }
            menu(fermee + ListeApps.shared.apps.map { ($0.app.bundle, $0.joue ? $0.app.nom + "  " + L("(playing)", "(joue du son)") : $0.app.nom) }
                 + speciales + [(ChoixApp.finder, ChoixApp.titreFinder)],
                 choisi: r.appBundle, texte: noeud.resume) { b in
                if b == ChoixApp.finder {
                    if let a = ChoixApp.depuisFinder(fenetre: false) {
                        session.modifier(noeud.id) { $0.appBundle = a.bundle; $0.appNom = a.nom }
                    }
                } else {
                    let nom = ChoixApp.nom(b)
                    session.modifier(noeud.id) { $0.appBundle = b; $0.appNom = nom }
                }
            }
        case .canaux:
            menu(ModeCanaux.allCases.map { ("\($0.rawValue)", $0.nom) }, choisi: "\(noeud.reglages.modeCanaux.rawValue)") { v in
                if let m = Int(v).flatMap(ModeCanaux.init(rawValue:)) { session.modifier(noeud.id) { $0.modeCanaux = m } }
            }
        case .enregistreur:
            menu(FormatFichier.allCases.map { ("\($0.rawValue)", $0.nom) }, choisi: "\(noeud.reglages.formatEnregistrement.rawValue)") { v in
                if let f = Int(v).flatMap(FormatFichier.init(rawValue:)) { session.modifier(noeud.id) { $0.formatEnregistrement = f } }
            }
        case .filtre:
            menu(TypeFiltre.allCases.map { ("\($0.rawValue)", $0.nom) }, choisi: "\(noeud.reglages.typeFiltre.rawValue)",
                 texte: noeud.resume) { v in
                if let t = Int(v).flatMap(TypeFiltre.init(rawValue:)) { session.modifier(noeud.id) { $0.typeFiltre = t } }
            }
        default:
            Text(noeud.resume).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    /// Menu discret : le texte du résumé et un petit chevron, qui s'éclaire
    /// au survol.
    private func menu(_ choix: [(String, String)], choisi: String, texte: String? = nil, choisir: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(choix, id: \.0) { valeur, nom in
                if valeur == ChoixApp.finder {
                    Divider()
                    Button(nom) { choisir(valeur) }
                } else {
                    Toggle(nom, isOn: Binding(get: { valeur == choisi }, set: { if $0 { choisir(valeur) } }))
                }
            }
        } label: {
            MenuEtiquette(texte: texte ?? noeud.resume)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("Click to choose", "Clique pour choisir"))
    }
}

private struct MenuEtiquette: View {
    let texte: String
    @State private var survol = false
    var body: some View {
        HStack(spacing: 3) {
            Text(texte).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 7, weight: .semibold))
        }
        .font(.caption)
        .foregroundStyle(survol ? Color.primary : .secondary)
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(Color.primary.opacity(survol ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .padding(.horizontal, -5)
        .contentShape(Rectangle())
        .onHover { survol = $0 }
    }
}

/// Inspecteur à largeur réglable, comme la bibliothèque : tirer son bord
/// gauche, double-clic pour revenir à la largeur de départ.
private struct ColonneInspecteur: View {
    /// 290 points au départ ; de 250 (curseurs encore lisibles) à 440 (au-delà,
    /// le canevas perd plus qu'il ne gagne).
    static let parDefaut: Double = 290
    @AppStorage("largeurInspecteur") private var largeur = ColonneInspecteur.parDefaut
    @State private var auDebut: Double?
    @State private var survol = false

    var body: some View {
        Inspecteur()
            .frame(width: largeur)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.accentColor.opacity(survol || auDebut != nil ? 0.5 : 0))
                    .frame(width: 2)
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .offset(x: -4)
                    .onHover { dedans in
                        survol = dedans
                        if dedans { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { v in
                                let depart = auDebut ?? largeur
                                auDebut = depart
                                // Le bord est à gauche : tirer vers la gauche élargit.
                                largeur = min(440, max(250, depart - v.translation.width))
                            }
                            .onEnded { _ in auDebut = nil }
                    )
                    .onTapGesture(count: 2) { withAnimation(.snappy) { largeur = Self.parDefaut } }
                    .animation(.easeOut(duration: 0.12), value: survol)
                    .help(L("Drag to resize, double-click to reset", "Tire pour redimensionner, double-clic pour revenir à la largeur de départ"))
                    .accessibilityElement()
                    .accessibilityLabel(L("Inspector width", "Largeur de l'inspecteur"))
                    .accessibilityValue("\(Int(largeur)) points")
                    .accessibilityAdjustableAction { sens in
                        // 30 points par geste, dans les bornes du glissement (250 à 440).
                        largeur = min(440, max(250, largeur + (sens == .increment ? 30 : -30)))
                    }
            }
    }
}

struct PortVue: View {
    let teinte: Color
    let relie: Bool
    /// Ronds rapprochés (modules à plusieurs entrées) : 10 points, prise de
    /// 22 points pour ne pas déborder sur le rond voisin.
    var petit = false
    @State private var survol = false

    var body: some View {
        let base: CGFloat = petit ? 10 : 12
        ZStack {
            Circle()
                .fill(relie ? teinte : Color(nsColor: .windowBackgroundColor))
                .overlay(Circle().strokeBorder(survol ? Color.accentColor : teinte.opacity(0.9), lineWidth: 2))
                .frame(width: survol ? base + 4 : base, height: survol ? base + 4 : base)
                .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
        }
        .frame(width: petit ? Mesures.ecartRonds : Mesures.prisePort, height: petit ? Mesures.ecartRonds : Mesures.prisePort)
        .contentShape(Circle())
        .onHover { survol = $0 }
        .animation(.snappy(duration: 0.15), value: survol)
    }
}

private struct NiveauBarre: View {
    let niveau: Float
    /// De -60 dB à 0 dB : en dessous de -60 dB, c'est inaudible dans une pièce.
    private var fraction: Double {
        guard niveau > 0 else { return 0 }
        return min(1, max(0, (20 * log10(Double(niveau)) + 60) / 60))
    }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                // Couleur fixe : « quaternary » s'adapte au verre et ressortait
                // en blanc épais (capture du 25/10, 10:07).
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(fraction > 0.95 ? Color.red : Color.accentColor)
                    .frame(width: g.size.width * fraction)
            }
        }
        .frame(height: 3)
    }
}

// MARK: Inspecteur

/// Onglets du panneau de droite, comme dans Audio Hijack.
enum OngletDroit: Int, CaseIterable, Identifiable {
    case inspecteur, enregistrements, programmation, scripts, infos
    var id: Int { rawValue }
    var nom: String {
        switch self {
        case .inspecteur: L("Module", "Module")
        case .enregistrements: L("Recordings", "Fichiers")
        case .programmation: L("Schedule", "Minuteurs")
        case .scripts: L("Scripting", "Scripts")
        case .infos: L("Info", "Infos")
        }
    }
    var symbole: String {
        switch self {
        case .inspecteur: "slider.horizontal.3"
        case .enregistrements: "waveform.badge.magnifyingglass"
        case .programmation: "clock"
        case .scripts: "point.3.connected.trianglepath.dotted"
        case .infos: "info.circle"
        }
    }
}

private struct BarreOnglets: View {
    @Binding var onglet: OngletDroit
    var body: some View {
        HStack(spacing: 0) {
            ForEach(OngletDroit.allCases) { o in
                Button { onglet = o } label: {
                    VStack(spacing: 3) {
                        Image(systemName: o.symbole).font(.system(size: 15, weight: .medium)).frame(height: 18)
                        Text(o.nom).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(onglet == o ? Color.accentColor : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(o.nom)
            }
        }
        .padding(.horizontal, 6)
        .animation(.snappy(duration: 0.15), value: onglet)
    }
}

private struct Inspecteur: View {
    @Bindable private var session = Session.shared
    @State private var onglet: OngletDroit = .infos
    @FocusState private var titreActif: Bool

    var body: some View {
        VStack(spacing: 0) {
            BarreOnglets(onglet: $onglet)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch onglet {
                    case .inspecteur: module
                    case .enregistrements: ListeEnregistrements()
                    case .programmation: VueProgrammation()
                    case .scripts: VueScripts()
                    case .infos: ApercuSession()
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defilementFin()
        }
        // Choisir un module sur le canevas ouvre ses réglages ; ne plus rien
        // choisir ramène aux infos de la session.
        .onChange(of: session.selectionnes) { _, s in
            if !s.isEmpty { onglet = .inspecteur } else if onglet == .inspecteur { onglet = .infos }
        }
        // « Renommer » du menu du bloc : onglet Module, curseur dans le titre.
        .onChange(of: session.demandeRenommage) { _, d in
            guard d != nil else { return }
            onglet = .inspecteur
            DispatchQueue.main.async { titreActif = true; session.demandeRenommage = nil }
        }
    }

    @ViewBuilder private var module: some View {
                if let id = session.selection, let n = session.graphe.noeud(id) {
                    HStack(spacing: 10) {
                        Icone(type: n.type, taille: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            // Titre modifiable : vide, le bloc reprend le nom du module.
                            TextField(n.nomDuType, text: Binding(
                                get: { session.graphe.noeud(n.id)?.reglages.titre ?? "" },
                                set: { v in session.modifier(n.id) { $0.titre = String(v.prefix(40)) } }))
                                .textFieldStyle(.plain)
                                .font(.title3.weight(.semibold))
                                .focused($titreActif)
                                .help(L("Rename this block", "Renommer ce bloc"))
                            Text(n.reglages.titre.isEmpty ? n.type.categorie.nom : n.nomDuType + " · " + n.type.categorie.nom)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if Prereglages.possible(n) { MenuPrereglages(noeud: n) }
                    }
                    ReglagesModule(noeud: n)
                    if !ReglagesMIDI.cles(n.type).isEmpty {
                        Divider()
                        ReglagesMIDI(noeud: n)
                    }
                    Divider()
                    Button(role: .destructive) { session.supprimer(n.id) } label: {
                        Label(L("Delete module", "Supprimer le module"), systemImage: "trash")
                    }
                    .buttonStyle(.borderless)
                } else if session.selectionnes.count > 1 {
                    SelectionMultiple()
                } else {
                    VideOnglet(symbole: "square.dashed", titre: L("No module selected", "Aucun module choisi"),
                               texte: L("Click a module on the canvas to see its settings here.", "Clique sur un module du canevas pour voir ses réglages ici."))
                }
    }
}

/// Préréglages du module : appliquer, enregistrer les réglages en cours,
/// supprimer ; pour un plugin, ses préréglages d'usine en plus.
private struct MenuPrereglages: View {
    let noeud: Noeud
    private let store = Prereglages.shared
    @State private var nomer = false
    @State private var nom = ""
    @State private var exporter = false
    @State private var erreur: String?

    private func charger(_ u: URL) {
        do { try HoteAU.shared.chargerPreset(noeud, u) } catch { erreur = "\(error)" }
    }

    var body: some View {
        let noms = store.noms(noeud)
        let usine = noeud.type == .audioUnit ? HoteAU.shared.presetsUsine(noeud) : []
        Menu {
            if noms.isEmpty && usine.isEmpty {
                Text(L("No preset yet", "Aucun préréglage pour l'instant"))
            }
            ForEach(noms, id: \.self) { p in
                Button(p) { store.appliquer(p, a: noeud) }
            }
            if !usine.isEmpty {
                Section(L("Factory presets", "Préréglages d'usine")) {
                    ForEach(usine, id: \.number) { p in
                        Button(p.name) { HoteAU.shared.choisirPresetUsine(noeud, p) }
                    }
                }
            }
            if noeud.type == .audioUnit {
                // Fichiers .aupreset (28/10), partagés avec Logic et les autres apps.
                let fichiers = HoteAU.shared.presetsFichiers(noeud)
                Section(L("Preset files (.aupreset)", "Fichiers de préréglage (.aupreset)")) {
                    ForEach(fichiers, id: \.self) { u in
                        Button(u.deletingPathExtension().lastPathComponent) { charger(u) }
                    }
                    Button(L("Open a File…", "Ouvrir un fichier…")) {
                        let p = NSOpenPanel()
                        p.allowedContentTypes = [UTType(filenameExtension: "aupreset") ?? .propertyList]
                        p.directoryURL = noeud.reglages.au.flatMap { HoteAU.dossiersPresets($0).first }
                        if p.runModal() == .OK, let u = p.url { charger(u) }
                    }
                    Button(L("Save as .aupreset…", "Enregistrer en .aupreset…")) { nom = ""; exporter = true }
                }
            }
            Divider()
            Button(L("Save Preset…", "Enregistrer un préréglage…")) { nom = ""; nomer = true }
            if !noms.isEmpty {
                Menu(L("Delete", "Supprimer")) {
                    ForEach(noms, id: \.self) { p in Button(p, role: .destructive) { store.supprimer(p, pour: noeud) } }
                }
            }
        } label: {
            Image(systemName: "slider.horizontal.below.square.and.square.filled")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("Presets", "Préréglages"))
        .accessibilityLabel(L("Presets", "Préréglages"))
        .alert(L("Save as .aupreset", "Enregistrer en .aupreset"), isPresented: $exporter) {
            TextField(L("Name", "Nom"), text: $nom)
            Button(L("Save", "Enregistrer")) {
                let n = nom.trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty else { return }
                do {
                    let u = try HoteAU.shared.enregistrerPreset(noeud, nom: n)
                    NSWorkspace.shared.activateFileViewerSelecting([u])
                } catch { erreur = "\(error)" }
            }
            .keyboardShortcut(.defaultAction)
            Button(L("Cancel", "Annuler"), role: .cancel) {}
        } message: {
            Text(L("Saved in Library › Audio › Presets, where Logic, GarageBand and MainStage find it too.",
                   "Enregistré dans Bibliothèque › Audio › Presets, où Logic, GarageBand et MainStage le trouvent aussi."))
        }
        .alert(L("Preset", "Préréglage"), isPresented: Binding(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(erreur ?? "") }
        .alert(L("Save Preset", "Enregistrer un préréglage"), isPresented: $nomer) {
            TextField(L("Name", "Nom"), text: $nom)
            Button(L("Save", "Enregistrer")) {
                let n = nom.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { store.enregistrer(n, depuis: noeud) }
            }
            .keyboardShortcut(.defaultAction)
            Button(L("Cancel", "Annuler"), role: .cancel) {}
        } message: {
            Text(L("The current settings of “\(noeud.nom)”, to reuse on any module of this kind.",
                   "Les réglages actuels de « \(noeud.nom) », à reprendre sur tout module de ce type."))
        }
    }
}

/// Plusieurs modules sélectionnés (lasso ou Maj + clic).
private struct SelectionMultiple: View {
    @Bindable private var session = Session.shared

    var body: some View {
        let noeuds = session.graphe.noeuds.filter { session.selectionnes.contains($0.id) }
        VStack(alignment: .leading, spacing: 14) {
            Text(L("\(noeuds.count) modules selected", "\(noeuds.count) modules sélectionnés"))
                .font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: 6) {
                ForEach(noeuds) { n in
                    HStack(spacing: 8) {
                        Icone(type: n.type, taille: 20)
                        Text(n.nom).font(.callout)
                        Spacer(minLength: 0)
                    }
                }
            }
            Text(L("Drag one of them to move the group. Shift-click adds or removes a module.",
                   "Glisse l'un d'eux pour déplacer le groupe. Maj + clic ajoute ou retire un module."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Button(role: .destructive) { session.supprimerSelection() } label: {
                Label(L("Delete \(noeuds.count) modules", "Supprimer \(noeuds.count) modules"), systemImage: "trash")
            }
            .buttonStyle(.borderless)
        }
    }
}

/// Quand aucun module n'est sélectionné : chemins du signal, problèmes
/// détectés et mesures, plutôt qu'un espace vide.
private struct ApercuSession: View {
    @Bindable private var session = Session.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Session").font(.title3.weight(.semibold))
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(session.enMarche ? Color.green : Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
                    Text(session.enMarche ? L("Running", "En marche") : L("Stopped", "Arrêté")).font(.caption).foregroundStyle(.secondary)
                }
            }

            Toggle(L("Start this profile when Eko opens", "Démarrer ce profil à l'ouverture d'Eko"),
                   isOn: Binding(get: { session.graphe.automatismes.demarrageAuto },
                                 set: { v in session.modifierAutomatismes { $0.demarrageAuto = v } }))
                .toggleStyle(.switch).controlSize(.small)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L("Sample rate", "Fréquence"))
                    Spacer()
                    Picker(L("Sample rate", "Fréquence"), selection: Binding(get: { session.graphe.frequence }, set: { session.changerFrequence($0) })) {
                        Text(L("Each device's own", "Celle des cartes")).tag(0.0)
                        Divider()
                        ForEach([44_100.0, 48_000, 88_200, 96_000], id: \.self) { f in
                            Text(String(format: "%g kHz", locale: .interface, f / 1000)).tag(f)
                        }
                    }
                    .labelsHidden().fixedSize()
                }
                Text(session.graphe.frequence > 0
                     ? L("The devices of this profile switch to this rate while it runs, then get theirs back.",
                         "Les cartes de ce profil passent à cette fréquence pendant la session, puis reprennent la leur.")
                     : L("Each chain runs at the rate of its source device.", "Chaque chaîne tourne à la fréquence de sa carte source."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            let problemes = session.problemes
            if !problemes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("To check", "À vérifier")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    ForEach(problemes) { p in
                        Button {
                            if let id = p.noeud { session.selection = id }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                                Text(p.texte).font(.callout).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(p.noeud == nil)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(L("Signal path", "Chemin du signal")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                let chemins = session.chemins
                if chemins.isEmpty {
                    Text(L("Drag a source from the library.", "Glisse une source depuis la bibliothèque."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(Array(chemins.enumerated()), id: \.offset) { _, chemin in
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(chemin.enumerated()), id: \.offset) { _, ligne in
                            Button { session.selection = ligne.noeud.id } label: {
                                HStack(spacing: 6) {
                                    if ligne.profondeur > 0 {
                                        Image(systemName: "arrow.turn.down.right").font(.caption2).foregroundStyle(.tertiary)
                                    }
                                    Icone(type: ligne.noeud.type, taille: 18)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(ligne.noeud.nom).font(.callout)
                                        Text(ligne.noeud.resume).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    if session.enMarche && session.actifs.contains(ligne.noeud.id) {
                                        NiveauBarre(niveau: session.niveaux[ligne.noeud.id] ?? 0).frame(width: 40)
                                    }
                                }
                                // 14 points de retrait par niveau de profondeur.
                                .padding(.leading, CGFloat(max(0, ligne.profondeur - 1)) * 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 3)
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            if session.enMarche {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow { Text(L("Latency", "Latence")).foregroundStyle(.secondary); Text(String(format: "%.0f ms", locale: .interface, session.latenceMs)).monospacedDigit() }
                    GridRow { Text(L("Buffer", "Tampon")).foregroundStyle(.secondary); Text(String(format: "%.0f ms", locale: .interface, session.tamponMs)).monospacedDigit() }
                    GridRow { Text(L("Dropouts", "Coupures")).foregroundStyle(.secondary); Text("\(session.coupures)").monospacedDigit() }
                }
                .font(.callout)
            }

            Champ(titre: L("Mac output", "Sortie du Mac")) { Text(session.sortieMacNom).font(.callout) }

            Text(L("Tips: drag from a module's right dot to connect, grab the left dot to replug. Hold the right button and draw through cables to cut them. Hold the left button in empty space to select several modules. Pinch or ⌘ + scroll to zoom.",
                   "Astuces : tire depuis le rond de droite d'un module pour relier, saisis le rond de gauche pour rebrancher. Maintiens le bouton droit et trace à travers des câbles pour les couper. Maintiens le bouton gauche dans le vide pour sélectionner plusieurs modules. Pince ou ⌘ + molette pour zoomer."))
                .font(.caption).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Choix de l'app d'un module : une app de la liste, ou le Finder. Le
/// Finder s'ouvre au choix de sa ligne ; annulé, l'app d'avant reste.
private func lienApp(_ id: UUID, fenetre: Bool) -> Binding<String> {
    let session = Session.shared
    return Binding(get: { session.graphe.noeud(id)?.reglages.appBundle ?? "" },
                   set: { b in
                       if b == ChoixApp.finder {
                           // Après la fermeture du menu, pas pendant.
                           DispatchQueue.main.async {
                               if let a = ChoixApp.depuisFinder(fenetre: fenetre) {
                                   session.modifier(id) { $0.appBundle = a.bundle; $0.appNom = a.nom }
                               }
                           }
                       } else {
                           let nom = ChoixApp.nom(b)
                           session.modifier(id) { $0.appBundle = b; $0.appNom = nom }
                       }
                   })
}

struct ReglagesModule: View {
    let noeud: Noeud
    /// Réglages tenus ailleurs que dans le graphe (l'éditeur, 28/10) : les
    /// contrôles lisent et écrivent là, et la session n'est pas touchée.
    var local: Binding<Reglages>? = nil
    private let session = Session.shared

    /// Les réglages en cours : ceux du graphe, ou les locaux.
    private var courant: Reglages? { local?.wrappedValue ?? session.graphe.noeud(noeud.id)?.reglages }

    private func changer(_ f: (inout Reglages) -> Void) {
        if let local { var r = local.wrappedValue; f(&r); local.wrappedValue = r } else { session.modifier(noeud.id, f) }
    }

    /// Liaison entre un réglage et un contrôle : lecture dans le graphe,
    /// écriture via la session (appliquée en direct si le son passe).
    private func lien<V>(_ chemin: WritableKeyPath<Reglages, V>) -> Binding<V> {
        Binding(get: { courant?[keyPath: chemin] ?? noeud.reglages[keyPath: chemin] },
                set: { v in changer { $0[keyPath: chemin] = v } })
    }

    private func nombre(_ v: Double, _ d: Int, _ unite: String) -> String {
        String(format: "%.\(d)f", locale: .interface, v) + unite
    }

    var body: some View {
        let r = local?.wrappedValue ?? noeud.reglages
        VStack(alignment: .leading, spacing: 16) {
            switch noeud.type {
            case .entree:
                Champ(titre: L("Audio device", "Carte son")) {
                    Picker(L("Audio device", "Carte son"), selection: lien(\.peripheriqueUID)) {
                        if r.peripheriqueUID.isEmpty { Text(L("Choose a device…", "Choisir une carte…")).tag("") }
                        ForEach(session.choixCartes(sortie: false)) { Text($0.nom).tag($0.uid) }
                    }.labelsHidden()
                }
                InfosCarte(uid: r.peripheriqueUID, sortie: false)
                // Micro Bluetooth (14/11) : qualité téléphone, solution en un clic.
                if let p = Peripheriques.resoudre(r.peripheriqueUID, sortie: false), Peripheriques.estBluetooth(p) {
                    Text(L("A Bluetooth microphone switches the headphones to phone quality (mono, 16 to 24 kHz), for listening too.",
                           "Un micro Bluetooth fait passer le casque en qualité téléphone (mono, 16 à 24 kHz), pour l'écoute aussi."))
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    if let m = Peripheriques.microIntegre() {
                        Button(L("Use “\(Peripheriques.nom(m))”", "Prendre « \(Peripheriques.nom(m)) »")) {
                            changer { $0.peripheriqueUID = Peripheriques.uid(m) }
                        }
                    }
                }
                if let p = Peripheriques.resoudre(r.peripheriqueUID, sortie: false), !Peripheriques.estVirtuelle(p) {
                    Toggle(L("Echo cancellation", "Annulation d'écho"), isOn: lien(\.annulationEcho)).toggleStyle(.switch).controlSize(.small)
                    if r.annulationEcho {
                        Toggle(L("Only when needed", "Seulement quand il faut"), isOn: lien(\.annulationAuto)).toggleStyle(.switch).controlSize(.small)
                        Text(L("On: natural voice at low volume, cancellation from 35 % of the Mac's speaker volume or as soon as feedback starts. Off: always on.",
                               "Allumé : voix naturelle à volume bas, annulation dès 35 % du volume des haut-parleurs du Mac ou dès qu'un larsen naît. Éteint : toujours active."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(L("For the Mac's own speakers: macOS removes from the microphone what the speakers play, so no feedback even loud. Your voice level is not touched; the voice sounds a little like a call. Leave it off with headphones.",
                           "Pour les haut-parleurs du Mac : macOS efface du micro ce que jouent les haut-parleurs, donc pas de larsen même fort. Le niveau de ta voix n'est pas touché ; la voix sonne un peu comme un appel. Laisse-le éteint au casque."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if ChoixDisposition.estEnki(r.peripheriqueUID) { ChoixDisposition() }
                Text(L("To capture the sound of apps, the Mac output must point to this device (Eko or BlackHole). Eko can switch it for you when starting.", "Pour capter le son des apps, la sortie du Mac doit pointer vers cette carte (Eko ou BlackHole). Eko peut la basculer pour toi au démarrage."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .sortie:
                if let a = session.anomalie(noeud.id) { AlerteProtection(anomalie: a) }
                Champ(titre: L("Audio device", "Carte son")) {
                    Picker(L("Audio device", "Carte son"), selection: lien(\.peripheriqueUID)) {
                        ForEach(session.choixCartes(sortie: true)) { Text($0.nom).tag($0.uid) }
                    }.labelsHidden()
                }
                InfosCarte(uid: r.peripheriqueUID, sortie: true)
                Toggle(L("Direct monitoring", "Écoute directe"), isOn: lien(\.ecouteDirecte)).toggleStyle(.switch).controlSize(.small)
                Text(session.enMarche && r.ecouteDirecte && session.latenceDirecteMs > 0
                     ? L("Hear yourself without echo: about \(Int(session.latenceDirecteMs.rounded())) ms from the mic to this output.",
                         "Pour t'entendre sans écho : environ \(Int(session.latenceDirecteMs.rounded())) ms du micro à cette sortie.")
                     : L("For your headphones: tiny device buffers, to hear yourself without echo (about 48 ms otherwise). Uses more of the Mac; leave it off for the stream output.",
                         "Pour ton casque : très petits tampons de carte, pour t'entendre sans écho (environ 48 ms sinon). Demande plus au Mac : laisse-le éteint sur la sortie du stream."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                // Carte à plus de 2 canaux (29/10) : sur quelle paire jouer.
                if let carte = Peripheriques.resoudre(r.peripheriqueUID, sortie: true) {
                    let nb = Peripheriques.canaux(carte, sortie: true)
                    if nb > 2 {
                        Champ(titre: L("Device channels", "Canaux de la carte")) {
                            Picker(L("Device channels", "Canaux de la carte"), selection: lien(\.paireSortie)) {
                                Text(L("macOS stereo pair", "Paire stéréo de macOS")).tag(0)
                                ForEach(Array(stride(from: 1, to: nb, by: 2)), id: \.self) { k in
                                    Text(L("Channels \(k) and \(k + 1)", "Canaux \(k) et \(k + 1)")).tag(k)
                                }
                            }.labelsHidden()
                        }
                    }
                }
                if let carte = Peripheriques.resoudre(r.peripheriqueUID, sortie: true), carte != Peripheriques.trouver(uid: Pilote.uid) {
                    VolumeDeLaCarte(carte: carte)
                }
                HautParleursVue(source: r.sourceHP, actifs: r.hpActifs, gains: r.hpGains,
                                canaux: Peripheriques.resoudre(r.peripheriqueUID, sortie: true).map { Peripheriques.canaux($0, sortie: true) } ?? 2) { changement in
                    changer(changement)
                }
                DecalageVue(noeud: noeud)
                SynchroVue(noeud: noeud)
            case .application:
                Champ(titre: L("App", "App")) {
                    Picker(L("App", "App"), selection: lienApp(noeud.id, fenetre: false)) {
                        if r.appBundle.isEmpty { Text(L("Choose…", "Choisir…")).tag("") }
                        if !r.appBundle.isEmpty && !ListeApps.shared.contient(r.appBundle) && SourceSpeciale.depuis(r.appBundle) == nil {
                            Text(r.appNom + " " + L("(closed)", "(fermée)")).tag(r.appBundle)
                        }
                        ForEach(ListeApps.shared.apps, id: \.app.bundle) { e in
                            Text(e.joue ? e.app.nom + "  " + L("(playing)", "(joue du son)") : e.app.nom).tag(e.app.bundle)
                        }
                        Divider()
                        Section(L("System sounds", "Sons du système")) {
                            ForEach(SourceSpeciale.allCases) { Text($0.nom).tag($0.rawValue) }
                        }
                        Divider()
                        Text(ChoixApp.titreFinder).tag(ChoixApp.finder)
                    }.labelsHidden()
                }
                Toggle(L("Mute the app's own sound", "Couper le son d'origine de l'app"), isOn: lien(\.couperOriginal)).toggleStyle(.switch).controlSize(.small)
                Text(L("Only the sound that goes through Eko is heard, not both at once. macOS shows the purple dot while an app is captured.",
                       "Seul le son passé par Eko s'entend, pas les deux à la fois. macOS affiche le rond violet tant qu'une app est captée."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .systeme:
                Toggle(L("Mute the Mac's direct sound", "Couper le son direct du Mac"), isOn: lien(\.couperOriginal)).toggleStyle(.switch).controlSize(.small)
                AppsExclues(noeud: noeud)
                Text(L("Captures every app except Eko itself. No virtual device and no change to the Mac output. macOS shows the purple dot during capture.",
                       "Capte toutes les apps sauf Eko lui-même. Pas de carte virtuelle, pas de changement de la sortie du Mac. macOS affiche le rond violet pendant la capture."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .tonalite:
                Curseur(titre: L("Frequency", "Fréquence"), valeur: lien(\.tonaliteHz), plage: 20...20000, logarithmique: true,
                        texte: nombre(r.tonaliteHz, 0, " Hz"))
                Curseur(titre: L("Level", "Niveau"), valeur: lien(\.tonaliteDB), plage: -60...0, texte: nombre(r.tonaliteDB, 0, " dB"))
            case .volume:
                Curseur(titre: "Gain", valeur: lien(\.gainDB), plage: r.overdrive ? -40...24 : -40...12, texte: nombre(r.gainDB, 1, " dB"))
                Toggle(L("Mute", "Couper le son"), isOn: lien(\.muet)).toggleStyle(.switch).controlSize(.small)
                Toggle("Overdrive", isOn: lien(\.overdrive)).toggleStyle(.switch).controlSize(.small)
                Text(L("Push the sound up to +24 dB: a limiter that looks 5 ms ahead keeps it under -1 dBFS, without distortion from clipping.",
                       "Pousse le son jusqu'à +24 dB : un limiteur qui voit 5 ms en avance le garde sous -1 dBFS, sans la distorsion d'un écrêtage."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .balance:
                Curseur(titre: "Position", valeur: lien(\.balance), plage: -1...1,
                        texte: r.balance == 0 ? L("Center", "Centre") : (r.balance < 0 ? L("Left \(Int(-r.balance * 100)) %", "Gauche \(Int(-r.balance * 100)) %") : L("Right \(Int(r.balance * 100)) %", "Droite \(Int(r.balance * 100)) %")))
                Button(L("Center", "Centrer")) { changer { $0.balance = 0 } }.controlSize(.small)
            case .surround:
                ReglagesCanauxFilm(noeud: noeud)
            case .voixNette:
                Curseur(titre: L("Strength", "Intensité"), valeur: lien(\.voixNetteIntensite), plage: 0...1, texte: "\(Int(r.voixNetteIntensite * 100)) %")
                Text(L("macOS's learned model keeps the voice and removes the rest: fan, keyboard, street, music. Made for a microphone; on music it removes the instruments too.",
                       "Le modèle appris de macOS garde la voix et retire le reste : ventilateur, clavier, rue, musique. Fait pour un micro ; sur de la musique, il retire aussi les instruments."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .spatialCasque:
                Curseur(titre: L("Room", "Pièce"), valeur: lien(\.spatialPiece), plage: 0...1, texte: "\(Int(r.spatialPiece * 100)) %")
                Text(L("Each channel becomes a speaker placed around your head: front at 30°, rear at 110° (5.1) or 135° (7.1), sides at 90°, height speakers 45° up. Put a To Surround module before it to place a stereo sound around you. For headphones only: on speakers the effect is lost.",
                       "Chaque canal devient une enceinte placée autour de ta tête : l'avant à 30°, l'arrière à 110° (5.1) ou 135° (7.1), les côtés à 90°, celles en hauteur 45° au-dessus. Mets un module Vers surround avant lui pour placer un son stéréo autour de toi. Seulement au casque : sur des enceintes, l'effet se perd."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .versSurround:
                Curseur(titre: L("Voice to the center", "Voix au centre"), valeur: lien(\.upmixCentre), plage: 0...1,
                        texte: "\(Int(r.upmixCentre * 100)) %")
                Curseur(titre: L("Ambience to the rear", "Ambiance à l'arrière"), valeur: lien(\.upmixAmbiance), plage: 0...1,
                        texte: "\(Int(r.upmixAmbiance * 100)) %")
                Text(L("The stereo goes through unchanged. Follow this module with Surround modules: each one sends the channels you pick (center, rear, sides, subwoofer) to an output.",
                       "La stéréo traverse le module sans changer. Mets ensuite des modules Surround : chacun envoie les canaux choisis (centre, arrière, côtés, basses) vers une sortie."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .canaux:
                Champ(titre: "Mode") {
                    Picker("Mode", selection: lien(\.modeCanaux)) {
                        ForEach(ModeCanaux.allCases) { Text($0.nom).tag($0) }
                    }.labelsHidden().pickerStyle(.radioGroup)
                }
            case .egaliseur:
                EgaliseurVue(bandes: lien(\.bandesDB))
                Button(L("Flatten", "Remettre à plat")) { changer { $0.bandesDB = Array(repeating: 0, count: 10) } }
                    .controlSize(.small)
            case .filtre:
                Champ(titre: "Type") {
                    Picker("Type", selection: lien(\.typeFiltre)) {
                        ForEach(TypeFiltre.allCases) { Text($0.nom).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                Curseur(titre: L("Cutoff frequency", "Fréquence de coupure"), valeur: lien(\.frequenceFiltre), plage: 20...20000, logarithmique: true,
                        texte: nombre(r.frequenceFiltre, 0, " Hz"))
            case .compresseur:
                Curseur(titre: L("Threshold", "Seuil"), valeur: lien(\.seuilDB), plage: -60...0, texte: nombre(r.seuilDB, 0, " dB"))
                Curseur(titre: L("Ratio", "Taux"), valeur: lien(\.ratio), plage: 1...20, texte: nombre(r.ratio, 1, ":1"))
                Curseur(titre: L("Attack", "Attaque"), valeur: lien(\.attaqueMs), plage: 0.1...100, logarithmique: true, texte: nombre(r.attaqueMs, 1, " ms"))
                Curseur(titre: L("Release", "Relâchement"), valeur: lien(\.relacheMs), plage: 10...1000, logarithmique: true, texte: nombre(r.relacheMs, 0, " ms"))
                Curseur(titre: L("Makeup gain", "Compensation"), valeur: lien(\.compensationDB), plage: 0...24, texte: nombre(r.compensationDB, 1, " dB"))
            case .tableSons:
                ReglagesTableSons(noeud: noeud)
            case .porte:
                Button {
                    session.apprendreSilence(noeud.id)
                } label: {
                    Label(session.porteEnApprentissage == noeud.id ? L("Listening… stay silent", "J'écoute… reste silencieux")
                                                                    : L("Set from silence (3 s)", "Régler d'après le silence (3 s)"),
                          systemImage: "waveform.badge.magnifyingglass")
                }
                .disabled(!session.enMarche || session.porteEnApprentissage != nil)
                .help(L("Start the session, stay silent and don't type for 3 s: the threshold is set 6 dB above the loudest noise heard.",
                        "Démarre la session, ne parle pas et ne tape pas pendant 3 s : le seuil est posé 6 dB au-dessus du bruit le plus fort entendu."))
                Curseur(titre: L("Opens above", "S'ouvre au-dessus de"), valeur: lien(\.porteSeuilDB), plage: -80...0, texte: nombre(r.porteSeuilDB, 0, " dB"))
                Curseur(titre: L("Closed: lowers by", "Fermée : baisse de"), valeur: lien(\.portePlageDB), plage: 3...80, texte: nombre(r.portePlageDB, 0, " dB"))
                Curseur(titre: L("Hold", "Maintien"), valeur: lien(\.porteMaintienMs), plage: 0...1000, texte: nombre(r.porteMaintienMs, 0, " ms"))
                Curseur(titre: L("Release", "Fermeture"), valeur: lien(\.porteRelacheMs), plage: 10...1000, logarithmique: true, texte: nombre(r.porteRelacheMs, 0, " ms"))
                Text(L("Only sound louder than the threshold passes: -80 dB lets everything through, -20 dB only a close voice. On the block's gauge, the white line is the threshold: your voice should cross it (green), the keyboard stay below (grey). A smaller “lowers by” (10 to 20 dB) sounds more natural than full silence.",
                       "Seul le son plus fort que le seuil passe : -80 dB laisse tout passer, -20 dB ne laisse passer qu'une voix proche. Sur la jauge du bloc, le trait blanc est le seuil : la voix doit le dépasser (vert), le clavier rester en dessous (gris). Une baisse plus faible (10 à 20 dB) sonne plus naturel qu'un silence complet."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .deesseur:
                Curseur(titre: L("Frequency", "Fréquence"), valeur: lien(\.deesFrequence), plage: 3000...12000, logarithmique: true, texte: nombre(r.deesFrequence, 0, " Hz"))
                Curseur(titre: L("Threshold", "Seuil"), valeur: lien(\.deesSeuilDB), plage: -60...0, texte: nombre(r.deesSeuilDB, 0, " dB"))
                Curseur(titre: L("At most", "Au plus"), valeur: lien(\.deesReductionDB), plage: 1...24, texte: nombre(r.deesReductionDB, 0, " dB"))
                Text(L("Only the band above the frequency is lowered, and only while an “s” whistles. 5 to 7 kHz suits most voices.",
                       "Seule la bande au-dessus de la fréquence est baissée, et seulement quand un « s » siffle. 5 à 7 kHz convient à la plupart des voix."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .loudness:
                Champ(titre: L("Target", "Cible")) {
                    Picker(L("Target", "Cible"), selection: lien(\.loudnessCible)) {
                        Text(L("−14 LUFS · YouTube, Spotify", "−14 LUFS · YouTube, Spotify")).tag(-14.0)
                        Text(L("−16 LUFS · Apple Podcasts", "−16 LUFS · Apple Podcasts")).tag(-16.0)
                        Text(L("−23 LUFS · TV (EBU R128)", "−23 LUFS · télé (EBU R128)")).tag(-23.0)
                    }.labelsHidden()
                }
                Button(L("Reset Integrated", "Remettre l'intégrée à zéro")) { Session.shared.remettreLoudness(noeud.id) }
                Text(L("Big number: last 3 s. M: last 0.4 s. I: since the start or the last reset. Green within 1 LU of the target, orange above.",
                       "Grand chiffre : 3 dernières secondes. M : 0,4 dernière seconde. I : depuis le début ou la dernière remise à zéro. Vert à 1 LU de la cible, orange au-dessus."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .limiteur:
                Curseur(titre: L("Ceiling", "Plafond"), valeur: lien(\.plafondDB), plage: -24...0, texte: nombre(r.plafondDB, 1, " dB"))
                Text(L("The sound never goes above this level.", "Le son ne dépasse jamais ce niveau.")).font(.caption).foregroundStyle(.secondary)
            case .delai:
                Curseur(titre: L("Delay", "Retard"), valeur: lien(\.delaiMs), plage: 0...2000, texte: nombre(r.delaiMs, 0, " ms"))
                Stepper(L("Adjust in 1 ms steps", "Ajuster par pas de 1 ms"), value: lien(\.delaiMs), in: 0...2000, step: 1).font(.callout)
                Text(L("Use it to align a speaker that lags behind, a Bluetooth one for example.", "Sert à caler une enceinte en retard, une enceinte Bluetooth par exemple."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .gravesAigus:
                Curseur(titre: L("Bass (100 Hz)", "Graves (100 Hz)"), valeur: lien(\.gravesDB), plage: -12...12, texte: nombre(r.gravesDB, 1, " dB"))
                Curseur(titre: L("Treble (10 kHz)", "Aigus (10 kHz)"), valeur: lien(\.aigusDB), plage: -12...12, texte: nombre(r.aigusDB, 1, " dB"))
                Button(L("Flatten", "Remettre à plat")) { changer { $0.gravesDB = 0; $0.aigusDB = 0 } }.controlSize(.small)
            case .panoramique:
                Curseur(titre: "Position", valeur: lien(\.pan), plage: -1...1,
                        texte: r.pan == 0 ? L("Center", "Centre") : (r.pan < 0 ? L("Left \(Int(-r.pan * 100)) %", "Gauche \(Int(-r.pan * 100)) %") : L("Right \(Int(r.pan * 100)) %", "Droite \(Int(r.pan * 100)) %")))
                Text(L("The sound is summed to mono, then placed. Unlike Balance, nothing is lost: a sound only on the left can be sent to the right.",
                       "Le son est ramené en mono, puis placé. Contrairement à la Balance, rien ne se perd : un son seul à gauche peut partir à droite."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .stereo:
                Curseur(titre: L("Width", "Largeur"), valeur: lien(\.largeur), plage: 0...2, texte: "\(Int((r.largeur * 100).rounded())) %")
                Curseur(titre: L("Enrich mono", "Enrichir le mono"), valeur: lien(\.enrichirMono), plage: 0...1, texte: "\(Int((r.enrichirMono * 100).rounded())) %")
                Text(L("0 % is mono, 100 % leaves the sound as it is, 200 % doubles the width. Enrich mono adds width to a mono source; summed back to mono, the sound stays exactly the same.",
                       "0 % donne du mono, 100 % laisse le son tel quel, 200 % double la largeur. Enrichir le mono donne de l'ampleur à une source mono ; repassé en mono, le son reste exactement le même."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .boost:
                Curseur(titre: L("Target level", "Niveau visé"), valeur: lien(\.boostCibleDB), plage: -40...(-6), texte: nombre(r.boostCibleDB, 0, " dBFS"))
                Curseur(titre: L("Maximum boost", "Remontée maximale"), valeur: lien(\.boostMaxDB), plage: 0...30, texte: "+" + nombre(r.boostMaxDB, 0, " dB"))
                Text(L("Quiet passages are raised toward the target, loud ones are left alone. Peaks never go above -1 dBFS.",
                       "Les passages faibles remontent vers la cible, les forts ne sont pas touchés. Les crêtes ne dépassent jamais -1 dBFS."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .antiRonflement:
                Champ(titre: L("Mains frequency", "Fréquence du secteur")) {
                    Picker(L("Mains frequency", "Fréquence du secteur"), selection: lien(\.secteurHz)) {
                        Text(L("50 Hz (Europe, Asia, Africa)", "50 Hz (Europe, Asie, Afrique)")).tag(50.0)
                        Text(L("60 Hz (Americas)", "60 Hz (Amériques)")).tag(60.0)
                    }.labelsHidden()
                }
                Stepper(L("Harmonics: \(r.harmoniques)", "Harmoniques : \(r.harmoniques)"), value: lien(\.harmoniques), in: 1...8).font(.callout)
                Text(L("Each harmonic is a very narrow notch (1.7 Hz wide at 50 Hz): the rest of the sound is untouched.",
                       "Chaque harmonique est un creux très étroit (1,7 Hz de large à 50 Hz) : le reste du son n'est pas touché."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .egaliseurParam:
                ForEach(r.bandesParam.indices, id: \.self) { i in
                    BandeVue(numero: i + 1, bande: Binding(get: { courant?.bandesParam[i] ?? r.bandesParam[i] },
                                                           set: { b in changer { $0.bandesParam[i] = b } }))
                }
                Button(L("Flatten", "Remettre à plat")) { changer { for i in $0.bandesParam.indices { $0.bandesParam[i].gainDB = 0 } } }
                    .controlSize(.small)
            case .declick:
                Curseur(titre: L("Threshold", "Seuil"), valeur: lien(\.declickSeuil), plage: 4...30, texte: nombre(r.declickSeuil, 0, "×"))
                Text(L("A jump this many times stronger than the recent average is a click. Lower catches more. The sound is delayed by 1.3 ms.",
                       "Un saut autant de fois plus fort que la moyenne récente est un clic. Plus bas, il en attrape plus. Le son est retardé de 1,3 ms."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .denoise:
                Curseur(titre: L("Noise reduction", "Baisse du bruit"), valeur: lien(\.denoiseDB), plage: 0...24, texte: nombre(r.denoiseDB, 0, " dB"))
                BruitAppris(noeud: noeud, r: courant ?? r, editeur: local != nil) { p, fe in
                    changer { $0.denoiseProfil = p; $0.denoiseProfilFe = fe }
                }
                Text(L("Steady noise only: fans, hiss, hum. The sound is delayed by 21 ms.",
                       "Bruit régulier seulement : ventilateur, souffle, ronronnement. Le son est retardé de 21 ms."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .fir:
                Champ(titre: L("Impulse response", "Réponse impulsionnelle")) {
                    Text(r.firChemin.isEmpty ? L("None", "Aucune") : URL(fileURLWithPath: r.firChemin).lastPathComponent).textSelection(.enabled)
                }
                Button(L("Choose a file…", "Choisir un fichier…")) {
                    let p = NSOpenPanel(); p.allowedContentTypes = [.audio]
                    if p.runModal() == .OK, let u = p.url { changer { $0.firChemin = u.path } }
                }.controlSize(.small)
                Curseur(titre: L("Mix", "Mélange"), valeur: lien(\.firMelange), plage: 0...1, texte: "\(Int((r.firMelange * 100).rounded())) %")
                Curseur(titre: "Gain", valeur: lien(\.firGainDB), plage: -24...12, texte: nombre(r.firGainDB, 1, " dB"))
                Text(L("Up to 10 s of response, mono or stereo. The sound is delayed by 11 ms.",
                       "Jusqu'à 10 s de réponse, mono ou stéréo. Le son est retardé de 11 ms."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .diffusion:
                ReglagesDiffusion(noeud: noeud)
            case .transcription:
                Champ(titre: L("Engine", "Moteur")) {
                    Picker(L("Engine", "Moteur"), selection: lien(\.moteurTranscription)) {
                        ForEach(MoteurTranscription.allCases) { Text($0.nom).tag($0) }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                if r.moteurTranscription == .qwen {
                    ChoixModeleQwen(choisi: lien(\.modeleQwen))
                }
                if r.moteurTranscription == .whisper {
                    #if canImport(WhisperKit)
                    ChoixModeleWhisper(choisi: lien(\.modeleWhisper))
                    #else
                    Text(L("Whisper is not included in this build yet.", "Whisper n'est pas encore inclus dans cette version."))
                        .font(.caption).foregroundStyle(.orange)
                    #endif
                }
                Champ(titre: L("Language", "Langue")) {
                    // Toutes les langues de macOS ; l'ancien choix (6 langues)
                    // se retrouve sous son identifiant.
                    Picker(L("Language", "Langue"), selection: Binding(
                        get: {
                            let r = courant ?? r
                            return !r.langueID.isEmpty ? r.langueID : (r.langueTranscription == .auto ? "" : r.langueTranscription.locale.identifier)
                        },
                        set: { v in changer { $0.langueID = v; $0.langueTranscription = .auto } })) {
                        Text(LangueTranscription.auto.nom).tag("")
                        Divider()
                        ForEach(Transcriptions.shared.langues, id: \.self) { Text(Transcriptions.nomLangue($0)).tag($0) }
                    }.labelsHidden()
                    .task { await Transcriptions.shared.chargerLangues() }
                }
                if let t = session.visuels[noeud.id]?.texte, !t.isEmpty {
                    ScrollView {
                        Text(t).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .defilementFin()
                    .frame(maxHeight: 220)
                }
                DossierTranscription(noeud: noeud)
            case .timeShift:
                Text(L("Keeps the last 5 minutes. Pause stops the sound while the live goes on; play resumes where you paused. The block buttons go back or forward 10 s, or return to live.",
                       "Garde les 5 dernières minutes. La pause arrête le son pendant que le direct continue ; la lecture reprend là où tu t'es arrêté. Les boutons du bloc reculent ou avancent de 10 s, ou reviennent au direct."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .vst3:
                ReglagesVST3(noeud: noeud)
            case .audioUnit:
                if let au = r.au {
                    Champ(titre: L("Plug-in", "Plugin")) { Text("\(au.nom) · \(au.marque)").textSelection(.enabled) }
                }
                Button { HoteAU.shared.ouvrirInterface(noeud) } label: {
                    Label(L("Open interface", "Ouvrir l'interface"), systemImage: "macwindow")
                }
                .controlSize(.regular)
                ParametresAU(noeud: noeud)
            case .mixeur:
                ForEach(0..<Mixeur.voies, id: \.self) { k in
                    VoieMixeur(noeud: noeud, k: k, r: r)
                }
                Text(L("Connect up to five sources to the dots on the left of the block. S: solo (several add up). Arrow: fade the input out or back in, in 0.5 s (2 s with Shift).",
                       "Branche jusqu'à cinq sources sur les ronds à gauche du bloc. S : solo (plusieurs s'additionnent). Flèche : baisser ou remonter l'entrée en fondu, en 0,5 s (2 s avec Maj)."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .selecteur:
                Champ(titre: L("Active input", "Entrée active")) {
                    Picker(L("Active input", "Entrée active"), selection: lien(\.entreeChoisie)) {
                        ForEach(0..<4, id: \.self) { Text("\($0 + 1)").tag($0) }
                    }.labelsHidden().pickerStyle(.segmented)
                }
                Text(L("Switching makes a 20 ms crossfade: instant to the ear, no click.", "Le changement fait un fondu de 20 ms : instantané à l'oreille, sans clic."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .ducking:
                Curseur(titre: L("Voice threshold", "Seuil de la voix"), valeur: lien(\.duckSeuilDB), plage: -60...0, texte: nombre(r.duckSeuilDB, 0, " dBFS"))
                Curseur(titre: L("Music lowered by", "Musique baissée de"), valeur: Binding(get: { -(courant?.duckProfondeurDB ?? 15) },
                                                                                          set: { v in changer { $0.duckProfondeurDB = -v } }),
                        plage: 0...40, texte: nombre(-r.duckProfondeurDB, 0, " dB"))
                Curseur(titre: L("Release", "Relâchement"), valeur: lien(\.duckRelacheMs), plage: 100...3000, logarithmique: true, texte: nombre(r.duckRelacheMs, 0, " ms"))
                Toggle(L("Also play the voice", "Faire entendre la voix aussi"), isOn: lien(\.duckMelanger)).toggleStyle(.switch).controlSize(.small)
                Text(L("Dot 1: the music. Dot 2: the voice. When the voice goes above the threshold, the music goes down in 50 ms, and comes back after the release time.",
                       "Rond 1 : la musique. Rond 2 : la voix. Quand la voix dépasse le seuil, la musique baisse en 50 ms, et remonte après le temps de relâchement."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .vu:
                Text(L("0 VU is -18 dBFS RMS, the EBU alignment of digital studios. The needle reaches 99 % of its travel in 300 ms, like a real VU meter.",
                       "0 VU correspond à -18 dBFS efficaces, l'alignement EBU des studios numériques. L'aiguille atteint 99 % de sa course en 300 ms, comme un vrai VU-mètre."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .vumetre:
                VumetreVue(niveau: session.niveaux[noeud.id] ?? 0, enMarche: session.enMarche)
            case .enregistreur:
                Champ(titre: "Format") {
                    Picker("Format", selection: lien(\.formatEnregistrement)) {
                        ForEach(FormatFichier.allCases) { Text($0.nom).tag($0) }
                    }.labelsHidden()
                }
                if r.formatEnregistrement == .mp3 {
                    Champ(titre: L("Quality", "Qualité")) {
                        Picker(L("Quality", "Qualité"), selection: lien(\.qualiteMP3)) {
                            ForEach(QualiteMP3.allCases) { Text($0.nom).tag($0) }
                        }.labelsHidden()
                    }
                }
                if r.formatEnregistrement == .wav || r.formatEnregistrement == .aiff {
                    Champ(titre: L("Bit depth", "Résolution")) {
                        Picker(L("Bit depth", "Résolution"), selection: lien(\.bitsEnregistrement)) {
                            Text("16 bits").tag(16)
                            Text("24 bits").tag(24)
                            Text(L("32 bits float", "32 bits flottant")).tag(32)
                        }.labelsHidden().pickerStyle(.segmented)
                    }
                    if r.bitsEnregistrement == 16 {
                        Toggle(L("Dither", "Tramage"), isOn: lien(\.tramage)).toggleStyle(.switch).controlSize(.small)
                    }
                    Text(r.bitsEnregistrement == 32
                         ? L("Keeps even what goes over 0 dBFS: nothing is clipped in the file.", "Garde même ce qui dépasse 0 dBFS : rien n'est écrêté dans le fichier.")
                         : r.bitsEnregistrement == 16
                         ? L("CD quality. Dither keeps sounds quieter than the last bit audible instead of cutting them.", "Qualité CD. Le tramage garde audibles les sons plus faibles que le dernier bit au lieu de les couper.")
                         : L("Studio quality, the usual choice.", "Qualité studio, le choix habituel."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Champ(titre: L("Sample rate", "Fréquence du fichier")) {
                    Picker(L("Sample rate", "Fréquence du fichier"), selection: lien(\.enrFrequence)) {
                        Text(L("Same as the source", "Celle de la source")).tag(0.0)
                        Text("44,1 kHz").tag(44_100.0)
                        Text("48 kHz").tag(48_000.0)
                        if !r.formatEnregistrement.compresse { Text("96 kHz").tag(96_000.0) }
                    }.labelsHidden()
                }
                Text(r.formatEnregistrement.detail + ".")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                FichierModule(noeud: noeud, r: r)
                ReglagesDecoupage(noeud: noeud, r: r, lien: { lien($0) })
            }
        }
    }
}

/// Les paramètres d'un Audio Unit, en curseurs. Les changements arrivent au
/// plugin tout de suite, même pendant le rendu (c'est prévu par Core Audio).
private struct ParametresAU: View {
    let noeud: Noeud

    var body: some View {
        let parametres = ((try? HoteAU.shared.instance(noeud))?.parameterTree?.allParameters ?? [])
            .filter { $0.flags.contains(.flag_IsWritable) && $0.maxValue > $0.minValue }
        VStack(alignment: .leading, spacing: 12) {
            if parametres.isEmpty {
                Text(L("This plug-in shows its settings only in its own interface.", "Ce plugin ne montre ses réglages que dans sa propre interface."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            // 40 paramètres au plus ici : au-delà, l'interface du plugin est plus lisible.
            ForEach(Array(parametres.prefix(40)), id: \.address) { p in
                CurseurParametre(parametre: p)
            }
        }
        .onDisappear { Session.shared.retenirEtatAU(noeud.id) }
    }
}

private struct CurseurParametre: View {
    let parametre: AUParameter
    /// Force le redessin après un changement : les paramètres ne sont pas
    /// observés par SwiftUI.
    @State private var valeur: Double = 0

    var body: some View {
        let mini = Double(parametre.minValue), maxi = Double(parametre.maxValue)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(parametre.displayName).font(.callout)
                Spacer()
                Text(parametre.string(fromValue: nil)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $valeur, in: mini...maxi)
                .controlSize(.small)
                .onChange(of: valeur) { _, v in parametre.value = AUValue(v) }
                .accessibilityLabel(parametre.displayName)
                .accessibilityValue(parametre.string(fromValue: nil))
        }
        .onAppear { valeur = Double(parametre.value) }
    }
}

/// Serveur Icecast : adresse, port, point de montage, identifiants.
private struct ReglagesDiffusion: View {
    let noeud: Noeud
    private let session = Session.shared
    @State private var motDePasse = ""

    private func champ(_ titre: String, _ chemin: WritableKeyPath<Reglages, String>, invite: String) -> some View {
        Champ(titre: titre) {
            TextField(invite, text: Binding(get: { session.graphe.noeud(noeud.id)?.reglages[keyPath: chemin] ?? "" },
                                            set: { v in session.modifier(noeud.id) { $0[keyPath: chemin] = v } }))
                .textFieldStyle(.roundedBorder)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            champ(L("Server", "Serveur"), \.diffHote, invite: "radio.exemple.com")
            Champ(titre: "Port") {
                TextField("8000", value: Binding(get: { session.graphe.noeud(noeud.id)?.reglages.diffPort ?? 8000 },
                                                 set: { v in session.modifier(noeud.id) { $0.diffPort = v } }), format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Port")
            }
            champ(L("Mount point", "Point de montage"), \.diffPoint, invite: "/enki")
            champ(L("User", "Utilisateur"), \.diffUtilisateur, invite: "source")
            Champ(titre: L("Password", "Mot de passe")) {
                SecureField(L("Kept in the Keychain", "Rangé dans le trousseau"), text: $motDePasse)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Trousseau.ecrire(motDePasse, noeud.id.uuidString) }
                    .onChange(of: motDePasse) { _, v in Trousseau.ecrire(v, noeud.id.uuidString) }
            }
            champ(L("Station name", "Nom de la station"), \.diffNom, invite: "Eko")
            Champ(titre: L("Bitrate", "Débit")) {
                Picker(L("Bitrate", "Débit"), selection: Binding(get: { session.graphe.noeud(noeud.id)?.reglages.diffDebit ?? 128 },
                                              set: { v in session.modifier(noeud.id) { $0.diffDebit = v } })) {
                    ForEach([96, 128, 192, 256], id: \.self) { Text("\($0) kbit/s").tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            Text(L("AAC stream for Icecast 2.4 and compatible servers. The password stays in the macOS Keychain, never in the profile file. Changes apply at the next start.",
                   "Flux AAC pour Icecast 2.4 et les serveurs compatibles. Le mot de passe reste dans le trousseau de macOS, jamais dans le fichier du profil. Les changements s'appliquent au prochain démarrage."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { motDePasse = Trousseau.lire(noeud.id.uuidString) }
    }
}

/// Une bande de l'égaliseur paramétrique dans l'inspecteur.
private struct BandeVue: View {
    let numero: Int
    @Binding var bande: BandeParam

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("Band \(numero)", "Bande \(numero)")).font(.callout.weight(.medium))
                Spacer()
                Picker(L("Band \(numero) shape", "Forme de la bande \(numero)"), selection: $bande.forme) {
                    ForEach(FormeBande.allCases) { Text($0.nom).tag($0) }
                }.labelsHidden().controlSize(.small).fixedSize()
            }
            Curseur(titre: L("Frequency", "Fréquence"), valeur: $bande.frequence, plage: 20...20000, logarithmique: true,
                    texte: String(format: "%.0f Hz", locale: .interface, bande.frequence))
            Curseur(titre: "Gain", valeur: $bande.gainDB, plage: -12...12, texte: String(format: "%.1f dB", locale: .interface, bande.gainDB))
            // Q de 0,3 (très large) à 10 (très étroit).
            Curseur(titre: "Q", valeur: $bande.q, plage: 0.3...10, logarithmique: true, texte: String(format: "%.2f", locale: .interface, bande.q))
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct Curseur: View {
    let titre: String
    @Binding var valeur: Double
    let plage: ClosedRange<Double>
    var logarithmique = false
    let texte: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(titre).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Text(texte).font(.caption).monospacedDigit()
            }
            if logarithmique {
                // Échelle logarithmique : une octave occupe la même largeur partout.
                Slider(value: Binding(get: { log10(max(valeur, plage.lowerBound)) },
                                      set: { valeur = pow(10, $0) }),
                       in: log10(plage.lowerBound)...log10(plage.upperBound))
                    .controlSize(.small)
                    .accessibilityLabel(titre).accessibilityValue(texte)
            } else {
                Slider(value: $valeur, in: plage).controlSize(.small)
                    .accessibilityLabel(titre).accessibilityValue(texte)
            }
        }
    }
}

struct EgaliseurVue: View {
    @Binding var bandes: [Double]
    private let etiquettes = ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0..<10, id: \.self) { i in
                VStack(spacing: 6) {
                    Text(String(format: "%+.0f", locale: .interface, bandes[i]))
                        .font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary)
                    // Curseur vertical : un curseur horizontal tourné d'un quart de tour.
                    Slider(value: Binding(get: { bandes[i] }, set: { v in var b = bandes; b[i] = v; bandes = b }), in: -12...12)
                        .controlSize(.mini)
                        .accessibilityLabel(L("\(etiquettes[i])Hz band", "Bande \(etiquettes[i])Hz"))
                        .accessibilityValue(String(format: "%+.0f dB", locale: .interface, bandes[i]))
                        .frame(width: 120)
                        .rotationEffect(.degrees(-90))
                        .frame(width: 24, height: 120)
                    Text(etiquettes[i]).font(.system(size: 9)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct VumetreVue: View {
    let niveau: Float
    let enMarche: Bool
    var body: some View {
        let db = niveau > 0 ? 20 * log10(Double(niveau)) : -120
        VStack(alignment: .leading, spacing: 8) {
            Text(enMarche ? (db > -120 ? String(format: "%.1f dB", locale: .interface, db) : "Silence") : L("Stopped", "Arrêté"))
                .font(.system(size: 28, weight: .light)).monospacedDigit()
            NiveauBarre(niveau: enMarche ? niveau : 0).frame(height: 6)
            Text(L("Peak measured after the previous module, scale from -60 to 0 dB.", "Crête mesurée après le module précédent, échelle de -60 à 0 dB."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct Champ<Contenu: View>: View {
    let titre: String
    @ViewBuilder var contenu: Contenu
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titre).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            contenu
        }
    }
}

/// Canaux, fréquence et latence lus directement sur la carte.
/// Les deux côtés de la carte et ce que chacun reçoit de la source.
/// Titre de la fenêtre dessiné comme celui de macOS : nom en gras, sous-titre
/// discret ; un chevron et un fond au survol quand il ouvre un menu.
private struct EtiquetteTitre: View {
    let titre: String
    let sousTitre: String
    let menu: Bool
    @State private var survol = false

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(titre).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(sousTitre).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            if menu {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(menu && survol ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onHover { survol = $0 }
    }
}

/// Les haut-parleurs d'une sortie (26/10) : ce qu'ils jouent, puis chaque
/// côté dessiné. Un clic l'allume ou l'éteint ; allumé, un curseur règle
/// son volume. Remplace le menu déroulant, jugé peu pratique.
struct HautParleursVue: View {
    let source: SourceHautParleurs
    let actifs: [Bool]
    let gains: [Double]
    /// Canaux annoncés par la carte : au-delà de 2, Eko joue sur la paire stéréo.
    let canaux: Int
    let changer: ((inout Reglages) -> Void) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Speakers", "Haut-parleurs")).font(.callout).foregroundStyle(.secondary)
            SourcesHP(choix: source) { s in changer { $0.sourceHP = s } }
            VolumeGeneralHP(gains: gains, actifs: actifs) { nouveaux in changer { $0.hpGains = nouveaux } }
            HStack(alignment: .top, spacing: 10) {
                ForEach(0..<2, id: \.self) { cote in
                    TuileHP(cote: cote, recu: source.recu(cote), actif: actifs[cote], gain: gains[cote],
                            basculer: { changer { $0.hpActifs[cote].toggle() } },
                            regler: { g in changer { $0.hpGains[cote] = g } })
                }
            }
            Text(canaux > 2
                 ? L("This device has \(canaux) channels: Eko plays on its stereo pair. macOS shows channels, not physical speakers.",
                     "Cette carte a \(canaux) canaux : Eko joue sur sa paire stéréo. macOS montre des canaux, pas les haut-parleurs.")
                 : L("Each side plays on all the speakers on that side (the MacBook Pro has 2 channels for 6 speakers).",
                     "Chaque côté joue sur tous les haut-parleurs de ce côté (le MacBook Pro a 2 canaux pour 6 haut-parleurs)."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Volume général de la sortie (demande du 28/10, 8 h 46) : bouge les deux
/// côtés ensemble, en gardant leur écart. Sa valeur est celle du côté le
/// plus fort ; à 50 %, un réglage 100 / 60 devient 50 / 30. Les deux curseurs
/// des côtés suivent en direct, et l'inverse aussi.
private struct VolumeGeneralHP: View {
    let gains: [Double]
    let actifs: [Bool]
    let regler: ([Double]) -> Void

    /// Le côté le plus fort parmi ceux qui jouent (les deux s'ils sont éteints).
    private var valeur: Double {
        let joues = gains.indices.filter { actifs[$0] }.map { gains[$0] }
        return (joues.isEmpty ? gains : joues).max() ?? 0
    }

    private func choisir(_ v: Double) {
        let m = valeur
        // Depuis 0, l'écart est perdu : les deux côtés repartent ensemble.
        regler(m > 0.0001 ? gains.map { min(1, max(0, $0 * v / m)) } : gains.map { _ in v })
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: valeur == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .contentTransition(.symbolEffect(.replace))
            Slider(value: Binding(get: { valeur }, set: { choisir($0) }), in: 0...1)
                .controlSize(.small)
                .accessibilityLabel(L("Overall volume", "Volume général"))
                .accessibilityValue(String(format: "%.0f %%", valeur * 100))
            Text(String(format: "%.0f %%", valeur * 100))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                .frame(width: 38, alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .help(L("Volume of this output: moves both sides together and keeps their difference.",
                "Volume de cette sortie : bouge les deux côtés ensemble et garde leur écart."))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Output volume", "Volume de la sortie"))
    }
}

/// Les cinq sources, en boutons côte à côte.
private struct SourcesHP: View {
    let choix: SourceHautParleurs
    let choisir: (SourceHautParleurs) -> Void
    @Namespace private var fond

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SourceHautParleurs.allCases) { s in
                let actif = s == choix
                Button { withAnimation(.snappy(duration: 0.22)) { choisir(s) } } label: {
                    Text(s.nom)
                        .font(.system(size: 11.5, weight: actif ? .semibold : .regular))
                        .foregroundStyle(actif ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 24)
                        .background {
                            if actif {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.12))
                                    .matchedGeometryEffect(id: "fond", in: fond)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(s.aide)
                .accessibilityAddTraits(actif ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Un côté : le haut-parleur, ce qu'il joue, et son volume s'il est allumé.
private struct TuileHP: View {
    let cote: Int
    let recu: String
    let actif: Bool
    let gain: Double
    let basculer: () -> Void
    let regler: (Double) -> Void
    @State private var survol = false

    var body: some View {
        VStack(spacing: 10) {
            Button(action: { withAnimation(.snappy(duration: 0.2)) { basculer() } }) {
                VStack(spacing: 6) {
                    Image(systemName: actif ? "hifispeaker.fill" : "speaker.slash.fill")
                        .font(.system(size: 26, weight: .regular))
                        .foregroundStyle(actif ? Color.accentColor : Color.secondary.opacity(0.6))
                        .frame(height: 34)
                        .contentTransition(.symbolEffect(.replace))
                    Text(cote == 0 ? L("Left", "Gauche") : L("Right", "Droit"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(actif ? Color.primary : Color.secondary)
                    Text(actif ? L("plays \(recu)", "joue \(recu)") : L("Off", "Éteint"))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(actif ? L("Click to turn this side off", "Clic : éteindre ce côté") : L("Click to turn this side on", "Clic : allumer ce côté"))
            if actif {
                VStack(spacing: 2) {
                    Slider(value: Binding(get: { gain }, set: { regler($0) }), in: 0...1)
                        .controlSize(.small)
                        .accessibilityLabel(cote == 0 ? L("Left volume", "Volume gauche") : L("Right volume", "Volume droit"))
                        .accessibilityValue(String(format: "%.0f %%", gain * 100))
                    Text(String(format: "%.0f %%", gain * 100)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(10)
        .background(actif ? Color.accentColor.opacity(survol ? 0.14 : 0.10) : Color.primary.opacity(survol ? 0.06 : 0.03),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(actif ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1)
        }
        .onHover { survol = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(cote == 0 ? L("Left speaker", "Haut-parleur gauche") : L("Right speaker", "Haut-parleur droit"))
    }
}

private struct InfosCarte: View {
    let uid: String
    let sortie: Bool

    var body: some View {
        if let id = Peripheriques.resoudre(uid, sortie: sortie) {
            let f = Peripheriques.frequence(id)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text(L("Channels", "Canaux")).foregroundStyle(.secondary)
                    Text("\(Peripheriques.canaux(id, sortie: sortie))").monospacedDigit()
                }
                GridRow {
                    Text(L("Frequency", "Fréquence")).foregroundStyle(.secondary)
                    Text(String(format: "%.1f kHz", locale: .interface, f / 1000)).monospacedDigit()
                }
                GridRow {
                    Text(L("Hardware latency", "Latence matérielle")).foregroundStyle(.secondary)
                    Text(f > 0 ? String(format: "%.1f ms", locale: .interface, Double(Peripheriques.latenceImages(id, sortie: sortie)) / f * 1000) : L("unknown", "inconnue"))
                        .monospacedDigit()
                }
            }
            .font(.callout)
        } else {
            Text(L("Device missing", "Carte absente")).font(.callout).foregroundStyle(.red)
        }
    }
}

// MARK: Barre d'état

private struct BarreEtat: View {
    private let session = Session.shared

    var body: some View {
        HStack(spacing: 18) {
            HStack(spacing: 6) {
                Circle().fill(session.enMarche ? Color.green : Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
                Text(etat).monospacedDigit()
            }
            if session.enMarche {
                Element(titre: L("Latency", "Latence"), valeur: String(format: "%.0f ms", locale: .interface, session.latenceMs))
                Element(titre: L("Buffer", "Tampon"), valeur: String(format: "%.0f ms", locale: .interface, session.tamponMs))
                Element(titre: L("Dropouts", "Coupures"), valeur: "\(session.coupures)")
                Element(titre: L("Errors", "Erreurs"), valeur: "\(session.erreurs)")
            }
            if let e = session.derniereErreur {
                Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            } else if let a = session.annonce {
                Label(a, systemImage: "cable.connector").foregroundStyle(.secondary)
                    .transition(.opacity)
            }
            Spacer()
            if session.enMarche {
                VStack(spacing: 3) {
                    NiveauBarre(niveau: session.picGauche)
                    NiveauBarre(niveau: session.picDroit)
                }
                .frame(width: 140)
            }
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .frame(height: 32)
    }

    private var etat: String {
        guard session.enMarche, let debut = session.debut else { return L("Stopped", "Arrêté") }
        let s = Int(Date.now.timeIntervalSince(debut))
        return String(format: L("Running · %d:%02d", "En marche · %d:%02d"), locale: .interface, s / 60, s % 60)
    }

    private struct Element: View {
        let titre: String
        let valeur: String
        var body: some View {
            HStack(spacing: 4) {
                Text(titre).foregroundStyle(.secondary)
                Text(valeur).monospacedDigit()
            }
        }
    }
}

/// « Tout le Mac sauf ces apps » : la liste des apps exclues, et un menu
/// des apps ouvertes pour en ajouter.
private struct AppsExclues: View {
    let noeud: Noeud
    private let session = Session.shared

    var body: some View {
        let exclues = session.graphe.noeud(noeud.id)?.reglages.appsExclues ?? []
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Except these apps", "Sauf ces apps")).font(.callout).foregroundStyle(.secondary)
            ForEach(exclues, id: \.self) { b in
                HStack(spacing: 8) {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 16, height: 16)
                        Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")).lineLimit(1)
                    } else {
                        Text(b).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Button { session.modifier(noeud.id) { $0.appsExclues.removeAll { $0 == b } } } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L("Hear this app again", "Entendre de nouveau cette app"))
                    .accessibilityLabel(L("Hear this app again", "Entendre de nouveau cette app"))
                }
                .font(.callout)
            }
            Menu {
                ForEach(ListeApps.shared.apps.filter { !exclues.contains($0.app.bundle) }, id: \.app.bundle) { e in
                    Button(e.joue ? e.app.nom + "  " + L("(playing)", "(joue du son)") : e.app.nom) {
                        session.modifier(noeud.id) { $0.appsExclues.append(e.app.bundle) }
                    }
                }
                Divider()
                Button(ChoixApp.titreFinder) {
                    if let a = ChoixApp.depuisFinder(fenetre: false), !exclues.contains(a.bundle) {
                        session.modifier(noeud.id) { $0.appsExclues.append(a.bundle) }
                    }
                }
            } label: {
                Label(L("Exclude an app", "Exclure une app"), systemImage: "plus")
            }
            .menuStyle(.borderlessButton).fixedSize()
        }
    }
}

/// Enregistreur : pause et nouveau fichier en marche, puis découpage,
/// arrêt et silence.
private struct ReglagesDecoupage: View {
    let noeud: Noeud
    let r: Reglages
    let lien: (WritableKeyPath<Reglages, Double>) -> Binding<Double>
    private let session = Session.shared

    private static let minutes: [Double] = [0, 5, 15, 30, 60, 120, 240]
    private static let megaoctets: [Double] = [0, 100, 500, 1000, 2000]

    private func duree(_ m: Double) -> String {
        m == 0 ? L("Never", "Jamais") : m < 60 ? "\(Int(m)) min" : "\(Int(m / 60)) h"
    }
    private func taille(_ mo: Double) -> String {
        mo == 0 ? L("Never", "Jamais") : mo < 1000 ? "\(Int(mo)) Mo" : "\(Int(mo / 1000)) Go"
    }

    var body: some View {
        let e = session.visuels[noeud.id] ?? EtatVisuel()
        if session.enMarche {
            HStack(spacing: 8) {
                Button { session.basculerPauseEnregistreur(noeud.id) } label: {
                    Label(e.enPause ? L("Resume", "Reprendre") : "Pause", systemImage: e.enPause ? "record.circle" : "pause.fill")
                }
                .disabled(e.termine)
                Button { session.couperEnregistreur(noeud.id) } label: {
                    Label(L("New file", "Nouveau fichier"), systemImage: "scissors")
                }
                .disabled(e.termine)
            }
            .controlSize(.small)
            Text(e.termine ? L("Stopped by a limit or a silence. Restart the session for a new recording.",
                               "Arrêté par une limite ou un silence. Redémarre la session pour un nouvel enregistrement.")
                 : e.enPause ? L("Paused: the file stays open, nothing is written.", "En pause : le fichier reste ouvert, rien n'est écrit.")
                 : L("\(e.fichiers) file(s) so far.", "\(e.fichiers) fichier(s) jusqu'ici."))
                .font(.caption).foregroundStyle(e.termine ? Color.orange : Color.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Champ(titre: L("New file after", "Nouveau fichier après")) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text(L("Duration", "Durée")).font(.caption).foregroundStyle(.secondary)
                    Picker(L("New file after this duration", "Nouveau fichier après cette durée"), selection: lien(\.enrNouveauMinutes)) {
                        ForEach(Self.minutes, id: \.self) { Text(duree($0)).tag($0) }
                    }.labelsHidden()
                }
                GridRow {
                    Text(L("Size", "Taille")).font(.caption).foregroundStyle(.secondary)
                    Picker(L("New file after this size", "Nouveau fichier après cette taille"), selection: lien(\.enrNouveauMo)) {
                        ForEach(Self.megaoctets, id: \.self) { Text(taille($0)).tag($0) }
                    }.labelsHidden()
                }
            }
        }
        Champ(titre: L("Stop after", "Arrêter après")) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text(L("Duration", "Durée")).font(.caption).foregroundStyle(.secondary)
                    Picker(L("Stop after this duration", "Arrêter après cette durée"), selection: lien(\.enrArretMinutes)) {
                        ForEach(Self.minutes, id: \.self) { Text(duree($0)).tag($0) }
                    }.labelsHidden()
                }
                GridRow {
                    Text(L("Size", "Taille")).font(.caption).foregroundStyle(.secondary)
                    Picker(L("Stop after this size", "Arrêter après cette taille"), selection: lien(\.enrArretMo)) {
                        ForEach(Self.megaoctets, id: \.self) { Text(taille($0)).tag($0) }
                    }.labelsHidden()
                }
            }
        }
        Champ(titre: L("Silence", "Silence")) {
            Picker(L("Silence", "Silence"), selection: Binding(get: { r.enrSilence }, set: { v in session.modifier(noeud.id) { $0.enrSilence = v } })) {
                ForEach(ActionSilence.allCases) { Text($0.nom).tag($0) }
            }.labelsHidden()
        }
        if r.enrSilence != .rien {
            Curseur(titre: L("Below", "Sous"), valeur: lien(\.enrSilenceSeuilDB), plage: -80...(-20),
                    texte: "\(Int(r.enrSilenceSeuilDB)) dB")
            Curseur(titre: L("For more than", "Pendant plus de"), valeur: lien(\.enrSilenceSecondes), plage: 0.5...30,
                    texte: String(format: "%.1f s", locale: .interface, r.enrSilenceSecondes))
            Text(L("-60 dB for an app's sound, -45 dB for a microphone (its hiss is louder).",
                   "-60 dB pour le son d'une app, -45 dB pour un micro (son souffle est plus fort)."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Text(L("A new file is created each time the session starts. WAV and AIFF files never exceed 2 GB: a new file starts on its own.",
               "Un nouveau fichier est créé à chaque démarrage de la session. En WAV et AIFF, un fichier ne dépasse jamais 2 Go : un nouveau commence tout seul."))
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Une entrée du mixeur : coupure, solo, fondu, gain et balance.
private struct VoieMixeur: View {
    let noeud: Noeud
    let k: Int
    let r: Reglages
    private let session = Session.shared

    private func bouton(_ symbole: String, actif: Bool, teinte: Color, aide: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbole)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(actif ? Color.white : Color.secondary)
                .frame(width: 22, height: 20)
                .background(actif ? teinte : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(aide)
        .accessibilityLabel(aide)
        .accessibilityAddTraits(actif ? .isSelected : [])
    }

    var body: some View {
        let muet = r.muetsMixeur[k], solo = k < r.solosMixeur.count && r.solosMixeur[k]
        let baisse = k < r.fondusMixeur.count && r.fondusMixeur[k]
        let balance = k < r.balancesMixeur.count ? r.balancesMixeur[k] : 0
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(L("Input \(k + 1)", "Entrée \(k + 1)")).font(.callout.weight(.medium))
                Spacer()
                bouton(muet ? "speaker.slash.fill" : "speaker.wave.2.fill", actif: muet, teinte: .red, aide: L("Mute this input", "Couper cette entrée")) {
                    session.modifier(noeud.id) { $0.muetsMixeur[k].toggle() }
                }
                bouton("s.square", actif: solo, teinte: .yellow, aide: L("Solo: hear only the inputs in solo", "Solo : n'entendre que les entrées en solo")) {
                    session.modifier(noeud.id) { $0.solosMixeur[k].toggle() }
                }
                bouton(baisse ? "arrow.up" : "arrow.down", actif: baisse, teinte: .accentColor,
                       aide: baisse ? L("Fade back in", "Remonter en fondu") : L("Fade out", "Baisser en fondu")) {
                    // Maj : fondu de 2 s, comme Audio Hijack.
                    let long = NSEvent.modifierFlags.contains(.shift)
                    session.modifier(noeud.id) { $0.dureeFonduMixeur = long ? 2 : 0.5; $0.fondusMixeur[k].toggle() }
                }
            }
            Curseur(titre: "Gain", valeur: Binding(get: { session.graphe.noeud(noeud.id)?.reglages.gainsMixeur[k] ?? 0 },
                                                   set: { v in session.modifier(noeud.id) { $0.gainsMixeur[k] = v } }),
                    plage: -40...12, texte: String(format: "%.1f dB", locale: .interface, r.gainsMixeur[k]))
            Curseur(titre: "Balance", valeur: Binding(get: { session.graphe.noeud(noeud.id)?.reglages.balancesMixeur[k] ?? 0 },
                                                      set: { v in session.modifier(noeud.id) { $0.balancesMixeur[k] = abs(v) < 0.04 ? 0 : v } }),
                    plage: -1...1,
                    texte: balance == 0 ? L("Center", "Centre") : (balance < 0 ? L("L \(Int(-balance * 100)) %", "G \(Int(-balance * 100)) %") : L("R \(Int(balance * 100)) %", "D \(Int(balance * 100)) %")))
        }
        .padding(.vertical, 4)
    }
}

#if canImport(WhisperKit)
/// Les modèles Whisper : choisir, télécharger, supprimer.
private struct ChoixModeleWhisper: View {
    @Binding var choisi: ModeleWhisper
    private let modeles = ModelesWhisper.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(ModeleWhisper.allCases) { m in
                ligne(m)
            }
        }
        .padding(4)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        Text(L("Models are downloaded once from Hugging Face (argmaxinc/whisperkit-coreml), then everything runs on the Mac. The first start of a large model takes a moment (Core ML prepares it).",
               "Les modèles se téléchargent une fois depuis Hugging Face (argmaxinc/whisperkit-coreml), puis tout se fait sur le Mac. Le premier démarrage d'un grand modèle prend un moment (Core ML le prépare)."))
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func ligne(_ m: ModeleWhisper) -> some View {
        let installe = modeles.installes.contains(m)
        let actif = choisi == m
        return HStack(spacing: 8) {
            Button { choisi = m } label: {
                Image(systemName: actif ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(actif ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(m.nom)
            VStack(alignment: .leading, spacing: 1) {
                Text(m.nom).font(.system(size: 12, weight: actif ? .semibold : .regular))
                Text(m.detail + " · " + m.taille).font(.caption2).foregroundStyle(.secondary)
                if let e = modeles.erreurs[m] { Text(e).font(.caption2).foregroundStyle(.orange).lineLimit(2) }
            }
            Spacer(minLength: 4)
            if let p = modeles.progression[m] {
                ProgressView(value: p).frame(width: 60)
                Text("\(Int(p * 100)) %").font(.caption2).monospacedDigit().foregroundStyle(.secondary)
            } else if installe {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help(L("Installed", "Installé"))
                Button { modeles.supprimer(m) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).help(L("Delete this model", "Supprimer ce modèle"))
                    .accessibilityLabel(L("Delete this model", "Supprimer ce modèle"))
            } else {
                Button(L("Download", "Télécharger")) { modeles.telecharger(m) }.controlSize(.small)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(actif ? Color.accentColor.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
#endif

/// Le volume de la carte dans macOS, et la sourdine. Quand la sortie du Mac
/// est Eko, les touches règlent Eko, plus cette carte : un volume
/// resté à 0 ou une sourdine la rendent muette sans moyen de la remonter.
private struct VolumeDeLaCarte: View {
    let carte: AudioDeviceID
    @State private var volume: Float?
    @State private var muet: Bool?

    var body: some View {
        Group {
            if let v = volume {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(L("Device volume in macOS", "Volume de la carte dans macOS")).font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((v * 100).rounded())) %").font(.callout).monospacedDigit()
                    }
                    HStack(spacing: 8) {
                        if let m = muet {
                            Button {
                                VolumeCarte.definirMuet(carte, !m); relire()
                            } label: {
                                Image(systemName: m ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .foregroundStyle(m ? Color.red : Color.secondary).frame(width: 18)
                            }
                            .buttonStyle(.borderless)
                            .help(m ? L("Muted in macOS: click to unmute", "En sourdine dans macOS : clic pour la retirer") : L("Mute", "Sourdine"))
                        }
                        Slider(value: Binding(get: { Double(volume ?? 0) }, set: { x in VolumeCarte.ecrire(carte, sortie: true, Float(x)); volume = Float(x) }), in: 0...1)
                            .controlSize(.small)
                            .accessibilityLabel(L("Device volume", "Volume de la carte"))
                            .accessibilityValue(String(format: "%.0f %%", Double(volume ?? 0) * 100))
                    }
                    if muet == true || v < 0.05 {
                        Text(muet == true ? L("This device is muted in macOS: no sound will come out.", "Cette carte est en sourdine dans macOS : aucun son n'en sortira.")
                                          : L("This device is almost at zero in macOS: you will hear nothing.", "Cette carte est presque à zéro dans macOS : tu n'entendras rien."))
                            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if muet == true {
                Button(L("Unmute this device in macOS", "Retirer la sourdine de cette carte dans macOS")) { VolumeCarte.definirMuet(carte, false); relire() }
                    .controlSize(.small)
            }
        }
        .onAppear(perform: relire)
        .onChange(of: carte) { relire() }
    }

    private func relire() {
        volume = VolumeCarte.lire(carte, sortie: true)
        muet = VolumeCarte.muet(carte)
    }
}


/// Sous le Retard d'une Sortie : d'où vient la valeur, et le bouton qui
/// mesure toutes les sorties au micro du Mac (demande du 28/10, 8 h 29).
/// Le bouton n'apparaît qu'avec au moins deux sorties branchées.
/// Décalage d'une sortie (29/10) : 0 au milieu, plus tôt à gauche, plus
/// tard à droite. Le même réglage, quelle que soit la sortie que l'on
/// touche : avancer le JMGO de 130 ms ou retarder le MacBook de 130 ms
/// donnent le même son.
struct DecalageVue: View {
    let noeud: Noeud
    private let session = Session.shared

    var body: some View {
        let n = session.graphe.noeud(noeud.id) ?? noeud
        let v = Moteur.decalage(n.reglages.retardMs)
        // Cette sortie comptée même si elle n'est pas (encore) dans les
        // sorties branchées : le texte reste juste pendant un rebranchement.
        let base = min(Moteur.baseRetards(session.graphe.noeuds), min(0, v))
        let applique = max(0, v - base)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("Offset", "Décalage")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Text(v == 0 ? L("None", "Aucun") : String(format: "%+.0f ms", locale: .interface, v))
                    .font(.caption).monospacedDigit()
                    .foregroundStyle(v == 0 ? .secondary : .primary)
            }
            // Pas de 5 ms ; à moins de 10 ms du milieu, le curseur se pose
            // sur 0 : on retrouve « Aucun » sans viser au pixel.
            Slider(value: Binding(get: { v },
                                  set: { x in
                                      let p = abs(x) < 10 ? 0 : (x / 5).rounded() * 5
                                      session.modifier(noeud.id) { $0.retardMs = p }
                                  }),
                   in: -Moteur.decalageMax...Moteur.decalageMax)
            .controlSize(.small)
            .accessibilityLabel(L("Offset", "Décalage"))
            .accessibilityValue(v == 0 ? L("None", "Aucun") : String(format: "%+.0f ms", locale: .interface, v))
            .contextMenu {
                Button(L("Reset to 0", "Remettre à 0")) { session.modifier(noeud.id) { $0.retardMs = 0 } }.disabled(v == 0)
            }
            // Repères sous le curseur : le 0 au milieu, cliquable pour y revenir.
            HStack {
                Text(L("Earlier", "Plus tôt"))
                Spacer()
                Button("0") { session.modifier(noeud.id) { $0.retardMs = 0 } }
                    .buttonStyle(.plain)
                    .foregroundStyle(v == 0 ? Color.accentColor : .secondary)
                    .help(L("Back to 0", "Revenir à 0"))
                    .accessibilityLabel(L("Reset offset to 0", "Remettre le décalage à 0"))
                Spacer()
                Text(L("Later", "Plus tard"))
            }
            .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
            .padding(.top, -2)
            Text(applique == v
                 ? L("Plays this output earlier or later than the others; adjusting one output or another gives the same result.",
                     "Fait jouer cette sortie plus tôt ou plus tard que les autres ; régler l'une ou l'autre revient au même.")
                 : v == base
                 ? L("To play this output first, Eko delays the others instead: a sound can't leave before it arrives.",
                     "Pour que cette sortie joue la première, Eko retarde les autres : un son ne peut pas partir avant d'arriver.")
                 : String(format: L("Delay actually applied: %.0f ms, because another output is set earlier (%+.0f ms).",
                                    "Retard réellement appliqué : %.0f ms, car une autre sortie est réglée plus tôt (%+.0f ms)."), applique, base))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SynchroVue: View {
    let noeud: Noeud
    private let session = Session.shared
    private let synchro = SynchroSorties.shared

    var body: some View {
        let n = session.graphe.noeud(noeud.id) ?? noeud
        VStack(alignment: .leading, spacing: 8) {
            if let o = synchro.origine(n) {
                Text(o).font(.caption).foregroundStyle(.secondary)
            }
            // Toujours visible, grisé quand il ne sert pas, avec la raison :
            // caché, on ne le trouvait pas (remarques du 28/10, 8 h 37 et 8 h 38).
            let blocs = session.graphe.noeuds.filter { $0.type == .sortie }
            let presents = synchro.cartesPresentes(session.graphe.noeuds)
            let absents = blocs.filter { b in !presents.contains { $0.0.id == b.id } }
            do {
                Button {
                    Task { await synchro.lancer() }
                } label: {
                    HStack(spacing: 6) {
                        if synchro.etat == .enCours {
                            ProgressView().controlSize(.small)
                            Text(L("Listening…", "Écoute en cours…"))
                        } else {
                            Image(systemName: "waveform.badge.mic")
                            Text(L("Sync all outputs", "Synchroniser toutes les sorties"))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .disabled(!session.enMarche || synchro.etat == .enCours || presents.count < 2)
                // Résultat de chaque sortie, le même dans chaque inspecteur :
                // la mesure règle toutes les sorties d'un coup (29/10).
                if presents.count >= 2, presents.contains(where: { synchro.mesures[$0.0.id] != nil }) {
                    VStack(spacing: 4) {
                        ForEach(presents, id: \.0.id) { b, _ in
                            let m = synchro.mesures[b.id]
                            let ici = b.id == noeud.id
                            HStack(spacing: 6) {
                                Text(b.resume).lineLimit(1).truncationMode(.middle)
                                    .fontWeight(ici ? .medium : .regular)
                                Spacer(minLength: 8)
                                if let m {
                                    Text(m.retardMs == 0 ? L("reference", "référence") : String(format: "%+.0f ms", locale: .interface, m.retardMs))
                                        .monospacedDigit()
                                    Text(String(format: L("%.0f dB", "%.0f dB"), m.nettete))
                                        .monospacedDigit().foregroundStyle(.tertiary)
                                        .help(L("Clarity of the sweep heard by the microphone (at least 12 dB).",
                                                "Netteté du balayage entendu au micro (au moins 12 dB)."))
                                } else {
                                    Text(L("not measured", "pas mesurée")).foregroundStyle(.tertiary)
                                }
                            }
                            .foregroundStyle(ici ? .primary : .secondary)
                        }
                    }
                    .font(.caption)
                    .padding(8)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(L("Last measurement of each output", "Dernière mesure de chaque sortie"))
                }
                Group {
                    switch synchro.etat {
                    case .fini(let m): Text(m).foregroundStyle(.green)
                    case .echec(let m): Text(m).foregroundStyle(.red)
                    case .enCours: Text(L("Each output plays a short sweep in turn. Keep the room quiet for a few seconds.",
                                          "Chaque sortie joue un court balayage à son tour. Garde la pièce calme quelques secondes."))
                            .foregroundStyle(.secondary)
                    case .repos where blocs.count < 2:
                        Text(L("Only useful with two outputs or more: add another Output to sync them.",
                               "Utile seulement avec au moins deux sorties : ajoute une autre Sortie pour les synchroniser."))
                            .foregroundStyle(.secondary)
                    case .repos where presents.count < 2:
                        Text(absents.count == 1
                             ? L("One output is unplugged (outlined in red). Plug it in to measure: at least two outputs are needed.",
                                 "Une sortie est débranchée (entourée de rouge). Branche-la pour mesurer : il faut au moins deux sorties.")
                             : L("\(absents.count) outputs are unplugged (outlined in red). At least two outputs are needed to measure.",
                                 "\(absents.count) sorties sont débranchées (entourées de rouge). Il faut au moins deux sorties pour mesurer."))
                            .foregroundStyle(.secondary)
                    case .repos:
                        Text(session.enMarche
                             ? L("Same button in every Output: plays a short sweep on each one, twice, listens with the Mac's microphone and sets every offset at once.",
                                 "Même bouton dans chaque Sortie : joue un court balayage sur chacune, deux fois, l'écoute au micro du Mac et règle tous les décalages d'un coup.")
                             : L("Start the session to measure.", "Lance la session pour mesurer."))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}


/// Disposition des canaux de la carte Eko (2.0 à 7.1.4), dans
/// l'inspecteur d'une Entrée qui lit cette carte. Même réglage que dans
/// Réglages › Carte son Eko : changer l'un change l'autre.
struct ChoixDisposition: View {
    private let session = Session.shared

    /// Vrai si ce réglage de carte désigne la carte Eko (directement,
    /// ou en suivant macOS quand macOS lit Eko).
    static func estEnki(_ uid: String) -> Bool {
        guard let enki = Peripheriques.trouver(uid: Pilote.uid) else { return false }
        return Peripheriques.resoudre(uid, sortie: false) == enki
    }

    var body: some View {
        if let actuelle = session.dispositionEnki {
            Champ(titre: L("Channels", "Canaux")) {
                Picker(L("Channels", "Canaux"), selection: Binding(get: { actuelle }, set: { session.choisirDisposition($0) })) {
                    ForEach(DispositionFilm.allCases) { d in
                        Text("\(d.rawValue)  \(d.detail)").tag(d)
                    }
                }.labelsHidden()
            }
            Text(session.enMarche
                 ? L("What apps and film players see. Changing it restarts the session for a moment.",
                     "Ce que voient les apps et les lecteurs de films. La changer relance la session un instant.")
                 : L("What apps and film players see: one channel per speaker of this layout.",
                     "Ce que voient les apps et les lecteurs de films : un canal par enceinte de cette disposition."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}


/// Qwen3-ASR : les deux modèles, ceux déjà téléchargés dans Nemeka cochés.
/// Eko ne télécharge rien lui-même pour l'instant.
private struct ChoixModeleQwen: View {
    @Binding var choisi: ModeleQwen
    private let trouve = RuntimeQwen.chercher()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(ModeleQwen.allCases) { m in
                let present = trouve?.modeles[m] != nil
                let actif = choisi == m
                Button { choisi = m } label: {
                    HStack(spacing: 8) {
                        Image(systemName: actif ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(actif ? Color.accentColor : Color.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.nom).font(.system(size: 12, weight: actif ? .semibold : .regular))
                            Text(m.taille).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: present ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(present ? Color.green : Color.secondary)
                            .help(present ? L("Downloaded in Nemeka", "Téléchargé dans Nemeka") : L("Not downloaded", "Pas téléchargé"))
                    }
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(actif ? Color.accentColor.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        Text(trouve == nil
             ? L("Qwen3-ASR is not installed. Install the runtime and a model in Nemeka (Settings › Speech to Text › Local): Eko uses the same files.",
                 "Qwen3-ASR n'est pas installé. Installe le moteur et un modèle dans Nemeka (Réglages › Speech to Text › Local) : Eko utilise les mêmes fichiers.")
             : L("Uses the Qwen3-ASR install of Nemeka, on the Mac, without network.",
                 "Utilise l'installation Qwen3-ASR de Nemeka, sur le Mac, sans réseau."))
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}


/// Où le module Transcription écrit son texte : le dossier des Réglages, ou
/// un dossier à lui (demande du 28/10, 10 h 10), et le dernier fichier écrit.
struct DossierTranscription: View {
    let noeud: Noeud
    private let session = Session.shared

    var body: some View {
        let r = session.graphe.noeud(noeud.id)?.reglages ?? noeud.reglages
        let source = session.graphe.sourceDe(noeud.id)?.nom ?? L("Speaker", "Orateur")
        let nommes = session.graphe.noeuds.filter { $0.type == .transcription && !$0.reglages.orateur.trimmingCharacters(in: .whitespaces).isEmpty }.count
        Champ(titre: L("Speaker", "Orateur")) {
            TextField(source, text: Binding(get: { r.orateur }, set: { v in session.modifier(noeud.id) { $0.orateur = v } }))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(L("Speaker", "Orateur"))
        }
        Text(nommes >= 2
             ? L("\(nommes) Transcribe modules have a speaker: Eko also writes the conversation in one file, each passage with its time and speaker.",
                 "\(nommes) modules Transcription ont un orateur : Eko écrit aussi la conversation dans un seul fichier, chaque passage avec son heure et son orateur.")
             : L("Name a speaker in two Transcribe modules (one per microphone or app) and Eko also writes the conversation in one file, passage by passage.",
                 "Nomme un orateur dans deux modules Transcription (un par micro ou par app) : Eko écrit aussi la conversation dans un seul fichier, passage par passage."))
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        FichierModule(noeud: noeud, r: r, cleModele: \.trModeleNom, cleDossier: \.dossierTranscription,
                      dossierDefaut: Preferences.shared.dossierTexte, extensionFichier: "txt",
                      fichierEnCours: Transcriptions.shared.fichier(noeud.id))
        Text(L("Recognition runs on the Mac, without network. The text is saved as it comes.",
               "La reconnaissance se fait sur le Mac, sans réseau. Le texte est enregistré au fur et à mesure."))
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}


/// En tête de l'inspecteur d'une sortie coupée par la protection : ce qui
/// s'est passé, la cause la plus probable, et le geste pour repartir.
struct AlerteProtection: View {
    let anomalie: Session.Anomalie

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: anomalie.boucle ? "arrow.triangle.2.circlepath" : "speaker.slash.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.red)
                Text(anomalie.boucle ? L("Loop: the profile won't start", "Boucle : le profil ne démarre pas")
                                     : L("Profile stopped", "Profil arrêté"))
                    .font(.callout.weight(.semibold))
            }
            Text(anomalie.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.red.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}


/// Nom et dossier des fichiers d'un module (28/10) : un modèle avec des
/// variables, l'aperçu du prochain nom, et un dossier propre au bloc.
/// Enregistreur par défaut ; la Transcription passe ses propres réglages.
struct FichierModule: View {
    /// Nom de profil montré dans l'aperçu du nom de fichier à la place du
    /// vrai, pour les images de la page GitHub (données d'exemple).
    static var profilDemo: String?
    let noeud: Noeud
    let r: Reglages
    var cleModele: WritableKeyPath<Reglages, String> = \.enrModeleNom
    var cleDossier: WritableKeyPath<Reglages, String> = \.enrDossier
    var dossierDefaut: URL = Preferences.shared.dossierAudio
    /// Extension du fichier (nil : celle du format de l'enregistreur).
    var extensionFichier: String? = nil
    /// Fichier en cours d'écriture, montré dans le Finder s'il existe.
    var fichierEnCours: URL? = nil
    private let session = Session.shared

    private var valeurModele: String { r[keyPath: cleModele] }
    private var valeurDossier: String { r[keyPath: cleDossier] }
    private var modele: Binding<String> {
        Binding(get: { valeurModele }, set: { v in let k = cleModele; session.modifier(noeud.id) { $0[keyPath: k] = v } })
    }
    private var dossier: URL {
        valeurDossier.isEmpty ? dossierDefaut : URL(fileURLWithPath: valeurDossier, isDirectory: true)
    }
    private var apercu: String {
        let base = ModeleNom.resoudre(valeurModele.isEmpty ? ModeleNom.defaut : valeurModele,
                                      profil: Self.profilDemo ?? session.profilActif, bloc: noeud.nom,
                                      source: session.graphe.sourceDe(noeud.id)?.nom ?? "")
        return base + "." + (extensionFichier ?? r.formatEnregistrement.extensionFichier)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("File name", "Nom du fichier")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    TextField(ModeleNom.defaut, text: modele)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.callout, design: .monospaced))
                    Menu {
                        Section(L("Insert", "Insérer")) {
                            ForEach(ModeleNom.variables) { v in
                                Button { inserer(v.jeton) } label: { Text(v.nom); Text(v.jeton) }
                            }
                        }
                        if !valeurModele.isEmpty {
                            Divider()
                            Button(L("Back to the Default Name", "Revenir au nom par défaut")) { modele.wrappedValue = "" }
                        }
                    } label: {
                        Image(systemName: "curlybraces")
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(L("Insert a variable", "Insérer une variable"))
                    .accessibilityLabel(L("Insert a variable", "Insérer une variable"))
                }
                Text(apercu)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(apercu)
                    .accessibilityLabel(L("Next file: \(apercu)", "Prochain fichier : \(apercu)"))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Folder", "Dossier")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(dossier.lastPathComponent).lineLimit(1)
                        Text(valeurDossier.isEmpty ? L("From Settings", "Celui des Réglages")
                                                  : (dossier.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    Menu {
                        Button(L("Choose…", "Choisir…")) { choisir() }
                        Button(L("Show in Finder", "Afficher dans le Finder")) {
                            if let f = fichierEnCours, FileManager.default.fileExists(atPath: f.path) {
                                NSWorkspace.shared.activateFileViewerSelecting([f])
                            } else {
                                try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
                                NSWorkspace.shared.open(dossier)
                            }
                        }
                        if !valeurDossier.isEmpty {
                            Divider()
                            Button(L("Use the Settings Folder", "Utiliser celui des Réglages")) {
                                let k = cleDossier
                                session.modifier(noeud.id) { $0[keyPath: k] = "" }
                            }
                        }
                    } label: {
                        Text(L("Change", "Changer"))
                    } primaryAction: {
                        choisir()
                    }
                    .menuStyle(.button)
                    .controlSize(.small)
                    .fixedSize()
                }
                .help(dossier.path)
            }
        }
    }

    private func inserer(_ jeton: String) {
        let t = valeurModele.isEmpty ? ModeleNom.defaut : valeurModele
        modele.wrappedValue = t.hasSuffix(" ") || t.isEmpty ? t + jeton : t + " " + jeton
    }

    private func choisir() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.directoryURL = dossier
        p.prompt = L("Choose", "Choisir")
        let k = cleDossier
        if p.runModal() == .OK, let u = p.url { session.modifier(noeud.id) { $0[keyPath: k] = u.path } }
    }
}


/// Le bruit à retirer (28/10) : suivi automatique, ou appris sur quelques
/// secondes de bruit seul, comme « Learn Noise » d'Audio Hijack. Dans le
/// Studio, pendant la session ; dans l'Éditeur, sur la sélection.
struct BruitAppris: View {
    let noeud: Noeud
    let r: Reglages
    let editeur: Bool
    let enregistrer: ([Float], Double) -> Void
    private let session = Session.shared
    private let montage = Montage.shared
    @State private var calcul = false

    private var appris: Bool { !r.denoiseProfil.isEmpty }
    private var debut: Date? { session.apprentissages[noeud.id] }
    private var possible: Bool {
        editeur ? (montage.selection.map { $0.count >= Denoise.n * 4 } ?? false)
                : session.enMarche && session.actifs.contains(noeud.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: appris ? "waveform.badge.checkmark" : "waveform.badge.magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(appris ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(appris ? L("Learned noise", "Bruit appris") : L("Automatic", "Automatique"))
                        .font(.callout.weight(.medium))
                    Text(appris ? L("Removes exactly the noise it heard.", "Retire exactement le bruit entendu.")
                                : L("Follows the quietest level of each frequency.", "Suit le niveau le plus bas de chaque fréquence."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if appris {
                    Button(L("Forget", "Oublier")) { enregistrer([], 0) }
                        .controlSize(.small)
                        .help(L("Back to automatic noise tracking", "Revenir au suivi automatique du bruit"))
                }
            }
            if let debut {
                TimelineView(.periodic(from: .now, by: 0.1)) { c in
                    let t = min(1, c.date.timeIntervalSince(debut) / Session.dureeApprentissage)
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: t).progressViewStyle(.linear)
                        Text(L("Listening to the noise… keep quiet", "Écoute du bruit… silence")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Button {
                    if editeur { apprendreSurSelection() } else { session.apprendreBruit(noeud.id) }
                } label: {
                    Label(editeur ? L("Learn From Selection", "Apprendre sur la sélection")
                                  : L("Learn the Noise (3 s)", "Apprendre le bruit (3 s)"),
                          systemImage: "ear")
                        .frame(maxWidth: .infinity)
                }
                .disabled(!possible || calcul)
                Text(editeur
                     ? L("Select a passage with the noise alone (at least 0.1 s), then learn it.",
                         "Sélectionne un passage où l'on n'entend que le bruit (0,1 s au moins), puis apprends-le.")
                     : (possible ? L("Let the noise play alone, without voice, for 3 seconds.",
                                     "Laisse jouer le bruit seul, sans voix, pendant 3 secondes.")
                                 : L("Start the session to learn the noise.", "Démarre la session pour apprendre le bruit.")))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Éditeur : le passage choisi passe dans un réducteur hors temps réel
    /// qui l'apprend ; le profil va dans les réglages de l'effet.
    private func apprendreSurSelection() {
        guard let p = montage.piste, let sel = montage.selection, sel.count >= Denoise.n * 4 else { return }
        calcul = true
        let g = Array(p.g[sel]), d = Array(p.d[sel]), fe = p.fe
        Task {
            let profil = await Task.detached { Denoise.apprendre(g, d, fe: fe) }.value
            enregistrer(profil, fe)
            calcul = false
            Journal.shared.log("Réduction de bruit : bruit appris sur \(String(format: "%.2f", Double(g.count) / fe)) s de la sélection")
        }
    }

}


// MARK: Table de sons (13/11)

/// Les 8 sons : nom, fichier (choisi ou déposé), volume, boucle, essai.
private struct ReglagesTableSons: View {
    let noeud: Noeud
    private let session = Session.shared
    private var r: Reglages { session.graphe.noeud(noeud.id)?.reglages ?? noeud.reglages }

    private func modifier(_ k: Int, _ f: @escaping (inout Reglages) -> Void) {
        session.modifier(noeud.id, f)
    }
    private func choisir(_ k: Int, _ u: URL) {
        modifier(k) { r in
            r.sonsChemins[k] = u.path
            if r.sonsNoms[k].isEmpty { r.sonsNoms[k] = String(u.deletingPathExtension().lastPathComponent.prefix(12)) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<TableSons.nombre, id: \.self) { k in
                let chemin = r.sonsChemins[k]
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("\(k + 1)").font(.caption.weight(.semibold)).monospacedDigit().frame(width: 14)
                        TextField(L("Name", "Nom"), text: Binding(get: { r.sonsNoms[k] }, set: { v in modifier(k) { $0.sonsNoms[k] = v } }))
                            .textFieldStyle(.roundedBorder).controlSize(.small)
                        Button {
                            let p = NSOpenPanel()
                            p.allowedContentTypes = [.audio]
                            p.prompt = L("Choose", "Choisir")
                            if p.runModal() == .OK, let u = p.url { choisir(k, u) }
                        } label: { Image(systemName: chemin.isEmpty ? "plus" : "arrow.triangle.2.circlepath") }
                            .controlSize(.small)
                            .help(chemin.isEmpty ? L("Choose a sound file", "Choisir un fichier son") : URL(fileURLWithPath: chemin).lastPathComponent)
                        Button { session.jouerSon(noeud.id, k) } label: { Image(systemName: "play.fill") }
                            .controlSize(.small).disabled(chemin.isEmpty || !session.enMarche)
                            .help(L("Play or stop", "Lancer ou arrêter"))
                    }
                    if !chemin.isEmpty {
                        HStack(spacing: 8) {
                            Slider(value: Binding(get: { r.sonsVolumesDB[k] }, set: { v in modifier(k) { $0.sonsVolumesDB[k] = (v * 2).rounded() / 2 } }), in: -40...6)
                                .controlSize(.small)
                            Text(String(format: "%+.1f dB", r.sonsVolumesDB[k])).font(.caption2).monospacedDigit().frame(width: 52, alignment: .trailing)
                            Toggle(L("Loop", "Boucle"), isOn: Binding(get: { r.sonsBoucle[k] }, set: { v in modifier(k) { $0.sonsBoucle[k] = v } }))
                                .toggleStyle(.checkbox).controlSize(.small)
                            Button { modifier(k) { $0.sonsChemins[k] = ""; $0.sonsNoms[k] = "" } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                                .buttonStyle(.plain).help(L("Remove this sound", "Retirer ce son"))
                        }
                        .padding(.leading, 20)
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    guard let u = urls.first else { return false }
                    choisir(k, u); return true
                }
            }
            Button(L("Stop All Sounds", "Arrêter tous les sons")) { session.arreterSons(noeud.id) }.disabled(!session.enMarche)
            Text(L("Drop an audio file on a row, or use +. 30 s at most per sound. Click a key on the block to play it, click again to stop it. From a Stream Deck key: the Eko command sounds.play with the sound number.",
                   "Dépose un fichier son sur une ligne, ou utilise +. 30 s au plus par son. Un clic sur une touche du bloc lance le son, un second l'arrête. Depuis une touche de Stream Deck : la commande Eko sounds.play avec le numéro du son."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
