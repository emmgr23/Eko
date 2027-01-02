//
//  EnkiAudioApp.swift
//  Eko
//
//  App de barre des menus, sans icône dans le Dock (LSUIElement = YES).
//

import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) var shared: AppDelegate?
    let testAudio = TestAudio()

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    /// Vrai quand le code tourne dans un aperçu Xcode : on n'y démarre rien,
    /// sinon l'aperçu crée une deuxième icône dans la barre des menus
    /// (constaté le 25/10 après un rendu d'aperçu à 09:20).
    static let dansUnApercu = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Self.dansUnApercu else { return }
        fermerLesAutresInstances()
        // Dock : 28/10 à 9 h 43, carré vide (l'icône d'attente de macOS)
        // alors que l'app contient bien l'icône (captures icone-*.png). On
        // la donne nous-mêmes à la tuile du Dock, depuis le catalogue (variante
        // claire ou sombre selon l'apparence), sinon depuis le .icns.
        IconeDock.appliquer()
        VeilleFilPrincipal.demarrer()
        PiloteMIDI.shared.demarrer()
        PolitiqueApp.surveiller()
        _ = Session.shared
        Programmateur.shared.demarrer()
        RaccourcisClavier.shared.installer()
        Pupitre.shared.demarrerSiBesoin()
        if Preferences.shared.pilotageActif { ServeurPilotage.shared.demarrer() }
        if Preferences.shared.compatOBS { CompatOBS.shared.demarrer() }
        // Sans icône dans la barre des menus : Dock et fenêtre principale.
        if !Preferences.shared.afficherDansBarre {
            Preferences.shared.appliquerPolitique()
            DispatchQueue.main.async { Ouvreur.ouvrirFenetre() }
        }
        AgentLancement.mettreAJour()
        MisesAJour.shared.nettoyerApresInstallation()
        MisesAJour.shared.verifierSiBesoin()
        // Clic droit sur l'icône de la barre des menus : le menu avec Mettre à jour.
        MenuBarre.shared.ecouter()
        // Eko reste ouvert des jours dans la barre des menus : la vérification
        // repasse toutes les 6 h (verifierSiBesoin attend 5 h 30 entre deux).
        Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in MisesAJour.shared.verifierSiBesoin() }
        }
        // Demandes (30/10) : la clé qui signe les décisions d'emm, créée une
        // fois par une version de développement, écrite au journal pour être
        // gravée dans CleDeveloppeur.publiqueGravee.
        if let cle = CleDeveloppeur.preparer() {
            Journal.shared.log("Demandes : clé publique du développeur \(cle) ; gravée \(CleDeveloppeur.estCeMac ? "oui" : "non") ; iCloud \(DemandesCloud.aLaCapacite ? "présent" : "absent de la signature")")
        }
        #if DEBUG
        // Lecture seule du tableau au lancement : le journal dit si iCloud répond.
        Task { await MagasinDemandes.shared.actualiser() }
        #endif
        let session = Session.shared
        // Version de développement (29/10) : le démarrage automatique attend
        // la fin des tests du lancement (environ 2 min 30), sinon les tests
        // qui touchent aux cartes son sont tous sautés (14 h 31 et 14 h 46).
        func demarrerAuto() {
            #if DEBUG
            TestAudio.demarrageApresTests = true
            Journal.shared.log("Démarrage automatique après les tests du lancement (version de développement)")
            #else
            session.demarrer()
            #endif
        }
        if UserDefaults.standard.bool(forKey: "demarrageAuto") || session.graphe.automatismes.demarrageAuto {
            Journal.shared.log("Démarrage automatique du profil « \(session.profilActif) »")
            demarrerAuto()
        } else if let autre = session.profils.first(where: { session.automatismes(de: $0).demarrageAuto }) {
            // Un autre profil est marqué « démarrer à l'ouverture » : il
            // démarre en arrière-plan, la fenêtre reste sur le dernier profil
            // ouvert (14/11, 14 h 03 : ouvert sur « test », Eko revenait
            // sur « Azorpa » à chaque lancement).
            Journal.shared.log("Démarrage automatique du profil « \(autre) » en arrière-plan, fenêtre sur « \(session.profilActif) »")
            #if DEBUG
            TestAudio.arrierePlanApresTests = autre
            #else
            session.demarrerArrierePlan(autre)
            #endif
        }
        // Relevé du service audio de macOS, 2 s après l'ouverture.
        Task {
            try? await Task.sleep(for: .seconds(2))
            Journal.shared.log(await DiagnosticAudio.releve())
        }
        #if DEBUG
        // Icône neuve (28/10) : l'app en marche a la bonne icône (captures
        // icone-*.png, 9 h 37) mais le Dock gardait un carré blanc en cache.
        // On réinscrit l'app auprès de Launch Services à chaque lancement.
        Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister")
            p.arguments = ["-f", Bundle.main.bundlePath]
            try? p.run(); p.waitUntilExit()
            let code = p.terminationStatus
            await MainActor.run { Journal.shared.log("Icône : app réinscrite auprès de Launch Services (code \(code))") }
        }
        Banc.lancer()
        CapturePanneau.enregistrer()
        CapturePanneau.enregistrerPageGitHub()
        CapturePanneau.enregistrerMiseAJour()
        Tournage.lancer()
        Task {
            // Les tests tournent en partie sur le fil principal (encodages,
            // lectures de fichiers : 0,5 à 1,5 s le 29/10) : leurs LENTEURs
            // restent notées, avec ce contexte pour ne pas les confondre.
            VeilleFilPrincipal.contexte = "pendant les tests du lancement, débogage"
            defer { VeilleFilPrincipal.contexte = nil }
            // Série courte (15/11) : si TestsSeuls.txt est à la racine du
            // projet, seuls les tests qu'il nomme tournent (« echo », « cartes »,
            // un par ligne), pour chercher une panne sans attendre les 4 min
            // de la série complète. Fichier retiré : la série complète revient.
            let fichierSeuls = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "TestsSeuls.txt")
            if let seuls = try? String(contentsOf: fichierSeuls, encoding: .utf8) {
                let mots = Set(seuls.lowercased().split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
                Journal.shared.log("Tests du lancement : série courte \(mots.sorted()) (TestsSeuls.txt)")
                if mots.contains("cartes") {
                    let noms = Peripheriques.tous().map { "\($0) « \(Peripheriques.nom($0)) » \(Peripheriques.uid($0))" }
                    Journal.shared.log("Cartes de macOS (\(noms.count)) : " + noms.joined(separator: " ; "))
                }
                if mots.contains("echo") {
                    await testAudio.materiel("TEST ANNULATION D'ÉCHO", enki: false) { await testAudio.testerAnnulationEcho() }
                    await testAudio.materiel("TEST ÉCHO DANS ENKI", enki: false) { await testAudio.testerEchoDansEnki() }
                    await testAudio.materiel("TEST ÉCHO DANS ENKI (fil principal)", enki: false) { await testAudio.testerEchoDansEnki(horsFil: false) }
                    await testAudio.materiel("TEST ANNULATION D'ÉCHO (fil principal)", enki: false) { await testAudio.testerAnnulationEcho(horsFil: false) }
                    await testAudio.materiel("TEST ANNULATION D'ÉCHO", enki: false) { await testAudio.testerAnnulationEcho() }
                }
                return
            }
            // D'abord : la boucle de la carte Eko (soir du 27/10, son
            // absent dans les sessions).
            await testAudio.materiel("TEST BOUCLE ENKI") { await testAudio.testerBoucleEnki() }
            await testAudio.materiel("TEST CARTES AJOUTÉES") { await testAudio.testerCartesAjoutees() }
            await testAudio.testerGraphe()
            await testAudio.testerAiguillage()
            await testAudio.testerFormats()
            await testAudio.testerTranscription()
            await testAudio.testerDiffusion()
            await testAudio.testerScripts()
            // Sans carte son : tonalité, moteur 3D et enregistreurs seulement.
            await testAudio.testerVersSurround()
            await testAudio.testerSpatial()
            await testAudio.testerDeuxMoteurs()
            await Session.shared.testerArrierePlan()
            await Session.shared.testerNomsFichiers()
            Session.shared.testerScripts()
            await Session.shared.testerActionsIntegrees()
            Session.shared.testerAupreset()
            await testAudio.testerIsolation()
            await testAudio.testerEtiquettes()
            #if canImport(WhisperKit)
            await testAudio.testerWhisper()
            // Une fois : le grand modèle rapide, pour mesurer sa qualité.
            if !UserDefaults.standard.bool(forKey: "testWhisperTurboFait") {
                UserDefaults.standard.set(true, forKey: "testWhisperTurboFait")
                await testAudio.testerWhisper(.turbo)
            }
            #endif
            // Qwen3-ASR par l'installation de Nemeka (28/10).
            await testAudio.testerQwen()
            testAudio.testerCoutDecoupage()
            // Tests qui ouvrent les cartes son, changent la sortie du Mac ou
            // passent par le pilote : jamais pendant une session.
            await testAudio.materiel("TEST RÉGLAGES") { await testAudio.testerReglages() }
            await testAudio.materiel("TEST LOT 1") { await testAudio.testerLot1() }
            await testAudio.materiel("TEST SOURCES SPÉCIALES") { await testAudio.testerSourcesSpeciales() }
            await testAudio.testerPlugins()
            await testAudio.testerPilotage()
            await testAudio.testerCompatOBS()
            await testAudio.testerMIDI()
            await testAudio.testerTableSons()
            // Une fois : il passe la sortie du Mac sur Eko pendant 3 s.
            if !UserDefaults.standard.bool(forKey: "testCaptureSortieEnkiFait2") {
                // Marqué fait seulement s'il a vraiment tourné (pas sauté).
                await testAudio.materiel("TEST CAPTURE SORTIE ENKI") { UserDefaults.standard.set(true, forKey: "testCaptureSortieEnkiFait2"); await testAudio.testerCaptureSortieEnki() }
            }
            await testAudio.materiel("TEST FRÉQUENCE") { await Session.shared.testerFrequenceSession() }
            await testAudio.materiel("TEST BOUCLE") { await Session.shared.testerBoucle() }
            await testAudio.materiel("TEST CARTE DÉBRANCHÉE") { await Session.shared.testerDebranchee() }
            await testAudio.testerResolutions()
            await testAudio.materiel("TEST PUPITRE") { await testAudio.testerPupitre() }
            await testAudio.testerMontage()
            await testAudio.materiel("TEST CHOIX D'APP") { await testAudio.testerChoixApp() }
            await testAudio.materiel("TEST SURVEILLANCE DES SORTIES") { await testAudio.testerSurveillanceSorties() }
            await testAudio.materiel("TEST RÉSERVE ANCRÉE") { await testAudio.testerReserveAncree() }
            await testAudio.materiel("TEST ÉCOUTE DIRECTE", enki: false) { await testAudio.testerEcouteDirecte() }
            await testAudio.materiel("TEST GARDE ANTI-LARSEN", enki: false) { await testAudio.testerGardeLarsen() }
            await testAudio.materiel("TEST ANNULATION D'ÉCHO", enki: false) { await testAudio.testerAnnulationEcho() }
            // Comparaison provisoire (15/11) : moteur de voix mis en route sur
            // le fil principal, comme jusqu'au 14/11 (12,7 à 24,8 dB effacés),
            // contre hors du fil (2,8 et 3,7 dB le 15/11, pièce plus calme).
            await testAudio.materiel("TEST ANNULATION D'ÉCHO (fil principal)", enki: false) { await testAudio.testerAnnulationEcho(horsFil: false) }
            await testAudio.materiel("TEST ÉCHO DANS ENKI", enki: false) { await testAudio.testerEchoDansEnki() }
            await testAudio.materiel("TEST RÉPARTITION") { await testAudio.testerRepartition() }
            await testAudio.materiel("TEST VOLUME DES TOUCHES") { await testAudio.testerVolumeTouches() }
            // Une fois seulement (réussis le 27/10 à 23 h 51) : ils changent la
            // disposition de la carte Eko, ce qui coupe le son des apps
            // qui jouent dessus.
            if !UserDefaults.standard.bool(forKey: "testsDispositionFaits") {
                UserDefaults.standard.set(true, forKey: "testsDispositionFaits")
                await testAudio.materiel("TEST 7.1") { await testAudio.testerSurround() }
                await testAudio.materiel("TEST DISPOSITIONS") { await testAudio.testerDispositions() }
            }
            await testAudio.materiel("TEST RETARD") { await testAudio.testerRetard() }
            await testAudio.materiel("TEST RETARD EN DIRECT") { await testAudio.testerRetardEnDirect() }
            // Une fois : il passe la carte Eko en 7.1 pendant 3 s.
            if !UserDefaults.standard.bool(forKey: "testPaireSortieFait") {
                // Marqué fait seulement s'il a vraiment tourné (pas sauté).
                await testAudio.materiel("TEST CANAUX DE LA SORTIE") { UserDefaults.standard.set(true, forKey: "testPaireSortieFait"); await testAudio.testerPaireSortie() }
            }
            // Une seule fois : il change la sortie du Mac pendant 1 s.
            if !UserDefaults.standard.bool(forKey: "testReanimationFait") {
                UserDefaults.standard.set(true, forKey: "testReanimationFait")
                await testAudio.materiel("TEST RÉANIMATION") { await testAudio.testerReanimation() }
            }
            await testAudio.materiel("TEST SORTIE ÉCARTÉE") { await testAudio.testerSortieEcartee() }
            if let autre = TestAudio.arrierePlanApresTests {
                TestAudio.arrierePlanApresTests = nil
                Journal.shared.log("Tests du lancement finis : démarrage automatique de « \(autre) » en arrière-plan")
                Session.shared.demarrerArrierePlan(autre)
            }
            if TestAudio.demarrageApresTests {
                TestAudio.demarrageApresTests = false
                if !Session.shared.enMarche {
                    Journal.shared.log("Tests du lancement finis : démarrage automatique du profil « \(Session.shared.profilActif) »")
                    Session.shared.demarrer()
                }
            }
            let raccourcis = await Task.detached { Raccourcis.liste() }.value
            Journal.shared.log("Raccourcis de l'utilisateur lus par « shortcuts list » : \(raccourcis.count)")
            // Jusqu'à réussite : le premier essai déclenche la demande
            // d'autorisation de macOS, et échoue tant qu'elle n'est pas donnée.
            if !UserDefaults.standard.bool(forKey: "testCaptureFait") {
                await testAudio.materiel("TEST CAPTURE") {
                    if await testAudio.testerCapture() { UserDefaults.standard.set(true, forKey: "testCaptureFait") }
                }
            }
            // Une seule fois : les profils (copie, renommage, retour, suppression).
            if !UserDefaults.standard.bool(forKey: "testProfilsFait") {
                UserDefaults.standard.set(true, forKey: "testProfilsFait")
                TestAudio.testerProfils()
            }
            // Une seule fois : vérifier que le son traverse la carte Eko
            // Audio installée le 25/10 (muet, 15 s, rond orange pendant le test).
            if Pilote.installe && !UserDefaults.standard.bool(forKey: "testCarteEnkiFait") && !session.enMarche {
                UserDefaults.standard.set(true, forKey: "testCarteEnkiFait")
                await testAudio.materiel("TEST CARTE ENKI") { await testAudio.lancer(carte: "Eko") }
            }
        }
        #endif
    }

    /// Une seule instance à la fois : la nouvelle remplace l'ancienne.
    private func fermerLesAutresInstances() {
        let moi = ProcessInfo.processInfo.processIdentifier
        let id = Bundle.main.bundleIdentifier ?? "com.emm.EnkiAudio"
        let autres = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != moi }
        for app in autres {
            let poli = app.terminate()
            Journal.shared.log("Autre instance d'Eko trouvée (pid \(app.processIdentifier)) : fermeture \(poli ? "demandée" : "refusée, arrêt forcé")")
            if !poli { app.forceTerminate() }
        }
    }

    /// Clic sur l'icône du Dock sans fenêtre ouverte : la fenêtre principale.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { Ouvreur.ouvrirFenetre() }
        return true
    }

    /// Un enregistrement en cours ne se perd pas sur un ⌘Q distrait.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard Preferences.shared.confirmerQuitter, Session.shared.enregistreEnCours else { return .terminateNow }
        let alerte = NSAlert()
        alerte.messageText = L("A recording is in progress", "Un enregistrement est en cours")
        alerte.informativeText = L("Quitting stops the session and closes the files being recorded.",
                                   "Quitter arrête la session et ferme les fichiers en cours d'enregistrement.")
        alerte.addButton(withTitle: L("Quit", "Quitter"))
        alerte.addButton(withTitle: L("Cancel", "Annuler"))
        NSApp.activate()
        return alerte.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    /// À la fermeture : arrêt propre et sortie du Mac rétablie.
    func applicationWillTerminate(_ notification: Notification) {
        Session.shared.arreter()
        Session.shared.arreterTousArrierePlan()
        Pupitre.shared.arreter()
        ServeurPilotage.shared.arreter()
        Session.shared.enregistrerMaintenant()
    }
}

