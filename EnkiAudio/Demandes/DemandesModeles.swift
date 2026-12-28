//
//  DemandesModeles.swift
//  Eko
//
//  LES DEMANDES DE FONCTIONS (emm, 30/10 : « que les gens, s'ils veulent
//  quelque chose, aient juste besoin de le marquer, et moi je l'implémente »).
//
//  Repris des Requests de Nemek (Kortex/Core/Community, 21/10), qui venaient
//  du tableau Feature de NabuKey et de Silim. Même principe : tout vit dans la
//  base PUBLIQUE iCloud du conteneur `iCloud.com.emm.EnkiAudio`, sans serveur.
//
//  CE QUI EST SIGNÉ. Les décisions d'emm (statut, réponse, version, fusion,
//  retrait) sont signées avec une clé Ed25519 qui ne quitte jamais son Mac
//  (CleDeveloppeur.swift). L'app ne croit que ce que la clé publique gravée
//  vérifie : n'importe quel compte iCloud peut écrire une fiche Décision,
//  une fiche qu'emm n'a pas signée est ignorée. Aucun rôle Admin à poser dans
//  la console CloudKit.
//
//  Ce fichier ne contient que du pur : les documents, les règles, les
//  calculs. Le banc les vérifie (Banc.swift, « Demandes »).
//

import Foundation
import CryptoKit

// MARK: - Les statuts

/// Ce qu'une demande est devenue. nil : une idée, sans réponse encore.
nonisolated enum StatutDemande: String, Codable, CaseIterable, Sendable {
    case etude, prevue, enCours, livree, refusee

    var symbole: String {
        switch self {
        case .etude: "eye"
        case .prevue: "clock"
        case .enCours: "circle.dotted"
        case .livree: "checkmark.circle"
        case .refusee: "xmark.circle"
        }
    }
}

/// Les noms suivent la langue de l'interface, lue sur le fil principal.
extension StatutDemande {
    @MainActor var nom: String {
        switch self {
        case .etude: L("Under review", "À l'étude")
        case .prevue: L("Planned", "Prévue")
        case .enCours: L("In progress", "En cours")
        case .livree: L("Shipped", "Livrée")
        case .refusee: L("Not planned", "Pas prévue")
        }
    }
}

// MARK: - Le document signé

/// UNE DÉCISION D'EMM sur une demande ou un commentaire. La plus récente qui
/// porte une signature valable l'emporte (`ReglesDemandes.decisions`).
nonisolated struct DecisionDemande: Codable, Equatable, Sendable {
    var v = 1
    /// Le nom de la fiche visée (demande ou commentaire).
    var cible: String
    var statut: StatutDemande?
    var reponse: String?
    /// La version d'arrivée, pour « Livrée dans 1.2 ».
    var version: String?
    /// Fusionnée dans cette demande : ses votes y passent.
    var fusionneeDans: String?
    /// Retirée pour tout le monde.
    var retiree = false
    /// Secondes depuis 1970 : un entier, pour une signature stable.
    var quand: Int

    var canonique: Data { ReglesDemandes.canonique(self) }
}

// MARK: - Ce que la vue montre

nonisolated struct Demande: Identifiable, Equatable, Sendable {
    let id: String
    var titre: String
    var detail: String
    var auteur: String
    var date: Date
    /// Le nom iCloud de l'auteur dans ce conteneur.
    var createur: String
    var estMienne = false
    /// Écrite par le compte d'emm : montrée sous le nom d'Eko.
    var officielle = false
    var voix = 0
    var votee = false
    var commentaires = 0
    var statut: StatutDemande?
    var reponse: String?
    var version: String?
    var fusionneeDans: String?
    var retiree = false
}

extension Demande {
    /// « Livrée dans 1.2 », ou le statut seul.
    @MainActor var nomStatut: String? {
        guard let statut else { return nil }
        if statut == .livree, let version, !version.isEmpty { return L("Shipped in \(version)", "Livrée dans \(version)") }
        return statut.nom
    }
}

nonisolated struct CommentaireDemande: Identifiable, Equatable, Sendable {
    let id: String
    var demande: String
    var texte: String
    var auteur: String
    var date: Date
    var createur: String
    var estMien = false
    var officiel = false
}

// MARK: - Les règles

