//
//  ChoixApp.swift
//  Eko
//
//  Le choix d'une app dans les modules Application et Fenêtre d'app :
//  une liste des apps ouvertes tenue à jour par macOS, et le Finder pour
//  en prendre n'importe quelle autre, même fermée.
//

import AppKit
import Observation
import UniformTypeIdentifiers

/// Apps ouvertes, refaites à chaque ouverture ou fermeture d'app et à chaque
/// changement des processus audio (pour « joue du son »). Avant, la liste
/// était lue une fois : une app ouverte ensuite n'y apparaissait pas tant
/// qu'on ne recréait pas le module (remarque du 25/10, 19 h 22).
@Observable final class ListeApps {
    static let shared = ListeApps()
    private(set) var apps: [(app: AppOuverte, joue: Bool)] = []
    @ObservationIgnored private var jetons: [NSObjectProtocol] = []

    private init() {
        rafraichir()
        let centre = NSWorkspace.shared.notificationCenter
        for nom in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            jetons.append(centre.addObserver(forName: nom, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { ListeApps.shared.rafraichir() }
            })
        }
    }

    func rafraichir() {
        apps = AppsOuvertes.liste()
    }

    func contient(_ bundle: String) -> Bool { apps.contains { $0.app.bundle == bundle } }
}

enum ChoixApp {
    /// Valeur des menus pour « Choisir dans le Finder… ».
    static let finder = "@finder"

    static var titreFinder: String { L("Choose in Finder…", "Choisir dans le Finder…") }

    /// Ouvre le dossier Applications dans un panneau du Finder. `fenetre` :
    /// pour la capture d'une fenêtre, l'app doit être ouverte au démarrage.
    static func depuisFinder(fenetre: Bool) -> AppOuverte? {
        let panneau = NSOpenPanel()
        panneau.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panneau.allowedContentTypes = [.application]
        panneau.allowsMultipleSelection = false
        panneau.prompt = L("Choose", "Choisir")
        panneau.message = fenetre
            ? L("Choose the app whose window you want to capture. It must be open when the session starts.",
                "Choisis l'app dont tu veux capter la fenêtre. Elle doit être ouverte au démarrage de la session.")
            : L("Choose the app whose sound you want to capture. It can be closed: Eko hears it as soon as it plays.",
                "Choisis l'app dont tu veux capter le son. Elle peut être fermée : Eko l'entend dès qu'elle joue.")
        guard panneau.runModal() == .OK, let u = panneau.url,
              let b = Bundle(url: u)?.bundleIdentifier, b != Bundle.main.bundleIdentifier else { return nil }
        var nom = FileManager.default.displayName(atPath: u.path)
        if nom.hasSuffix(".app") { nom = String(nom.dropLast(4)) }
        Journal.shared.log("App choisie dans le Finder : « \(nom) » (\(b))\(ListeApps.shared.contient(b) ? "" : ", fermée pour l'instant")")
        return AppOuverte(bundle: b, nom: nom)
    }

    /// Nom affiché d'une app ouverte, ou du bundle s'il n'est pas trouvé.
    static func nom(_ bundle: String) -> String {
        if let s = SourceSpeciale.depuis(bundle) { return s.nom }
        return ListeApps.shared.apps.first { $0.app.bundle == bundle }?.app.nom
            ?? NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundle }?.localizedName ?? bundle
    }
}
