//
//  PanneauView.swift
//  Eko
//
//  Panneau de la barre des menus : état, chaîne de modules, niveaux, mesures.
//

import SwiftUI
import AppKit

struct PanneauView: View {
    @Bindable private var session = Session.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.colorScheme) private var schema

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            entete
            // Une nouvelle version : la carte prend la couleur de l'icône.
            CarteMiseAJour()
            if session.profils.count > 1 { profils }
            chaine
            VuePupitre()
            // À l'arrêt, la sortie du Mac se lit et se change dans le Pupitre.
            if session.enMarche {
                niveaux
                mesures
                indicateur
            }
            if !session.piloteInstalle {
                Button { openSettings(); NSApp.activate() } label: {
                    HStack(spacing: 8) {
                        PointPulsant()
                        Text(L("Driver missing: click to install", "Pilote manquant : clique pour l'installer"))
                            .font(.caption)
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
            }
            if let e = session.derniereErreur {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Toggle(L("Switch the Mac output during routing", "Basculer la sortie du Mac pendant le routage"), isOn: $session.basculerSortieMac)
                .toggleStyle(.checkbox)
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            pied
        }
        .padding(16)
        .frame(width: 360)
        .preferredColorScheme(Apparence.shared.theme.schema)
    }

    // MARK: Profils (29/10)

    @State private var modulesProfils: [String: Int] = [:]

    /// Le profil de la fenêtre, ceux qui tournent, puis les épinglés (ou les
    /// derniers ouverts) ; tous les autres dans « Tous les profils ».
    private var profils: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L("Profiles", "Profils")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    ForEach(session.profils, id: \.self) { nom in
                        let epingle = session.profilsEpingles.contains(nom)
                        Menu {
                            Button(L("Open", "Ouvrir")) { session.choisirProfil(nom) }
                            Button(epingle ? L("Remove from Panel", "Retirer du panneau") : L("Pin to Panel", "Épingler dans le panneau")) {
                                session.epingler(nom, !epingle)
                            }
                        } label: {
                            if epingle { Label(nom, systemImage: "pin.fill") } else { Text(nom) }
                        }
                    }
                } label: {
                    Text(L("All Profiles (\(session.profils.count))", "Tous les profils (\(session.profils.count))")).font(.caption)
                }
                .menuStyle(.borderlessButton).fixedSize()
            }
            VStack(spacing: 1) {
                ForEach(session.profilsDuPanneau, id: \.self) { nom in
                    LigneProfil(nom: nom, modules: modulesProfils[nom] ?? 0) { session.choisirProfil(nom) }
                        .contextMenu {
                            let epingle = session.profilsEpingles.contains(nom)
                            Button(epingle ? L("Remove from Panel", "Retirer du panneau") : L("Pin to Panel", "Épingler dans le panneau")) {
                                session.epingler(nom, !epingle)
                            }
                        }
                }
            }
            .padding(.horizontal, -10)
            if session.profilsEpingles.filter({ session.profils.contains($0) }).isEmpty && session.profils.count > session.profilsDuPanneau.count {
                Text(L("Last opened. Pin your favorites from All Profiles.", "Les derniers ouverts. Épingle tes favoris depuis Tous les profils."))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .onAppear {
            var m: [String: Int] = [:]
            for n in session.profils { m[n] = session.nombreModules(n) }
            modulesProfils = m
        }
    }

    // MARK: Profils en arrière-plan (28/10)

    /// Les profils qui tournent hors de la fenêtre, arrêtables d'ici.
    private var arrierePlan: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Also running", "Tournent aussi")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            ForEach(session.enArrierePlan.keys.sorted(), id: \.self) { nom in
                HStack(spacing: 8) {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                    Text(nom).font(.callout).lineLimit(1)
                    Spacer(minLength: 4)
                    Button { session.arreterArrierePlan(nom) } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 8, weight: .bold))
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.primary.opacity(0.10)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(L("Stop", "Arrêter"))
                    .accessibilityLabel(L("Stop \(nom)", "Arrêter \(nom)"))
                }
            }
        }
    }

    // MARK: En-tête

    private var entete: some View {
        HStack(spacing: 10) {
            // Icône de l'app (29/10), claire ou sombre selon les Réglages ;
            // un point vert pendant la session.
            ZStack(alignment: .bottomTrailing) {
                if let i = Preferences.shared.styleIcone.image(sombreActif: schema == .dark) {
                    Image(nsImage: i).resizable().interpolation(.high)
                        .frame(width: 34, height: 34)
                }
                if session.enMarche {
                    Circle().fill(Color.green).frame(width: 9, height: 9)
                        .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                        .offset(x: 1, y: 1)
                }
            }
            .frame(width: 34, height: 34)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Button { ouvrirFenetre() } label: {
                    Text(L("Open Eko", "Ouvrir Eko")).font(.headline)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .help(L("Open the Eko window", "Ouvrir la fenêtre d'Eko"))
                Text(etat).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Toggle(L("Session running", "Session en marche"), isOn: Binding(get: { session.enMarche }, set: { _ in session.basculer() }))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
    }

    private var etat: String {
        guard session.enMarche, let debut = session.debut else { return L("Stopped", "Arrêté") }
        let s = Int(Date.now.timeIntervalSince(debut))
        return String(format: L("Running · %d:%02d", "En marche · %d:%02d"), locale: .interface, s / 60, s % 60)
    }

    // MARK: Chaîne de modules (première source → effets → première sortie)

    private var chaine: some View {
        HStack(spacing: 0) {
            Menu {
                if let src = session.premiereSource, src.type == .entree {
                    ForEach(session.choixCartes(sortie: false)) { c in
                        Button { session.modifier(src.id) { $0.peripheriqueUID = c.uid } } label: {
                            if c.uid == src.reglages.peripheriqueUID { Label(c.nom, systemImage: "checkmark") } else { Text(c.nom) }
                        }
                    }
                }
            } label: {
                Module(titre: "Source", valeur: session.premiereSource?.resume ?? L("None", "Aucune"),
                       symbole: session.premiereSource?.type.symbole ?? "mic.and.signal.meter", actif: session.enMarche)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .disabled(session.enMarche || session.premiereSource?.type != .entree)

            Trait(active: session.enMarche)

            Button { ouvrirFenetre() } label: {
                Module(titre: L("Effects", "Effets"), valeur: session.nombreEffets == 0 ? L("None", "Aucun") : "\(session.nombreEffets) module\(session.nombreEffets > 1 ? "s" : "")",
                       symbole: "slider.horizontal.3", actif: session.enMarche)
            }
            .buttonStyle(.plain)
            .help(L("Open the window to adjust the effects", "Ouvrir la fenêtre pour régler les effets"))

            Trait(active: session.enMarche)

            Menu {
                if let s = session.premiereSortie {
                    ForEach(session.choixCartes(sortie: true)) { c in
                        Button { session.modifier(s.id) { $0.peripheriqueUID = c.uid } } label: {
                            if c.uid == s.reglages.peripheriqueUID { Label(c.nom, systemImage: "checkmark") } else { Text(c.nom) }
                        }
                    }
                }
            } label: {
                Module(titre: L("Output", "Sortie"), valeur: session.premiereSortie?.resume ?? L("None", "Aucune"), symbole: "hifispeaker", actif: session.enMarche)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .disabled(session.enMarche || session.premiereSortie == nil)
        }
    }

    private func ouvrirFenetre() {
        Ouvreur.demande = .now
        // Dock d'abord, puis la fenêtre, puis l'activation (13/11 : activée
        // en app accessoire, la fenêtre restait grisée).
        PolitiqueApp.regler(.regular, cause: "ouverture depuis la barre des menus")
        openWindow(id: "principale")
        NSApp.activate()
    }

    // MARK: Niveaux

    private var niveaux: some View {
        VStack(spacing: 4) {
            Vumetre(canal: L("L", "G"), niveau: session.picGauche)
            Vumetre(canal: L("R", "D"), niveau: session.picDroit)
        }
    }

    // MARK: Mesures

    private var mesures: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                Mesure(titre: L("Latency", "Latence"), valeur: String(format: "%.0f ms", locale: .interface, session.latenceMs))
                Mesure(titre: "Format", valeur: String(format: "%.1f kHz", locale: .interface, session.frequence / 1000))
                Mesure(titre: L("Buffer", "Tampon"), valeur: String(format: "%.0f ms", locale: .interface, session.tamponMs))
            }
            GridRow {
                Mesure(titre: L("Dropouts", "Coupures"), valeur: "\(session.coupures)", alerte: session.coupures > 0)
                Mesure(titre: L("Errors", "Erreurs"), valeur: "\(session.erreurs)", alerte: session.erreurs > 0)
                Mesure(titre: L("Mac output", "Sortie du Mac"), valeur: session.sortieMacNom)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var sortieMac: some View {
        HStack {
            Text(L("Mac output", "Sortie du Mac")).foregroundStyle(.secondary)
            Spacer()
            Text(session.sortieMacNom).lineLimit(1).truncationMode(.middle)
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var indicateur: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle().fill(.orange).frame(width: 7, height: 7)
            Text(L("macOS shows the orange dot while an audio input is being read.", "macOS affiche le rond orange tant qu'une entrée audio est lue."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Pied

    private var pied: some View {
        HStack(spacing: 14) {
            Button(L("Log", "Journal")) {
                openWindow(id: "journal")
                NSApp.activate()
            }
            Button(L("Requests", "Demandes")) {
                openWindow(id: "demandes")
                NSApp.activate()
            }
            .help(L("Ask for a feature, or vote for one", "Demander une fonction, ou voter pour une autre"))
            #if DEBUG
            // Les essais ne sont pas compilés en Release : le 02/01, trois d'entre eux, appelés
            // d'ici, faisaient échouer l'archive de la 1.0.
            Menu("Tests") {
                Button(L("Capture aggregate and ARZOPA", "Agrégat de capture et ARZOPA")) {
                    Task { await AppDelegate.shared?.testAudio.testerAgregat() }
                }
                Button(L("Output devices: start and cadence", "Cartes de sortie : démarrage et cadence")) {
                    Task { await AppDelegate.shared?.testAudio.testerCartesSortie(); await AppDelegate.shared?.testAudio.testerCadence() }
                }
                Button(L("Effects bench", "Banc des effets")) { Banc.lancer() }
                Button(L("Two outputs, silent 30 s", "Deux sorties, silencieux 30 s")) { Task { await AppDelegate.shared?.testAudio.testerDeuxSorties() } }
                Button(L("Graph engine, silent 2 s", "Moteur de graphe, silencieux 2 s")) { Task { await AppDelegate.shared?.testAudio.testerGraphe() } }
                Button(L("Engine, muted 15 s", "Moteur, muet 15 s")) { Task { await AppDelegate.shared?.testAudio.lancer() } }
                Button(L("Eko device, muted 15 s", "Carte Eko, muet 15 s")) { Task { await AppDelegate.shared?.testAudio.lancer(carte: "Eko") } }
            }
            .menuStyle(.button).menuIndicator(.hidden).fixedSize()
            #endif
            Spacer()
            Button(L("Settings", "Réglages")) {
                openSettings()
                NSApp.activate()
            }
            Button(L("Quit", "Quitter")) { NSApp.terminate(nil) }
        }
        .buttonStyle(.plain)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

// MARK: Composants

private struct Module: View {
    let titre: String
    let valeur: String
    let symbole: String
    let actif: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbole)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(actif ? Color.accentColor : .secondary)
                .frame(height: 20)
            VStack(spacing: 1) {
                Text(titre.uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                // Deux lignes : « MacBook Pro Speakers » était tronqué en
                // « MacBoo…Speakers » sur une seule (capture du 25/10).
                Text(valeur)
                    .font(.caption)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.9)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 6)
        }
        .frame(width: 96, height: 84)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(actif ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

private struct Trait: View {
    let active: Bool
    var body: some View {
        Rectangle()
            .fill(active ? Color.accentColor : Color.secondary.opacity(0.3))
            .frame(height: active ? 2 : 1)
            .frame(maxWidth: .infinity)
    }
}

private struct Vumetre: View {
    let canal: String
    let niveau: Float

    /// Échelle de -60 dB à 0 dB : en dessous de -60 dB, le son est inaudible
    /// dans une pièce normale.
    private var fraction: Double {
        guard niveau > 0 else { return 0 }
        let db = 20 * log10(Double(niveau))
        return min(1, max(0, (db + 60) / 60))
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(canal).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).frame(width: 10)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule()
                        .fill(fraction > 0.95 ? Color.red : Color.accentColor)
                        .frame(width: g.size.width * fraction)
                }
            }
            .frame(height: 4)
        }
    }
}

private struct Mesure: View {
    let titre: String
    let valeur: String
    var alerte = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titre).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(valeur)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(alerte ? .red : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
