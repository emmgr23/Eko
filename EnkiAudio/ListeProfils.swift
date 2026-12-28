//
//  ListeProfils.swift
//  Eko
//
//  La liste des profils (28/10), ouverte par le titre de la fenêtre : chaque
//  profil avec son état et son niveau, démarré ou arrêté d'un clic, comme la
//  liste des sessions d'Audio Hijack. Plusieurs profils tournent ensemble :
//  celui de la fenêtre, et les autres en arrière-plan.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ListeProfils: View {
    @Bindable private var session = Session.shared
    let fermer: () -> Void
    let nouveau: () -> Void
    let renommer: () -> Void
    let supprimer: () -> Void
    /// Lu une fois à l'ouverture : la liste ne relit pas les fichiers à chaque image.
    @State private var modules: [String: Int] = [:]
    /// Captures d'écran seulement : des profils fictifs dans un état choisi.
    var apercu: [Apercu]? = nil

    struct Apercu {
        let nom: String
        let etat: Session.EtatProfil
        let fenetre: Bool
        let modules: Int
        let niveau: Float
    }

    private var enMarche: Int {
        apercu.map { $0.filter { $0.etat != .arrete }.count } ?? session.profils.filter { session.etat($0) != .arrete }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Profiles", "Profils")).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(enMarche == 0 ? L("All stopped", "Tous arrêtés")
                                   : L("\(enMarche) running", "\(enMarche) en marche"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            ScrollView {
                VStack(spacing: 2) {
                    if let apercu {
                        ForEach(apercu, id: \.nom) { a in
                            LigneProfil(nom: a.nom, modules: a.modules, ouvrir: {}, force: a)
                        }
                    } else {
                        ForEach(session.profils, id: \.self) { nom in
                            LigneProfil(nom: nom, modules: modules[nom] ?? 0) {
                                session.choisirProfil(nom)
                                fermer()
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 380)
            .fixedSize(horizontal: false, vertical: true)

            if let m = session.messageArrierePlan {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(m).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { session.effacerMessageArrierePlan() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel(L("Dismiss", "Fermer"))
                }
                .font(.system(size: 11))
                .padding(10)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, 10)
                .padding(.top, 6)
            }

            Divider().padding(.top, 8)

            HStack(spacing: 8) {
                Menu {
                    Button(L("Empty Profile…", "Profil vide…")) { fermer(); nouveau() }
                    Section(L("From a Template", "Depuis un modèle")) {
                        ForEach(ModeleSession.allCases) { m in
                            Button { session.nouveauProfil(m.nom, modele: m); fermer() } label: {
                                Text(m.nom)
                                Text(m.detail)
                            }
                        }
                    }
                } label: {
                    Label(L("New Profile", "Nouveau profil"), systemImage: "plus")
                }
                .menuStyle(.button)
                .fixedSize()

                Spacer()

                Menu {
                    Section(session.profilActif) {
                        Button(L("Duplicate", "Dupliquer")) { session.dupliquerProfil(); fermer() }
                        Button(L("Rename…", "Renommer…")) { fermer(); renommer() }
                        Button(L("Export…", "Exporter…")) { fermer(); exporter() }
                    }
                    Button(L("Import…", "Importer…")) { fermer(); importer() }
                    Divider()
                    Button(L("Delete “\(session.profilActif)”…", "Supprimer « \(session.profilActif) »…"), role: .destructive) { fermer(); supprimer() }
                        .disabled(session.profils.count < 2)
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 18)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(L("More actions", "Autres actions"))
            }
            .controlSize(.regular)
            .padding(10)
        }
        .frame(width: 340)
        .onAppear {
            var m: [String: Int] = [:]
            for n in session.profils { m[n] = session.nombreModules(n) }
            modules = m
        }
    }

    private func exporter() {
        let p = NSSavePanel()
        p.nameFieldStringValue = session.profilActif + "." + Session.extensionProfil
        p.allowedContentTypes = [.json]
        p.allowsOtherFileTypes = true
        if p.runModal() == .OK, let u = p.url { session.exporterProfil(vers: u) }
    }

    private func importer() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        if p.runModal() == .OK { for u in p.urls { session.importerProfil(depuis: u) } }
    }
}

/// Une ligne : témoin, nom, état, niveau et bouton de lecture. Un clic sur
/// la ligne ouvre le profil dans la fenêtre ; le bouton le démarre sans
/// changer ce qu'on regarde.
struct LigneProfil: View {
    let nom: String
    let modules: Int
    let ouvrir: () -> Void
    var force: ListeProfils.Apercu? = nil
    private let session = Session.shared
    @State private var survol = false

    private var etat: Session.EtatProfil { force?.etat ?? session.etat(nom) }
    private var dansFenetre: Bool { force?.fenetre ?? (nom == session.profilActif) }

    private var detail: String {
        let m = L("\(modules) modules", "\(modules) modules")
        // Le témoin vert dit déjà « en marche » : la ligne dit seulement où.
        switch etat {
        case .arrierePlan: return L("In the background", "En arrière-plan") + " · " + m
        case .fenetre, .arrete: return (dansFenetre ? L("In the window", "Dans la fenêtre") + " · " : "") + m
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(etat == .arrete ? Color.primary.opacity(0.18) : Color.green)
                .frame(width: 7, height: 7)
                .shadow(color: etat == .arrete ? .clear : .green.opacity(0.7), radius: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(nom)
                    .font(.system(size: 13, weight: dansFenetre ? .semibold : .regular))
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if etat != .arrete {
                NiveauProfil(nom: nom, force: force?.niveau)
                    .transition(.opacity)
            }
            Button { withAnimation(.easeOut(duration: 0.15)) { session.basculer(nom) } } label: {
                Image(systemName: etat == .arrete ? "play.fill" : "stop.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(etat == .arrete ? Color.white : Color.primary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(etat == .arrete ? Color.accentColor : Color.primary.opacity(0.10)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(dansFenetre && session.demarrageEnCours)
            .help(etat == .arrete
                  ? (dansFenetre ? L("Start", "Démarrer") : L("Start in the background", "Démarrer en arrière-plan"))
                  : L("Stop", "Arrêter"))
            .accessibilityLabel(etat == .arrete ? L("Start \(nom)", "Démarrer \(nom)") : L("Stop \(nom)", "Arrêter \(nom)"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(dansFenetre ? Color.accentColor.opacity(0.12) : (survol ? Color.primary.opacity(0.05) : .clear))
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { survol = $0 }
        .onTapGesture { if !dansFenetre { ouvrir() } }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(dansFenetre ? [.isSelected] : [])
        .accessibilityHint(dansFenetre ? "" : L("Opens this profile in the window", "Ouvre ce profil dans la fenêtre"))
    }
}

/// Deux barres fines, gauche et droite, de -60 à 0 dBFS, relues 20 fois par
/// seconde comme les vumètres du canevas.
private struct NiveauProfil: View {
    let nom: String
    var force: Float? = nil
    static let largeur: CGFloat = 44
    @State private var g: Float = 0
    @State private var d: Float = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.05)) { contexte in
            VStack(spacing: 2) {
                barre(force ?? g)
                barre(force.map { $0 * 0.8 } ?? d)
            }
            .onChange(of: contexte.date) { _, _ in
                let (a, b) = Session.shared.niveauProfil(nom)
                // Retombée de 15 % par relevé, comme les vumètres des blocs.
                g = max(a, g * 0.85); d = max(b, d * 0.85)
            }
        }
        .frame(width: Self.largeur)
        .accessibilityHidden(true)
    }

    private func barre(_ v: Float) -> some View {
        let db = 20 * log10(max(Double(v), 1e-6))
        let part = CGFloat(max(0, min(1, (db + 60) / 60)))
        return ZStack(alignment: .leading) {
            Capsule().fill(Color.primary.opacity(0.10))
            Capsule()
                .fill(db > -3 ? Color.red : (db > -12 ? Color.yellow : Color.green))
                .frame(width: Self.largeur * part)
        }
        .frame(height: 3)
    }
}
