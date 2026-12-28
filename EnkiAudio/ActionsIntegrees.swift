//
//  ActionsIntegrees.swift
//  Eko
//
//  Les automatisations toutes faites de l'onglet Scripts (28/10) : ce qui
//  arrive au fichier qu'un enregistrement ou une transcription vient d'écrire.
//

import Foundation
import AppKit

enum ActionsIntegrees {
    @MainActor static func lancer(_ a: ActionIntegree, fichier: URL, dossier: String?) {
        let j = Journal.shared
        guard FileManager.default.fileExists(atPath: fichier.path) else {
            j.log("Action « \(a.nom) » : fichier introuvable, \(fichier.lastPathComponent)"); return
        }
        let texte = fichier.pathExtension.lowercased() == "txt"
        guard !texte || a.pourTexte else { return }
        switch a {
        case .montrer:
            NSWorkspace.shared.activateFileViewerSelecting([fichier])
            j.log("Action : « \(fichier.lastPathComponent) » montré dans le Finder")
        case .editeur:
            Espaces.shared.editer(fichier)
            Ouvreur.ouvrirFenetre()
            j.log("Action : « \(fichier.lastPathComponent) » ouvert dans l'Éditeur")
        case .musique:
            // Ajouté à la bibliothèque sans le jouer (ouvrir le fichier avec
            // Musique le lancerait). macOS demande l'accord une fois.
            let chemin = fichier.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            var erreur: NSDictionary?
            NSAppleScript(source: "tell application \"Music\" to add (POSIX file \"\(chemin)\")")?.executeAndReturnError(&erreur)
            j.log("Action : « \(fichier.lastPathComponent) » " + (erreur == nil ? "ajouté à Musique" : "non ajouté à Musique (\(erreur?[NSAppleScript.errorMessage] as? String ?? "?"))"))
        case .copier:
            guard let dossier, !dossier.isEmpty else { j.log("Action « Copier » : aucun dossier choisi"); return }
            let d = URL(fileURLWithPath: dossier, isDirectory: true)
            Task.detached {
                do {
                    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
                    let u = libre(d.appending(path: fichier.lastPathComponent))
                    try FileManager.default.copyItem(at: fichier, to: u)
                    await MainActor.run { j.log("Action : « \(fichier.lastPathComponent) » copié dans « \(d.lastPathComponent) »") }
                } catch {
                    await MainActor.run { j.log("Action « Copier » : ERREUR \(error.localizedDescription)") }
                }
            }
        case .mp3, .podcast:
            Task.detached {
                do {
                    let u = try convertir(fichier, podcast: a == .podcast)
                    await MainActor.run { j.log("Action : « \(u.lastPathComponent) » écrit") }
                } catch {
                    await MainActor.run { j.log("Action « \(a.nom) » : ERREUR \(error)") }
                }
            }
        }
    }

    /// « nom.mp3 », puis « nom (2).mp3 » s'il existe déjà.
    nonisolated static func libre(_ u: URL) -> URL {
        var v = u, k = 2
        let base = u.deletingPathExtension().lastPathComponent, ext = u.pathExtension
        while FileManager.default.fileExists(atPath: v.path) {
            v = u.deletingLastPathComponent().appending(path: "\(base) (\(k)).\(ext)"); k += 1
        }
        return v
    }

    /// Copie MP3 (V2) à côté du fichier ; version podcast : ramenée à
    /// -16 LUFS (la cible d'Apple Podcasts), crête limitée à -1 dBFS.
    nonisolated static func convertir(_ fichier: URL, podcast: Bool) throws -> URL {
        var p = try FichierMontage.lire(fichier)
        if podcast, let lufs = AnalyseSon.loudness(p) {
            let gain = -16 - lufs
            let k = Float(pow(10, gain / 20))
            for i in 0..<p.images { p.g[i] *= k; p.d[i] *= k }
            let crete = 20 * log10(Double(max(p.crete(0..<p.images), 1e-9)))
            if crete > -1 {
                // Limiteur créé ici, hors du fil principal : le passage par
                // Reglages et Moteur (isolés sur le fil principal) était
                // signalé par le compilateur (29/10).
                let t = Limiteur()
                t.regler(plafondDB: -1, fe: p.fe)
                let s = EffetsHorsLigne.traiter(t, g: p.g, d: p.d, fe: p.fe)
                p.g = s.g; p.d = s.d
            }
        }
        let nom = fichier.deletingPathExtension().lastPathComponent + (podcast ? " (podcast)" : "")
        let u = libre(fichier.deletingLastPathComponent().appending(path: nom + ".mp3"))
        // Écrit sous un nom caché, puis renommé d'un coup : personne ne voit
        // un MP3 à moitié écrit (29/10 : lu à 323 712 images sur 480 000
        // pendant l'encodage, par le test des actions).
        let partiel = u.deletingLastPathComponent().appending(path: ".\(nom).partiel-\(UUID().uuidString.prefix(6)).mp3")
        do {
            try FichierMontage.ecrire(p, vers: partiel, format: .mp3, bits: 24, tramage: false, qualiteMP3: .v2)
            let final = libre(u)
            try FileManager.default.moveItem(at: partiel, to: final)
            return final
        } catch {
            try? FileManager.default.removeItem(at: partiel)
            throw error
        }
    }
}