@main
struct EnkiAudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let session = Session.shared
    @Bindable private var preferences = Preferences.shared

    var body: some Scene {
        MenuBarExtra(isInserted: Binding(get: { !AppDelegate.dansUnApercu && preferences.afficherDansBarre },
                                         set: { preferences.afficherDansBarre = $0 })) {
            PanneauView()
        } label: {
            IconeBarreMenus()
        }
        .menuBarExtraStyle(.window)

        Window("Eko", id: "principale") {
            FenetrePrincipale()
        }
        // Sans icône dans la barre des menus, la fenêtre s'ouvre au lancement.
        .defaultLaunchBehavior(Preferences.shared.afficherDansBarre ? .automatic : .presented)
        .defaultSize(width: 1240, height: 720)
        .windowResizability(.contentMinSize)

        Window(L("Eko Log", "Journal Eko"), id: "journal") {
            JournalView()
        }

        // Les demandes de fonctions (30/10), comme dans Nemek et NabuKey.
        Window(L("Feature Requests", "Demandes de fonctions"), id: "demandes") {
            DemandesView()
        }
        .defaultSize(width: 980, height: 680)

        Settings {
            ReglagesView()
        }
        .defaultSize(width: 760, height: 480)
    }
}

/// Icône de la barre des menus, choisie dans les réglages. Toujours dessinée
/// tant qu'elle est affichée : elle dépose l'action d'ouverture de fenêtre
/// pour les raccourcis clavier et l'icône du Dock.
struct IconeBarreMenus: View {
    private let session = Session.shared
    private let preferences = Preferences.shared
    private let maj = MisesAJour.shared
    @Environment(\.openWindow) private var ouvrirFenetre
    @Environment(\.colorScheme) private var schema
    /// Change à chaque teinte du clignotement (LueurMiseAJour) : l'icône se redessine.
    @State private var instant = Date()

