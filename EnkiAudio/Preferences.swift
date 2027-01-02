//
//  Preferences.swift
//  Eko
//
//  Réglages de l'app (fenêtre Réglages), hors profils : icône de la barre
//  des menus, dossiers, éditeur audio, latence, scripts, mises à jour.
//

import SwiftUI
import AppKit
import Observation
import ServiceManagement

// MARK: Latence

/// Réserve tenue avant chaque sortie et chaque module à plusieurs entrées.
/// Plus elle est petite, plus le son passe vite, mais plus une carte ou une
/// source un peu irrégulière fait des coupures.
nonisolated enum Latence: Int, CaseIterable, Codable, Sendable {
    case minimale, reduite, equilibree, sure

    /// Images d'amorce. 1024 (21 ms à 48 kHz) est la valeur mesurée sans
    /// coupure sur 15 s le 25/10 : c'est le réglage par défaut. Le minimum
    /// est 512, la taille de tampon des cartes du Mac : 256 donnait 6 à 8
    /// coupures en 3 s (25/10, 14:29 et 14:36).
    var cible: Int {
        switch self {
        case .minimale: 512
        case .reduite: 768
        case .equilibree: 1024
        case .sure: 2048
        }
    }
    /// Rattrapage au-delà de 4 fois la cible, comme le 4096 pour 1024
    /// d'origine. 8192 reste sous la file de 16 384 images.
    var seuilRattrapage: Int { cible * 4 }

    @MainActor var nom: String {
        switch self {
        case .minimale: L("Lowest", "Minimale")
        case .reduite: L("Low", "Réduite")
        case .equilibree: L("Balanced", "Équilibrée")
        case .sure: L("Safest", "Plus sûre")
        }
    }
}

// MARK: Icône de l'app (29/10)

/// Icône de l'app dans le Dock et en tête du panneau de la barre des menus :
/// claire (fond crème), sombre (fond bleu nuit) ou comme le système.
enum StyleIcone: String, CaseIterable, Identifiable {
    case systeme, claire, sombre
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .systeme: L("System", "Système")
        case .claire: L("Light", "Clair")
        case .sombre: L("Dark", "Sombre")
        }
    }
    /// L'image à montrer, selon l'apparence en cours pour « Système ».
    func image(sombreActif: Bool) -> NSImage? {
        let sombre = self == .sombre || (self == .systeme && sombreActif)
        return NSImage(named: sombre ? "IconeAppSombre" : "IconeAppClaire")
    }
}

// MARK: Icône de la barre des menus

enum IconeBarre: String, CaseIterable, Identifiable {
    case enki, onde, cercle, ecg, hautParleur, micro, bouton
    var id: String { rawValue }
    /// L'icône Eko (EnkiMenuBar.svg fourni le 28/10) : une image du
    /// catalogue, pas un symbole SF. Les autres restent des symboles.
    var estImage: Bool { self == .enki }
    /// Symbole à l'arrêt, puis en marche : la version pleine montre d'un
    /// coup d'œil que le son passe.
    var symboles: (arret: String, marche: String) {
        switch self {
        case .enki: ("EnkiBarre", "EnkiBarre")
        case .onde: ("waveform", "waveform.circle.fill")
        case .cercle: ("waveform.circle", "waveform.circle.fill")
        case .ecg: ("waveform.path.ecg.rectangle", "waveform.path.ecg.rectangle.fill")
        case .hautParleur: ("hifispeaker", "hifispeaker.fill")
        case .micro: ("mic", "mic.fill")
        case .bouton: ("dial.low", "dial.low.fill")
        }
    }
    func symbole(enMarche: Bool) -> String { enMarche ? symboles.marche : symboles.arret }
}

// MARK: Mises à jour

nonisolated enum CanalMiseAJour: String, CaseIterable, Sendable {
    case officielles, tests
    @MainActor var nom: String {
        switch self {
        case .officielles: L("Official releases", "Versions officielles")
        case .tests: L("Test releases", "Versions de test")
        }
    }
}

// MARK: Préférences

@Observable
final class Preferences {
    static let shared = Preferences()
    private let d = UserDefaults.standard

