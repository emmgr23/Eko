//
//  DemandesView.swift
//  Eko
//
//  LA FENÊTRE DES DEMANDES : la liste à gauche, la demande ouverte à côté
//  (rien ne passe par dessus, choix d'emm sur Nemek le 21/10), la feuille
//  d'une nouvelle demande avec les doublons proposés pendant qu'on tape, et
//  la partie Développeur que seul le Mac d'emm montre.
//

import SwiftUI
import AppKit

struct DemandesView: View {
    private let magasin = MagasinDemandes.shared
    @State private var recherche = ""
    @State private var tri: TriDemandes = .top
    @State private var ouverte: String?
    @State private var nouvelle = false

    /// `ouverte` : une demande déjà ouverte (captures de débogage).
    init(ouverte: String? = nil) { _ouverte = State(initialValue: ouverte) }

    private var liste: [Demande] { tri.appliquer(magasin.demandes, recherche: recherche) }

    var body: some View {
        VStack(spacing: 0) {
            entete
            Divider()
            HStack(spacing: 0) {
                colonne
                if let id = ouverte, let d = magasin.demandes.first(where: { $0.id == id }) {
                    Divider()
                    DetailDemande(demande: d) { withAnimation(.snappy(duration: 0.25)) { ouverte = nil } }
                        .id(d.id)
                        .frame(width: 440)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.25), value: ouverte)
        }
        .frame(minWidth: 620, minHeight: 460)
        .background(Color(nsColor: .windowBackgroundColor))
        .task { await magasin.actualiser() }
        .sheet(isPresented: $nouvelle) { NouvelleDemande(depart: recherche) { nouvelle = false } }
    }

    private var entete: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Feature requests", "Demandes de fonctions")).font(.system(size: 20, weight: .semibold))
                    Text(L("Ask for what you need, vote for what others asked. One vote per person.",
                           "Demande ce qu'il te manque, vote pour ce que les autres ont demandé. Une voix par personne."))
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { Task { await magasin.actualiser() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(magasin.chargement)
                .help(L("Refresh", "Actualiser"))
                Button { nouvelle = true } label: { Label(L("New request", "Nouvelle demande"), systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("n", modifiers: .command)
            }
            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.tertiary)
                    TextField(L("Search, or describe your idea", "Chercher, ou décrire ton idée"), text: $recherche)
                        .textFieldStyle(.plain).font(.system(size: 13))
                        .onSubmit { if liste.isEmpty, !recherche.isEmpty { nouvelle = true } }
                }
                .padding(.horizontal, 10).frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.6)))
                // Des onglets en texte, comme la bibliothèque (29/10).
                HStack(spacing: 14) {
                    ForEach(TriDemandes.allCases) { t in
                        Button { tri = t } label: {
                            Text(t.nom).font(.system(size: 12.5, weight: tri == t ? .semibold : .regular))
                                .foregroundStyle(tri == t ? Color.primary : Color.secondary)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 14)
    }

    private var colonne: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if let p = magasin.probleme {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(p).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(L("Retry", "Réessayer")) { Task { await magasin.actualiser() } }.controlSize(.small)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.orange.opacity(0.08)))
                }
                if liste.isEmpty {
                    Text(magasin.chargement ? L("Loading…", "Chargement…")
                         : (recherche.isEmpty ? L("No request yet. Be the first to share an idea.", "Pas encore de demande. Partage la première idée.")
                            : L("Nothing matches. Press Return to make it a request.", "Rien ne correspond. Retour pour en faire une demande.")))
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                }
                ForEach(liste) { d in
                    LigneDemande(demande: d, ouverte: ouverte == d.id,
                                 signalements: magasin.estDeveloppeur ? magasin.signalements[d.id] : nil)
                        .onTapGesture { withAnimation(.snappy(duration: 0.25)) { ouverte = d.id } }
                }
            }
            .padding(16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 340)
    }
}

// MARK: - Une ligne

private struct BoutonVoix: View {
    let demande: Demande
    var horizontal = false
    var body: some View {
        Button { Task { await MagasinDemandes.shared.basculerVoix(demande) } } label: {
            Group {
                if horizontal {
                    HStack(spacing: 4) { Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold)); Text("\(demande.voix)") }
                        .padding(.horizontal, 10).frame(height: 26)
                } else {
                    VStack(spacing: 1) { Image(systemName: "chevron.up").font(.system(size: 11, weight: .bold)); Text("\(demande.voix)") }
                        .frame(width: 44, height: 48)
                }
            }
            .font(.system(size: 13, weight: .semibold).monospacedDigit())
            .foregroundStyle(demande.votee ? Color.accentColor : Color.primary)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(demande.votee ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(demande.votee ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.09), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(demande.votee ? L("Remove your vote", "Retirer ta voix") : L("Vote for this request", "Voter pour cette demande"))
        .accessibilityLabel(L("\(demande.voix) votes", "\(demande.voix) voix"))
    }
}