    var body: some View {
        Group {
            if maj.prete {
                // Une mise à jour attend : la même icône, peinte en rose et violet.
                let _ = instant
                Image(nsImage: LueurMiseAJour.teinter(modele, LueurMiseAJour.teinte(LueurMiseAJour.rang(.now).rang, sombre: schema == .dark)))
                    .accessibilityLabel(L("Eko: an update is ready", "Eko : une mise à jour est prête"))
            } else {
                icone
            }
        }
            .onAppear { if Ouvreur.action == nil { Ouvreur.action = ouvrirFenetre } }
            // Le clignotement ne tourne que pendant une mise à jour prête.
            .task(id: maj.prete) {
                while maj.prete && !Task.isCancelled {
                    let suivant = LueurMiseAJour.rang(.now).suivant
                    try? await Task.sleep(for: .seconds(max(0.02, suivant.timeIntervalSinceNow)))
                    instant = .now
                }
            }
    }

    /// L'icône du moment en image modèle, pour la peindre.
    private var modele: NSImage {
        if session.enMarche && preferences.animationBarre == .egaliseur {
            return IconeNiveaux.egaliseur(niveau: max(session.picGauche, session.picDroit), temps: Date().timeIntervalSinceReferenceDate)
        } else if session.enMarche && preferences.animationBarre == .vumetre {
            return IconeNiveaux.image(gauche: session.picGauche, droite: session.picDroit)
        } else if preferences.iconeBarre.estImage {
            return IconeNiveaux.enki(enMarche: session.enMarche)
        }
        // 15 points, la taille des symboles de la barre des menus.
        let i = NSImage(systemSymbolName: preferences.iconeBarre.symbole(enMarche: session.enMarche), accessibilityDescription: "Eko")?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular)) ?? NSImage(size: IconeNiveaux.taille)
        i.isTemplate = true
        return i
    }

    @ViewBuilder private var icone: some View {
        Group {
            if session.enMarche && preferences.animationBarre == .egaliseur {
                // Redessinée à chaque relevé des niveaux (20 par seconde) : le
                // temps fait bouger les barres, le niveau leur hauteur.
                Image(nsImage: IconeNiveaux.egaliseur(niveau: max(session.picGauche, session.picDroit), temps: Date().timeIntervalSinceReferenceDate))
            } else if session.enMarche && preferences.animationBarre == .vumetre {
                Image(nsImage: IconeNiveaux.image(gauche: session.picGauche, droite: session.picDroit))
            } else if preferences.iconeBarre.estImage {
                Image(nsImage: IconeNiveaux.enki(enMarche: session.enMarche))
            } else {
                Image(systemName: preferences.iconeBarre.symbole(enMarche: session.enMarche))
            }
        }
    }
}


