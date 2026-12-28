//
//  Pilote.swift
//  Eko
//
//  Installation et désinstallation du pilote « Eko » (la carte son
//  virtuelle qui remplace BlackHole). macOS demande le mot de passe
//  administrateur dans sa propre fenêtre : l'app ne le voit jamais.
//

import AppKit
import Foundation
import CoreAudio

enum Pilote {
    /// nonisolated : lu par Peripheriques.resoudre, hors du fil principal.
    nonisolated static let uid = "EnkiAudio_UID"
    /// Propriété du pilote (Edsp) : la disposition des canaux, en texte.
    nonisolated static let proprieteDisposition: AudioObjectPropertySelector = 0x4564_7370
    /// Propriété du pilote (Ecrt, 14/11) : les cartes ajoutées, en texte
    /// (voir CarteVirtuelle.texte). Absente d'un pilote plus ancien.
    nonisolated static let proprieteCartes: AudioObjectPropertySelector = 0x4563_7274
    static let dossierHAL = "/Library/Audio/Plug-Ins/HAL"
    static let nomPaquet = "EnkiAudio.driver"

    /// Vrai si macOS présente la carte « Eko ».
    static var installe: Bool { Peripheriques.trouver(uid: uid) != nil }

    /// Faux si le pilote installé diffère de celui qu'Eko apporte : une
    /// nouvelle version attend (le 25/10 au soir, celle qui ajoute le volume
    /// des touches ; l'écran disait seulement « Installé »). Nil si on ne
    /// peut pas comparer.
    static var aJour: Bool? {
        guard let src = source else { return nil }
        let binaire = "Contents/MacOS/EnkiPilote"
        let installe = "\(dossierHAL)/\(nomPaquet)/\(binaire)"
        guard FileManager.default.fileExists(atPath: installe) else { return nil }
        return FileManager.default.contentsEqual(atPath: installe, andPath: src.appending(path: binaire).path)
    }

