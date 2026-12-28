//
//  MagasinDemandes.swift
//  Eko
//
//  LA RÉSERVE DES DEMANDES : ce que la fenêtre Demandes lit, et les gestes
//  (demander, voter, commenter, signaler, masquer ; et chez emm, décider).
//  Une lecture qui échoue n'est jamais une liste vide : la liste garde ce
//  qu'elle avait et le problème est dit à part (`probleme`).
//

import Foundation
import CloudKit
import Observation

@MainActor
@Observable
final class MagasinDemandes {
    static let shared = MagasinDemandes()

    private(set) var demandes: [Demande] = []
    private(set) var commentaires: [String: [CommentaireDemande]] = [:]
    /// Les signalements par fiche visée, chez emm.
    private(set) var signalements: [String: Int] = [:]
    private(set) var chargement = false
    private(set) var probleme: String?
    private(set) var moi: String?
    /// Ce Mac porte la clé de signature : c'est celui d'emm.
    #if DEBUG
    /// Modifiable en débogage : les captures du site (31/10) montrent la
    /// fenêtre d'un visiteur, sans la barre du développeur.
    var estDeveloppeur = CleDeveloppeur.estCeMac
    #else
    let estDeveloppeur = CleDeveloppeur.estCeMac
    #endif

    /// Le nom sous lequel emm publie : celui de l'app.
    static let nomOfficiel = "Eko"

    var versionActuelle: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    // MARK: Le pseudo

    private enum Cles {
        static let pseudo = "demandes.pseudo.v1"
        static let masquees = "demandes.masquees.v1"
        static let envoisDemandes = "demandes.envois.v1"
        static let envoisCommentaires = "demandes.envoisCommentaires.v1"
    }

    /// Choisi une fois au hasard (« Heron42 »), changeable dans la feuille
    /// d'une nouvelle demande. Chez emm : le nom de l'app.
    var pseudo: String {
        if estDeveloppeur { return Self.nomOfficiel }
        if let p = pseudoEnregistre { return p }
        let animaux = ["Owl", "Ibex", "Otter", "Lynx", "Wren", "Heron", "Marten", "Vireo", "Sable", "Tern"]
        let fait = animaux.randomElement()! + String(Int.random(in: 10...99))
        UserDefaults.standard.set(fait, forKey: Cles.pseudo)
        pseudoEnregistre = fait
        return fait
    }
    private var pseudoEnregistre: String? = UserDefaults.standard.string(forKey: "demandes.pseudo.v1")

    /// Faux quand le nom est refusé (filtre, ou il se fait passer pour l'app).
    func renommer(_ nom: String) -> Bool {
        let t = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ReglesDemandes.pseudoValable(t) else { return false }
        UserDefaults.standard.set(t, forKey: Cles.pseudo)
        pseudoEnregistre = t
        return true
    }

    var demandesRestantes: Int {
        ReglesDemandes.restant(envois: Self.envois(Cles.envoisDemandes), limite: ReglesDemandes.demandesParJour, maintenant: Date())
    }

    // MARK: Le délai de CloudKit

    /// Une fiche qu'on vient d'écrire met quelques secondes à apparaître dans
    /// les requêtes de la base publique, et une fiche effacée à en
    /// disparaître (vu sur Nemek le 21/10). Ce qu'on a écrit ou effacé ici est
    /// retenu dix minutes (600 s) et fusionné avec ce que CloudKit rend.
    @ObservationIgnored private var ecrites: [String: (fiche: CKRecord, quand: Date)] = [:]
    @ObservationIgnored private var effacees: [String: Date] = [:]
    private static let fenetre: TimeInterval = 600

    private func ecrit(_ r: CKRecord) {
        ecrites[r.recordID.recordName] = (r, Date())
        effacees[r.recordID.recordName] = nil
    }

    private func efface(_ nom: String) {
        effacees[nom] = Date()
        ecrites[nom] = nil
    }