/// Icône du Dock en pixels (28/10, 9 h 44 : le carré d'attente restait même
/// avec applicationIconImage, car l'image du catalogue n'est qu'une référence
/// que le Dock fait rendre par le service d'icônes de macOS, qui échoue ici).
/// On la dessine nous-mêmes dans une image bitmap de 512 × 512 pixels, que
/// le Dock affiche telle quelle, et on la redessine quand l'apparence change.
enum IconeDock {
    private static var observateur: NSKeyValueObservation?
    private static var dejaJournalise = false
    private static var copiesJournalisees: [String] = []

    static func appliquer() {
        // Clair ou sombre imposé dans les Réglages (29/10) : l'image exportée
        // d'Icon Composer ; « Système » : l'icône de l'app, dessinée dans
        // l'apparence en cours.
        let style = Preferences.shared.styleIcone
        let imposee = style == .systeme ? nil : style.image(sombreActif: false)
        let source = imposee
            ?? Bundle.main.url(forResource: "EnkiAudioIcon", withExtension: "icns").flatMap { NSImage(contentsOf: $0) }
            ?? NSImage(named: "EnkiAudioIcon")
        guard let source,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 512, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 2048, bitsPerPixel: 32),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            Journal.shared.log("Icône : introuvable dans l'app, le Dock garde celle de macOS")
            return
        }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            source.draw(in: NSRect(x: 0, y: 0, width: 512, height: 512))
        }
        NSGraphicsContext.restoreGraphicsState()
        // Pixels réellement opaques : une icône vide ne doit pas passer pour bonne.
        var opaques = 0
        if let p = rep.bitmapData { for k in stride(from: 3, to: 512 * 512 * 4, by: 4 * 16) where p[k] > 128 { opaques += 1 } }
        let image = NSImage(size: NSSize(width: 512, height: 512))
        image.addRepresentation(rep)
        NSApp.applicationIconImage = image
        NSApp.dockTile.display()
        // Une ligne au premier dessin seulement : redessinée à chaque ouverture
        // de la fenêtre, elle remplissait le journal (28/10, 10 h 28).
        if !dejaJournalise {
            dejaJournalise = true
            Journal.shared.log("Icône : dessinée en pixels pour le Dock (512 × 512, \(opaques) points opaques sur 16 384 relevés)")
        }
        // Quelles copies d'Eko tournent : la tuile vue peut être une autre copie.
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .map { "\($0.processIdentifier) \($0.bundleURL?.path ?? "?")" }
        if copiesJournalisees != copies {
            copiesJournalisees = copies
            Journal.shared.log("Icône : copies d'Eko en marche : " + copies.joined(separator: " ; "))
        }
        if observateur == nil {
            observateur = NSApp.observe(\.effectiveAppearance) { _, _ in
                DispatchQueue.main.async { appliquer() }
            }
            surveiller()
        }
    }

    /// 5/11, carré blanc dans le Dock après deux jours sans relance : l'image
    /// donnée à la tuile vit dans le Dock, pas dans l'app ; un Dock relancé
    /// (mise à jour, écran rebranché) ou un réveil la perd, et le Dock
    /// retombe sur le service d'icônes de macOS, qui échoue ici (28/10). On
    /// la redonne à chacun de ces moments, et le journal dit lequel.
    private static var observations: [NSObjectProtocol] = []
    private static var attenteEcrans: DispatchWorkItem?
    private static func surveiller() {
        let ws = NSWorkspace.shared.notificationCenter
        func redonner(_ cause: String) {
            // Durée sur le fil principal (13/11 : cinq fois en une minute
            // pendant que la fenêtre restait grisée, avec des arrêts de
            // l'interface jusqu'à 739 ms) : le journal dit ce qu'elle coûte.
            let t0 = Date()
            appliquer()
            Journal.shared.log(String(format: "Icône : redonnée au Dock (%@), %.0f ms", cause, Date().timeIntervalSince(t0) * 1000))
        }
        // Les changements d'écran arrivent en rafale (un écran qui se
        // rallume en envoie plusieurs, et la tuile du Dock qui apparaît en
        // envoie un aussi) : un seul dessin, 1 s après le dernier
        // (`attenteEcrans`).
        observations.append(ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == "com.apple.dock" else { return }
            // 1 s : le temps que le nouveau Dock pose ses tuiles.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { redonner("Dock relancé") }
        })
        observations.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { redonner("réveil du Mac") }
        })
        observations.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                attenteEcrans?.cancel()
                let w = DispatchWorkItem { redonner("écrans changés") }
                attenteEcrans = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
            }
        })
    }
}