    var afficherDansBarre: Bool = UserDefaults.standard.object(forKey: "afficherDansBarre") as? Bool ?? true {
        didSet {
            d.set(afficherDansBarre, forKey: "afficherDansBarre")
            appliquerPolitique()
        }
    }
    // Icône Eko choisie une fois pour tous à son arrivée (28/10) ; le choix
    // reste ensuite libre dans Réglages › Apparence.
    var iconeBarre: IconeBarre = {
        let ud = UserDefaults.standard
        if !ud.bool(forKey: "iconeEnkiProposee") {
            ud.set(true, forKey: "iconeEnkiProposee")
            ud.set(IconeBarre.enki.rawValue, forKey: "iconeBarre")
        }
        return IconeBarre(rawValue: ud.string(forKey: "iconeBarre") ?? "") ?? .enki
    }() {
        didSet { d.set(iconeBarre.rawValue, forKey: "iconeBarre") }
    }
    /// Pendant la session, l'icône de la barre des menus devient un vumètre.
    var vumetreBarre: Bool = UserDefaults.standard.bool(forKey: "vumetreBarre") {
        didSet { d.set(vumetreBarre, forKey: "vumetreBarre") }
    }
    /// Ce que montre l'icône pendant la session. Par défaut, l'égaliseur
    /// animé ; un vumètre choisi avant le 27/10 reste un vumètre.
    var animationBarre: AnimationBarre = AnimationBarre(rawValue: UserDefaults.standard.string(forKey: "animationBarre") ?? "")
        ?? (UserDefaults.standard.bool(forKey: "vumetreBarre") ? .vumetre : .egaliseur) {
        didSet { d.set(animationBarre.rawValue, forKey: "animationBarre") }
    }
    var latence: Latence = Latence(rawValue: UserDefaults.standard.object(forKey: "latence") as? Int ?? -1) ?? .equilibree {
        didSet { d.set(latence.rawValue, forKey: "latence") }
    }
    /// Comme Audio Hijack : désactivé tant que l'utilisateur ne l'a pas choisi.
    var scriptsAutorises: Bool = UserDefaults.standard.bool(forKey: "scriptsAutorises") {
        didSet { d.set(scriptsAutorises, forKey: "scriptsAutorises") }
    }
    /// Protection des haut-parleurs (28/10) : active par défaut, comme un
    /// fusible. La couper n'a de sens que pour un son volontairement écrêté.
    /// Carte branchée : Eko passe au profil dont une Sortie l'utilise
    /// (demande d'Emm, 29/10). Activé par défaut.
    var profilParCarte: Bool = UserDefaults.standard.object(forKey: "profilParCarte") as? Bool ?? true {
        didSet { d.set(profilParCarte, forKey: "profilParCarte") }
    }
    /// Et démarre ce profil sans appui sur Démarrer (bouton Auto de la
    /// barre d'outils, même réglage). Désactivé par défaut.
    var demarrerAuBranchement: Bool = UserDefaults.standard.object(forKey: "demarrerAuBranchement") as? Bool ?? false {
        didSet { d.set(demarrerAuBranchement, forKey: "demarrerAuBranchement") }
    }

    /// Compatibilité OBS (14/11) : éteinte par défaut, car OBS ouvert tient
    /// déjà le port 4455 et les applis doivent viser l'un ou l'autre.
    var compatOBS: Bool = UserDefaults.standard.bool(forKey: "compatOBS") {
        didSet {
            d.set(compatOBS, forKey: "compatOBS")
            if compatOBS { CompatOBS.shared.demarrer() } else { CompatOBS.shared.arreter() }
        }
    }

    /// Interface de pilotage locale (29/10) : Stream Deck, plugins, outils.
    /// Activée par défaut, n'écoute que sur le Mac lui-même.
    var pilotageActif: Bool = UserDefaults.standard.object(forKey: "pilotageActif") as? Bool ?? true {
        didSet {
            d.set(pilotageActif, forKey: "pilotageActif")
            if pilotageActif { ServeurPilotage.shared.demarrer() } else { ServeurPilotage.shared.arreter() }
        }
    }

    var styleIcone: StyleIcone = StyleIcone(rawValue: UserDefaults.standard.string(forKey: "styleIcone") ?? "") ?? .systeme {
        didSet {
            d.set(styleIcone.rawValue, forKey: "styleIcone")
            IconeDock.appliquer()
        }
    }

