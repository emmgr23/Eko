//
//  CapturePanneau.swift
//  Eko
//
//  En débogage seulement : dessine le panneau dans une fenêtre hors écran et
//  l'enregistre en PNG (clair et sombre) dans captures/ à la racine du projet,
//  pour vérifier le rendu sans ouvrir le menu ni capturer l'écran.
//

#if DEBUG
import AppKit
import SwiftUI

enum CapturePanneau {
    static func enregistrer(suffixe: String = "") {
        // Une centaine de rendus d'écran à la suite, en débogage seulement
        // (6,95 s le 29/10) : noté à part, pas comme une LENTEUR.
        VeilleFilPrincipal.occuper("captures d'écran")
        defer { VeilleFilPrincipal.liberer() }
        let dossier = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "captures", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)

        // Icône de l'app (28/10, 9 h 37 : carré blanc dans le Dock) : le .icns
        // produit par Xcode, l'icône que donne NSWorkspace, et celle de l'app
        // en marche, en PNG 256 × 256 pour les regarder.
        func ecrireIcone(_ image: NSImage?, _ nom: String) {
            guard let image, let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8,
                                                        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                        bytesPerRow: 1024, bitsPerPixel: 32),
                  let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
                Journal.shared.log("Capture icône \(nom) : absente"); return
            }
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
            image.draw(in: NSRect(x: 0, y: 0, width: 256, height: 256))
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: dossier.appending(path: "icone-\(nom).png"))
            Journal.shared.log("Capture : icone-\(nom).png")
        }
        ecrireIcone(Bundle.main.url(forResource: "EnkiAudioIcon", withExtension: "icns").flatMap { NSImage(contentsOf: $0) }, "icns")
        ecrireIcone(NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath), "finder")
        ecrireIcone(NSApp.applicationIconImage, "dock")
        ecrireIcone(NSImage(named: "EnkiAudioIcon"), "catalogue")

        // Dans les deux langues, pour vérifier la traduction ; la langue
        // choisie est remise à la fin.
        let choisie = Langues.shared.langue
        for langue in Langue.allCases {
            Langues.shared.langue = langue
            let s = "\(suffixe)-\(langue.rawValue)"
            capturer(PanneauView(), nom: "panneau", taille: nil, dossier: dossier, suffixe: s)
            // Bibliothèque : au repos, puis une recherche tapée.
            capturer(Bibliotheque().frame(height: 640), nom: "bibliotheque", taille: nil, dossier: dossier, suffixe: s)
            capturer(Bibliotheque(recherche: langue == .francais ? "voix" : "voice", onglet: .audio).frame(height: 640),
                     nom: "bibliotheque-recherche", taille: nil, dossier: dossier, suffixe: s)
            capturer(FenetreInsertion(titre: L("AFTER AUDIO INPUT", "APRÈS ENTRÉE AUDIO"), candidats: { t in
                Insertion.candidats(texte: t, apres: .entree, avant: nil, suites: ["entree>voixNette": 3, "entree>compresseur": 1],
                                    recents: [.egaliseur, .vumetre], plugins: [])
            }, choisir: { _ in }, annuler: {}).padding(30), nom: "recherche-canevas", taille: nil, dossier: dossier, suffixe: s)
            // Demandes (30/10) : la liste, puis une demande ouverte.
            MagasinDemandes.shared.exemple(true)
            capturer(DemandesView(), nom: "demandes", taille: CGSize(width: 980, height: 640), dossier: dossier, suffixe: s)
            capturer(DemandesView(ouverte: "e1"), nom: "demandes-ouverte", taille: CGSize(width: 1100, height: 640), dossier: dossier, suffixe: s)
            MagasinDemandes.shared.exemple(false)
            // 1240 × 720 : taille par défaut de la fenêtre principale. Sans
            // sélection, pour voir l'aperçu de session dans l'inspecteur.
            let selection = Session.shared.selection
            Session.shared.selection = nil
            capturer(FenetrePrincipale(pourCapture: true), nom: "fenetre", taille: CGSize(width: 1240, height: 720), dossier: dossier, suffixe: s)
            Session.shared.selection = selection
            // Chaque onglet des réglages à part, sur 480 points comme la
            // fenêtre : le TabView dessiné hors écran laissait la barre
            // d'onglets vide et déclenchait 144 erreurs CoreUI au lancement.
            capturer(General().frame(width: 480), nom: "reglages-general", taille: nil, dossier: dossier, suffixe: s)
            capturer(ApparenceReglages().frame(width: 480), nom: "reglages-apparence", taille: nil, dossier: dossier, suffixe: s)
            capturer(PiloteReglages().frame(width: 480), nom: "reglages-pilote", taille: nil, dossier: dossier, suffixe: s)
            capturer(RaccourcisReglages().frame(width: 480), nom: "reglages-raccourcis", taille: nil, dossier: dossier, suffixe: s)
            capturer(AvanceReglages().frame(width: 480), nom: "reglages-avance", taille: nil, dossier: dossier, suffixe: s)
            capturer(Form { StreamDeckReglages(pilotageActif: true) }.formStyle(.grouped).frame(width: 480), nom: "reglages-streamdeck", taille: nil, dossier: dossier, suffixe: s)
            capturer(PluginsReglages().frame(width: 480, height: 640), nom: "reglages-plugins", taille: nil, dossier: dossier, suffixe: s)
            capturer(EffetsApp(bundle: "com.apple.Music", nom: "Musique", apercu: ReglageApp(egaliseur: ReglageApp.preregles[4].bandes, boost: true)),
                     nom: "pupitre-effets", taille: nil, dossier: dossier, suffixe: s)
            capturer(SelecteurEspace().padding(12), nom: "selecteur-espace", taille: nil, dossier: dossier, suffixe: s)
            capturer(VStack(spacing: 18) {
                HautParleursVue(source: .stereo, actifs: [true, true], gains: [1, 0.6], canaux: 2) { _ in }
                HautParleursVue(source: .droite, actifs: [true, false], gains: [0.8, 1], canaux: 2) { _ in }
            }.padding(14).frame(width: 290), nom: "haut-parleurs", taille: nil, dossier: dossier, suffixe: s)
            capturer(ListeEnregistrements().padding(18).frame(width: 290), nom: "enregistrements", taille: CGSize(width: 290, height: 420), dossier: dossier, suffixe: s)
        }
        Langues.shared.langue = choisie
        // Blocs agrandis à 2 : égaliseur paramétrique, VU, transcription.
        do {
            func bloc(_ t: TypeModule, _ regler: (inout Noeud) -> Void = { _ in }) -> Noeud {
                var n = Noeud(type: t, x: 0, y: 0); n.reglages.echelleBloc = 2; regler(&n); return n
            }
            var e = EtatVisuel()
            e.texte = "Bonjour à tous et bienvenue dans ce direct. Aujourd'hui on va parler de la nouvelle mise à jour, des modules vidéo et du son, et répondre à vos questions dans le chat."
            e.vuG = -3; e.vuD = -1
            let blocs = [bloc(.egaliseurParam), bloc(.vu), bloc(.transcription)]
            let vue = HStack(alignment: .top, spacing: 16) {
                ForEach(blocs) { n in
                    BlocVue(noeud: n, selectionne: false, etat: e, enMarche: true, actif: true)
                        .frame(width: Mesures.taille(n).width, height: Mesures.taille(n).height)
                }
            }.padding(16)
            capturer(vue, nom: "blocs-agrandis", taille: nil, dossier: dossier, suffixe: suffixe)
            // Bloc Transcription refait (28/10) : taille libre 460 × 320 et
            // un long texte, pour voir défilement et barre d'actions.
            var tr = Noeud(type: .transcription, x: 0, y: 0)
            tr.reglages.largeurBloc = 460; tr.reglages.hauteurBloc = 320
            Transcriptions.shared.modifierDocument(tr.id, String(repeating: e.texte + " ", count: 4))
            capturer(BlocVue(noeud: tr, selectionne: true, etat: e, enMarche: true, actif: true)
                        .frame(width: Mesures.taille(tr).width, height: Mesures.taille(tr).height).padding(16),
                     nom: "transcription-libre", taille: nil, dossier: dossier, suffixe: suffixe)
            // Une sortie en panne : cadre rouge et mention sous le titre.
            var sortie = Noeud(type: .sortie, x: 0, y: 0); sortie.reglages.titre = "ARZOPA"
            let panne = HStack(spacing: 16) {
                BlocVue(noeud: sortie, selectionne: false, etat: EtatVisuel(), enMarche: true, actif: false, panne: "« ARZOPA » ne répond pas")
                    .frame(width: Mesures.taille(sortie).width, height: Mesures.taille(sortie).height)
                BlocVue(noeud: sortie, selectionne: true, etat: EtatVisuel(), enMarche: true, actif: true)
                    .frame(width: Mesures.taille(sortie).width, height: Mesures.taille(sortie).height)
            }.padding(16)
            capturer(panne, nom: "bloc-en-panne", taille: nil, dossier: dossier, suffixe: suffixe)
            // Protection des haut-parleurs (28/10) : le bloc coupé, et l'alerte
            // en tête de son inspecteur (largeur de l'inspecteur : 280 points).
            let coupe = HStack(alignment: .top, spacing: 16) {
                BlocVue(noeud: sortie, selectionne: false, etat: EtatVisuel(), enMarche: false, actif: true, anomalie: Session.Anomalie(boucle: false, detail: ""))
                    .frame(width: Mesures.taille(sortie).width, height: Mesures.taille(sortie).height)
                BlocVue(noeud: sortie, selectionne: true, etat: EtatVisuel(), enMarche: false, actif: true, anomalie: Session.Anomalie(boucle: true, detail: ""))
                    .frame(width: Mesures.taille(sortie).width, height: Mesures.taille(sortie).height)
                AlerteProtection(anomalie: Session.Anomalie(boucle: true, detail: "Cette sortie joue dans « Eko », la carte que lit « Entrée audio » : son son y reviendrait et monterait jusqu'à saturer. Choisis une autre carte pour l'une des deux.")).frame(width: 280)
            }.padding(16)
            capturer(coupe, nom: "protection-hp", taille: nil, dossier: dossier, suffixe: suffixe)
            // Liste des profils (28/10) : un dans la fenêtre en marche, un en
            // arrière-plan, deux arrêtés.
            let liste = ListeProfils(fermer: {}, nouveau: {}, renommer: {}, supprimer: {}, apercu: [
                .init(nom: "Film", etat: .fenetre, fenetre: true, modules: 6, niveau: 0.5),
                .init(nom: "Podcast", etat: .arrierePlan, fenetre: false, modules: 4, niveau: 0.12),
                .init(nom: "Réunion", etat: .arrete, fenetre: false, modules: 5, niveau: 0),
                .init(nom: "Musique", etat: .arrete, fenetre: false, modules: 3, niveau: 0)
            ])
            capturer(liste, nom: "liste-profils", taille: nil, dossier: dossier, suffixe: suffixe)
            // Nom et dossier d'un enregistreur (28/10), largeur de l'inspecteur.
            var voix = Noeud(type: .enregistreur, x: 0, y: 0)
            voix.reglages.titre = "Voix"; voix.reglages.formatEnregistrement = .mp3
            voix.reglages.enrModeleNom = "{profil} · {bloc} {date}"
            capturer(FichierModule(noeud: voix, r: voix.reglages).padding(16).frame(width: 300),
                     nom: "fichier-enregistreur", taille: nil, dossier: dossier, suffixe: suffixe)
            // Réduction de bruit (28/10) : automatique, puis bruit appris.
            let bruitAuto = Noeud(type: .denoise, x: 0, y: 0)
            var bruitAppris = Noeud(type: .denoise, x: 0, y: 0)
            bruitAppris.reglages.denoiseProfil = [Float](repeating: 1e-6, count: Denoise.cases)
            capturer(VStack(spacing: 12) {
                BruitAppris(noeud: bruitAuto, r: bruitAuto.reglages, editeur: false) { _, _ in }
                BruitAppris(noeud: bruitAppris, r: bruitAppris.reglages, editeur: true) { _, _ in }
            }.padding(16).frame(width: 300), nom: "bruit-appris", taille: nil, dossier: dossier, suffixe: suffixe)
            // Décalage des sorties (29/10) : aucun, plus tard, plus tôt.
            capturer(VStack(alignment: .leading, spacing: 18) {
                ForEach([0.0, 130, -130], id: \.self) { ms in
                    DecalageVue(noeud: { var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.retardMs = ms; return s }())
                }
            }.padding(16).frame(width: 300), nom: "decalage-sortie", taille: nil, dossier: dossier, suffixe: suffixe)
            // Transcription : orateur, nom et dossier du fichier texte.
            var orateur = Noeud(type: .transcription, x: 0, y: 0)
            orateur.reglages.orateur = "Emm"
            capturer(VStack(alignment: .leading, spacing: 16) { DossierTranscription(noeud: orateur) }.padding(16).frame(width: 300),
                     nom: "transcription-orateur", taille: nil, dossier: dossier, suffixe: suffixe)
            // Canaux 7.1 : le bloc (centre et côtés choisis) et son inspecteur.
            var film = Noeud(type: .surround, x: 0, y: 0); film.reglages.canauxChoisis = 0b1100_0100
            let salle = HStack(alignment: .top, spacing: 16) {
                BlocVue(noeud: film, selectionne: true, etat: EtatVisuel(), enMarche: false, actif: false)
                    .frame(width: Mesures.taille(film).width, height: Mesures.taille(film).height)
                ReglagesCanauxFilm(noeud: film, apercu: .d71).frame(width: 290)
            }.padding(16)
            capturer(salle, nom: "canaux-71", taille: nil, dossier: dossier, suffixe: suffixe)
            var atmos = Noeud(type: .surround, x: 0, y: 0); atmos.reglages.canauxChoisis = 0b11 | DispositionFilm.d714.masque & ~DispositionFilm.d71.masque
            capturer(ReglagesCanauxFilm(noeud: atmos, apercu: .d714).frame(width: 290).padding(16),
                     nom: "canaux-714", taille: nil, dossier: dossier, suffixe: suffixe)
            // Enregistreur : découpage toutes les 30 min, silence enlevé.
            var enr = Noeud(type: .enregistreur, x: 0, y: 0)
            enr.reglages.enrNouveauMinutes = 30; enr.reglages.enrSilence = .enlever
            capturer(ScrollView { VStack(alignment: .leading, spacing: 12) { ReglagesModule(noeud: enr) } }.frame(width: 290, height: 640).padding(16),
                     nom: "enregistreur-reglages", taille: nil, dossier: dossier, suffixe: suffixe)
            var mix = Noeud(type: .mixeur, x: 0, y: 0)
            mix.reglages.solosMixeur[1] = true; mix.reglages.fondusMixeur[2] = true; mix.reglages.balancesMixeur[0] = -0.4
            capturer(ScrollView { VStack(alignment: .leading, spacing: 12) { ReglagesModule(noeud: mix) } }.frame(width: 290, height: 760).padding(16),
                     nom: "mixeur-reglages", taille: nil, dossier: dossier, suffixe: suffixe)
            // Égaliseur de la barre des menus, agrandi 4 fois : silence, -30 dB,
            // puis 0 dB à quatre instants (0,1 s d'écart).
            let images: [NSImage] = [IconeNiveaux.egaliseur(niveau: 0, temps: 0), IconeNiveaux.egaliseur(niveau: 0.03, temps: 0.3)]
                + (0..<4).map { IconeNiveaux.egaliseur(niveau: 1, temps: Double($0) * 0.1) }
            capturer(HStack(spacing: 18) {
                ForEach(0..<images.count, id: \.self) { k in
                    Image(nsImage: images[k]).resizable().interpolation(.none).frame(width: 64, height: 64)
                        .padding(6).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }
            }.padding(16), nom: "egaliseur-barre", taille: nil, dossier: dossier, suffixe: suffixe)
            let upmix = Noeud(type: .versSurround, x: 0, y: 0)
            capturer(BlocVue(noeud: upmix, selectionne: true, etat: EtatVisuel(), enMarche: false, actif: false)
                        .frame(width: Mesures.taille(upmix).width, height: Mesures.taille(upmix).height).padding(16),
                     nom: "stereo-vers-surround", taille: nil, dossier: dossier, suffixe: suffixe)
            var cinq = Noeud(type: .surround, x: 0, y: 0); cinq.reglages.canauxChoisis = 0b11_0100
            capturer(ReglagesCanauxFilm(noeud: cinq, apercu: .d51).frame(width: 290).padding(16),
                     nom: "canaux-51", taille: nil, dossier: dossier, suffixe: suffixe)
        }
        // Montage : le MP3 de test, normalisé, avec une sélection au milieu.
        do {
            let racine = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            let m = Montage()
            if (try? m.ouvrirToutDeSuite(racine.appending(path: "Fixtures/sinus-1k-3s.mp3"))) != nil, let p = m.piste {
                m.normaliser()
                m.selection = 0..<(p.images / 4)
                m.fondu(entree: true)
                m.selection = (p.images / 2)..<(p.images * 3 / 4)
                capturer(MontageView(montage: m), nom: "montage", taille: CGSize(width: 1000, height: 700), dossier: dossier, suffixe: suffixe)
                // Les trois autres onglets du panneau de l'éditeur (28/10).
                let avant = UserDefaults.standard.string(forKey: "ongletEditeur")
                m.ajouterMarqueur(); m.marqueurs[0].nom = "Intro"
                for o in [OngletEditeur.analyse, .transcription, .marqueurs] {
                    UserDefaults.standard.set(o.rawValue, forKey: "ongletEditeur")
                    // L'analyse se mesure en tâche de fond : 1,5 s laissé à la boucle principale
                    // (la mesure de 3 s de son prend environ 20 ms, marge large).
                    capturer(MontageView(montage: m), nom: "montage-\(o.rawValue)", taille: CGSize(width: 1000, height: 700), dossier: dossier, suffixe: suffixe, attente: o == .analyse ? 1.5 : 0)
                }
                UserDefaults.standard.set(avant, forKey: "ongletEditeur")
                // Séparation tirée (28/10) : 400 points d'onde, puis 10 qui
                // doivent être ramenés au minimum de 80.
                let ondeAvant = UserDefaults.standard.double(forKey: "montageHauteurOnde")
                for (h, nom) in [(400.0, "montage-onde-haute"), (10.0, "montage-onde-basse")] {
                    UserDefaults.standard.set(h, forKey: "montageHauteurOnde")
                    capturer(MontageView(montage: m), nom: nom, taille: CGSize(width: 1000, height: 800), dossier: dossier, suffixe: suffixe)
                }
                UserDefaults.standard.set(ondeAvant, forKey: "montageHauteurOnde")
                m.marqueurs = []
            }
            capturer(MontageView(montage: Montage()), nom: "montage-vide", taille: CGSize(width: 1040, height: 540), dossier: dossier, suffixe: suffixe)
        }
        // 5 colonnes de 188 points et 5 lignes de 148, plus 16 de marge.
        // Tous les modules (29/10 : la planche s'arrêtait aux 25 premiers,
        // sur 43 ; les sources, sorties et blocs vidéo n'y figuraient pas).
        let rangees = (TypeModule.allCases.count + 4) / 5
        capturer(PlancheModules(), nom: "modules", taille: CGSize(width: 5 * 188 + 16, height: CGFloat(rangees) * 148 + 16), dossier: dossier, suffixe: suffixe)
    }

    /// Images de la page GitHub (28/12) : l'app réelle avec des données
    /// d'exemple, en anglais, en sombre, au double (nettes sur un écran
    /// Retina), dans docs/images à la racine du projet. Refaites quand le
    /// numéro de la clé change.
    /// La mise à jour façon Vigyl (29/12), pour la montrer à emm : la
    /// fenêtre (version prête, téléchargement), la carte du panneau et
    /// l'icône dans ses deux couleurs. En français, clair et sombre, dans
    /// _publication/captures-maj. Les états sont des exemples, remis ensuite.
    static func enregistrerMiseAJour() {
        let cle = "capturesMiseAJour2"
        guard !UserDefaults.standard.bool(forKey: cle) else { return }
        UserDefaults.standard.set(true, forKey: cle)
        let dossier = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "_publication/captures-maj", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let maj = MisesAJour.shared
        let avant = (maj.etat, maj.publiee)
        defer { maj.montrerExemple(avant.0, publiee: avant.1) }
        let v = InstallationMiseAJour.Publiee(numero: "1.1", archive: URL(string: "https://github.com/emmgr23/Eko/releases/download/v1.1/Eko-1.1.zip")!,
                                              octets: 31_457_280, empreinte: nil, page: URL(string: "https://github.com/emmgr23/Eko/releases/tag/v1.1")!,
                                              notes: "- Anti-larsen plus rapide pendant la voix\n- Clic droit sur l'icône : Mettre à jour\n- L'icône clignote quand une version sort")
        maj.montrerExemple(.disponible(version: "v1.1", page: v.page), publiee: v)
        capturer(VueMiseAJour(fermer: {}), nom: "fenetre-prete", taille: nil, dossier: dossier, suffixe: "", echelle: 2)
        capturer(CarteMiseAJour().padding(14).frame(width: 340), nom: "carte-panneau", taille: nil, dossier: dossier, suffixe: "", echelle: 2)
        maj.montrerExemple(.disponible(version: "v1.1", page: v.page), publiee: v, installation: .enCours(.telechargement), avancement: 0.46)
        capturer(VueMiseAJour(fermer: {}), nom: "fenetre-telechargement", taille: nil, dossier: dossier, suffixe: "", echelle: 2)
        maj.montrerExemple(.disponible(version: "v1.1", page: v.page), publiee: v, installation: .enCours(.installation), avancement: 0.95)
        capturer(VueMiseAJour(fermer: {}), nom: "fenetre-installation", taille: nil, dossier: dossier, suffixe: "", echelle: 2)
        // L'icône : ordinaire, puis rose, puis violet, comme dans la barre, à 4 fois.
        struct Icones: View {
            @Environment(\.colorScheme) private var schema
            var body: some View {
                let m = IconeNiveaux.enki(enMarche: true)
                HStack(spacing: 28) {
                    Image(nsImage: m).renderingMode(.template).resizable().interpolation(.high).frame(width: 76, height: 64).foregroundStyle(.primary)
                    Image(nsImage: LueurMiseAJour.teinter(m, LueurMiseAJour.teinte(0, sombre: schema == .dark))).resizable().interpolation(.high).frame(width: 76, height: 64)
                    Image(nsImage: LueurMiseAJour.teinter(m, LueurMiseAJour.teinte(5, sombre: schema == .dark))).resizable().interpolation(.high).frame(width: 76, height: 64)
                }
                .padding(24)
            }
        }
        capturer(Icones(), nom: "icone", taille: nil, dossier: dossier, suffixe: "", echelle: 2)
    }

    static func enregistrerPageGitHub() {
        let cle = "capturesGitHub5"
        guard !UserDefaults.standard.bool(forKey: cle) else { return }
        UserDefaults.standard.set(true, forKey: cle)
        VeilleFilPrincipal.occuper("images de la page GitHub")
        defer { VeilleFilPrincipal.liberer() }
        let dossier = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "docs/images", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let choisie = Langues.shared.langue
        Langues.shared.langue = .anglais
        defer { Langues.shared.langue = choisie }
        // Fond plein des blocs : le verre ne se dessine pas hors écran (blocs
        // transparents et titres ternes sur le canevas, 23/12).
        let verre = Apparence.shared.verre
        Apparence.shared.verre = false
        defer { Apparence.shared.verre = verre }
        FichierModule.profilDemo = "Podcast"
        defer { FichierModule.profilDemo = nil }
        // Sombre seulement : une image par vue, comme la page de Vigyl.
        func image<V: View>(_ vue: V, _ nom: String, _ taille: CGSize? = nil) {
            capturer(vue, nom: nom, taille: taille, dossier: dossier, suffixe: "", echelle: 2, noms: (clair: "", sombre: nom), seulementSombre: true)
        }

        // 1. La fenêtre : bibliothèque (360 points, sa largeur propre : à 236
        //    elle était coupée et le canevas la recouvrait, 28/12), canevas
        //    d'un podcast à 100 % (1 190 points de blocs dans 1 220),
        //    inspecteur (290). 560 de haut : les blocs finissent vers 520.
        let demo = CanevasDemo.exemple()
        let comp = demo.graphe.noeuds.first { $0.type == .compresseur }!
        image(HStack(spacing: 0) {
            Bibliotheque().frame(width: 360).clipped()
            Divider()
            CanevasDemo(graphe: demo.graphe, etats: demo.etats, selection: comp.id, zoom: 1).frame(width: 1220).clipped()
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(comp.nom).font(.title3.weight(.semibold))
                    ReglagesModule(noeud: comp, local: .constant(comp.reglages))
                }.padding(16)
            }.frame(width: 290)
        }, "overview", CGSize(width: 1872, height: 560))

        // 2. Tous les modules, avec des niveaux simulés.
        let rangees = (TypeModule.allCases.count + 4) / 5
        image(PlancheModules(), "modules", CGSize(width: 5 * 188 + 16, height: CGFloat(rangees) * 148 + 16))

        // 3. Trouver un module : la recherche de la bibliothèque, et celle
        //    qui s'ouvre quand on lâche un câble dans le vide.
        image(Bibliotheque(recherche: "voice", onglet: .audio).frame(height: 560), "library-search")
        image(FenetreInsertion(titre: L("AFTER AUDIO INPUT", "APRÈS ENTRÉE AUDIO"), candidats: { t in
            Insertion.candidats(texte: t, apres: .entree, avant: nil, suites: ["entree>voixNette": 3, "entree>compresseur": 1],
                                recents: [.egaliseur, .vumetre], plugins: [])
        }, choisir: { _ in }, annuler: {}).padding(30), "canvas-search")

        // 4. Blocs agrandis et transcription en direct, texte d'exemple.
        var e = EtatVisuel()
        e.texte = "Welcome back to the show. Today we talk about the new update, how to route the sound of each app, and we answer your questions from the chat."
        e.vuG = -3; e.vuD = -1
        func bloc(_ t: TypeModule) -> Noeud { var n = Noeud(type: t, x: 0, y: 0); n.reglages.echelleBloc = 2; return n }
        image(HStack(alignment: .top, spacing: 16) {
            ForEach([bloc(.egaliseurParam), bloc(.vu)]) { n in
                BlocVue(noeud: n, selectionne: false, etat: e, enMarche: true, actif: true)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(width: Mesures.taille(n).width, height: Mesures.taille(n).height)
            }
        }.padding(16), "big-blocks")
        var tr = Noeud(type: .transcription, x: 0, y: 0)
        tr.reglages.largeurBloc = 460; tr.reglages.hauteurBloc = 300
        Transcriptions.shared.modifierDocument(tr.id, String(repeating: e.texte + " ", count: 3))
        image(BlocVue(noeud: tr, selectionne: true, etat: e, enMarche: true, actif: true)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(width: Mesures.taille(tr).width, height: Mesures.taille(tr).height).padding(16), "transcription")

        // 5. Sorties : haut-parleurs, décalage, protection.
        image(VStack(spacing: 18) {
            HautParleursVue(source: .stereo, actifs: [true, true], gains: [1, 0.6], canaux: 2) { _ in }
            HautParleursVue(source: .droite, actifs: [true, false], gains: [0.8, 1], canaux: 2) { _ in }
        }.padding(14).frame(width: 290), "speakers")
        image(VStack(alignment: .leading, spacing: 18) {
            ForEach([0.0, 130, -130], id: \.self) { ms in
                DecalageVue(noeud: { var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.retardMs = ms; return s }())
            }
        }.padding(16).frame(width: 300), "output-delay")
        var sortie = Noeud(type: .sortie, x: 0, y: 0); sortie.reglages.titre = "Living room"
        image(HStack(alignment: .top, spacing: 16) {
            BlocVue(noeud: sortie, selectionne: true, etat: EtatVisuel(), enMarche: false, actif: true, anomalie: Session.Anomalie(boucle: true, detail: ""))
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(width: Mesures.taille(sortie).width, height: Mesures.taille(sortie).height)
            AlerteProtection(anomalie: Session.Anomalie(boucle: true, detail: "This output plays into “Eko”, the device that “Audio input” reads: its sound would come back and rise until it clips. Pick another device for one of the two.")).frame(width: 280)
        }.padding(16), "speaker-protection")

        // 6. Surround : 7.1 et 7.1.4.
        var film = Noeud(type: .surround, x: 0, y: 0); film.reglages.canauxChoisis = 0b1100_0100
        image(HStack(alignment: .top, spacing: 16) {
            BlocVue(noeud: film, selectionne: true, etat: EtatVisuel(), enMarche: false, actif: false)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(width: Mesures.taille(film).width, height: Mesures.taille(film).height)
            ReglagesCanauxFilm(noeud: film, apercu: .d71).frame(width: 290)
        }.padding(16), "surround")
        var atmos = Noeud(type: .surround, x: 0, y: 0); atmos.reglages.canauxChoisis = 0b11 | DispositionFilm.d714.masque & ~DispositionFilm.d71.masque
        image(ReglagesCanauxFilm(noeud: atmos, apercu: .d714).frame(width: 290).padding(16), "surround-714")

        // 7. Enregistrer : réglages, nom du fichier, réduction de bruit, mixeur.
        var enr = Noeud(type: .enregistreur, x: 0, y: 0)
        enr.reglages.enrNouveauMinutes = 30; enr.reglages.enrSilence = .enlever
        image(ScrollView { VStack(alignment: .leading, spacing: 12) { ReglagesModule(noeud: enr) } }.frame(width: 290, height: 640).padding(16),
              "recorder-settings")
        var voix = Noeud(type: .enregistreur, x: 0, y: 0)
        voix.reglages.titre = "Voice"; voix.reglages.formatEnregistrement = .mp3
        voix.reglages.enrModeleNom = "{profile} · {block} {date}"
        image(FichierModule(noeud: voix, r: voix.reglages).padding(16).frame(width: 300), "file-naming")
        let bruitAuto = Noeud(type: .denoise, x: 0, y: 0)
        var bruitAppris = Noeud(type: .denoise, x: 0, y: 0)
        bruitAppris.reglages.denoiseProfil = [Float](repeating: 1e-6, count: Denoise.cases)
        image(VStack(spacing: 12) {
            BruitAppris(noeud: bruitAuto, r: bruitAuto.reglages, editeur: false) { _, _ in }
            BruitAppris(noeud: bruitAppris, r: bruitAppris.reglages, editeur: true) { _, _ in }
        }.padding(16).frame(width: 300), "denoise")
        var mix = Noeud(type: .mixeur, x: 0, y: 0)
        mix.reglages.solosMixeur[1] = true; mix.reglages.fondusMixeur[2] = true; mix.reglages.balancesMixeur[0] = -0.4
        image(ScrollView { VStack(alignment: .leading, spacing: 12) { ReglagesModule(noeud: mix) } }.frame(width: 290, height: 700).padding(16),
              "mixer")

        // 8. Effets par app, cartes virtuelles, profils.
        image(EffetsApp(bundle: "com.apple.Music", nom: "Music", apercu: ReglageApp(egaliseur: ReglageApp.preregles[4].bandes, boost: true)), "app-effects")
        image(PiloteReglages().frame(width: 480), "virtual-devices")
        image(ListeProfils(fermer: {}, nouveau: {}, renommer: {}, supprimer: {}, apercu: [
            .init(nom: "Movie", etat: .fenetre, fenetre: true, modules: 6, niveau: 0.5),
            .init(nom: "Podcast", etat: .arrierePlan, fenetre: false, modules: 4, niveau: 0.12),
            .init(nom: "Meeting", etat: .arrete, fenetre: false, modules: 5, niveau: 0),
            .init(nom: "Music", etat: .arrete, fenetre: false, modules: 3, niveau: 0)
        ]), "profiles")

        // 9. Programmation et scripts : deux minuteurs, une règle.
        var soirs = Creneau(); soirs.heure = 20; soirs.minute = 30
        var samedi = Creneau(); samedi.jours = [7]; samedi.heure = 10; samedi.dureeMinutes = 60
        var regle = RegleScript(); regle.evenement = .enregistrement; regle.action = .integree; regle.cible = ActionIntegree.mp3.rawValue
        image(VStack(alignment: .leading, spacing: 12) {
            ForEach([soirs, samedi]) { c in
                LigneCreneau(creneau: .constant(c), supprimer: {})
                    .padding(12).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            LigneRegle(regle: .constant(regle), raccourcis: [], supprimer: {})
                .padding(12).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }.padding(16).frame(width: 420), "automation")

        // 10. Éditeur : le son d'essai, normalisé, une sélection, puis les
        //     trois autres onglets du panneau.
        let racine = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let m = Montage()
        if (try? m.ouvrirToutDeSuite(racine.appending(path: "Fixtures/sinus-1k-3s.mp3"))) != nil, let p = m.piste {
            m.normaliser()
            m.selection = 0..<(p.images / 4)
            m.fondu(entree: true)
            m.selection = (p.images / 2)..<(p.images * 3 / 4)
            let avant = UserDefaults.standard.string(forKey: "ongletEditeur")
            UserDefaults.standard.set(OngletEditeur.effets.rawValue, forKey: "ongletEditeur")
            image(MontageView(montage: m), "editor", CGSize(width: 1000, height: 700))
            m.ajouterMarqueur(); m.marqueurs[0].nom = "Intro"
            // L'analyse se mesure en tâche de fond : 1,5 s laissées à la boucle
            // principale (3 s de son se mesurent en 20 ms environ).
            UserDefaults.standard.set(OngletEditeur.analyse.rawValue, forKey: "ongletEditeur")
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            image(MontageView(montage: m), "editor-analysis", CGSize(width: 1000, height: 700))
            UserDefaults.standard.set(OngletEditeur.marqueurs.rawValue, forKey: "ongletEditeur")
            image(MontageView(montage: m), "editor-markers", CGSize(width: 1000, height: 700))
            UserDefaults.standard.set(avant, forKey: "ongletEditeur")
            m.marqueurs = []
        }

        // 11. Réglages et Demandes.
        image(General().frame(width: 480), "settings-general")
        image(RaccourcisReglages().frame(width: 480), "settings-shortcuts")
        image(AvanceReglages().frame(width: 480), "settings-control")
        image(PluginsReglages().frame(width: 480, height: 600), "settings-plugins")
        image(Form { StreamDeckReglages(pilotageActif: true) }.formStyle(.grouped).frame(width: 480), "stream-deck")
        MagasinDemandes.shared.exemple(true)
        let developpeur = MagasinDemandes.shared.estDeveloppeur
        MagasinDemandes.shared.estDeveloppeur = false
        image(DemandesView(ouverte: "e1"), "requests", CGSize(width: 1100, height: 640))
        MagasinDemandes.shared.estDeveloppeur = developpeur
        MagasinDemandes.shared.exemple(false)
    }

    /// Une vue dessinée hors écran, à l'échelle donnée (1 ou 2).
    static func rendu<V: View>(_ vue: V, taille: CGSize, apparence: NSAppearance.Name, echelle: CGFloat) -> NSBitmapImageRep? {
        let hote = NSHostingView(rootView: vue.background(Color(nsColor: .windowBackgroundColor)))
        hote.appearance = NSAppearance(named: apparence)
        hote.frame = NSRect(origin: .zero, size: taille)
        let fenetre = NSWindow(contentRect: hote.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        fenetre.appearance = NSAppearance(named: apparence)
        fenetre.contentView = hote
        hote.layoutSubtreeIfNeeded()
        guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(taille.width * echelle), pixelsHigh: Int(taille.height * echelle),
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        r.size = taille
        hote.cacheDisplay(in: hote.bounds, to: r)
        return r
    }

    private static func capturer<V: View>(_ vue: V, nom base: String, taille impose: CGSize?, dossier: URL, suffixe: String, attente: TimeInterval = 0,
                                          echelle: CGFloat = 1, noms: (clair: String, sombre: String) = ("clair", "sombre"), seulementSombre: Bool = false) {
        let apparences: [(String, NSAppearance.Name)] = seulementSombre ? [(noms.sombre, .darkAqua)] : [(noms.clair, .aqua), (noms.sombre, .darkAqua)]
        for (nom, apparence) in apparences { autoreleasepool {
            // Fond explicite : cacheDisplay n'inclut pas le fond de la fenêtre,
            // la version sombre sortait vide (texte blanc sur transparent).
            let hote = NSHostingView(rootView: vue.background(Color(nsColor: .windowBackgroundColor)))
            hote.appearance = NSAppearance(named: apparence)
            let taille = impose ?? hote.fittingSize
            hote.frame = NSRect(origin: .zero, size: taille)
            let fenetre = NSWindow(contentRect: hote.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            fenetre.appearance = NSAppearance(named: apparence)
            fenetre.backgroundColor = .windowBackgroundColor
            fenetre.contentView = hote
            // Fermée à la fin de la capture : le 23/12, 101 fenêtres hors écran
            // restaient ouvertes après la série (alerte d'AppKit au-delà de 100).
            fenetre.isReleasedWhenClosed = false
            // Vue retirée avant la fermeture : SwiftUI gardait la fenêtre en vie.
            defer { fenetre.contentView = nil; fenetre.close() }
            hote.layoutSubtreeIfNeeded()
            if attente > 0 {
                RunLoop.main.run(until: Date().addingTimeInterval(attente))
                hote.layoutSubtreeIfNeeded()
            }
            // Échelle 2 pour le site (31/10) : la fenêtre hors écran rend à 1,
            // trop flou sur un écran Retina ; même taille en points, pixels doublés.
            let rep: NSBitmapImageRep
            if echelle == 1 {
                guard let r = hote.bitmapImageRepForCachingDisplay(in: hote.bounds) else { return }
                rep = r
            } else {
                guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(taille.width * echelle), pixelsHigh: Int(taille.height * echelle),
                                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
                r.size = taille
                rep = r
            }
            hote.cacheDisplay(in: hote.bounds, to: rep)
            let url = dossier.appending(path: seulementSombre ? "\(base).png" : "\(base)-\(nom)\(suffixe).png")
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: url)
                Journal.shared.log("Capture : \(url.lastPathComponent) \(rep.pixelsWide)×\(rep.pixelsHigh) pixels")
            }
        } }
    }
}
/// Les 13 visuels avec des niveaux simulés, pour vérifier leur dessin.
struct PlancheModules: View {
    /// Tournage de la vidéo (01/01) : l'état de chaque image, à la place des niveaux fixes.
    var etatImpose: EtatVisuel? = nil
    private var etat: EtatVisuel {
        if let etatImpose { return etatImpose }
        var e = EtatVisuel()
        // -6 dB à gauche, -10 dB à droite, crête à -3 dB.
        e.g = 0.501; e.d = 0.316; e.crete = 0.708; e.tenue = 10
        e.historique = (0..<EtatVisuel.longueurHistorique).map { Float(0.05 + 0.6 * abs(sin(Double($0) / 5))) }
        e.reductionDB = 3.2
        e.secondesEnregistrees = 42
        e.vuG = -3; e.vuD = 1
        e.entrees = [0.5, 0.2, 0.05, 0, 0]
        return e
    }