/// Veille du fil principal (28/10, 10 h 28 : roue multicolore pendant une
/// transcription, rien dans le journal pour dire combien ni quand). Un
/// minuteur de 100 ms, actif même pendant un pincement ou un défilement
/// (mode commun) : un écart de plus de 500 ms entre deux appels veut dire
/// que le fil principal était bloqué, et le journal le note.
enum VeilleFilPrincipal {
    private static var dernier = Date()
    private static var minuteur: Timer?

    static func demarrer() {
        guard minuteur == nil else { return }
        dernier = .now
        let t = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                #if DEBUG
                EchantillonneurFil.battre()
                #endif
                let ecart = Date().timeIntervalSince(dernier)
                dernier = .now
                if ecart > 0.5 { noter(ecart) }
                // Un relevé prévu toutes les 100 ms : au-delà de 150, l'interface
                // a été retenue plus de 50 ms (3 images à 60 Hz), ce qui se voit.
                if ecart > 0.15 { arrets += 1; pireArret = max(pireArret, ecart - 0.1) }
                // Au-delà de 125 ms : 25 ms de retenue, une image et demie à
                // 60 Hz, déjà sensible quand on fait glisser une vidéo.
                if ecart > 0.125 { petitsArrets += 1 }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        minuteur = t
        #if DEBUG
        EchantillonneurFil.demarrer()
        #endif
    }