private struct PastilleStatut: View {
    let demande: Demande
    var body: some View {
        if let s = demande.statut, let nom = demande.nomStatut {
            HStack(spacing: 4) {
                Image(systemName: s.symbole).font(.system(size: 9.5, weight: .semibold))
                Text(nom).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .foregroundStyle(couleur(s))
            .background(Capsule().fill(couleur(s).opacity(0.13)))
            .fixedSize()
        }
    }
    private func couleur(_ s: StatutDemande) -> Color {
        switch s {
        case .etude, .refusee: .secondary
        case .prevue: .accentColor
        case .enCours: .purple
        case .livree: .green
        }
    }
}

private struct Auteur: View {
    let nom: String
    let officiel: Bool
    var body: some View {
        if officiel {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.accentColor)
                Text(MagasinDemandes.nomOfficiel).foregroundStyle(.primary)
            }
        } else {
            Text("@" + nom)
        }
    }
}

private func age(_ d: Date) -> String {
    let f = RelativeDateTimeFormatter()
    f.unitsStyle = .short
    f.locale = .interface
    return f.localizedString(for: d, relativeTo: Date())
}

private struct LigneDemande: View {
    let demande: Demande
    let ouverte: Bool
    var signalements: Int?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            BoutonVoix(demande: demande)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(demande.titre).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    PastilleStatut(demande: demande)
                    if let signalements, signalements > 0 {
                        Label("\(signalements)", systemImage: "flag.fill").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.red).help(L("Reported", "Signalée"))
                    }
                }
                if !demande.detail.isEmpty {
                    Text(demande.detail).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(2).padding(.top, 3)
                }
                HStack(spacing: 12) {
                    Auteur(nom: demande.auteur, officiel: demande.officielle)
                    Label("\(demande.commentaires)", systemImage: "bubble.left")
                    Text(age(demande.date))
                }
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
                .padding(.top, 7)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(ouverte ? Color.accentColor.opacity(0.07) : Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
            .strokeBorder(ouverte ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.07), lineWidth: 1))
        .contentShape(Rectangle())
    }
}

// MARK: - Une demande ouverte

private struct DetailDemande: View {
    let demande: Demande
    let fermer: () -> Void
    private let magasin = MagasinDemandes.shared
    @State private var signaler: String?
    @State private var confirmerSuppression = false

    private var dits: [CommentaireDemande] { magasin.commentaires[demande.id] ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            haut
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !demande.detail.isEmpty {
                        Text(demande.detail).font(.system(size: 13.5)).lineSpacing(3).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let r = demande.reponse, !r.isEmpty { carteReponse(r) }
                    Text(L("DISCUSSION · \(dits.count)", "DISCUSSION · \(dits.count)"))
                        .font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(.tertiary).padding(.top, 20)
                    if dits.isEmpty {
                        Text(L("No comment yet.", "Pas encore de commentaire.")).font(.system(size: 12.5)).foregroundStyle(.secondary).padding(.top, 8)
                    }
                    ForEach(dits) { c in LigneCommentaire(commentaire: c, signaler: { signaler = c.id }) }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ChampCommentaire(demande: demande.id).padding(.horizontal, 16).padding(.bottom, 12)
            if magasin.estDeveloppeur { BarreDeveloppeur(demande: demande) }
        }
        .onExitCommand(perform: fermer)
        .sheet(item: Binding(get: { signaler.map(Cible.init) }, set: { signaler = $0?.id })) { c in
            FeuilleSignalement(cible: c.id) { signaler = nil; if c.id == demande.id { fermer() } }
        }
        .confirmationDialog(L("Delete your request?", "Supprimer ta demande ?"), isPresented: $confirmerSuppression) {
            Button(L("Delete", "Supprimer"), role: .destructive) { Task { await magasin.supprimer(demande); fermer() } }
        } message: { Text(L("Nobody else has voted for it yet. It disappears for everyone.",
                            "Personne d'autre n'a encore voté pour elle. Elle disparaît pour tout le monde.")) }
    }

    private struct Cible: Identifiable { let id: String }

