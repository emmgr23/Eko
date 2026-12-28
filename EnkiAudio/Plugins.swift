//
//  Plugins.swift
//  Eko
//
//  Plugins Audio Unit (29/10, demande d'Emm) : le format d'Apple, lu aussi
//  par Logic et GarageBand. Liste des effets installés, vérification par
//  l'outil d'Apple (auval), installation d'un plugin glissé, plugins
//  masqués de la bibliothèque. Aucun format maison : n'importe quel
//  développeur crée un plugin avec le modèle « Audio Unit Extension »
//  d'Xcode.
//

import Foundation
import AVFoundation
import AudioToolbox
import AppKit
import Observation

struct FichePlugin: Identifiable, Hashable {
    let identite: IdentiteAU
    let version: String
    /// Audio Unit v3 : extension d'app, tourne dans un processus séparé.
    let v3: Bool
    var id: String { identite.id }
    var apple: Bool { identite.fabricant == kAudioUnitManufacturer_Apple }
    /// Clé de vérification : une nouvelle version se vérifie de nouveau.
    var cle: String { id + "@" + version }
}

@Observable
final class Plugins {
    static let shared = Plugins()

    enum Verification: Equatable { case aucune, enCours, ok, refuse(String) }

    private(set) var fiches: [FichePlugin] = []
    private(set) var verifications: [String: Verification] = [:]
    private(set) var masques: Set<String>
    /// Dernier message d'installation, pour l'onglet.
    private(set) var message: String?

    private let defauts = UserDefaults.standard
    private static let cleMasques = "enki.plugins.masques"
    private static let cleVerifs = "enki.plugins.verifications"
    @ObservationIgnored private var observateur: NSObjectProtocol?

    /// Dossier des plugins de l'utilisateur, là où Logic les cherche aussi.
    static let dossier = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Audio/Plug-Ins/Components", directoryHint: .isDirectory)