    var protectionHP: Bool = UserDefaults.standard.object(forKey: "protectionHP") as? Bool ?? true {
        didSet { d.set(protectionHP, forKey: "protectionHP") }
    }
    var confirmerQuitter: Bool = UserDefaults.standard.object(forKey: "confirmerQuitter") as? Bool ?? true {
        didSet { d.set(confirmerQuitter, forKey: "confirmerQuitter") }
    }
    var verifierMisesAJour: Bool = UserDefaults.standard.object(forKey: "verifierMisesAJour") as? Bool ?? true {
        didSet { d.set(verifierMisesAJour, forKey: "verifierMisesAJour") }
    }
    var canal: CanalMiseAJour = CanalMiseAJour(rawValue: UserDefaults.standard.string(forKey: "canalMiseAJour") ?? "") ?? .officielles {
        didSet { d.set(canal.rawValue, forKey: "canalMiseAJour") }
    }
    /// Chemin de l'app choisie pour retoucher les enregistrements.
    var editeurAudio: String? = UserDefaults.standard.string(forKey: "editeurAudio") {
        didSet { d.set(editeurAudio, forKey: "editeurAudio") }
    }
    var dossierAudio: URL = Preferences.dossier("dossierAudio", defaut: .musicDirectory) {
        didSet { d.set(dossierAudio.path, forKey: "dossierAudio") }
    }
    var dossierVideo: URL = Preferences.dossier("dossierVideo", defaut: .moviesDirectory) {
        didSet { d.set(dossierVideo.path, forKey: "dossierVideo") }
    }
    /// Transcriptions (.txt) : demande du 28/10, 10 h 10. Par défaut le
    /// dossier Audio, là où elles allaient jusqu'ici.
    var dossierTexte: URL = Preferences.dossierTexteParDefaut {
        didSet { d.set(dossierTexte.path, forKey: "dossierTexte") }
    }
    nonisolated static var dossierTexteParDefaut: URL {
        if let p = UserDefaults.standard.string(forKey: "dossierTexte"), !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        return dossier("dossierAudio", defaut: .musicDirectory)
    }

    /// Lisible hors du fil principal (listes de fichiers, moteur).
    nonisolated static func dossier(_ cle: String, defaut: FileManager.SearchPathDirectory) -> URL {
        if let p = UserDefaults.standard.string(forKey: cle), !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        return NomApp.dossier(dans: FileManager.default.urls(for: defaut, in: .userDomainMask)[0])
    }

    /// Sans icône dans la barre des menus, Eko passe dans le Dock :
    /// sinon il n'y aurait plus aucun moyen de l'ouvrir.
    func appliquerPolitique() {
        guard !AppDelegate.dansUnApercu else { return }
        let fenetreOuverte = NSApp.windows.contains { $0.identifier?.rawValue == "principale" && $0.isVisible }
        PolitiqueApp.regler(afficherDansBarre && !fenetreOuverte ? .accessory : .regular,
                            cause: fenetreOuverte ? "fenêtre ouverte" : (afficherDansBarre ? "fenêtre fermée" : "pas d'icône dans la barre des menus"))
        if NSApp.activationPolicy() == .regular { DispatchQueue.main.async { IconeDock.appliquer() } }
    }

    // Ouverture à la connexion : l'état vit chez macOS, pas ici.
    var ouvrirALaConnexion: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                Journal.shared.log("Ouverture à la connexion : \(newValue ? "activée" : "désactivée")")
            } catch {
                Journal.shared.log("ERREUR ouverture à la connexion : \(error.localizedDescription)")
            }
        }
    }

    var nomEditeur: String? {
        editeurAudio.map { FileManager.default.displayName(atPath: $0).replacingOccurrences(of: ".app", with: "") }
    }
}

// MARK: Ouverture de la fenêtre principale

/// L'action d'ouverture de SwiftUI n'existe que dans une vue : l'icône de la
/// barre des menus et la fenêtre principale la déposent ici, pour les
/// raccourcis clavier et le clic sur l'icône du Dock.
enum Ouvreur {
    static var action: OpenWindowAction?
    /// Heure de la dernière demande d'ouverture, pour mesurer l'affichage.
    static var demande: Date?
    static func ouvrirFenetre() {
        demande = .now
        // Dock d'abord, activation ensuite (13/11) : activée en app
        // accessoire puis passée dans le Dock par la fenêtre, l'app restait
        // à moitié active, fenêtre grisée.
        PolitiqueApp.regler(.regular, cause: "ouverture de la fenêtre")
        NSApp.activate()
        if let f = NSApp.windows.first(where: { $0.identifier?.rawValue == "principale" && $0.isVisible }) {
            f.makeKeyAndOrderFront(nil)
        } else {
            action?(id: "principale")
        }
    }
}