    private var haut: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                PastilleStatut(demande: demande)
                Spacer()
                Menu {
                    if magasin.peutSupprimer(demande) {
                        Button(L("Delete My Request…", "Supprimer ma demande…"), role: .destructive) { confirmerSuppression = true }
                    }
                    if !demande.estMienne {
                        Button(L("Report…", "Signaler…")) { signaler = demande.id }
                        Button(L("Hide for Me", "Masquer pour moi")) { magasin.masquer(demande.id); fermer() }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Button(action: fermer) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(.borderless).help(L("Close", "Fermer"))
            }
            Text(demande.titre).font(.system(size: 17, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.top, 10)
            HStack(spacing: 10) {
                Auteur(nom: demande.auteur, officiel: demande.officielle)
                Text(age(demande.date))
                Spacer()
                BoutonVoix(demande: demande, horizontal: true)
            }
            .font(.system(size: 12)).foregroundStyle(.tertiary).padding(.top, 6)
        }
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 14)
    }

    private func carteReponse(_ r: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.accentColor)
                Text(MagasinDemandes.nomOfficiel).font(.system(size: 12, weight: .semibold))
                Text(L("· reply", "· réponse")).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Text(r).font(.system(size: 13)).lineSpacing(2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1))
        .padding(.top, 16)
    }
}

private struct LigneCommentaire: View {
    let commentaire: CommentaireDemande
    let signaler: () -> Void
    private let magasin = MagasinDemandes.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Auteur(nom: commentaire.auteur, officiel: commentaire.officiel).font(.system(size: 12, weight: .semibold))
                Text("· " + age(commentaire.date)).font(.system(size: 12)).foregroundStyle(.tertiary)
            }
            Text(commentaire.texte).font(.system(size: 13)).lineSpacing(2).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 14)
        .contentShape(Rectangle())
        .contextMenu {
            if commentaire.estMien {
                Button(L("Delete Comment", "Supprimer le commentaire"), role: .destructive) {
                    Task { await magasin.supprimerCommentaire(commentaire) }
                }
            } else {
                Button(L("Report…", "Signaler…"), action: signaler)
                Button(L("Hide for Me", "Masquer pour moi")) { magasin.masquer(commentaire.id) }
            }
            if magasin.estDeveloppeur, !commentaire.estMien {
                Divider()
                Button(L("Remove for Everyone", "Retirer pour tout le monde"), role: .destructive) {
                    Task { _ = await magasin.decider(commentaire.id, statut: nil, reponse: nil, version: nil, retiree: true) }
                }
            }
        }
    }
}

private struct ChampCommentaire: View {
    let demande: String
    @State private var brouillon = ""
    @State private var envoi = false
    @State private var erreur: String?

    private var vide: Bool { brouillon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField(L("Add to the discussion", "Ajouter à la discussion"), text: $brouillon, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...4)
                    .onSubmit(envoyer)
                Button(action: envoyer) {
                    Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(vide ? Color.accentColor.opacity(0.35) : Color.accentColor))
                }
                .buttonStyle(.plain)
                .disabled(envoi || vide)
                .help(L("Send", "Envoyer"))
            }
            .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.6)))
            if let erreur { Text(erreur).font(.system(size: 11.5)).foregroundStyle(.red) }
        }
    }

    private func envoyer() {
        guard !envoi, !vide else { return }
        envoi = true
        let texte = brouillon
        Task {
            erreur = await MagasinDemandes.shared.commenter(demande, texte: texte)
            if erreur == nil { brouillon = "" }
            envoi = false
        }
    }
}

// MARK: - La partie Développeur (le Mac d'emm seulement)