    private func lire(_ type: String) async throws -> [CKRecord] {
        let trouvees = try await DemandesCloud.toutes(type)
        let t = Date()
        ecrites = ecrites.filter { t.timeIntervalSince($0.value.quand) < Self.fenetre }
        effacees = effacees.filter { t.timeIntervalSince($0.value) < Self.fenetre }
        let noms = Set(trouvees.map(\.recordID.recordName))
        let enPlus = ecrites.values
            .filter { $0.fiche.recordType == type && !noms.contains($0.fiche.recordID.recordName) }
            .map(\.fiche)
        return (trouvees + enPlus).filter { effacees[$0.recordID.recordName] == nil }
    }

    // MARK: La lecture

    private struct Tableau {
        var demandes: [CKRecord]
        var voix: [CKRecord]
        var commentaires: [CKRecord]
        var decisions: [CKRecord]
        var signalements: [CKRecord]
    }
    @ObservationIgnored private var brut: Tableau?

    private init() {}

    func actualiser() async {
        guard !chargement else { return }
        chargement = true
        defer { chargement = false }
        if moi == nil {
            moi = await DemandesCloud.moi()
            Journal.shared.log("Demandes : compte iCloud \(moi ?? "absent") dans \(DemandesCloud.conteneur)")
        }
        do {
            async let d = lire(DemandesCloud.typeDemande)
            async let v = lire(DemandesCloud.typeVoix)
            async let c = lire(DemandesCloud.typeCommentaire)
            async let x = lire(DemandesCloud.typeDecision)
            let t = Tableau(demandes: try await d, voix: try await v, commentaires: try await c, decisions: try await x,
                            signalements: estDeveloppeur ? ((try? await DemandesCloud.toutes(DemandesCloud.typeSignalement)) ?? []) : [])
            brut = t
            reconstruire()
            probleme = nil
            Journal.shared.log("Demandes : \(demandes.count) lue(s), \(t.voix.count) voix, \(t.commentaires.count) commentaire(s), \(t.decisions.count) décision(s)")
        } catch {
            probleme = Self.dire(error)
            Journal.shared.log("Demandes : lecture impossible, \(error)")
        }
    }

    private func decisionsSignees() -> [String: DecisionDemande] {
        guard let b = brut else { return [:] }
        return ReglesDemandes.decisions(
            b.decisions.compactMap { r in (r["doc"] as? Data).flatMap { d in (r["sig"] as? Data).map { (d, $0) } } },
            cle: CleDeveloppeur.publique)
    }

    private func reconstruire() {
        guard let b = brut else { return }
        let decisions = decisionsSignees()
        let masquees = Set(UserDefaults.standard.stringArray(forKey: Cles.masquees) ?? [])
        // Est officiel le compte iCloud qui a écrit une décision bien signée :
        // celui d'emm. Un pseudo « Eko » tapé à la main ne suffit pas.
        var officiels: Set<String> = []
        for r in b.decisions {
            if let d = r["doc"] as? Data, let s = r["sig"] as? Data,
               ReglesDemandes.authentique(d, signature: s, cle: CleDeveloppeur.publique) {
                officiels.insert(DemandesCloud.createur(r, moi: moi))
            }
        }
        if estDeveloppeur, let moi { officiels.insert(moi) }
        let liste = b.demandes.map { r in
            Demande(id: r.recordID.recordName, titre: r["titre"] as? String ?? "",
                    detail: r["detail"] as? String ?? "", auteur: r["auteur"] as? String ?? "",
                    date: r.creationDate ?? Date(), createur: DemandesCloud.createur(r, moi: moi),
                    estMienne: DemandesCloud.estAMoi(r, moi: moi),
                    officielle: officiels.contains(DemandesCloud.createur(r, moi: moi)))
        }
        let voix = b.voix.compactMap { r in (r["demande"] as? String).map { ($0, DemandesCloud.createur(r, moi: moi)) } }
        let dits = b.commentaires.compactMap { r -> CommentaireDemande? in
            guard let sur = r["demande"] as? String else { return nil }
            return CommentaireDemande(id: r.recordID.recordName, demande: sur, texte: r["texte"] as? String ?? "",
                                      auteur: r["auteur"] as? String ?? "", date: r.creationDate ?? Date(),
                                      createur: DemandesCloud.createur(r, moi: moi), estMien: DemandesCloud.estAMoi(r, moi: moi),
                                      officiel: officiels.contains(DemandesCloud.createur(r, moi: moi)))
        }
        demandes = ReglesDemandes.construire(demandes: liste, voix: voix, commentaires: dits, decisions: decisions,
                                             moi: moi, masquees: masquees)
        var parDemande: [String: [CommentaireDemande]] = [:]
        for c in dits where decisions[c.id]?.retiree != true && !masquees.contains(c.id) && !c.texte.isEmpty {
            parDemande[c.demande, default: []].append(c)
        }
        for k in parDemande.keys { parDemande[k]?.sort { $0.date < $1.date } }
        commentaires = parDemande
        var comptes: [String: Int] = [:]
        for r in b.signalements { if let c = r["cible"] as? String { comptes[c, default: 0] += 1 } }
        signalements = comptes
    }