    /// Le paquet du pilote : dans l'app une fois livrée ; en développement,
    /// la copie que la cible EnkiPilote dépose dans Application Support. Pas
    /// le dossier du projet : il est sur le Bureau, protégé par macOS, et la
    /// copie y échouait (« Operation not permitted », 25/10).
    static var source: URL? {
        if let u = Bundle.main.url(forResource: "EnkiAudio", withExtension: "driver") { return u }
        let u = NomApp.support.appending(path: "\(nomPaquet)", directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// Copie le pilote dans le dossier des pilotes audio, puis arrête le
    /// service audio de macOS, que macOS relance aussitôt en chargeant les
    /// pilotes (le son se coupe une à deux secondes). « launchctl kickstart »
    /// est refusé par la protection SIP sur macOS 27 (erreur 150, 25/10).
    static func installer() -> String {
        guard let src = source else { return L("Driver package not found: build the EnkiPilote target first", "Paquet du pilote introuvable : construis d'abord la cible EnkiPilote") }
        let dest = "\(dossierHAL)/\(nomPaquet)"
        return executerEnAdministrateur("""
            rm -rf '\(dest)' && cp -R '\(src.path)' '\(dossierHAL)/' && chown -R root:wheel '\(dest)' \
            && killall coreaudiod
            """)
    }

    /// Relance le service audio de macOS (coreaudiod), que macOS redémarre
    /// aussitôt. Débloque une carte restée en 'stop' sans redémarrer le Mac.
    static func relancerServiceAudio() -> String {
        executerEnAdministrateur("killall coreaudiod")
    }

    static func desinstaller() -> String {
        executerEnAdministrateur("""
            rm -rf '\(dossierHAL)/\(nomPaquet)' && killall coreaudiod
            """)
    }

    /// Exécute une commande avec les droits administrateur ; macOS affiche
    /// la demande de mot de passe. Renvoie « OK » ou le message d'erreur.
    static func executerEnAdministrateur(_ commande: String) -> String {
        let echappee = commande.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(echappee)\" with administrator privileges"
        var erreur: NSDictionary?
        guard let s = NSAppleScript(source: script) else { return L("Invalid script", "Script invalide") }
        s.executeAndReturnError(&erreur)
        if let e = erreur {
            return L("Failed: ", "Échec : ") + "\(e[NSAppleScript.errorMessage] ?? e)"
        }
        return "OK"
    }
}

/// Une carte virtuelle ajoutée dans le pilote (14/11), en plus de « Eko
/// Audio ». Elle renvoie à son entrée ce qu'on joue sur sa sortie : Eko y
/// envoie un mix, l'app (OBS, Discord) la choisit comme micro.
struct CarteVirtuelle: Identifiable, Hashable, Sendable {
    /// Emplacement 1 à 16 dans le pilote : fixe l'identifiant, pas le nom,
    /// pour qu'OBS et Discord gardent la carte choisie après un renommage.
    var emplacement: Int
    /// 2 (stéréo) ou 8 (4 paires stéréo séparées).
    var canaux: Int
    var nom: String
    var id: Int { emplacement }
    nonisolated var uid: String { "EnkiAudio_Carte\(emplacement)_UID" }

    /// 16 emplacements dans le pilote (kNombreCartes 17, la principale en plus).
    nonisolated static let emplacementsMax = 16
    /// 60 caractères : le pilote garde 256 octets, 4 au plus par caractère.
    nonisolated static let nomMax = 60

    /// Nom sans tabulation ni retour à la ligne (séparateurs du texte du
    /// pilote), sans espace au bout, 60 caractères au plus.
    nonisolated static func nettoyer(_ nom: String) -> String {
        let sans = nom.map { $0 == "\t" || $0.isNewline ? " " : $0 }
        return String(String(sans).trimmingCharacters(in: .whitespaces).prefix(nomMax))
    }

    /// Le texte que lit le pilote : « emplacement<tab>canaux<tab>nom », une
    /// ligne par carte.
    nonisolated static func texte(_ cartes: [CarteVirtuelle]) -> String {
        cartes.sorted { $0.emplacement < $1.emplacement }
            .map { "\($0.emplacement)\t\($0.canaux)\t\(nettoyer($0.nom))" }.joined(separator: "\n")
    }

    nonisolated static func lire(_ texte: String) -> [CarteVirtuelle] {
        texte.split(separator: "\n").compactMap { ligne in
            let champs = ligne.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard champs.count == 3, let e = Int(champs[0]), let n = Int(champs[1]) else { return nil }
            return CarteVirtuelle(emplacement: e, canaux: n, nom: String(champs[2]))
        }
    }
}

/// Cartes proposées à l'ajout : un nom et un usage de départ, qu'on peut
/// renommer ensuite.
enum PropositionCarte: CaseIterable, Identifiable {
    case stream, discord, casque, multipiste, vide
    var id: Self { self }
    var nom: String {
        switch self {
        case .stream: "Eko Stream"
        case .discord: "Eko Discord"
        case .casque: "Eko Casque"
        case .multipiste: "Eko Multipiste"
        case .vide: L("Eko Device", "Eko Carte")
        }
    }
    var canaux: Int { self == .multipiste ? 8 : 2 }
    var detail: String {
        switch self {
        case .stream: L("Stereo, the mix for OBS or another streaming app", "Stéréo, le mix pour OBS ou une autre app de stream")
        case .discord: L("Stereo, the mix sent to a call (Discord, Zoom, FaceTime)", "Stéréo, le mix envoyé dans un appel (Discord, Zoom, FaceTime)")
        case .casque: L("Stereo, what you hear without sending it", "Stéréo, ce que tu entends sans l'envoyer")
        case .multipiste: L("8 channels, 4 separate stereo pairs for OBS tracks", "8 canaux, 4 paires stéréo séparées pour les pistes d'OBS")
        case .vide: L("Stereo, name it yourself", "Stéréo, à nommer toi même")
        }
    }
}
