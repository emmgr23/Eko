//
//  CleDeveloppeur.swift
//  Eko
//
//  LA CLÉ QUI SIGNE LES DÉCISIONS D'EMM sur les demandes (statut, réponse,
//  version, fusion, retrait). Ed25519, comme les licences de Nemek.
//
//  La clé privée (32 octets) vit dans le trousseau de SON Mac, jamais dans
//  le code ni dans un fichier. La clé publique est gravée ci-dessous : l'app
//  ne croit que les décisions qu'elle vérifie. Ce Mac porte la clé privée qui
//  va avec : c'est celui d'emm, et la partie Développeur s'y montre.
//
//  Création : une seule fois, par une version de développement (lancée depuis
//  Xcode, donc chez emm) qui ne trouve pas de clé. Elle écrit la clé publique
//  dans le journal, à recopier dans `publiqueGravee`. Une version distribuée
//  n'en crée jamais.
//

import Foundation
import CryptoKit
import Security

enum CleDeveloppeur {
    private static let service = "com.emm.EnkiAudio.cle-demandes"
    private static let compte = "emm"

    /// La clé publique d'emm, en base 64 (32 octets), recopiée du journal du
    /// 30/10 à 09:58:14, quand la clé privée a été créée dans son trousseau.
    static let publiqueGravee = "LX7WNU3dkOr6uNbhma+qUjvXJMa9JlKliQcLOsXfQMo="

    static var publique: Curve25519.Signing.PublicKey? {
        guard let d = Data(base64Encoded: publiqueGravee) else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: d)
    }

    /// La clé privée de ce Mac, si le trousseau en a une.
    static func privee() -> Curve25519.Signing.PrivateKey? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: compte, kSecReturnData as String: true]
        var r: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return try? Curve25519.Signing.PrivateKey(rawRepresentation: d)
    }

    /// Ce Mac porte la clé qui va avec la clé publique gravée.
    static var estCeMac: Bool {
        guard let p = privee(), !publiqueGravee.isEmpty else { return false }
        return p.publicKey.rawRepresentation.base64EncodedString() == publiqueGravee
    }

    static func signer(_ donnees: Data) throws -> Data {
        guard let p = privee(), estCeMac else { throw ErreurDemandes.pasDeCle }
        return try p.signature(for: donnees)
    }

    /// Au lancement d'une version de développement : crée la clé si le
    /// trousseau n'en a pas, et rend la clé publique à écrire au journal.
    static func preparer() -> String? {
        #if DEBUG
        if let p = privee() { return p.publicKey.rawRepresentation.base64EncodedString() }
        let nouvelle = Curve25519.Signing.PrivateKey()
        var a: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: compte]
        a[kSecValueData as String] = nouvelle.rawRepresentation
        a[kSecAttrLabel as String] = "Eko, clé des demandes"
        guard SecItemAdd(a as CFDictionary, nil) == errSecSuccess else { return nil }
        return nouvelle.publicKey.rawRepresentation.base64EncodedString()
        #else
        return nil
        #endif
    }
}
