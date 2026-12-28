//
//  Prereglages.swift
//  Eko
//
//  Préréglages de bloc : les réglages d'un module enregistrés sous un nom,
//  pour les retrouver sur n'importe quel module du même type (ou du même
//  plugin). Fichier Application Support/Eko/Prereglages.json.
//

import Foundation
import AudioToolbox
import Observation

@Observable final class Prereglages {
    static let shared = Prereglages()
    /// Clé : le type de module, ou « au:identifiant » pour un plugin.
    private(set) var tous: [String: [String: Reglages]] = [:]
    private let fichier = NomApp.support.appending(path: "Prereglages.json")

    private init() {
        if let d = try? Data(contentsOf: fichier), let t = try? JSONDecoder().decode([String: [String: Reglages]].self, from: d) { tous = t }
    }

    static func cle(_ n: Noeud) -> String {
        n.type == .audioUnit ? "au:" + (n.reglages.au?.id ?? "") : n.type.rawValue
    }

    /// Tous les blocs ont des préréglages, comme dans Audio Hijack 4.
    static func possible(_ n: Noeud) -> Bool { true }

    func noms(_ n: Noeud) -> [String] {
        (tous[Self.cle(n)] ?? [:]).keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func enregistrer(_ nom: String, depuis n: Noeud) {
        var r = n.reglages
        if n.type == .audioUnit { r.auEtat = HoteAU.shared.etat(n.id) ?? r.auEtat }
        tous[Self.cle(n), default: [:]][nom] = r
        sauver()
        Journal.shared.log("Préréglage « \(nom) » enregistré pour \(n.nom)")
    }

    func supprimer(_ nom: String, pour n: Noeud) {
        tous[Self.cle(n)]?[nom] = nil
        sauver()
    }

    /// Applique un préréglage : tous les réglages du module, sauf ce qui le
    /// relie au matériel (carte, plugin chargé).
    func appliquer(_ nom: String, a n: Noeud) {
        guard let p = tous[Self.cle(n)]?[nom] else { return }
        Session.shared.modifier(n.id) { r in
            let carte = r.peripheriqueUID, au = r.au, titre = r.titre
            r = p
            // Pour une entrée ou une sortie, la carte fait partie du
            // préréglage ; ailleurs elle n'a pas de sens et reste.
            if n.type != .entree && n.type != .sortie { r.peripheriqueUID = carte }
            r.au = au
            r.titre = titre
        }
        if n.type == .audioUnit, let e = p.auEtat { HoteAU.shared.appliquerEtat(n.id, e) }
        Journal.shared.log("Préréglage « \(nom) » appliqué à \(n.nom)")
    }

    private func sauver() {
        try? FileManager.default.createDirectory(at: fichier.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(tous).write(to: fichier)
    }
}