    private func noeud(_ t: TypeModule) -> Noeud {
        var n = Noeud(type: t, x: 0, y: 0)
        n.reglages.peripheriqueUID = ""
        n.reglages.gainDB = -4
        n.reglages.balance = -0.4
        n.reglages.modeCanaux = .inverser
        n.reglages.bandesDB = [4, 3, 1, 0, -2, -1, 0, 2, 4, 5]
        n.reglages.delaiMs = 250
        n.reglages.tonaliteHz = 1000
        n.reglages.gravesDB = 4; n.reglages.aigusDB = -3
        n.reglages.pan = 0.5
        n.reglages.largeur = 1.5; n.reglages.enrichirMono = 0.4
        n.reglages.bandesParam[1].gainDB = -4; n.reglages.bandesParam[3].gainDB = 5
        n.reglages.gainsMixeur = [0, -6, 4, -20, 0]; n.reglages.muetsMixeur[3] = true
        n.reglages.entreeChoisie = 1
        return n
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(172), spacing: 16), count: 5), spacing: 16) {
            ForEach(TypeModule.allCases) { t in
                VStack(alignment: .leading, spacing: 6) {
                    Text(t.nom).font(.callout.weight(.semibold))
                    Text(noeud(t).resume).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    VisuelModule(noeud: noeud(t), etat: etat, vivant: true)
                }
                .padding(10)
                .frame(width: 172, height: 132)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                // Les aperçus vidéo ont une hauteur minimale plus grande que
                // la case de la planche : coupés au bord, pas par-dessus la suivante.
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(8)
    }
}