private struct BarreDeveloppeur: View {
    let demande: Demande
    private let magasin = MagasinDemandes.shared
    @State private var repondre = false
    @State private var fusionner = false
    @State private var confirmerRetrait = false
    @State private var erreur: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L("DEVELOPER", "DÉVELOPPEUR"), systemImage: "key.fill")
                .font(.system(size: 10.5, weight: .bold)).tracking(0.6).foregroundStyle(.orange)
            // Deux rangées : sur une seule, dans les 440 points du panneau, les
            // boutons se coupaient (« Livrée da… », capture du 30/10).
            HStack(spacing: 8) {
                Menu(L("Status: \(demande.statut?.nom ?? "none")", "Statut : \(demande.statut?.nom ?? "aucun")")) {
                    Button(L("None", "Aucun")) { envoyer(statut: nil, reponse: demande.reponse, version: demande.version) }
                    ForEach(StatutDemande.allCases, id: \.self) { s in
                        Button(s.nom) { envoyer(statut: s, reponse: demande.reponse, version: demande.version) }
                    }
                }
                .fixedSize()
                Button(L("Shipped in \(magasin.versionActuelle)", "Livrée dans \(magasin.versionActuelle)")) {
                    envoyer(statut: .livree, reponse: demande.reponse, version: magasin.versionActuelle)
                }
                .fixedSize()
            }
            .controlSize(.small)
            HStack(spacing: 8) {
                Button(L("Reply", "Répondre")) { repondre = true }
                Button(L("Merge…", "Fusionner…")) { fusionner = true }
                Button(L("Remove", "Retirer"), role: .destructive) { confirmerRetrait = true }
            }
            .controlSize(.small)
            if let erreur { Text(erreur).font(.system(size: 11.5)).foregroundStyle(.red) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.04))
        .overlay(alignment: .top) { Divider() }
        .sheet(isPresented: $repondre) {
            FeuilleReponse(depart: demande.reponse ?? "") { t in
                repondre = false
                if let t { envoyer(statut: demande.statut, reponse: t, version: demande.version) }
            }
        }
        .sheet(isPresented: $fusionner) {
            FeuilleFusion(demande: demande) { vers in
                fusionner = false
                if let vers { envoyer(statut: demande.statut, reponse: demande.reponse, version: demande.version, fusion: vers) }
            }
        }
        .confirmationDialog(L("Remove this request for everyone?", "Retirer cette demande pour tout le monde ?"), isPresented: $confirmerRetrait) {
            Button(L("Remove", "Retirer"), role: .destructive) {
                envoyer(statut: demande.statut, reponse: demande.reponse, version: demande.version, retiree: true)
            }
        }
    }

    private func envoyer(statut: StatutDemande?, reponse: String?, version: String?, fusion: String? = nil, retiree: Bool = false) {
        Task {
            erreur = await magasin.decider(demande.id, statut: statut, reponse: reponse, version: version,
                                           fusionneeDans: fusion, retiree: retiree)
        }
    }
}

// MARK: - Les feuilles

private struct CadreFeuille<Contenu: View, Pied: View>: View {
    let titre: String
    let sousTitre: String
    var largeur: CGFloat = 480
    @ViewBuilder let contenu: Contenu
    @ViewBuilder let pied: Pied

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(titre).font(.system(size: 16, weight: .semibold))
                Text(sousTitre).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 16)
            contenu
            HStack(spacing: 8) { pied }.padding(.top, 18)
        }
        .padding(22)
        .frame(width: largeur)
    }
}

private struct Etiquette: View {
    let texte: String
    var body: some View {
        Text(texte).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary).padding(.top, 10).padding(.bottom, 5)
    }
}

private struct NouvelleDemande: View {
    let depart: String
    let fermer: () -> Void
    private let magasin = MagasinDemandes.shared
    @State private var titre = ""
    @State private var detail = ""
    @State private var pseudo = ""
    @State private var envoi = false
    @State private var erreur: String?
    @FocusState private var focus: Bool

    private var semblables: [Demande] { magasin.semblables(a: titre) }
    private var pseudoRefuse: Bool { !magasin.estDeveloppeur && !pseudo.isEmpty && !ReglesDemandes.pseudoValable(pseudo) }