    private init() {
        masques = Set(UserDefaults.standard.stringArray(forKey: Self.cleMasques) ?? [])
        if let d = UserDefaults.standard.dictionary(forKey: Self.cleVerifs) as? [String: String] {
            verifications = d.mapValues { $0 == "ok" ? .ok : .refuse(String($0.dropFirst("refus:".count))) }
        }
        rafraichir()
        // macOS prévient quand un plugin est installé ou retiré.
        observateur = NotificationCenter.default.addObserver(forName: AVAudioUnitComponentManager.registrationsChangedNotification,
                                                             object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rafraichir() }
        }
    }

    /// Effets installés : type « aufx » et « aumf ». Hors Apple d'abord,
    /// puis par marque et nom.
    func rafraichir() {
        let types: Set<OSType> = [kAudioUnitType_Effect, kAudioUnitType_MusicEffect]
        let composants = AVAudioUnitComponentManager.shared().components { c, _ in types.contains(c.audioComponentDescription.componentType) }
        let avant = Set(fiches.map(\.id))
        fiches = composants.map { c in
            let d = c.audioComponentDescription
            return FichePlugin(identite: IdentiteAU(type: d.componentType, sousType: d.componentSubType, fabricant: d.componentManufacturer,
                                                    nom: c.name, marque: c.manufacturerName),
                               version: c.versionString,
                               v3: d.componentFlags & AudioComponentFlags.isV3AudioUnit.rawValue != 0)
        }
        .sorted { a, b in
            if a.apple != b.apple { return !a.apple }
            if a.identite.marque != b.identite.marque { return a.identite.marque.localizedStandardCompare(b.identite.marque) == .orderedAscending }
            return a.identite.nom.localizedStandardCompare(b.identite.nom) == .orderedAscending
        }
        let nouveaux = fiches.filter { !avant.contains($0.id) && !$0.apple }
        if !avant.isEmpty, !nouveaux.isEmpty {
            Journal.shared.log("Plugins : nouveau(x) " + nouveaux.map { "« \($0.identite.nom) » (\($0.identite.marque))" }.joined(separator: ", "))
        }
        // Un plugin d'un autre éditeur, jamais vérifié : vérifié tout de suite.
        for f in fiches where !f.apple && verifications[f.cle] == nil { verifier(f) }
    }

    /// Plugins proposés dans la bibliothèque de modules : tous, sauf ceux
    /// masqués et ceux refusés par la vérification.
    var visibles: [IdentiteAU] {
        fiches.filter { !masques.contains($0.id) && !estRefuse($0) }.map(\.identite)
    }

    func estRefuse(_ f: FichePlugin) -> Bool {
        if case .refuse = verifications[f.cle] { return true }
        return false
    }

    func masquer(_ f: FichePlugin, _ oui: Bool) {
        if oui { masques.insert(f.id) } else { masques.remove(f.id) }
        defauts.set(Array(masques), forKey: Self.cleMasques)
    }

    // MARK: Vérification par auval

    private static func quatre(_ v: UInt32) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8((v >> $0) & 0xFF) }, encoding: .macOSRoman) ?? "????"
    }

    /// auval, l'outil d'Apple qui teste un Audio Unit (format, rendu,
    /// paramètres, état). Un plugin refusé n'entre pas dans une session :
    /// il pourrait la faire planter.
    func verifier(_ f: FichePlugin) {
        guard verifications[f.cle] != .enCours else { return }
        verifications[f.cle] = .enCours
        let i = f.identite
        let arguments = ["-v", Self.quatre(i.type), Self.quatre(i.sousType), Self.quatre(i.fabricant)]
        Task {
            let t0 = Date()
            let (code, sortie) = await Task.detached(priority: .utility) { Self.executer("/usr/bin/auval", arguments, delai: 120) }.value
            let ok = code == 0 && sortie.contains("AU VALIDATION SUCCEEDED")
            let raison = ok ? "" : (sortie.split(separator: "\n").last { $0.contains("FAIL") || $0.contains("ERROR") || $0.contains("rror") }.map(String.init)
                                    ?? (code == -1 ? L("no answer in 2 minutes", "pas de réponse en 2 minutes") : "code \(code)"))
            verifications[f.cle] = ok ? .ok : .refuse(raison)
            enregistrerVerifs()
            Journal.shared.log(String(format: "Plugins : « %@ » (%@) %@ par auval en %.1f s%@", i.nom, i.marque, ok ? "vérifié" : "REFUSÉ",
                                      Date().timeIntervalSince(t0), ok ? "" : " : " + raison))
        }
    }

    private func enregistrerVerifs() {
        var d: [String: String] = [:]
        for (k, v) in verifications {
            switch v {
            case .ok: d[k] = "ok"
            case .refuse(let r): d[k] = "refus:" + r
            default: break
            }
        }
        defauts.set(d, forKey: Self.cleVerifs)
    }

    nonisolated static func executer(_ outil: String, _ arguments: [String], delai: TimeInterval) -> (Int32, String) {
        let p = Process(), tube = Pipe()
        p.executableURL = URL(fileURLWithPath: outil)
        p.arguments = arguments
        p.standardOutput = tube; p.standardError = tube
        do { try p.run() } catch { return (-2, "\(error)") }
        let fin = Date().addingTimeInterval(delai)
        var donnees = Data()
        while p.isRunning && Date() < fin {
            donnees.append(tube.fileHandleForReading.availableData)
        }
        if p.isRunning { p.terminate(); return (-1, String(decoding: donnees, as: UTF8.self)) }
        donnees.append(tube.fileHandleForReading.readDataToEndOfFile())
        return (p.terminationStatus, String(decoding: donnees, as: UTF8.self))
    }

    // MARK: Installation

    /// Un plugin glissé ou choisi : .component copié dans le dossier des
    /// plugins de l'utilisateur ; installeur .pkg ou app de plugin (v3)
    /// ouverts, macOS fait le reste.
    func installer(_ urls: [URL]) {
        var faits: [String] = [], refuses: [String] = []
        for u in urls {
            switch u.pathExtension.lowercased() {
            case "component":
                do {
                    try FileManager.default.createDirectory(at: Self.dossier, withIntermediateDirectories: true)
                    let cible = Self.dossier.appending(path: u.lastPathComponent)
                    if FileManager.default.fileExists(atPath: cible.path) { try FileManager.default.trashItem(at: cible, resultingItemURL: nil) }
                    try FileManager.default.copyItem(at: u, to: cible)
                    faits.append(u.deletingPathExtension().lastPathComponent)
                } catch { refuses.append("\(u.lastPathComponent) (\(error.localizedDescription))") }
            case "pkg", "mpkg", "app":
                NSWorkspace.shared.open(u)
                faits.append(u.deletingPathExtension().lastPathComponent)
            default:
                refuses.append(u.lastPathComponent)
            }
        }
        Journal.shared.log("Plugins : installation " + (faits.isEmpty ? "" : "de " + faits.joined(separator: ", ")) + (refuses.isEmpty ? "" : " ; refusé(s) : " + refuses.joined(separator: ", ")))
        message = refuses.isEmpty
            ? L("Done. A new plugin shows up here within a few seconds; if not, quit and reopen Eko.",
                "C'est fait. Un nouveau plugin apparaît ici en quelques secondes ; sinon, quitte et rouvre Eko.")
            : L("Not a plugin: ", "Pas un plugin : ") + refuses.joined(separator: ", ")
        // macOS met parfois quelques secondes à inscrire un plugin copié.
        Task {
            for _ in 0..<5 {
                try? await Task.sleep(for: .seconds(2))
                rafraichir()
            }
        }
    }
}
