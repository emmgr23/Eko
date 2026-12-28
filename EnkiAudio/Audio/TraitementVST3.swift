//
//  TraitementVST3.swift
//  Eko
//
//  Un plugin VST3 dans la chaîne (14/11, point 6), par l'hôte C de
//  VST3/HoteVST3.mm. Le plugin est ouvert à la fréquence de la chaîne, pour
//  des tampons jusqu'à imagesMaxParTampon ; ses réglages passent au fil
//  audio par la file de l'hôte.
//

import Foundation

nonisolated final class TraitementVST3: Traitement, @unchecked Sendable {
    private let plugin: OpaquePointer
    let nom: String
    let nombreParametres: Int

    init(chemin: String, index: Int, fe: Double) throws {
        var erreur = [CChar](repeating: 0, count: 512)
        guard let p = enki_vst3_ouvrir(chemin, Int32(index), fe, Int32(imagesMaxParTampon), &erreur, 512) else {
            throw ErreurGraphe(description: L("VST3 plug-in refused: ", "Plugin VST3 refusé : ") + String(cString: erreur))
        }
        plugin = p
        nom = (chemin as NSString).lastPathComponent
        nombreParametres = Int(enki_vst3_parametres(p))
    }

    deinit { enki_vst3_fermer(plugin) }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        enki_vst3_traiter(plugin, g, d, Int32(n))
    }

    func regler(_ valeurs: [Double]) {
        for (k, v) in valeurs.enumerated() where k < nombreParametres { enki_vst3_regler(plugin, Int32(k), v) }
    }

    func valeur(_ k: Int) -> Double { enki_vst3_parametre(plugin, Int32(k)) }

    func nomParametre(_ k: Int) -> String {
        var t = [CChar](repeating: 0, count: 128)
        return enki_vst3_parametre_nom(plugin, Int32(k), &t, 128) != 0 ? String(cString: t) : "\(k + 1)"
    }

    var latence: Int { Int(enki_vst3_latence(plugin)) }

    /// Effets d'un fichier .vst3 : (index, nom, éditeur).
    static func lister(_ chemin: String) -> (effets: [(Int, String, String)], erreur: String?) {
        var sortie = [CChar](repeating: 0, count: 8192), erreur = [CChar](repeating: 0, count: 512)
        let n = enki_vst3_lister(chemin, &sortie, 8192, &erreur, 512)
        guard n >= 0 else { return ([], String(cString: erreur)) }
        let lignes = String(cString: sortie).split(separator: "\n")
        return (lignes.compactMap { l in
            let c = l.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard c.count >= 3, let i = Int(c[0]) else { return nil }
            return (i, c[1], c[2])
        }, nil)
    }

    /// Fichiers .vst3 installés (dossiers de macOS pour les plugins VST3).
    static func installes() -> [URL] {
        let dossiers = [URL(fileURLWithPath: "/Library/Audio/Plug-Ins/VST3"),
                        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Audio/Plug-Ins/VST3")]
        return dossiers.flatMap { d in
            ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "vst3" }
        }
    }
}
