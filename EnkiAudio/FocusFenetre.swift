import AppKit

/// Fenêtre principale grisée (13/11, 18 h 48) : boutons de la barre d'outils
/// et feux de la fenêtre gris, la fenêtre recevait pourtant les clics (le
/// module « Tout le Mac » sélectionné sur la capture), et il fallait parfois
/// plusieurs clics pour qu'elle redevienne active. Le journal montrait
/// l'ouverture de la fenêtre par la barre des menus (18 h 47 min 01 s) : Eko
/// était activé encore en app « accessoire » (sans Dock), puis passé en app
/// normale par la fenêtre une fois affichée. macOS garde alors l'app dans un
/// état à moitié actif, sans fenêtre clé. Ici : le passage d'une politique à
/// l'autre est fait au bon moment, noté au journal avec sa cause, et une
/// fenêtre principale visible sans fenêtre clé est rendue clé.
enum PolitiqueApp {
    static func regler(_ politique: NSApplication.ActivationPolicy, cause: String) {
        guard NSApp.activationPolicy() != politique else { return }
        NSApp.setActivationPolicy(politique)
        Journal.shared.log("Fenêtre : Eko passe \(politique == .regular ? "dans le Dock" : "dans la barre des menus seule") (\(cause))")
    }

    static var principale: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == "principale" && $0.isVisible }
    }

    /// Fenêtres d'Eko qui ont le droit d'être clés à la place de la
    /// principale : Réglages, Journal, Demandes, fenêtres d'Audio Units,
    /// feuilles et alertes. Une fenêtre clé sans titre, invisible ou hors
    /// écran ne compte pas.
    private static func cleLegitime(_ f: NSWindow) -> Bool {
        f.isVisible && f.alphaValue > 0.05 && f.screen != nil && (f.sheetParent != nil || f.isSheet || f is NSPanel || !f.title.isEmpty)
    }

    private static var observations: [NSObjectProtocol] = []
    private static var dernierConstat: String?

    static func surveiller() {
        guard observations.isEmpty else { return }
        let nc = NotificationCenter.default
        // 300 ms après l'activation : le temps que macOS donne la fenêtre clé
        // (relevé habituel sous 50 ms) ; au-delà, elle ne viendra plus seule.
        observations.append(nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { verifier("activation") }
        })
        observations.append(nc.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { n in
            guard (n.object as? NSWindow)?.identifier?.rawValue == "principale" else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { verifier("fenêtre principale plus active") }
        })
    }

    /// App au premier plan, fenêtre principale visible, mais aucune fenêtre
    /// clé (ou une fenêtre clé invisible) : c'est l'état grisé. On le note
    /// et on rend la principale clé.
    static func verifier(_ moment: String) {
        guard NSApp.isActive, let p = principale, !p.isKeyWindow, !p.isMiniaturized else { dernierConstat = nil; return }
        if let k = NSApp.keyWindow, cleLegitime(k) { return }
        let cle = NSApp.keyWindow.map { "\(type(of: $0)) « \($0.title) » visible \($0.isVisible)" } ?? "aucune"
        let constat = "\(moment) : app au premier plan, fenêtre principale visible mais pas active ; fenêtre clé \(cle) ; politique \(NSApp.activationPolicy() == .regular ? "Dock" : "barre des menus")"
        if constat != dernierConstat { Journal.shared.log("Fenêtre : " + constat + " ; rendue active") }
        dernierConstat = constat
        p.makeKeyAndOrderFront(nil)
    }
}