// MARK: Agent de lancement (programmateur installé)

/// Agent launchd de l'utilisateur : il ouvre Eko à l'heure de chaque
/// créneau de la Programmation, même après l'avoir quitté. Le Programmateur
/// démarre ensuite le bon profil. Si le Mac dort à cette heure-là, launchd
/// lance l'agent au réveil (contrairement à cron, qui saute l'heure).
enum AgentLancement {
    static let etiquette = "com.emm.EnkiAudio.programmateur"
    static func url(_ etiquette: String = etiquette) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/LaunchAgents/\(etiquette).plist")
    }
    static var installe: Bool { FileManager.default.fileExists(atPath: url().path) }

    /// Une entrée par jour de chaque créneau actif, sur tous les profils.
    /// launchd compte les jours de 0 (dimanche) à 6, Calendar de 1 à 7.
    static func heures(_ creneaux: [Creneau]) -> [[String: Int]] {
        var vues = Set<[Int]>(), liste: [[String: Int]] = []
        for c in creneaux where c.actif && c.dureeMinutes > 0 {
            for j in c.jours.sorted() {
                let cle = [j - 1, c.heure, c.minute]
                if vues.insert(cle).inserted { liste.append(["Weekday": j - 1, "Hour": c.heure, "Minute": c.minute]) }
            }
        }
        return liste
    }

    static func contenu(etiquette: String, heures: [[String: Int]]) -> [String: Any] {
        var p: [String: Any] = [
            "Label": etiquette,
            // -g : en arrière-plan, sans prendre la main sur l'app au premier plan.
            "ProgramArguments": ["/usr/bin/open", "-g", Bundle.main.bundlePath],
            "ProcessType": "Interactive",
        ]
        if !heures.isEmpty { p["StartCalendarInterval"] = heures }
        return p
    }

    /// Écrit l'agent et le charge. Code de sortie de launchctl bootstrap.
    @discardableResult
    static func installer(etiquette: String = etiquette, heures: [[String: Int]]) -> Int32 {
        let u = url(etiquette)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? PropertyListSerialization.data(fromPropertyList: contenu(etiquette: etiquette, heures: heures), format: .xml, options: 0),
              (try? data.write(to: u)) != nil else { return -1 }
        _ = launchctl(["bootout", "gui/\(getuid())/\(etiquette)"])
        return launchctl(["bootstrap", "gui/\(getuid())", u.path])
    }

    static func desinstaller(etiquette: String = etiquette) {
        _ = launchctl(["bootout", "gui/\(getuid())/\(etiquette)"])
        try? FileManager.default.removeItem(at: url(etiquette))
    }

    /// Code de « launchctl print » : 0 si launchd connaît l'agent.
    static func charge(_ etiquette: String = etiquette) -> Bool {
        launchctl(["print", "gui/\(getuid())/\(etiquette)"]) == 0
    }

    /// Après chaque changement de la Programmation, l'agent suit.
    static func mettreAJour() {
        // La liste des réveils suit les créneaux, service installé ou non.
        ReveilMac.ecrireListe()
        guard installe else { return }
        let session = Session.shared
        let tous = session.profils.flatMap { session.automatismes(de: $0).creneaux }
        let code = installer(heures: heures(tous))
        Journal.shared.log("Programmateur : agent de lancement mis à jour, \(heures(tous).count) heure(s), code \(code)")
    }

    @discardableResult
    static func launchctl(_ arguments: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = arguments
        p.standardOutput = Pipe(); p.standardError = Pipe()
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}

// MARK: Mises à jour

/// Lit les versions publiées sur GitHub. Rien n'est envoyé, aucune clé n'est
/// utilisée : c'est l'API publique, sans connexion. Une version plus récente
/// avec son archive fait clignoter l'icône de la barre des menus en rose et
/// violet (LueurMiseAJour.swift) ; elle s'installe au clic, jamais seule.
@Observable
final class MisesAJour {
    static let shared = MisesAJour()
    static let depot = "emmgr23/Eko"

