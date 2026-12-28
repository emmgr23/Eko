//
//  InstallationMiseAJour.swift
//  Eko
//
//  Mise à jour automatique (23/12) : quand GitHub publie une version plus
//  récente avec son archive Eko-x.y.zip, Eko la télécharge, vérifie qu'elle
//  est bien signée par Emm (Developer ID, équipe 4YP5DUU8MU, identifiant
//  com.emm.EnkiAudio), puis remplace l'app. La nouvelle version sert au
//  prochain lancement, ou tout de suite par le bouton « Relancer » : jamais
//  de relance automatique, elle couperait un son en cours.
//

import AppKit
import Foundation
import Security

nonisolated enum InstallationMiseAJour {
    /// Seule une app signée par l'équipe d'Emm, avec l'identifiant d'Eko,
    /// remplace Eko. Une archive changée en route ou signée par un autre est
    /// refusée.
    static let exigence = "identifier \"com.emm.EnkiAudio\" and anchor apple generic and certificate leaf[subject.OU] = \"4YP5DUU8MU\""

    enum Erreur: Error, CustomStringConvertible {
        case telechargement(Int), archive, signature(OSStatus), version(String), emplacement(String)
        var description: String {
            switch self {
            case .telechargement(let c): L("Download failed (HTTP \(c))", "Téléchargement refusé (HTTP \(c))")
            case .archive: L("No app in the archive", "Aucune app dans l'archive")
            case .signature(let s): L("Signature refused (\(s))", "Signature refusée (\(s))")
            case .version(let v): L("Unexpected version \(v)", "Version inattendue \(v)")
            case .emplacement(let p): L("Cannot replace \(p)", "Impossible de remplacer \(p)")
            }
        }
    }

    /// L'archive .zip d'une version GitHub : la première dont le nom finit
    /// par .zip et commence par « Eko ».
    static func archive(_ version: [String: Any]) -> URL? {
        let fichiers = version["assets"] as? [[String: Any]] ?? []
        let zip = fichiers.first { ($0["name"] as? String).map { $0.hasPrefix("Eko") && $0.hasSuffix(".zip") } ?? false }
        return (zip?["browser_download_url"] as? String).flatMap(URL.init(string:))
    }

    /// Vrai si l'app à ce chemin est signée comme l'exige `exigence`, avec
    /// toutes ses parties intactes (code imbriqué compris : pilote, LAME).
    static func signatureValide(_ app: URL) -> OSStatus {
        var code: SecStaticCode?
        var s = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        guard s == errSecSuccess, let code else { return s }
        var req: SecRequirement?
        s = SecRequirementCreateWithString(exigence as CFString, [], &req)
        guard s == errSecSuccess, let req else { return s }
        let options = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, options, req)
    }

    /// Télécharge, décompresse et vérifie : rend l'app prête à poser.
    static func preparer(_ archive: URL, version attendue: String) async throws -> URL {
        let (fichier, reponse) = try await URLSession.shared.download(from: archive)
        let code = (reponse as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw Erreur.telechargement(code) }
        let dossier = FileManager.default.temporaryDirectory.appending(path: "Eko-maj-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        // ditto garde les signatures et les attributs, comme le Finder.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", fichier.path, dossier.path]
        try p.run()
        p.waitUntilExit()
        let contenu = (try? FileManager.default.contentsOfDirectory(at: dossier, includingPropertiesForKeys: nil)) ?? []
        guard p.terminationStatus == 0, let app = contenu.first(where: { $0.pathExtension == "app" }) else { throw Erreur.archive }
        let s = signatureValide(app)
        guard s == errSecSuccess else { throw Erreur.signature(s) }
        let v = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        guard !MisesAJour.plusRecente(attendue, que: v), !MisesAJour.plusRecente(v, que: attendue) else { throw Erreur.version(v) }
        return app
    }

    /// Remplace l'app en place. Refusé hors d'un dossier Applications : une
    /// version lancée depuis Xcode (dossier DerivedData) n'est jamais écrasée.
    static func poser(_ neuve: URL, sur actuelle: URL = Bundle.main.bundleURL) throws {
        let chemin = actuelle.path
        guard chemin.hasPrefix("/Applications/") || chemin.contains("/Applications/") else { throw Erreur.emplacement(chemin) }
        do {
            _ = try FileManager.default.replaceItemAt(actuelle, withItemAt: neuve)
        } catch {
            throw Erreur.emplacement(chemin)
        }
    }

    /// Relance Eko : un shell attend que celle-ci soit fermée (1 s suffit,
    /// la fermeture prend environ 0,2 s), puis ouvre la nouvelle.
    @MainActor static func relancer() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }
}
