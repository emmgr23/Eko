//
//  StreamDeckEnki.swift
//  Eko
//
//  Le plugin Stream Deck d'Eko, livré dans l'app (29/10) : Réglages ›
//  Avancé › Stream Deck l'installe d'un clic. Le fichier est la copie de
//  StreamDeck/dist/com.emm.enki.streamDeckPlugin ; à recopier ici après
//  chaque nouvelle version du plugin (voir StreamDeck/LISEZMOI.md).
//

import AppKit

enum StreamDeckEnki {
    static let identifiant = "com.emm.enki"
    /// Version du plugin livré, celle de son manifest.json.
    static let versionLivree = "1.2.0.0"
    static let pageTelechargement = URL(string: "https://www.elgato.com/downloads")!

    /// Le fichier du plugin dans l'app.
    static var fichier: URL? { Bundle.main.url(forResource: identifiant, withExtension: "streamDeckPlugin") }

    /// Le logiciel qui ouvre ce fichier : Stream Deck s'il est installé.
    /// Demandé à macOS plutôt que deviné par un chemin.
    static var logiciel: URL? {
        guard let f = fichier, let app = NSWorkspace.shared.urlForApplication(toOpen: f) else { return nil }
        // Sans Stream Deck, macOS propose l'Utilitaire d'archive (le fichier est un zip) : ce n'est pas lui.
        return app.lastPathComponent.localizedCaseInsensitiveContains("Stream Deck") ? app : nil
    }

    /// Version du plugin installé, lue dans le dossier des plugins de Stream Deck.
    static var versionInstallee: String? {
        let manifeste = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.elgato.StreamDeck/Plugins/\(identifiant).sdPlugin/manifest.json")
        guard let d = try? Data(contentsOf: manifeste),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return o["Version"] as? String
    }

    /// « 1.0.0.0 » affiché « 1.0 ».
    static func courte(_ v: String) -> String {
        var p = v.split(separator: ".").map(String.init)
        while p.count > 2, p.last == "0" { p.removeLast() }
        return p.joined(separator: ".")
    }

    /// Ouvre le fichier avec Stream Deck, qui l'installe.
    @discardableResult
    static func installer() -> Bool {
        guard let f = fichier, let app = logiciel else { return false }
        NSWorkspace.shared.open([f], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        Journal.shared.log("Stream Deck : plugin Eko \(versionLivree) envoyé au logiciel Stream Deck")
        return true
    }
}