    enum Etat: Equatable {
        case inconnu, verification, aJour, aucunePublication
        case disponible(version: String, page: URL)
        case erreur(String)
    }
    var etat: Etat = .inconnu
    /// Les étapes de l'installation, comme dans Vigyl.
    enum Etape: Equatable { case telechargement, verification, installation }
    enum Installation: Equatable {
        case aucune
        case enCours(Etape)
        case echec(String)
    }
    private(set) var installation: Installation = .aucune
    /// De 0 à 1 sur tout le tour : le téléchargement compte pour 80 %, mesuré
    /// octet par octet ; les vérifications et l'échange se partagent le reste.
    private(set) var avancement = 0.0
    /// La dernière version vue sur GitHub, si elle a une archive.
    private(set) var publiee: InstallationMiseAJour.Publiee?
    var archive: URL? { publiee?.archive }
    var derniere: Date? = UserDefaults.standard.object(forKey: "derniereVerification") as? Date
    /// La recherche demandée par un clic : la fenêtre attend sa réponse.
    private(set) var recherche = false
    @ObservationIgnored private var tache: Task<Void, Never>?

    var versionInstallee: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }

    /// Une version plus récente attend d'être installée : l'icône clignote.
    var prete: Bool {
        guard case .disponible = etat, publiee != nil else { return false }
        if case .enCours = installation { return false }
        return true
    }

    /// « 1.10 » est plus récent que « 1.9 » : comparaison nombre par nombre.
    nonisolated static func plusRecente(_ a: String, que b: String) -> Bool {
        func nombres(_ s: String) -> [Int] {
            s.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        let x = nombres(a), y = nombres(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// Toutes les 6 h au plus (5 h 30 entre deux demandes, le minuteur passe
    /// toutes les 6 h) : 4 demandes par jour, loin des 60 par heure que GitHub
    /// accorde sans compte. Eko reste ouvert des jours dans la barre des menus.
    func verifierSiBesoin() {
        guard Preferences.shared.verifierMisesAJour else { return }
        if let derniere, Date.now.timeIntervalSince(derniere) < 19_800 { return }
        Task { await verifier() }
    }

    /// Le geste « Chercher une mise à jour » : la fenêtre s'ouvre et attend.
    func chercherMaintenant() {
        guard !recherche else { return }
        if case .echec = installation { installation = .aucune }
        recherche = true
        Task {
            await verifier()
            recherche = false
        }
    }

    /// Code HTTP de la réponse, pour le journal et les tests.
    @discardableResult
    func verifier() async -> Int {
        // Pendant l'installation, rien ne change sous ses pieds.
        if case .enCours = installation { return 0 }
        etat = .verification
        let tests = Preferences.shared.canal == .tests
        // « latest » ignore les versions de test ; la liste les inclut.
        let chemin = tests ? "releases?per_page=1" : "releases/latest"
        var requete = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.depot)/\(chemin)")!)
        requete.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        requete.setValue("Eko/\(versionInstallee)", forHTTPHeaderField: "User-Agent")
        requete.timeoutInterval = 15
        requete.setValue("close", forHTTPHeaderField: "Connection")
        requete.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            // Session éphémère, sans connexion gardée ouverte : GitHub la
            // coupait 47 s plus tard, une ligne d'erreur TCP dans le journal.
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            let (data, reponse) = try await session.data(for: requete)
            let code = (reponse as? HTTPURLResponse)?.statusCode ?? 0
            derniere = .now
            UserDefaults.standard.set(derniere, forKey: "derniereVerification")
            guard code == 200 else {
                // 404 : dépôt privé ou sans version publiée.
                etat = code == 404 ? .aucunePublication : .erreur("HTTP \(code)")
                publiee = nil
                Journal.shared.log("Mises à jour : réponse \(code) de GitHub (\(Self.depot))")
                return code
            }
            let objet = try JSONSerialization.jsonObject(with: data)
            let version = (tests ? (objet as? [[String: Any]])?.first : objet as? [String: Any])
            guard let version, let tag = version["tag_name"] as? String,
                  let page = (version["html_url"] as? String).flatMap(URL.init(string:)) else {
                etat = .aucunePublication
                publiee = nil
                return code
            }
            let nouvelle = Self.plusRecente(tag, que: versionInstallee)
            etat = nouvelle ? .disponible(version: tag, page: page) : .aJour
            publiee = nouvelle ? InstallationMiseAJour.lire(version) : nil
            Journal.shared.log("Mises à jour : dernière version \(tag), installée \(versionInstallee), archive \(publiee.map { "\($0.archive.lastPathComponent), \($0.octets) octets, empreinte \($0.empreinte == nil ? "absente" : "annoncée")" } ?? "absente")")
            return code
        } catch {
            etat = .erreur(error.localizedDescription)
            Journal.shared.log("Mises à jour : ERREUR \(error.localizedDescription)")
            return -1
        }
    }

    /// Le bouton « Mettre à jour » : télécharge, vérifie, échange, rouvre.
    func installer() {
        guard let v = publiee else { return }
        if case .enCours = installation { return }
        let cible = Bundle.main.bundleURL
        guard InstallationMiseAJour.remplacable(cible) else {
            installation = .echec(L("Eko must be in the Applications folder to update itself", "Eko doit être dans le dossier Applications pour se mettre à jour"))
            Journal.shared.log("Mises à jour : refusée hors du dossier Applications (\(cible.path))")
            return
        }
        avancement = 0
        installation = .enCours(.telechargement)
        Journal.shared.log("Mises à jour : installation de \(v.numero) demandée")
        tache = Task {
            let debut = ContinuousClock.now
            do {
                let app = try await InstallationMiseAJour.telecharger(v, pour: cible, versionActuelle: versionInstallee,
                    recu: { p in self.avancement = max(self.avancement, 0.8 * p) },
                    verification: { self.installation = .enCours(.verification); self.avancement = 0.85 })
                installation = .enCours(.installation)
                avancement = 0.95
                // Annuler vaut jusqu'ici. 700 ms : le temps de lire « Installation ».
                try await Task.sleep(for: .milliseconds(700))
                try Task.checkCancellation()
                try InstallationMiseAJour.echanger(app, avec: cible)
                avancement = 1
                Journal.shared.log("Mises à jour : \(v.numero) vérifiée (signature de l'équipe 4YP5DUU8MU, macOS d'accord) et posée en \(Int((ContinuousClock.now - debut).components.seconds)) s, Eko se rouvre")
                // Après l'échange, l'ancienne est à la place de la neuve : elle
                // part avec son dossier de travail au prochain lancement.
                UserDefaults.standard.set(app.deletingLastPathComponent().path, forKey: "ancienneCopieEko")
                try InstallationMiseAJour.rouvrirApresArret(cible)
                try? await Task.sleep(for: .milliseconds(600))
                NSApp.terminate(nil)
            } catch {
                guard !Task.isCancelled else { return }
                let texte = (error as? InstallationMiseAJour.Refus)?.texte ?? error.localizedDescription
                installation = .echec(texte)
                Journal.shared.log("Mises à jour : installation de \(v.numero) arrêtée, \(texte)")
            }
        }
    }

    /// Annuler : possible jusqu'à l'échange, qui tient en un instant.
    func annuler() {
        guard case .enCours(let e) = installation, e != .installation else { return }
        tache?.cancel()
        tache = nil
        installation = .aucune
        avancement = 0
        Journal.shared.log("Mises à jour : annulée")
    }

    /// Au lancement : l'ancienne copie gardée pendant l'échange s'en va, la
    /// nouvelle a su se lancer.
    func nettoyerApresInstallation() {
        guard let p = UserDefaults.standard.string(forKey: "ancienneCopieEko") else { return }
        UserDefaults.standard.removeObject(forKey: "ancienneCopieEko")
        Task.detached(priority: .background) { try? FileManager.default.removeItem(atPath: p) }
        Journal.shared.log("Mises à jour : Eko \(versionInstallee) installée depuis Eko, ancienne copie retirée")
    }

    /// Pour les captures et le banc : un état d'exemple, jamais gardé.
    /// Hors DEBUG aussi : le banc est compilé dans toutes les versions.
    func montrerExemple(_ e: Etat, publiee p: InstallationMiseAJour.Publiee?, installation i: Installation = .aucune, avancement a: Double = 0) {
        (etat, publiee, installation, avancement) = (e, p, i, a)
    }
}