/// Un canevas d'exemple pour le site (31/10) : les mêmes câbles, blocs et
/// ronds que Canevas, sur un graphe inventé, sans toucher à la session.
struct CanevasDemo: View {
    let graphe: Graphe
    let etats: [UUID: EtatVisuel]
    let selection: UUID?
    let zoom: CGFloat
    /// Vidéo de présentation (01/01) : l'instant où chaque bloc apparaît, en
    /// secondes, et l'instant du film. Un bloc absent de la table est là dès
    /// le départ. Un bloc apparaît en 0,4 s (fondu et 10 points de glissé) ;
    /// un câble se trace en 0,6 s, 0,2 s après que ses deux blocs sont là.
    var apparitions: [UUID: Double] = [:]
    var instant: Double = .infinity

    private func presence(_ id: UUID) -> Double {
        guard let a = apparitions[id] else { return 1 }
        let x = min(1, max(0, (instant - a) / 0.4)); return x * x * (3 - 2 * x)
    }
    private func trace(_ l: Liaison) -> Double {
        let a = max(apparitions[l.de] ?? -10, apparitions[l.vers] ?? -10) + 0.2
        let x = min(1, max(0, (instant - a) / 0.6)); return x * x * (3 - 2 * x)
    }

    var body: some View {
        Grille(zoom: zoom, decalage: .zero)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(graphe.liaisons) { l in
                        if let a = graphe.noeud(l.de), let b = graphe.noeud(l.vers), trace(l) > 0 {
                            // Le son ne passe qu'une fois le câble tracé en entier.
                            Cable(depart: Mesures.portSortie(a), arrivee: Mesures.portEntree(b, l.entree), actif: true,
                                  image: a.type.mediaSortie == .image, son: trace(l) >= 1 ? etats[a.id] : nil, trace: trace(l))
                        }
                    }
                    ForEach(graphe.noeuds) { n in
                        // Fond plein : verre et matériaux ne se dessinent pas
                        // dans une fenêtre hors écran (blocs transparents le 31/10).
                        BlocVue(noeud: n, selectionne: n.id == selection, etat: etats[n.id] ?? EtatVisuel(), enMarche: true, actif: true)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .frame(width: Mesures.taille(n).width, height: Mesures.taille(n).height)
                            .opacity(presence(n.id))
                            .position(x: n.x, y: n.y + 10 * (1 - presence(n.id)))
                    }
                    ForEach(graphe.noeuds) { n in
                        ForEach(0..<n.type.nombreEntrees, id: \.self) { k in
                            PortVue(teinte: n.type.categorie.teinte, relie: graphe.entreeDe(n.id, rond: k) != nil, petit: n.type.nombreEntrees > 1)
                                .opacity(presence(n.id))
                                .offset(y: 10 * (1 - presence(n.id)))
                                .position(Mesures.portEntree(n, k))
                        }
                        if n.type.aUneSortie {
                            PortVue(teinte: n.type.categorie.teinte, relie: !graphe.enfants(n.id).isEmpty)
                                .opacity(presence(n.id))
                                .offset(y: 10 * (1 - presence(n.id)))
                                .position(Mesures.portSortie(n))
                        }
                    }
                }
                .frame(width: 1600, height: 1100, alignment: .topLeading)
                .scaleEffect(zoom, anchor: .topLeading)
            }
            .clipped()
    }

    /// Un podcast type : micro nettoyé et compressé, musique, mixés vers le
    /// casque et un enregistreur. Positions en points du canevas (blocs de
    /// 172 × 132), 50 points d'écart entre deux blocs.
    static func exemple() -> (graphe: Graphe, etats: [UUID: EtatVisuel]) {
        func n(_ t: TypeModule, _ x: CGFloat, _ y: CGFloat, _ titre: String = "") -> Noeud {
            var m = Noeud(type: t, x: x, y: y)
            if !titre.isEmpty { m.reglages.titre = titre }
            // La carte que suit macOS : pas de cadre rouge « aucune carte ».
            m.reglages.peripheriqueUID = Peripheriques.uidSysteme
            return m
        }
        let micro = n(.entree, 120, 110, "Microphone")
        var musique = n(.application, 120, 290, "Music")
        musique.reglages.appBundle = "com.apple.Music"
        musique.reglages.appNom = "Music"
        let voix = n(.voixNette, 350, 110)
        let comp = n(.compresseur, 580, 110)
        let mix = n(.mixeur, 810, 200)
        let casque = n(.sortie, 1100, 110, "Headphones")
        let enr = n(.enregistreur, 1100, 290, "Podcast")
        var g = Graphe()
        g.noeuds = [micro, musique, voix, comp, mix, casque, enr]
        g.liaisons = [
            Liaison(de: micro.id, vers: voix.id), Liaison(de: voix.id, vers: comp.id),
            Liaison(de: comp.id, vers: mix.id, entree: 0), Liaison(de: musique.id, vers: mix.id, entree: 1),
            Liaison(de: mix.id, vers: casque.id), Liaison(de: mix.id, vers: enr.id),
        ]
        // Niveaux simulés : -6 dB à gauche, -8 à droite, crête à -3 dB,
        // 3,2 dB de réduction au compresseur, 12 min 34 enregistrées.
        var e = EtatVisuel()
        e.g = 0.501; e.d = 0.398; e.crete = 0.708; e.tenue = 10
        e.historique = (0..<EtatVisuel.longueurHistorique).map { Float(0.08 + 0.5 * abs(sin(Double($0) / 4))) }
        e.reductionDB = 3.2
        e.secondesEnregistrees = 754
        e.vuG = -4; e.vuD = -6
        e.entrees = [0.5, 0.25, 0, 0, 0]
        var etats: [UUID: EtatVisuel] = [:]
        for m in g.noeuds { etats[m.id] = e }
        return (g, etats)
    }
}

#endif
