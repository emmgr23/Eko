//
//  NomApp.swift
//  Eko
//
//  Le nom de l'app : Eko depuis le 23/12/2026 (Enki Audio avant). Les
//  identifiants internes ne changent pas (com.emm.EnkiAudio, conteneur
//  iCloud, identifiants des cartes virtuelles EnkiAudio_UID) : les changer
//  perdrait les réglages, le trousseau, les Demandes, et le choix de carte
//  gardé par OBS ou Discord.
//

import Foundation

nonisolated enum NomApp {
    /// Nom affiché partout.
    static let nom = "Eko"
    /// Nom des dossiers avant le 23/12, déplacés une fois sous le nouveau.
    static let ancien = "Enki Audio"

    /// Dossier d'Application Support d'Eko, celui d'Enki Audio déplacé au
    /// premier lancement (profils, journal, modèles Whisper, pilote d'essai).
    static let support: URL = dossier(dans: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])

    /// « Eko » dans un dossier parent (Musique, Films, Documents…). S'il
    /// n'existe pas encore et que l'ancien « Enki Audio » est là, l'ancien
    /// est renommé : les fichiers déjà faits restent ensemble.
    static func dossier(dans parent: URL) -> URL {
        let neuf = parent.appending(path: nom, directoryHint: .isDirectory)
        let vieux = parent.appending(path: ancien, directoryHint: .isDirectory)
        let fm = FileManager.default
        if !fm.fileExists(atPath: neuf.path), fm.fileExists(atPath: vieux.path) {
            try? fm.moveItem(at: vieux, to: neuf)
        }
        return neuf
    }
}