// MARK: Vumètre de la barre des menus

/// Deux barres verticales (gauche, droite) dessinées en image modèle : macOS
/// les colore comme les autres icônes de la barre, clair ou sombre.
/// L'icône de la barre des menus pendant que le son passe.
enum AnimationBarre: String, CaseIterable, Identifiable {
    case egaliseur, vumetre, aucune
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .egaliseur: L("Animated equalizer", "Égaliseur animé")
        case .vumetre: L("Level meter", "Vumètre")
        case .aucune: L("Filled icon", "Icône pleine")
        }
    }
}

enum IconeNiveaux {
    /// 16 × 16 points : la taille des symboles de la barre des menus.
    static let taille = NSSize(width: 16, height: 16)

    /// Hauteur de barre de 0 à 1, sur 60 dB comme les vumètres des blocs.
    static func fraction(_ v: Float) -> Double {
        guard v > 0 else { return 0 }
        return min(1, max(0, (20 * log10(Double(v)) + 60) / 60))
    }

    /// Égaliseur : 5 barres qui dansent au rythme du son. Chaque barre suit
    /// le niveau réel (sur 60 dB), modulé par sa propre oscillation (de 0,9
    /// à 1,9 tour par seconde, déphasées) pour qu'elles ne bougent pas
    /// ensemble. Silence : 5 petits traits immobiles.
    static let vitesses: [Double] = [1.3, 1.9, 0.9, 1.6, 1.1]
    static let phases: [Double] = [0, 1.7, 3.1, 0.6, 2.4]