    // MARK: Les gestes de tous

    /// Publier une demande. Rend le problème à dire, nil si c'est fait.
    func publier(titre: String, detail: String) async -> String? {
        let tete = titre.trimmingCharacters(in: .whitespacesAndNewlines)
        let corps = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard tete.count >= ReglesDemandes.titreMin else {
            return L("Give your request a title of a few words.", "Donne un titre de quelques mots à ta demande.")
        }
        guard ReglesDemandes.accepte(tete), ReglesDemandes.accepte(corps) else {
            return L("Links and insults are not allowed in requests.", "Les liens et les insultes ne sont pas acceptés.")
        }
        guard demandesRestantes > 0 || estDeveloppeur else {
            return L("You can post 3 requests a day. Vote for others in the meantime.",
                     "Trois demandes par jour au plus. En attendant, vote pour celles des autres.")
        }
        let id = "demande-" + UUID().uuidString
        let r = CKRecord(recordType: DemandesCloud.typeDemande, recordID: CKRecord.ID(recordName: id))
        r["titre"] = String(tete.prefix(ReglesDemandes.titreMax)) as CKRecordValue
        r["detail"] = String(corps.prefix(ReglesDemandes.detailMax)) as CKRecordValue
        r["auteur"] = pseudo as CKRecordValue
        do { try await DemandesCloud.enregistrer([r]) } catch { return Self.dire(error) }
        ecrit(r)
        Self.noter(Cles.envoisDemandes)
        Journal.shared.log("Demandes : demande publiée, « \(tete.prefix(40)) »")
        brut?.demandes.append(r)
        // Sa propre voix : on l'a demandée.
        await voter(true, pour: id)
        return nil
    }

    func basculerVoix(_ d: Demande) async { await voter(!d.votee, pour: d.id) }

    private func voter(_ oui: Bool, pour demande: String) async {
        guard let moi else { probleme = ErreurDemandes.pasDeCompte.texte; return }
        let id = CKRecord.ID(recordName: "voix.\(demande).\(moi)")
        do {
            if oui {
                let r = CKRecord(recordType: DemandesCloud.typeVoix, recordID: id)
                r["demande"] = demande as CKRecordValue
                try await DemandesCloud.enregistrerUneFois(r)
                ecrit(r)
                if brut?.voix.contains(where: { $0.recordID == id }) == false { brut?.voix.append(r) }
            } else {
                try await DemandesCloud.supprimer([id])
                efface(id.recordName)
                brut?.voix.removeAll { $0.recordID == id }
            }
            reconstruire()
        } catch { probleme = Self.dire(error) }
    }

