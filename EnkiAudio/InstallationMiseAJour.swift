//
//  InstallationMiseAJour.swift
//  Eko
//
//  Mettre Eko à jour depuis Eko (23/12, refait le 29/12 sur le modèle de
//  Vigyl, à la demande d'emm : « exactement la même chose »). Quand GitHub
//  publie une version plus récente avec son archive Eko-x.y.zip, l'icône de
//  la barre des menus clignote rose et violet. Un clic sur « Mettre à jour »
//  (clic droit sur l'icône, carte du panneau ou Réglages) ouvre la petite
//  fenêtre : téléchargement suivi, vérifications, puis Eko prend la place de
//  l'ancienne version d'un seul geste du disque, se ferme et se rouvre.
//
//  RIEN NE S'INSTALLE SANS UN CLIC, et jamais autre chose qu'Eko signé par
//  l'équipe d'emm : GitHub peut être piraté, la signature non. Une version
//  plus ancienne que celle qui tourne est refusée aussi : la réinstaller
//  remettrait un défaut corrigé.
//

import AppKit
import CryptoKit
import Foundation
import Security

nonisolated enum InstallationMiseAJour {
    /// Seule une app signée par l'équipe d'Emm, avec l'identifiant d'Eko,
    /// remplace Eko. Une archive changée en route ou signée par un autre est
    /// refusée.
    static let exigence = "identifier \"com.emm.EnkiAudio\" and anchor apple generic and certificate leaf[subject.OU] = \"4YP5DUU8MU\""

    /// Une version publiée sur GitHub, avec son archive.
    struct Publiee: Equatable, Sendable {
        let numero: String
        let archive: URL
        let octets: Int
        /// SHA-256 annoncé par GitHub pour l'archive (champ « digest »), s'il y est.
        let empreinte: String?
        let page: URL
        var notes = ""
    }

    struct Refus: Error, CustomStringConvertible, Sendable {
        let texte: String
        var description: String { texte }
    }

    /// L'archive .zip d'une version GitHub : la première dont le nom finit
    /// par .zip et commence par « Eko », servie en https par github.com.
    static func archive(_ version: [String: Any]) -> URL? {
        fichier(version).flatMap { ($0["browser_download_url"] as? String).flatMap(URL.init(string:)) }
    }

    private static func fichier(_ version: [String: Any]) -> [String: Any]? {
        let fichiers = version["assets"] as? [[String: Any]] ?? []
        return fichiers.first { ($0["name"] as? String).map { $0.hasPrefix("Eko") && $0.hasSuffix(".zip") } ?? false }
    }

    /// Lit une version GitHub : numéro sans le « v », archive, taille,
    /// empreinte et notes. Rien sans archive valable.
    static func lire(_ version: [String: Any]) -> Publiee? {
        guard let tag = version["tag_name"] as? String,
              let page = (version["html_url"] as? String).flatMap(URL.init(string:)),
              let f = fichier(version),
              let url = (f["browser_download_url"] as? String).flatMap(URL.init(string:)),
              url.scheme == "https", url.host() == "github.com",
              let octets = f["size"] as? Int, octets > 0 else { return nil }
        let numero = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        guard !numero.isEmpty, numero.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        let digest = f["digest"] as? String
        let empreinte = digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil }
        // 4 000 caractères : au-delà, la page GitHub se lit mieux.
        let notes = String(((version["body"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(4_000))
        return Publiee(numero: numero, archive: url, octets: octets, empreinte: empreinte, page: page, notes: notes)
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

    /// Eko ne se remplace que dans un dossier Applications : une version
    /// lancée depuis Xcode (DerivedData) n'est jamais écrasée.
    static func remplacable(_ app: URL = Bundle.main.bundleURL) -> Bool {
        app.path.hasPrefix("/Applications/") || app.path.contains("/Applications/")
    }

    /// Télécharge l'archive à part, sur le même disque que l'app, et la
    /// vérifie : taille et empreinte annoncées, signature, numéro écrit
    /// dans l'app, avis de macOS. Rend l'app prête à prendre la place.
    static func telecharger(_ v: Publiee, pour cible: URL, versionActuelle: String,
                            recu: @escaping @MainActor (Double) -> Void,
                            verification: @escaping @MainActor () -> Void) async throws -> URL {
        let dossier = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: cible, create: true)
        var garde = false
        defer { if !garde { try? FileManager.default.removeItem(at: dossier) } }
        let zip = dossier.appending(path: "Eko.zip"), deplie = dossier.appending(path: "dossier", directoryHint: .isDirectory)
        try await recevoir(v.archive, dans: zip, octets: v.octets, recu: recu)
        await verification()
        let taille = (try? FileManager.default.attributesOfItem(atPath: zip.path)[.size] as? Int) ?? -1
        guard taille == v.octets else {
            throw Refus(texte: L("the file received is not the one GitHub announces (\(taille) bytes for \(v.octets))",
                                 "le fichier reçu n'est pas celui que GitHub annonce (\(taille) octets pour \(v.octets))"))
        }
        if let attendue = v.empreinte, try sha256(zip) != attendue.lowercased() {
            throw Refus(texte: L("the file received does not match its fingerprint on GitHub", "le fichier reçu ne correspond pas à son empreinte sur GitHub"))
        }
        // ditto garde les signatures et les attributs, comme le Finder. 120 s.
        try await exiger("/usr/bin/ditto", ["-x", "-k", zip.path, deplie.path], delai: 120,
                         sinon: L("the archive could not be opened", "l'archive n'a pas pu être ouverte"))
        try? FileManager.default.removeItem(at: zip)
        let contenu = (try? FileManager.default.contentsOfDirectory(at: deplie, includingPropertiesForKeys: nil)) ?? []
        guard let trouvee = contenu.first(where: { $0.pathExtension == "app" }) else {
            throw Refus(texte: L("no app in the archive", "aucune app dans l'archive"))
        }
        let app = dossier.appending(path: cible.lastPathComponent, directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: trouvee, to: app)
        let s = signatureValide(app)
        guard s == errSecSuccess else {
            throw Refus(texte: L("the signature of the new version is not Eko's (\(s))", "la signature de la nouvelle version n'est pas celle d'Eko (\(s))"))
        }
        // Le numéro écrit dans l'app signée, pas celui de la page : une
        // ancienne version republiée sous un nouveau nom s'arrête ici.
        let dedans = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        guard MisesAJour.plusRecente(dedans, que: versionActuelle) else {
            throw Refus(texte: L("the archive holds version \(dedans), not a newer one", "l'archive contient la version \(dedans), pas une plus récente"))
        }
        // Le dernier mot à macOS : la question que lui posera le lancement.
        try await exiger("/usr/sbin/spctl", ["-a", "-t", "exec", app.path], delai: 60,
                         sinon: L("macOS would refuse to open the new version", "macOS refuserait d'ouvrir la nouvelle version"))
        try Task.checkCancellation()
        garde = true
        return app
    }

    /// Empreinte SHA-256 d'un fichier, lu par morceaux de 1 Mo.
    static func sha256(_ fichier: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: fichier)
        defer { try? h.close() }
        var e = SHA256()
        while let d = try h.read(upToCount: 1 << 20), !d.isEmpty { e.update(data: d) }
        return e.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Le téléchargement, et sa part reçue toutes les 100 ms.
    static func recevoir(_ adresse: URL, dans zip: URL, octets: Int, recu: @escaping @MainActor (Double) -> Void) async throws {
        let suivi = SuiviTelechargement(zip)
        let session = URLSession(configuration: .ephemeral, delegate: suivi, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let t = session.downloadTask(with: adresse)
        let regard = Task {
            while !Task.isCancelled {
                await recu(min(1, Double(t.countOfBytesReceived) / Double(max(octets, 1))))
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        defer { regard.cancel() }
        let code = await withTaskCancellationHandler {
            await withCheckedContinuation { c in suivi.attendre(c); t.resume() }
        } onCancel: { t.cancel() }
        try Task.checkCancellation()
        guard code == 200 else {
            throw Refus(texte: code > 0 ? L("the download failed (HTTP \(code))", "le téléchargement a échoué (HTTP \(code))")
                                        : L("the download did not finish", "le téléchargement n'a pas abouti"))
        }
        await recu(1)
    }

    private static func exiger(_ executable: String, _ arguments: [String], delai: TimeInterval, sinon texte: String) async throws {
        let code = await Task.detached { () -> Int32 in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: executable)
            p.arguments = arguments
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return -1 }
            let fin = Date().addingTimeInterval(delai)
            while p.isRunning && Date() < fin { usleep(50_000) }
            if p.isRunning { p.terminate(); return -2 }
            return p.terminationStatus
        }.value
        guard code == 0 else { throw Refus(texte: texte + " (\(code))") }
    }

    /// Les deux apps échangent leur place d'un coup : à aucun moment le
    /// dossier n'est sans Eko, et l'ancienne reste entière à côté tant que
    /// la nouvelle ne s'est pas lancée.
    static func echanger(_ neuve: URL, avec cible: URL) throws {
        guard renamex_np(neuve.path, cible.path, UInt32(RENAME_SWAP)) == 0 else {
            throw Refus(texte: L("macOS does not let the app be replaced (\(String(cString: strerror(errno))))",
                                 "macOS ne laisse pas remplacer l'app (\(String(cString: strerror(errno))))"))
        }
    }

    /// Attend la fin de cet Eko, 60 s au plus (300 fois 0,2 s), fait relire
    /// l'app par macOS (icône, version), puis ouvre la nouvelle.
    static func rouvrirApresArret(_ cible: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        let ls = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        p.arguments = ["-c", "n=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ $n -lt 300 ]; do /bin/sleep 0.2; n=$((n+1)); done; /usr/bin/touch \"$2\"; \"$3\" -f \"$2\"; /usr/bin/open \"$2\"",
                       "sh", "\(ProcessInfo.processInfo.processIdentifier)", cible.path, ls]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run()
    }
}

/// Range le fichier reçu à sa place, et rend la main une seule fois avec le
/// code HTTP (0 si rien n'est arrivé).
nonisolated private final class SuiviTelechargement: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let place: URL, verrou = NSLock()
    private var suite: CheckedContinuation<Int, Never>?
    private var code = 0
    init(_ place: URL) { self.place = place }

    func attendre(_ c: CheckedContinuation<Int, Never>) { verrou.withLock { suite = c } }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Le fichier temporaire disparaît dès que cette fonction rend la main.
        let c = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let range = c == 200 && (try? FileManager.default.moveItem(at: location, to: place)) != nil
        verrou.withLock { code = range ? 200 : (c == 200 ? 0 : c) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (s, c) = verrou.withLock { () -> (CheckedContinuation<Int, Never>?, Int) in defer { suite = nil }; return (suite, error == nil ? code : 0) }
        s?.resume(returning: c)
    }
}