    /// Travail long voulu sur le fil principal (le banc des effets au
    /// démarrage en débogage, environ 4 s le 29/10) : la veille le note à
    /// part, pour qu'une vraie LENTEUR ne se perde pas parmi celles-là.
    private static var occupation: String?
    /// Ajouté à chaque LENTEUR tant qu'il est posé (tests du lancement).
    static var contexte: String?

    private static var arrets = 0
    private static var petitsArrets = 0
    private static var pireArret = 0.0

    /// Arrêts comptés depuis le dernier relevé (plus de 50 ms, plus de
    /// 25 ms) et le plus long, en secondes.
    static func releverArrets() -> (Int, Double, Int) {
        defer { arrets = 0; pireArret = 0; petitsArrets = 0 }
        return (arrets, pireArret, petitsArrets)
    }

    static func occuper(_ raison: String) {
        occupation = raison
        #if DEBUG
        EchantillonneurFil.marquerVoulu(true)
        #endif
    }

    /// Fin du travail voulu : l'écart en cours lui est compté, puis la
    /// veille repart de zéro.
    static func liberer() {
        let ecart = Date().timeIntervalSince(dernier)
        if ecart > 0.5 { noter(ecart) }
        dernier = .now
        occupation = nil
        #if DEBUG
        EchantillonneurFil.marquerVoulu(false)
        #endif
    }

    private static func noter(_ ecart: Double) {
        if let occupation {
            Journal.shared.log(String(format: "Fil principal occupé %.2f s : %@ (voulu)", ecart, occupation))
        } else {
            let notes = [Session.shared.enMarche ? "session en marche" : nil, contexte].compactMap { $0 }
            Journal.shared.log(String(format: "LENTEUR : fil principal bloqué %.2f s%@", ecart,
                                      notes.isEmpty ? "" : " (" + notes.joined(separator: ", ") + ")"))
        }
    }
}