    static func hauteurs(niveau: Float, temps: Double) -> [Double] {
        let f = fraction(niveau)
        return (0..<5).map { k in
            let o = abs(sin(2 * .pi * vitesses[k] * temps + phases[k]))
            return f * (0.35 + 0.65 * o)
        }
    }

    static func egaliseur(niveau: Float, temps: Double) -> NSImage {
        let h = hauteurs(niveau: niveau, temps: temps)
        let i = NSImage(size: taille, flipped: false) { r in
            // 5 barres de 2 points, 1,25 point d'écart : 15 points de large.
            let largeur: CGFloat = 2, ecart: CGFloat = 1.25
            let x0 = (r.width - 5 * largeur - 4 * ecart) / 2
            let haut = r.height - 3
            NSColor.black.setFill()
            for k in 0..<5 {
                // 2 points au moins : l'icône reste lisible dans le silence.
                let hk = max(2, haut * CGFloat(h[k]))
                // Posées sur le bas, comme les barres d'un égaliseur.
                let rect = NSRect(x: x0 + CGFloat(k) * (largeur + ecart), y: 1.5, width: largeur, height: hk)
                NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1).fill()
            }
            return true
        }
        i.isTemplate = true
        return i
    }

    /// L'icône Eko dans la barre des menus : 19 × 16 points (le dessin fait
    /// 722 × 617, rapport 1,17), en image modèle comme les symboles. À l'arrêt
    /// elle est à 55 % : les symboles SF passent du contour au plein, ce
    /// dessin n'a pas de version contour.
    static func enki(enMarche: Bool) -> NSImage {
        let taille = NSSize(width: 19, height: 16)
        let source = NSImage(named: "EnkiBarre")
        let i = NSImage(size: taille, flipped: false) { r in
            guard let source else { return false }
            // 1 point de marge en haut et en bas, centré en largeur.
            let h = r.height - 2, l = h * 722 / 617
            source.draw(in: NSRect(x: (r.width - l) / 2, y: 1, width: l, height: h),
                        from: .zero, operation: .sourceOver, fraction: enMarche ? 1 : 0.55)
            return true
        }
        i.isTemplate = true
        return i
    }

    static func image(gauche: Float, droite: Float) -> NSImage {
        let i = NSImage(size: taille, flipped: false) { r in
            let largeur: CGFloat = 5, ecart: CGFloat = 2
            let x0 = (r.width - 2 * largeur - ecart) / 2
            for (k, v) in [gauche, droite].enumerated() {
                let x = x0 + CGFloat(k) * (largeur + ecart)
                // Rail à 25 % d'opacité, barre pleine par-dessus.
                NSColor.black.withAlphaComponent(0.25).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 1, width: largeur, height: r.height - 2), xRadius: 1.5, yRadius: 1.5).fill()
                let h = (r.height - 2) * fraction(v)
                if h > 0.5 {
                    NSColor.black.setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: 1, width: largeur, height: h), xRadius: 1.5, yRadius: 1.5).fill()
                }
            }
            return true
        }
        i.isTemplate = true
        return i
    }
}
