//
//  AutomatismesView.swift
//  Eko
//
//  Onglets Programmation et Scripts du panneau de droite.
//

import SwiftUI
import UniformTypeIdentifiers

/// Vide d'un onglet : une icône en pointillés et une phrase, en bas du panneau
/// comme dans Audio Hijack, au-dessus du bouton d'ajout.
struct VideOnglet: View {
    let symbole: String
    let titre: String
    let texte: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbole)
                .font(.system(size: 34, weight: .ultraLight))
                .foregroundStyle(.tertiary)
            Text(titre).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            Text(texte).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

/// Bouton d'ajout en bas d'un onglet.
struct BoutonAjout: View {
    let titre: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(titre, systemImage: "plus")
                .font(.callout.weight(.medium))
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .foregroundStyle(Color.accentColor)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: Programmation

struct VueProgrammation: View {
    private let session = Session.shared

    var body: some View {
        let creneaux = session.graphe.automatismes.creneaux
        VStack(alignment: .leading, spacing: 12) {
            if creneaux.isEmpty {
                Spacer(minLength: 40)
                VideOnglet(symbole: "clock", titre: L("No Timers Yet", "Aucun minuteur"),
                           texte: L("A timer starts this profile by itself on the days and at the time you choose, then stops it.",
                                    "Un minuteur démarre ce profil tout seul aux jours et à l'heure choisis, puis l'arrête."))
            }
            ForEach(creneaux) { c in
                LigneCreneau(creneau: Binding(
                    get: { session.graphe.automatismes.creneaux.first { $0.id == c.id } ?? c },
                    set: { v in session.modifierAutomatismes { a in
                        if let i = a.creneaux.firstIndex(where: { $0.id == c.id }) { a.creneaux[i] = v }
                    } }),
                    supprimer: { session.modifierAutomatismes { $0.creneaux.removeAll { $0.id == c.id } } })
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            BoutonAjout(titre: L("New Timer", "Nouveau minuteur")) {
                session.modifierAutomatismes { $0.creneaux.append(Creneau()) }
            }
            Text(L("Eko must be open (it lives in the menu bar) and the Mac awake.",
                   "Eko doit être ouvert (il vit dans la barre des menus) et le Mac éveillé."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct LigneCreneau: View {
    @Binding var creneau: Creneau
    let supprimer: () -> Void

    /// Lundi en premier ; 1 = dimanche dans Calendar.
    private let ordre = [2, 3, 4, 5, 6, 7, 1]
    /// Initiales des jours dans la langue de l'interface.
    static var jours: [String] {
        var c = Calendar.current
        c.locale = .interface
        return c.veryShortWeekdaySymbols
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                DatePicker(L("Start time", "Heure de début"), selection: Binding(get: {
                    Calendar.current.date(bySettingHour: creneau.heure, minute: creneau.minute, second: 0, of: .now) ?? .now
                }, set: { d in
                    creneau.heure = Calendar.current.component(.hour, from: d)
                    creneau.minute = Calendar.current.component(.minute, from: d)
                }), displayedComponents: .hourAndMinute)
                .labelsHidden()
                .environment(\.locale, .interface)
                Spacer()
                Toggle(L("Time slot enabled", "Créneau actif"), isOn: $creneau.actif).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            Stepper(L("For \(creneau.dureeMinutes) min", "Pendant \(creneau.dureeMinutes) min"),
                    value: $creneau.dureeMinutes, in: 5...720, step: 5)
                .font(.callout)
            HStack(spacing: 4) {
                ForEach(ordre, id: \.self) { j in
                    let symbole = Self.jours[j - 1]
                    let pris = creneau.jours.contains(j)
                    Button {
                        if pris { creneau.jours.remove(j) } else { creneau.jours.insert(j) }
                    } label: {
                        Text(symbole)
                            .font(.caption.weight(pris ? .semibold : .regular))
                            .frame(maxWidth: .infinity).frame(height: 22)
                            .background(pris ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .foregroundStyle(pris ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Spacer()
                Button(role: .destructive, action: supprimer) { Label(L("Delete", "Supprimer"), systemImage: "trash") }
                    .buttonStyle(.borderless).font(.caption)
            }
        }
        .opacity(creneau.actif ? 1 : 0.55)
    }
}

// MARK: Scripts

struct VueScripts: View {
    private let session = Session.shared
    private let preferences = Preferences.shared
    @State private var raccourcis: [String] = []

    var body: some View {
        let regles = session.graphe.automatismes.regles
        VStack(alignment: .leading, spacing: 12) {
            if !preferences.scriptsAutorises && !regles.isEmpty {
                // Bandeau : sans l'autorisation des réglages, rien ne part.
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("Scripts are turned off", "Les scripts sont désactivés")).font(.callout.weight(.medium))
                        Text(L("These rules are ignored until you allow scripts.", "Ces règles sont ignorées tant que tu n'autorises pas les scripts."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button(L("Allow Scripts", "Autoriser les scripts")) { preferences.scriptsAutorises = true }
                            .controlSize(.small)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            if regles.isEmpty {
                Spacer(minLength: 40)
                VideOnglet(symbole: "point.3.connected.trianglepath.dotted", titre: L("No Scripts Yet", "Aucun script"),
                           texte: L("Run a Shortcut, a JavaScript, AppleScript or shell script when the session starts, stops, or when a recording is done.",
                                    "Lance un raccourci, un script JavaScript, AppleScript ou shell au démarrage, à l'arrêt ou à la fin d'un enregistrement."))
            }
            ForEach(regles) { r in
                LigneRegle(regle: Binding(
                    get: { session.graphe.automatismes.regles.first { $0.id == r.id } ?? r },
                    set: { v in session.modifierAutomatismes { a in
                        if let i = a.regles.firstIndex(where: { $0.id == r.id }) { a.regles[i] = v }
                    } }),
                    raccourcis: raccourcis,
                    supprimer: { session.modifierAutomatismes { $0.regles.removeAll { $0.id == r.id } } })
            }
            BoutonAjout(titre: L("New Script", "Nouveau script")) {
                session.modifierAutomatismes { $0.regles.append(RegleScript()) }
            }
            Text(L("A recording or transcript is given as input to the Shortcut, or to the script as its first argument and in ENKI_FICHIER.",
                   "Un enregistrement ou une transcription est donné en entrée au raccourci, ou au script en premier argument et dans ENKI_FICHIER."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .task { raccourcis = await Task.detached { Raccourcis.liste() }.value }
    }
}

private struct LigneRegle: View {
    @Binding var regle: RegleScript
    let raccourcis: [String]
    let supprimer: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Event:", "Événement :")).font(.callout).foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
                Picker(L("Event", "Événement"), selection: $regle.evenement) {
                    ForEach(EvenementScript.allCases) { Text($0.nom).tag($0) }
                }.labelsHidden()
                Toggle(L("Rule enabled", "Règle active"), isOn: $regle.actif).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            HStack {
                Text(L("Run:", "Lancer :")).font(.callout).foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
                Picker(L("Run", "Lancer"), selection: Binding(get: { regle.action }, set: { a in
                    guard a != regle.action else { return }
                    regle.action = a
                    // La cible d'un genre n'a pas de sens pour un autre.
                    regle.cible = a == .integree ? ActionIntegree.montrer.rawValue : ""
                    regle.parametre = nil
                })) {
                    ForEach(ActionScript.allCases) { Text($0.nom).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            HStack {
                Spacer().frame(width: 74)
                if regle.action == .integree {
                    let fichier = regle.evenement == .enregistrement || regle.evenement == .transcription
                    if fichier {
                        Picker(L("Action", "Action"), selection: $regle.cible) {
                            ForEach(ActionIntegree.allCases.filter { regle.evenement == .enregistrement || $0.pourTexte }) { Text($0.nom).tag($0.rawValue) }
                        }.labelsHidden()
                        if regle.cible == ActionIntegree.copier.rawValue {
                            Button {
                                let p = NSOpenPanel()
                                p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
                                p.prompt = L("Choose", "Choisir")
                                if p.runModal() == .OK, let u = p.url { regle.parametre = u.path }
                            } label: {
                                Text(regle.parametre.map { URL(fileURLWithPath: $0).lastPathComponent } ?? L("Folder…", "Dossier…"))
                                    .lineLimit(1).truncationMode(.middle)
                            }
                        }
                    } else {
                        Text(L("Built-in actions work on a file: choose “Recording Stop” or “Transcript Written”.",
                               "Les actions intégrées travaillent sur un fichier : choisis « Fin d'un enregistrement » ou « Transcription écrite »."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                } else if regle.action == .raccourci {
                    Picker(L("Shortcut", "Raccourci"), selection: $regle.cible) {
                        Text(L("Choose…", "Choisir…")).tag("")
                        if !regle.cible.isEmpty && !raccourcis.contains(regle.cible) { Text(regle.cible).tag(regle.cible) }
                        ForEach(raccourcis, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden()
                } else {
                    Button {
                        let p = NSOpenPanel()
                        p.allowedContentTypes = [.javaScript, .shellScript, UTType(filenameExtension: "scpt") ?? .data,
                                                 UTType(filenameExtension: "applescript") ?? .plainText, .script]
                        if p.runModal() == .OK, let u = p.url { regle.cible = u.path }
                    } label: {
                        Text(regle.cible.isEmpty ? L("Choose a script…", "Choisir un script…") : URL(fileURLWithPath: regle.cible).lastPathComponent)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                }
                Button(role: .destructive, action: supprimer) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help(L("Delete this script", "Supprimer ce script"))
            }
        }
        .padding(12)
        .background(regle.actif ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