nonisolated enum ReglesDemandes {
    // Les plafonds de Silim, NabuKey et Nemek : un titre tient en deux
    // lignes, un détail en un écran, un commentaire en un paragraphe.
    static let titreMax = 90
    static let detailMax = 800
    static let commentaireMax = 500
    static let titreMin = 4
    /// Trois demandes et vingt commentaires par jour et par Mac : assez pour
    /// tout dire, trop peu pour inonder le tableau.
    static let demandesParJour = 3
    static let commentairesParJour = 20
    /// 24 signes : la ligne d'auteur d'une carte les porte sans couper la date.
    static let pseudoMax = 24

    static func canonique<T: Encodable>(_ valeur: T) -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Encoder un type valeur sans fermeture ne peut pas échouer.
        return (try? enc.encode(valeur)) ?? Data()
    }

    static func authentique(_ donnees: Data, signature: Data, cle: Curve25519.Signing.PublicKey?) -> Bool {
        guard let cle, !donnees.isEmpty else { return false }
        return cle.isValidSignature(signature, for: donnees)
    }

    /// LES DÉCISIONS EN VIGUEUR : par cible, la plus récente qui est bien
    /// signée. Une fiche écrite par un autre compte qu'emm n'a pas de
    /// signature valable et ne compte pas.
    static func decisions(_ signees: [(doc: Data, sig: Data)], cle: Curve25519.Signing.PublicKey?) -> [String: DecisionDemande] {
        var sortie: [String: DecisionDemande] = [:]
        let dec = JSONDecoder()
        for s in signees where authentique(s.doc, signature: s.sig, cle: cle) {
            guard let d = try? dec.decode(DecisionDemande.self, from: s.doc) else { continue }
            if let ancienne = sortie[d.cible], ancienne.quand > d.quand { continue }
            sortie[d.cible] = d
        }
        return sortie
    }

    /// LES VOIX, COMPTÉES PAR PERSONNE DISTINCTE. Une demande fusionnée passe
    /// ses votants à l'autre, chacun compté une fois.
    static func compter(voix: [(demande: String, votant: String)], fusions: [String: String],
                        moi: String?) -> [String: (nombre: Int, votee: Bool)] {
        var votants: [String: Set<String>] = [:]
        for v in voix { votants[v.demande, default: []].insert(v.votant) }
        for (de, vers) in fusions where de != vers {
            votants[vers, default: []].formUnion(votants[de] ?? [])
        }
        return votants.mapValues { e in (e.count, moi.map(e.contains) ?? false) }
    }

    /// Les demandes, avec leurs voix, leurs commentaires et ce qu'emm en a
    /// décidé ; sans les fusionnées, les retirées et ce que cette personne a
    /// masqué.
    static func construire(demandes: [Demande], voix: [(demande: String, votant: String)],
                           commentaires: [CommentaireDemande], decisions: [String: DecisionDemande],
                           moi: String?, masquees: Set<String>) -> [Demande] {
        var fusions: [String: String] = [:]
        for (cible, d) in decisions { if let vers = d.fusionneeDans, !vers.isEmpty { fusions[cible] = vers } }
        let comptes = compter(voix: voix, fusions: fusions, moi: moi)
        var parDemande: [String: Int] = [:]
        for c in commentaires where decisions[c.id]?.retiree != true && !masquees.contains(c.id) {
            parDemande[c.demande, default: 0] += 1
        }
        return demandes.compactMap { d in
            var d = d
            if let x = decisions[d.id] {
                d.statut = x.statut
                d.reponse = x.reponse
                d.version = x.version
                d.fusionneeDans = x.fusionneeDans
                d.retiree = x.retiree
            }
            guard !d.retiree, d.fusionneeDans == nil, !masquees.contains(d.id),
                  !d.titre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            d.voix = comptes[d.id]?.nombre ?? 0
            d.votee = comptes[d.id]?.votee ?? false
            d.commentaires = parDemande[d.id] ?? 0
            return d
        }
    }

    // MARK: Le filtre

    /// Ce qui est refusé avant de quitter le Mac : insultes en anglais et en
    /// français, et liens, dont une demande n'a jamais besoin et le spam
    /// toujours. Mots entiers, sans accents ni casse. Repris de NabuKey.
    private static let mots: Set<String> = [
        "fuck", "fucking", "fucker", "shit", "bitch", "cunt", "dick", "asshole",
        "bastard", "whore", "slut", "nigger", "nigga", "faggot", "fag", "retard",
        "rape", "kys",
        "merde", "putain", "pute", "salope", "connard", "connasse", "encule",
        "enculer", "batard", "nique", "niquer", "pd", "tapette", "negre", "bougnoule",
        "youpin", "gouine", "fdp",
    ]

    static func accepte(_ texte: String) -> Bool {
        let plie = texte.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        if plie.contains("http") || plie.contains("www.") { return false }
        let jetons = plie.components(separatedBy: CharacterSet.alphanumerics.inverted)
        return !jetons.contains { mots.contains($0) }
    }

    /// Un pseudo acceptable pour quelqu'un d'autre qu'emm : filtré, et sans
    /// se faire passer pour l'app (« Eko », « admin »), que seul le compte
    /// d'emm porte.
    static func pseudoValable(_ nom: String) -> Bool {
        let t = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2, t.count <= pseudoMax, accepte(t) else { return false }
        let plie = t.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        // Le nom de l'app, l'actuel (Eko) comme l'ancien (Enki), réservé au
        // développeur : refusé comme mot entier, pour garder « Ekow » ou
        // « Rebeko » ; « admin » refusé partout.
        let mots = plie.split { !$0.isLetter }.map(String.init)
        return !mots.contains("eko") && !mots.contains("enki") && !plie.contains("enki") && !plie.contains("admin")
    }

    // MARK: Les doublons

    private static let courants: Set<String> = [
        "the", "and", "for", "with", "that", "this", "les", "des", "pour", "avec",
        "une", "dans", "qui", "que", "sur", "pas", "plus", "est", "add", "ajouter",
        "enki", "eko", "audio", "app", "would", "could", "should", "please", "pouvoir",
    ]

    static func motsCles(_ texte: String) -> Set<String> {
        let plie = texte.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return Set(plie.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 && !courants.contains($0) })
    }

    /// LES DEMANDES QUI RESSEMBLENT À CE QU'ON TAPE : des mots en commun, les
    /// plus proches et les plus votées d'abord, trois au plus.
    static func semblables(a texte: String, dans demandes: [Demande]) -> [Demande] {
        let cherches = motsCles(texte)
        guard !cherches.isEmpty, texte.count >= titreMin else { return [] }
        let requis = max(1, min(2, cherches.count))
        var notees: [(demande: Demande, communs: Int)] = []
        for d in demandes {
            let communs = motsCles(d.titre).intersection(cherches).count
            if communs >= requis { notees.append((d, communs)) }
        }
        notees.sort { a, b in a.communs != b.communs ? a.communs > b.communs : a.demande.voix > b.demande.voix }
        return notees.prefix(3).map(\.demande)
    }

    // MARK: Les limites par jour

    /// Combien il en reste aujourd'hui, d'après les envois des dernières
    /// 24 heures (86 400 s).
    static func restant(envois: [Double], limite: Int, maintenant: Date) -> Int {
        let depuis = maintenant.timeIntervalSince1970 - 86_400
        return max(0, limite - envois.filter { $0 > depuis }.count)
    }
}

