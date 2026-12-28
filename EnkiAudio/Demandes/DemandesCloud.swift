//
//  DemandesCloud.swift
//  Eko
//
//  LE LIEN AVEC ICLOUD des demandes. Base publique du conteneur
//  `iCloud.com.emm.EnkiAudio`. Les types sont déclarés dans
//  scripts/cloudkit_schema.py, puis déployés en Production depuis la console
//  (DEMANDES.md). Lire ne demande pas de compte iCloud ; écrire (demander,
//  voter, commenter, signaler) en demande un, comme le veut CloudKit.
//

import Foundation
import CloudKit
import Security

enum ErreurDemandes: Error, Equatable {
    case sansICloud
    case pasDeCompte
    case pasPret
    case pasDeCle
    case echec(String)

    @MainActor var texte: String {
        switch self {
        case .sansICloud: L("This copy of Eko was built without iCloud, so requests cannot be read.",
                            "Cette copie d'Eko est construite sans iCloud : les demandes ne peuvent pas être lues.")
        case .pasDeCompte: L("Sign in to iCloud on this Mac (System Settings › Apple Account), then try again.",
                             "Connecte-toi à iCloud sur ce Mac (Réglages Système › Compte Apple), puis réessaie.")
        case .pasPret: L("Requests are not ready in iCloud yet. Try again later.",
                         "Les demandes ne sont pas encore prêtes dans iCloud. Réessaie plus tard.")
        case .pasDeCle: L("This Mac does not hold the developer key.", "Ce Mac ne porte pas la clé du développeur.")
        case .echec(let m): m
        }
    }
}

enum DemandesCloud {
    static let conteneur = "iCloud.com.emm.EnkiAudio"
    static let typeDemande = "EnkiDemande"
    static let typeVoix = "EnkiVoix"
    static let typeCommentaire = "EnkiCommentaire"
    static let typeDecision = "EnkiDecision"
    static let typeSignalement = "EnkiSignalement"

    /// Sans la capacité iCloud dans la signature, CKContainer fait planter
    /// l'app : on le vérifie avant tout appel.
    nonisolated static let aLaCapacite: Bool = {
        guard let tache = SecTaskCreateFromSelf(nil),
              let v = SecTaskCopyValueForEntitlement(tache, "com.apple.developer.icloud-services" as CFString, nil) as? [String]
        else { return false }
        return v.contains("CloudKit")
    }()

    private static var container: CKContainer { CKContainer(identifier: conteneur) }
    static var base: CKDatabase { container.publicCloudDatabase }

    static func traduire(_ e: Error) -> ErreurDemandes {
        if let e = e as? ErreurDemandes { return e }
        if let ck = e as? CKError {
            switch ck.code {
            case .notAuthenticated: return .pasDeCompte
            // Type de fiche inconnu : le schéma n'est pas encore déployé.
            case .unknownItem: return .pasPret
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
                return .echec("iCloud injoignable : \(ck.localizedDescription)")
            default: return .echec(ck.localizedDescription)
            }
        }
        return .echec(e.localizedDescription)
    }

    static func pret() throws { guard aLaCapacite else { throw ErreurDemandes.sansICloud } }

    static func exigerCompte() async throws {
        try pret()
        let etat: CKAccountStatus
        do { etat = try await container.accountStatus() } catch { throw traduire(error) }
        guard etat == .available else { throw ErreurDemandes.pasDeCompte }
    }

    /// Le nom de ce compte iCloud dans ce conteneur. nil sans compte.
    static func moi() async -> String? {
        guard aLaCapacite else { return nil }
        return try? await container.userRecordID().recordName
    }

    /// Mes propres fiches reviennent sous le nom générique de CloudKit : on
    /// les ramène à mon vrai nom, pour qu'une voix ne compte jamais deux fois.
    static func createur(_ r: CKRecord, moi: String?) -> String {
        let nom = r.creatorUserRecordID?.recordName ?? ""
        if nom == CKCurrentUserDefaultName, let moi { return moi }
        return nom
    }

    static func estAMoi(_ r: CKRecord, moi: String?) -> Bool {
        let nom = r.creatorUserRecordID?.recordName
        return nom == CKCurrentUserDefaultName || (moi != nil && nom == moi)
    }

    /// Toutes les fiches d'un type, page par page (200 par page).
    static func toutes(_ type: String) async throws -> [CKRecord] {
        try pret()
        let q = CKQuery(recordType: type, predicate: NSPredicate(value: true))
        var trouvees: [CKRecord] = []
        do {
            var (page, curseur) = try await base.records(matching: q, resultsLimit: 200)
            while true {
                for (_, r) in page { if case .success(let f) = r { trouvees.append(f) } }
                guard let suite = curseur else { break }
                (page, curseur) = try await base.records(continuingMatchFrom: suite, resultsLimit: 200)
            }
        } catch { throw traduire(error) }
        return trouvees
    }

    static func enregistrer(_ fiches: [CKRecord]) async throws {
        try await exigerCompte()
        guard !fiches.isEmpty else { return }
        do {
            let (faits, _) = try await base.modifyRecords(saving: fiches, deleting: [], savePolicy: .allKeys, atomically: false)
            for (_, r) in faits { if case .failure(let e) = r { throw e } }
        } catch { throw traduire(error) }
    }

    /// Une fiche déjà partie n'est pas une erreur.
    static func supprimer(_ ids: [CKRecord.ID]) async throws {
        try await exigerCompte()
        guard !ids.isEmpty else { return }
        do {
            let (_, supprimees) = try await base.modifyRecords(saving: [], deleting: ids, savePolicy: .allKeys, atomically: false)
            for (_, r) in supprimees {
                if case .failure(let e) = r, (e as? CKError)?.code != .unknownItem { throw e }
            }
        } catch { throw traduire(error) }
    }

    /// Une fiche qui ne se crée qu'une fois (une voix) : si elle existe déjà,
    /// c'est fait, pas une erreur.
    static func enregistrerUneFois(_ r: CKRecord) async throws {
        try await exigerCompte()
        do {
            let (faits, _) = try await base.modifyRecords(saving: [r], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false)
            if case .failure(let e)? = faits[r.recordID] {
                if (e as? CKError)?.code == .serverRecordChanged { return }
                throw e
            }
        } catch {
            if (error as? CKError)?.code == .serverRecordChanged { return }
            throw traduire(error)
        }
    }
}
