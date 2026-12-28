//
//  Journal.swift
//  Eko
//
//  Journal in-app : vue Live (effaçable) et vue Aujourd'hui (persistée sur disque).
//  Effacer ne vide que le Live ; Aujourd'hui garde tout jusqu'à minuit.
//

import Foundation
import Observation
import AppKit

@Observable
final class Journal {
    static let shared = Journal()

    /// Lignes affichées dans la vue Live.
    private(set) var live: [String] = []
    /// Toutes les lignes du jour, rechargées depuis le fichier au lancement.
    private(set) var today: [String] = []

    /// 5000 lignes : au rythme d'un relevé toutes les 0,5 s, le Live ne logue
    /// que les changements, 5000 lignes couvrent largement une séance de test
    /// sans que la liste SwiftUI ne ralentisse.
    private let liveLimit = 5000

    let fileURL: URL
    private let stamp: DateFormatter

    private init() {
        let dir = NomApp.support
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        fileURL = dir.appending(path: "journal-\(day.string(from: .now)).log")

        stamp = DateFormatter()
        stamp.dateFormat = "HH:mm:ss.SSS"

        if let texte = try? String(contentsOf: fileURL, encoding: .utf8) {
            today = texte.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        }
    }

    func log(_ message: String) {
        let ligne = "\(stamp.string(from: .now))  \(message)"
        print(ligne)
        live.append(ligne)
        if live.count > liveLimit { live.removeFirst(live.count - liveLimit) }
        today.append(ligne)
        ajouterAuFichier(ligne + "\n")
    }

    func effacerLive() {
        live.removeAll()
    }

    private func ajouterAuFichier(_ texte: String) {
        guard let data = texte.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: fileURL)
        }
    }
}

extension Locale {
    /// Interface en français : virgule décimale (« 44,1 kHz ») quelle que soit
    /// la langue du Mac, qui est en anglais chez emm.
    static let francais = Locale(identifier: "fr_FR")
}

extension Journal {
    /// Copie des lignes dans le presse-papiers, relue pour vérifier (14/11,
    /// 14 h 03 : « Copié » affiché au premier clic mais rien dans le
    /// presse-papiers, il fallait cliquer deux fois). Un second essai si la
    /// relecture ne rend pas le même texte ; la ligne du journal dit ce qui
    /// s'est passé. Faux : rien n'a été copié, le journal n'est pas vidé.
    @MainActor static func copier(_ lignes: [String]) -> Bool {
        let texte = lignes.joined(separator: "\n")
        let pb = NSPasteboard.general
        var essais = 0, relu = false
        while essais < 2 && !relu {
            essais += 1
            pb.clearContents()
            let pose = pb.setString(texte, forType: .string)
            relu = pose && pb.string(forType: .string) == texte
        }
        Journal.shared.log(relu
            ? "Journal copié : \(lignes.count) lignes, \(texte.count) caractères" + (essais > 1 ? " (au second essai)" : "")
            : "Journal : copie refusée par le presse-papiers (\(essais) essais, \(texte.count) caractères), rien n'est vidé")
        return relu
    }
}