// MARK: - Le tri

enum TriDemandes: String, CaseIterable, Identifiable {
    case top, nouvelles, prevues, livrees, miennes
    var id: String { rawValue }

    var nom: String {
        switch self {
        case .top: L("Top", "Top")
        case .nouvelles: L("New", "Nouvelles")
        case .prevues: L("Planned", "Prévues")
        case .livrees: L("Shipped", "Livrées")
        case .miennes: L("Mine", "Les miennes")
        }
    }

    func appliquer(_ liste: [Demande], recherche: String) -> [Demande] {
        let q = recherche.trimmingCharacters(in: .whitespacesAndNewlines)
        var gardees = liste.filter { d in
            q.isEmpty || d.titre.localizedCaseInsensitiveContains(q) || d.detail.localizedCaseInsensitiveContains(q)
        }
        switch self {
        case .top: gardees.sort { $0.voix != $1.voix ? $0.voix > $1.voix : $0.date > $1.date }
        case .nouvelles: gardees.sort { $0.date > $1.date }
        case .prevues:
            gardees = gardees.filter { $0.statut == .prevue || $0.statut == .enCours }
            gardees.sort { $0.voix > $1.voix }
        case .livrees:
            gardees = gardees.filter { $0.statut == .livree }
            gardees.sort { $0.date > $1.date }
        case .miennes:
            gardees = gardees.filter { $0.estMienne || $0.votee }
            gardees.sort { $0.date > $1.date }
        }
        return gardees
    }
}