    var body: some View {
        CadreFeuille(titre: L("New request", "Nouvelle demande"),
                     sousTitre: L("One idea per request. Others can vote and discuss it.",
                                  "Une idée par demande. Les autres peuvent voter et en discuter."), largeur: 540) {
            Etiquette(texte: L("Title", "Titre"))
            TextField(L("What would you like Eko to do?", "Qu'aimerais-tu qu'Eko sache faire ?"), text: $titre)
                .textFieldStyle(.roundedBorder).focused($focus)
            if !semblables.isEmpty { doublons }
            Etiquette(texte: L("Details", "Détails"))
            TextField(L("What would it let you do? When would you use it?", "Qu'est-ce que ça te permettrait ? Quand t'en servirais-tu ?"),
                      text: $detail, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(4...8)
            Etiquette(texte: L("Shown as", "Affiché comme"))
            if magasin.estDeveloppeur {
                Label(MagasinDemandes.nomOfficiel, systemImage: "checkmark.seal.fill").font(.system(size: 13))
            } else {
                TextField("", text: $pseudo).textFieldStyle(.roundedBorder)
                if pseudoRefuse {
                    Text(L("2 to 24 characters, no insult, no link, not the app's name.",
                           "De 2 à 24 signes, sans insulte, sans lien, pas le nom de l'app."))
                        .font(.system(size: 11)).foregroundStyle(.red).padding(.top, 3)
                }
            }
            if let erreur { Text(erreur).font(.system(size: 12)).foregroundStyle(.red).padding(.top, 10) }
        } pied: {
            Label(L("Posted with your iCloud account. \(ReglesDemandes.demandesParJour) per day.",
                    "Publiée avec ton compte iCloud. \(ReglesDemandes.demandesParJour) par jour."), systemImage: "icloud")
                .font(.system(size: 11)).foregroundStyle(.tertiary)
            Spacer()
            Button(L("Cancel", "Annuler"), action: fermer).keyboardShortcut(.cancelAction)
            Button(envoi ? L("Posting…", "Publication…") : L("Post Request", "Publier")) { publier() }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .disabled(envoi || pseudoRefuse || titre.trimmingCharacters(in: .whitespaces).count < ReglesDemandes.titreMin)
        }
        .onAppear {
            titre = depart
            pseudo = magasin.pseudo
            focus = true
        }
    }

    private var doublons: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(L("Already asked? Vote instead, it counts more.", "Déjà demandé ? Vote plutôt, ça compte plus."), systemImage: "info.circle")
                .font(.system(size: 11.5)).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.vertical, 7)
            ForEach(semblables) { d in
                Divider()
                HStack(spacing: 8) {
                    Text(d.titre).font(.system(size: 12.5)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text("\(d.voix)").font(.system(size: 11.5).monospacedDigit()).foregroundStyle(.tertiary)
                    if d.votee {
                        Text(L("Voted", "Votée")).font(.system(size: 12)).foregroundStyle(Color.accentColor)
                    } else {
                        Button(L("Vote", "Voter")) { Task { await magasin.basculerVoix(d); fermer() } }.controlSize(.small)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
            }
        }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.035)))
        .padding(.top, 8)
    }

    private func publier() {
        if !magasin.estDeveloppeur, pseudo != magasin.pseudo, !magasin.renommer(pseudo) { return }
        envoi = true
        erreur = nil
        Task {
            erreur = await magasin.publier(titre: titre, detail: detail)
            envoi = false
            if erreur == nil { fermer() }
        }
    }
}

private struct FeuilleSignalement: View {
    let cible: String
    let fermer: () -> Void
    @State private var raison = 0
    private var raisons: [String] {
        [L("Offensive", "Offensant"), L("Spam", "Spam"), L("Off topic", "Hors sujet"), L("Something else", "Autre chose")]
    }

    var body: some View {
        CadreFeuille(titre: L("Report", "Signaler"),
                     sousTitre: L("It disappears for you now, and the developer will look at it.",
                                  "Elle disparaît pour toi tout de suite, et le développeur la regardera."), largeur: 380) {
            Picker(L("Reason", "Raison"), selection: $raison) {
                ForEach(raisons.indices, id: \.self) { i in Text(raisons[i]).tag(i) }
            }
        } pied: {
            Spacer()
            Button(L("Cancel", "Annuler"), action: fermer).keyboardShortcut(.cancelAction)
            Button(L("Report", "Signaler")) {
                let r = raisons[raison]
                Task { await MagasinDemandes.shared.signaler(cible, raison: r); fermer() }
            }
            .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
    }
}

private struct FeuilleReponse: View {
    let depart: String
    let fini: (String?) -> Void
    @State private var texte = ""

    var body: some View {
        CadreFeuille(titre: L("Reply as Eko", "Répondre en tant qu'Eko"),
                     sousTitre: L("Shown above the discussion, signed with your key.", "Affichée au dessus de la discussion, signée avec ta clé.")) {
            TextField(L("Working on it…", "J'y travaille…"), text: $texte, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(3...8)
        } pied: {
            Spacer()
            Button(L("Cancel", "Annuler")) { fini(nil) }.keyboardShortcut(.cancelAction)
            Button(L("Post Reply", "Publier la réponse")) { fini(texte) }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
        .onAppear { texte = depart }
    }
}

private struct FeuilleFusion: View {
    let demande: Demande
    let fini: (String?) -> Void
    @State private var vers: String?

    var body: some View {
        CadreFeuille(titre: L("Merge into…", "Fusionner dans…"),
                     sousTitre: L("The votes move to the request you pick, each person counted once.",
                                  "Les voix passent à la demande choisie, chaque personne comptée une fois.")) {
            List(MagasinDemandes.shared.demandes.filter { $0.id != demande.id }, selection: $vers) { d in
                HStack {
                    Text(d.titre).lineLimit(1)
                    Spacer()
                    Text("\(d.voix)").foregroundStyle(.secondary).monospacedDigit()
                }
                .tag(d.id)
            }
            .frame(height: 240)
        } pied: {
            Spacer()
            Button(L("Cancel", "Annuler")) { fini(nil) }.keyboardShortcut(.cancelAction)
            Button(L("Merge", "Fusionner")) { fini(vers) }.buttonStyle(.borderedProminent).disabled(vers == nil)
        }
    }
}