    func commenter(_ demande: String, texte: String) async -> String? {
        let corps = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !corps.isEmpty else { return nil }
        guard ReglesDemandes.accepte(corps) else {
            return L("Links and insults are not allowed.", "Les liens et les insultes ne sont pas acceptés.")
        }
        guard estDeveloppeur || ReglesDemandes.restant(envois: Self.envois(Cles.envoisCommentaires),
                                                       limite: ReglesDemandes.commentairesParJour, maintenant: Date()) > 0 else {
            return L("That is a lot of comments for today. Come back tomorrow.", "Beaucoup de commentaires pour aujourd'hui. Reviens demain.")
        }
        let r = CKRecord(recordType: DemandesCloud.typeCommentaire,
                         recordID: CKRecord.ID(recordName: "commentaire-" + UUID().uuidString))
        r["demande"] = demande as CKRecordValue
        r["texte"] = String(corps.prefix(ReglesDemandes.commentaireMax)) as CKRecordValue
        r["auteur"] = pseudo as CKRecordValue
        do { try await DemandesCloud.enregistrer([r]) } catch { return Self.dire(error) }
        ecrit(r)
        Self.noter(Cles.envoisCommentaires)
        brut?.commentaires.append(r)
        reconstruire()
        return nil
    }

    /// Signaler : la fiche disparaît aussitôt pour cette personne, et emm
    /// voit le signalement.
    func signaler(_ cible: String, raison: String) async {
        masquer(cible)
        let r = CKRecord(recordType: DemandesCloud.typeSignalement,
                         recordID: CKRecord.ID(recordName: "signalement-" + UUID().uuidString))
        r["cible"] = cible as CKRecordValue
        r["raison"] = String(raison.prefix(200)) as CKRecordValue
        do { try await DemandesCloud.enregistrer([r]) } catch { probleme = Self.dire(error) }
    }

    /// Masquer pour soi. Rien n'est effacé.
    func masquer(_ id: String) {
        var m = UserDefaults.standard.stringArray(forKey: Cles.masquees) ?? []
        guard !m.contains(id) else { return }
        m.append(id)
        UserDefaults.standard.set(m, forKey: Cles.masquees)
        reconstruire()
    }

    /// Reprendre sa demande : tant que personne d'autre ne l'a votée et
    /// qu'emm n'y a pas répondu (sinon elle porte la voix des autres).
    func peutSupprimer(_ d: Demande) -> Bool {
        d.estMienne && d.voix - (d.votee ? 1 : 0) == 0 && d.statut == nil && (d.reponse ?? "").isEmpty
    }

    func supprimer(_ d: Demande) async {
        guard peutSupprimer(d) else { return }
        do {
            let v = moi.map { CKRecord.ID(recordName: "voix.\(d.id).\($0)") }
            try await DemandesCloud.supprimer([CKRecord.ID(recordName: d.id)] + (v.map { [$0] } ?? []))
            efface(d.id)
            brut?.demandes.removeAll { $0.recordID.recordName == d.id }
            reconstruire()
        } catch { probleme = Self.dire(error) }
    }

    func supprimerCommentaire(_ c: CommentaireDemande) async {
        guard c.estMien else { return }
        do {
            try await DemandesCloud.supprimer([CKRecord.ID(recordName: c.id)])
            efface(c.id)
            brut?.commentaires.removeAll { $0.recordID.recordName == c.id }
            reconstruire()
        } catch { probleme = Self.dire(error) }
    }

    func semblables(a texte: String) -> [Demande] { ReglesDemandes.semblables(a: texte, dans: demandes) }

    // MARK: Les gestes d'emm (signés)

    func decider(_ cible: String, statut: StatutDemande?, reponse: String?, version: String?,
                 fusionneeDans: String? = nil, retiree: Bool = false) async -> String? {
        let d = DecisionDemande(cible: cible, statut: statut, reponse: Self.net(reponse), version: Self.net(version),
                                fusionneeDans: fusionneeDans, retiree: retiree, quand: Int(Date().timeIntervalSince1970))
        do {
            let sig = try CleDeveloppeur.signer(d.canonique)
            let r = CKRecord(recordType: DemandesCloud.typeDecision,
                             recordID: CKRecord.ID(recordName: "decision-" + UUID().uuidString))
            r["cible"] = cible as CKRecordValue
            r["doc"] = d.canonique as CKRecordValue
            r["sig"] = sig as CKRecordValue
            try await DemandesCloud.enregistrer([r])
            ecrit(r)
            brut?.decisions.append(r)
            reconstruire()
            Journal.shared.log("Demandes : décision sur \(cible), \(statut?.rawValue ?? "aucun statut")\(retiree ? ", retirée" : "")")
            return nil
        } catch { return Self.dire(error) }
    }

    func derniereDecision(_ cible: String) -> DecisionDemande? { decisionsSignees()[cible] }

    #if DEBUG
    /// Un tableau d'exemple pour les captures hors écran (CapturePanneau),
    /// puis le vrai rendu : `exemple(false)` remet ce qui était lu.
    @ObservationIgnored private var garde: ([Demande], [String: [CommentaireDemande]], String?)?
    func exemple(_ oui: Bool) {
        if oui {
            garde = (demandes, commentaires, probleme)
            let h = Date().addingTimeInterval(-3600)
            demandes = [
                Demande(id: "e1", titre: L("MIDI controller module", "Module contrôleur MIDI"),
                        detail: L("Map faders and knobs of a MIDI controller to any setting.", "Relier les curseurs et boutons d'un contrôleur MIDI à n'importe quel réglage."),
                        auteur: "Heron42", date: h.addingTimeInterval(-86_400 * 3), createur: "a", voix: 18, votee: true, commentaires: 2,
                        statut: .prevue, reponse: L("Planned for the next version.", "Prévu pour la prochaine version.")),
                Demande(id: "e2", titre: L("Noise gate per input", "Porte de bruit par entrée"), detail: "",
                        auteur: "Lynx17", date: h, createur: "b", voix: 9, commentaires: 0, statut: .enCours),
                Demande(id: "e3", titre: L("Record each source to its own file", "Enregistrer chaque source dans son fichier"),
                        detail: L("For editing later in a DAW.", "Pour monter ensuite dans un logiciel audio."),
                        auteur: "Wren88", date: h.addingTimeInterval(-86_400 * 10), createur: "c", voix: 6, statut: .livree, version: "1.0"),
                Demande(id: "e4", titre: L("Twitch chat overlay", "Incrustation du chat Twitch"), detail: "",
                        auteur: "Otter23", date: h.addingTimeInterval(-600), createur: "d", estMienne: true, voix: 1, votee: true),
            ]
            commentaires = ["e1": [
                CommentaireDemande(id: "c1", demande: "e1", texte: L("Yes please, with a learn mode.", "Oui, avec un mode apprentissage."),
                                   auteur: "Sable51", date: h, createur: "e"),
                CommentaireDemande(id: "c2", demande: "e1", texte: L("Learn mode is in the plan.", "Le mode apprentissage est prévu."),
                                   auteur: "", date: h.addingTimeInterval(1800), createur: "f", officiel: true),
            ]]
            probleme = nil
        } else if let g = garde {
            (demandes, commentaires, probleme) = g
            garde = nil
        }
    }
    #endif

    // MARK: Briques

    private static func dire(_ e: Error) -> String { DemandesCloud.traduire(e).texte }

    private static func net(_ s: String?) -> String? {
        let t = s?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? nil : t
    }

    private static func envois(_ cle: String) -> [Double] { UserDefaults.standard.array(forKey: cle) as? [Double] ?? [] }

    private static func noter(_ cle: String) {
        let gardes = envois(cle).filter { $0 > Date().timeIntervalSince1970 - 86_400 }
        UserDefaults.standard.set(gardes + [Date().timeIntervalSince1970], forKey: cle)
    }
}
