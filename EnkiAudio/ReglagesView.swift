//
//  ReglagesView.swift
//  Eko
//
//  Fenêtre des réglages (⌘, ou le bouton du panneau) : trois onglets.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ReglagesView: View {
    enum Onglet: Hashable { case general, apparence, raccourcis, plugins, avance, pilote }
    @State private var onglet: Onglet = Session.shared.piloteInstalle && Session.shared.piloteAJour ? .general : .pilote

    var body: some View {
        TabView(selection: $onglet) {
            Tab(L("General", "Général"), systemImage: "gearshape", value: Onglet.general) { General() }
            Tab(L("Appearance", "Apparence"), systemImage: "paintpalette", value: Onglet.apparence) { ApparenceReglages() }
            Tab(L("Shortcuts", "Raccourcis"), systemImage: "command", value: Onglet.raccourcis) { RaccourcisReglages() }
            Tab(L("Plugins", "Plugins"), systemImage: "waveform.badge.plus", value: Onglet.plugins) { PluginsReglages() }
            Tab(L("Advanced", "Avancé"), systemImage: "gearshape.2", value: Onglet.avance) { AvanceReglages() }
            Tab(L("Audio Driver", "Pilote audio"), systemImage: "puzzlepiece.extension", value: Onglet.pilote) { PiloteReglages() }
        }
        // 480 points de large : les phrases tiennent sur deux lignes au plus.
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(Apparence.shared.theme.schema)
    }
}

/// Pied de section : petit texte gris, sur plusieurs lignes.
struct Note: View {
    let texte: String
    init(_ texte: String) { self.texte = texte }
    var body: some View {
        Text(texte).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct General: View {
    @Bindable private var langues = Langues.shared
    @Bindable private var session = Session.shared
    @Bindable private var p = Preferences.shared
    private let maj = MisesAJour.shared
    /// Relu à l'affichage : l'état vit chez macOS.
    @State private var connexion = Preferences.shared.ouvrirALaConnexion

    var body: some View {
        Form {
            Section {
                Picker(L("Language", "Langue"), selection: $langues.langue) {
                    ForEach(Langue.allCases) { Text($0.nom).tag($0) }
                }
            } footer: {
                Note(L("The interface switches immediately. The log stays in French.",
                       "L'interface change tout de suite. Le journal reste en français."))
            }
            Section {
                Toggle(L("Open Eko at login", "Ouvrir Eko à la connexion"), isOn: $connexion)
                    .onChange(of: connexion) { _, v in p.ouvrirALaConnexion = v; connexion = p.ouvrirALaConnexion }
                Toggle(L("Start the session when Eko opens", "Démarrer la session à l'ouverture d'Eko"),
                       isOn: Binding(get: { UserDefaults.standard.bool(forKey: "demarrageAuto") },
                                     set: { UserDefaults.standard.set($0, forKey: "demarrageAuto") }))
                Toggle(L("Ask before quitting while recording", "Demander avant de quitter pendant un enregistrement"),
                       isOn: $p.confirmerQuitter)
            } header: {
                Text(L("Opening and quitting", "Ouverture et fermeture"))
            } footer: {
                Note(L("Both together: the sound is routed as soon as you log in.",
                       "Les deux ensemble : le son est routé dès l'ouverture de ta session macOS."))
            }
            Section {
                Toggle(L("Switch to the profile of a device you plug in", "Passer au profil d'une carte que tu branches"), isOn: $p.profilParCarte)
                Toggle(L("Start it right away", "Le démarrer tout de suite"), isOn: $p.demarrerAuBranchement)
                    .disabled(!p.profilParCarte)
            } header: {
                Text(L("Devices and profiles", "Cartes et profils"))
            } footer: {
                Note(L("When a device appears, Eko opens the profile with an Output set to it (the last one used if several are). Unplugged, the previous profile comes back. Outputs set to follow macOS don't count. Same setting as the Auto button next to Start.",
                       "Quand une carte apparaît, Eko ouvre le profil dont une Sortie est réglée sur elle (le dernier utilisé s'il y en a plusieurs). Débranchée, le profil d'avant revient. Les Sorties qui suivent macOS ne comptent pas. Même réglage que le bouton Auto à côté de Démarrer."))
            }
            Section {
                Toggle(L("Protect speakers", "Protéger les haut-parleurs"), isOn: $p.protectionHP)
            } footer: {
                Note(L("A feedback loop stops the profile before it starts. An output whose sound stays at maximum for half a second stops it too. The module in question is outlined in red.",
                       "Une boucle empêche le profil de démarrer. Une sortie dont le son reste au maximum pendant une demi-seconde l'arrête aussi. Le module en cause est entouré de rouge."))
            }
            Section {
                Toggle(L("Switch the Mac output to the first source during routing",
                         "Basculer la sortie du Mac vers la première source pendant le routage"),
                       isOn: $session.basculerSortieMac)
            } footer: {
                Note(L("The previous output is restored when routing stops or when you quit.",
                       "La sortie d'avant est rétablie à l'arrêt du routage ou en quittant."))
            }
            Section {
                LigneDossier(titre: L("Audio", "Audio"), dossier: $p.dossierAudio)
                LigneDossier(titre: L("Transcriptions", "Transcriptions"), dossier: $p.dossierTexte)
                LabeledContent(L("Audio editor", "Éditeur audio")) {
                    HStack(spacing: 8) {
                        if let chemin = p.editeurAudio {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: chemin)).resizable().frame(width: 16, height: 16)
                            Text(p.nomEditeur ?? "")
                            Button { p.editeurAudio = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                                .buttonStyle(.plain).help(L("Remove", "Retirer"))
                                .accessibilityLabel(L("Remove", "Retirer"))
                        } else {
                            Text(L("None", "Aucun")).foregroundStyle(.secondary)
                        }
                        Button(L("Choose…", "Choisir…"), action: choisirEditeur)
                    }
                }
            } header: {
                Text(L("Recordings", "Enregistrements"))
            } footer: {
                Note(L("The editor appears first when you right-click a recording.",
                       "L'éditeur apparaît en premier au clic droit sur un enregistrement."))
            }
            Section {
                LabeledContent(L("Version \(maj.versionInstallee)", "Version \(maj.versionInstallee)")) {
                    HStack(spacing: 8) {
                        EtatMiseAJour()
                        Button(L("Check Now", "Vérifier")) { Task { await maj.verifier() } }
                            .disabled(maj.etat == .verification)
                    }
                }
                Toggle(L("Check for updates every day", "Vérifier les mises à jour chaque jour"), isOn: $p.verifierMisesAJour)
                Picker(L("Check for", "Chercher"), selection: $p.canal) {
                    ForEach(CanalMiseAJour.allCases, id: \.self) { Text($0.nom).tag($0) }
                }
            } header: {
                Text(L("Updates", "Mises à jour"))
            } footer: {
                Note(L("Reads the versions published on GitHub (\(MisesAJour.depot)), every 6 hours. Nothing is sent. When a newer version is out, the menu bar icon blinks pink and violet: right-click it, or use the card in its panel, to update. Nothing installs without your click, and only a version signed by its developer replaces Eko. Eko then closes and reopens. Test releases come earlier but are less tried.",
                       "Lit les versions publiées sur GitHub (\(MisesAJour.depot)), toutes les 6 heures. Rien n'est envoyé. Quand une version plus récente sort, l'icône de la barre des menus clignote en rose et violet : clic droit dessus, ou la carte de son panneau, pour mettre à jour. Rien ne s'installe sans ton clic, et seule une version signée par son développeur remplace Eko. Eko se ferme alors et se rouvre. Les versions de test arrivent plus tôt mais sont moins éprouvées."))
            }
        }
        .formStyle(.grouped)
    }

    private func choisirEditeur() {
        let panneau = NSOpenPanel()
        panneau.directoryURL = URL(fileURLWithPath: "/Applications")
        panneau.allowedContentTypes = [.application]
        panneau.prompt = L("Choose", "Choisir")
        if panneau.runModal() == .OK, let u = panneau.url { p.editeurAudio = u.path }
    }
}

/// Dossier d'enregistrement : chemin abrégé, Choisir et Afficher.
struct LigneDossier: View {
    let titre: String
    @Binding var dossier: URL
    var body: some View {
        LabeledContent(titre) {
            HStack(spacing: 6) {
                Text((dossier.path as NSString).abbreviatingWithTildeInPath)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    .help(dossier.path)
                Button(L("Choose…", "Choisir…")) {
                    let panneau = NSOpenPanel()
                    panneau.canChooseFiles = false; panneau.canChooseDirectories = true; panneau.canCreateDirectories = true
                    panneau.directoryURL = dossier
                    panneau.prompt = L("Choose", "Choisir")
                    if panneau.runModal() == .OK, let u = panneau.url { dossier = u }
                }
                Button {
                    try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(dossier)
                } label: { Image(systemName: "folder") }
                .help(L("Show in Finder", "Afficher dans le Finder"))
            }
        }
    }
}

struct EtatMiseAJour: View {
    private let maj = MisesAJour.shared
    var body: some View {
        switch maj.installation {
        case .enCours(let e):
            Button { FenetreMiseAJour.shared.ouvrir() } label: {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("\(FenetreMiseAJour.titre(e)), \(Int(maj.avancement * 100)) %").font(.caption) }
            }
            .buttonStyle(.plain)
        case .echec(let e):
            HStack(spacing: 6) {
                Text(e).font(.caption).foregroundStyle(.orange).lineLimit(1).help(e)
                Button(L("Retry", "Réessayer")) { FenetreMiseAJour.shared.ouvrir(); maj.installer() }
            }
        case .aucune:
            etat
        }
    }

    @ViewBuilder private var etat: some View {
        switch maj.etat {
        case .inconnu: EmptyView()
        case .verification: ProgressView().controlSize(.small)
        case .aJour: Label(L("Up to date", "À jour"), systemImage: "checkmark.circle.fill").foregroundStyle(.green).labelStyle(.titleAndIcon).font(.caption)
        case .aucunePublication: Text(L("No release published", "Aucune version publiée")).font(.caption).foregroundStyle(.secondary)
        case .disponible(let v, let page):
            if maj.prete {
                Button(L("Update to \(v)", "Mettre à jour vers \(v)")) { FenetreMiseAJour.shared.ouvrir() }.buttonStyle(.borderedProminent)
            } else {
                // Une version sans archive Eko-x.y.zip : sa page GitHub.
                Button(L("Get \(v)", "Obtenir \(v)")) { NSWorkspace.shared.open(page) }.buttonStyle(.borderedProminent)
            }
        case .erreur(let e): Text(e).font(.caption).foregroundStyle(.orange).lineLimit(1).help(e)
        }
    }
}

struct RaccourcisReglages: View {
    var body: some View {
        Form {
            Section(L("General", "Général")) {
                ForEach(ActionClavier.allCases.filter { !$0.estTimeShift }) { a in
                    LabeledContent(a.nom) { ChampRaccourci(action: a) }
                }
            }
            Section {
                ForEach(ActionClavier.allCases.filter(\.estTimeShift)) { a in
                    LabeledContent(a.nom) { ChampRaccourci(action: a) }
                }
            } header: {
                Text("Time Shift")
            } footer: {
                Note(L("These shortcuts work everywhere, even with Eko in the background. Time Shift ones act on every running Time Shift block. Each shortcut needs ⌘, ⌥ or ⌃, except function keys.",
                       "Ces raccourcis marchent partout, même avec Eko en arrière-plan. Ceux du Time Shift agissent sur tous les blocs Time Shift en marche. Chacun demande ⌘, ⌥ ou ⌃, sauf les touches de fonction."))
            }
        }
        .formStyle(.grouped)
    }
}

struct AvanceReglages: View {
    @Bindable private var p = Preferences.shared
    private let session = Session.shared
    @State private var agent = AgentLancement.installe
    @State private var reveil = ReveilMac.installe
    @State private var messageReveil: String?

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L("Latency", "Latence"))
                        Spacer()
                        Text(p.latence.nom + " · " + duree(p.latence.cible)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: Binding(get: { Double(p.latence.rawValue) },
                                          set: { p.latence = Latence(rawValue: Int($0.rounded())) ?? .equilibree }),
                           in: 0...Double(Latence.allCases.count - 1), step: 1) { EmptyView() }
                        .labelsHidden()
                        .accessibilityLabel(L("Latency", "Latence"))
                        .accessibilityValue(p.latence.nom + ", " + duree(p.latence.cible))
                    HStack {
                        Text(L("Lower latency", "Latence plus faible"))
                        Spacer()
                        Text(L("More reliable", "Plus fiable"))
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                if session.enMarche && session.latenceReglee != p.latence {
                    HStack {
                        Note(L("The session uses the previous setting.", "La session en cours garde l'ancien réglage."))
                        Spacer()
                        Button(L("Restart Session", "Redémarrer la session")) { session.arreter(); session.demarrer() }
                            .controlSize(.small)
                    }
                }
            } header: {
                Text(L("Audio processing", "Traitement audio"))
            } footer: {
                Note(L("Sound kept in reserve before each output, never less than what the device asks for at each call (usually 512 frames). Less latency reduces echo when you listen live, but a source that hiccups can then cause dropouts.",
                       "Le son gardé en réserve avant chaque sortie, jamais moins que ce que la carte demande à chaque appel (512 images en général). Moins de latence réduit l'écho quand tu écoutes en direct, mais une source irrégulière peut alors faire des coupures."))
            }
            Section {
                Toggle(L("Allow running scripts and shortcuts", "Autoriser l'exécution de scripts et de raccourcis"), isOn: $p.scriptsAutorises)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Control Eko from a script", "Piloter Eko par un script"))
                        Text(verbatim: "tell application \"Eko\" to start \"Film\"")
                            .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button(L("Commands…", "Commandes…")) {
                        // Le dictionnaire d'Eko ouvert dans l'Éditeur de scripts.
                        let editeur = URL(fileURLWithPath: "/System/Applications/Utilities/Script Editor.app")
                        NSWorkspace.shared.open([Bundle.main.bundleURL], withApplicationAt: editeur, configuration: NSWorkspace.OpenConfiguration())
                    }
                    .controlSize(.small)
                    .help(L("Shows Eko's AppleScript dictionary in Script Editor", "Montre le dictionnaire AppleScript d'Eko dans l'Éditeur de scripts"))
                }
            } header: {
                Text(L("Scripting", "Scripts"))
            } footer: {
                Note(L("When enabled, the rules of the Scripts tab run your Shortcuts and script files. Off, they are ignored and noted in the log. Any script can start and stop profiles, read levels and change block settings (AppleScript, JavaScript, osascript).",
                       "Activé, les règles de l'onglet Scripts lancent tes raccourcis et tes fichiers de script. Désactivé, elles sont ignorées et notées dans le journal. Tout script peut démarrer et arrêter les profils, lire les niveaux et changer les réglages des blocs (AppleScript, JavaScript, osascript)."))
            }
            Section {
                Toggle(L("Allow control by Stream Deck, plug-ins and tools", "Autoriser le pilotage par la Stream Deck, les plugins et les outils"), isOn: $p.pilotageActif)
                if p.pilotageActif {
                    let serveur = ServeurPilotage.shared
                    HStack(spacing: 8) {
                        Circle().fill(serveur.actif ? Color.green : (serveur.erreur == nil ? Color.secondary.opacity(0.4) : Color.red))
                            .frame(width: 8, height: 8)
                        if serveur.actif {
                            Text(verbatim: "ws://127.0.0.1:\(ServeurPilotage.port)")
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer()
                            Text(serveur.nombreClients == 0 ? L("No client", "Aucun client")
                                 : L("\(serveur.nombreClients) connected", "\(serveur.nombreClients) connecté\(serveur.nombreClients > 1 ? "s" : "")"))
                                .foregroundStyle(.secondary).monospacedDigit()
                        } else {
                            Text(serveur.erreur ?? L("Starting…", "Démarrage…")).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(L("Control", "Pilotage"))
            } footer: {
                Note(L("A local WebSocket interface, on this Mac only (nothing listens on the network). The Stream Deck, plug-ins and any tool use it to start profiles, change settings and follow levels. “api.describe” lists every command.",
                       "Une interface WebSocket locale, sur ce Mac seulement (rien n'écoute sur le réseau). La Stream Deck, les plugins et n'importe quel outil s'en servent pour démarrer les profils, changer les réglages et suivre les niveaux. « api.describe » donne la liste des commandes."))
            }
            Section {
                Toggle(L("Answer as OBS (obs-websocket, port 4455)", "Répondre comme OBS (obs-websocket, port 4455)"), isOn: $p.compatOBS)
                if p.compatOBS {
                    let obs = CompatOBS.shared
                    HStack(spacing: 8) {
                        Circle().fill(obs.actif ? Color.green : (obs.erreur == nil ? Color.secondary.opacity(0.4) : Color.red)).frame(width: 8, height: 8)
                        Text(obs.actif ? "ws://127.0.0.1:\(CompatOBS.port)" : (obs.erreur ?? L("Starting…", "Démarrage…")))
                            .font(obs.actif ? .system(.callout, design: .monospaced) : .callout)
                            .foregroundStyle(obs.actif ? .primary : .secondary)
                        Spacer()
                        if obs.actif {
                            Text(obs.nombreClients == 0 ? L("No client", "Aucun client") : L("\(obs.nombreClients) connected", "\(obs.nombreClients) connecté\(obs.nombreClients > 1 ? "s" : "")"))
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            } footer: {
                Note(L("The Stream Deck's “OBS Studio” keys and apps made for OBS control Eko without anything to install: scenes are your profiles, inputs are the Volume blocks (mute, volume), Stream and Record start or stop the session. Leave it off while OBS itself is open: they share the port.",
                       "Les touches « OBS Studio » de la Stream Deck et les applis faites pour OBS pilotent Eko sans rien installer : les scènes sont tes profils, les entrées sont les blocs Volume (couper, volume), Stream et Enregistrer démarrent ou arrêtent la session. Laisse-le éteint quand OBS lui-même est ouvert : ils partagent le port."))
            }
            StreamDeckReglages(pilotageActif: p.pilotageActif)
            Section {
                HStack(spacing: 8) {
                    Circle().fill(agent ? Color.green : Color.secondary.opacity(0.4)).frame(width: 8, height: 8)
                    Text(agent ? L("Installed", "Installé") : L("Not installed", "Non installé"))
                    Spacer()
                    if agent {
                        Button(L("Uninstall", "Désinstaller"), role: .destructive) {
                            AgentLancement.desinstaller(); agent = AgentLancement.installe
                            Journal.shared.log("Programmateur : agent de lancement désinstallé")
                        }
                    } else {
                        Button(L("Install…", "Installer…")) {
                            let tous = session.profils.flatMap { session.automatismes(de: $0).creneaux }
                            let code = AgentLancement.installer(heures: AgentLancement.heures(tous))
                            agent = AgentLancement.installe
                            Journal.shared.log("Programmateur : agent de lancement installé, \(AgentLancement.heures(tous).count) heure(s), code \(code)")
                        }
                    }
                }
                HStack(spacing: 8) {
                    Circle().fill(reveil ? Color.green : Color.secondary.opacity(0.4)).frame(width: 8, height: 8)
                    Text(L("Wake the Mac", "Réveiller le Mac"))
                    Spacer()
                    if reveil {
                        Button(L("Uninstall", "Désinstaller"), role: .destructive) {
                            let r = ReveilMac.desinstaller(); reveil = ReveilMac.installe
                            messageReveil = r == "OK" ? nil : r
                        }
                    } else {
                        Button(L("Install…", "Installer…")) {
                            let r = ReveilMac.installer(); reveil = ReveilMac.installe
                            messageReveil = r == "OK" ? nil : r
                        }
                    }
                }
                if let m = messageReveil { Text(m).font(.caption).foregroundStyle(.orange) }
            } header: {
                Text(L("Scheduler", "Programmateur"))
            } footer: {
                Note(L("Opens Eko at the start of each time slot of the Schedule tab, even after you quit it. Wake the Mac: a small system service (administrator password, once) wakes a sleeping Mac 1 minute before each slot.",
                       "Ouvre Eko au début de chaque créneau de l'onglet Programmation, même après l'avoir quitté. Réveiller le Mac : un petit service système (mot de passe administrateur, une fois) réveille un Mac endormi 1 minute avant chaque créneau."))
            }
            Section {
                LigneLogiciel(nom: "LAME " + EncodeurMP3.version, role: L("MP3 encoding", "Encodage MP3"), licence: "LGPL 2",
                              fichier: Bundle(identifier: "com.emm.EnkiAudio.LAME")?.url(forResource: "COPYING-LAME", withExtension: "txt"))
                LigneLogiciel(nom: "WhisperKit", role: L("Whisper transcription", "Transcription Whisper"), licence: "MIT", fichier: nil)
            } header: {
                Text(L("Third-party software", "Logiciels tiers"))
            } footer: {
                Note(L("LAME is built as a separate library inside the app (Contents/Frameworks/LAME.framework), which the LGPL lets you replace.",
                       "LAME est une bibliothèque à part dans l'app (Contents/Frameworks/LAME.framework), que la LGPL te permet de remplacer."))
            }
        }
        .formStyle(.grouped)
    }

    private func duree(_ images: Int) -> String {
        // À 48 kHz, la fréquence la plus courante des cartes son.
        "\(images) " + L("frames", "images") + " · " + String(format: "%.0f ms", Double(images) / 48)
    }
}

struct ApparenceReglages: View {
    @Bindable private var a = Apparence.shared
    @Bindable private var p = Preferences.shared
    var body: some View {
        Form {
            Section {
                Picker(L("Theme", "Thème"), selection: $a.theme) {
                    ForEach(Theme.allCases) { Text($0.nom).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                ChoixStyleIcone(choix: $p.styleIcone)
            } header: {
                Text(L("App icon", "Icône de l'app"))
            } footer: {
                Note(L("In the Dock and at the top of the menu bar panel. System follows light or dark mode.",
                       "Dans le Dock et en haut du panneau de la barre des menus. Système suit le mode clair ou sombre."))
            }
            Section {
                Toggle(L("Show Eko in the menu bar", "Afficher Eko dans la barre des menus"), isOn: $p.afficherDansBarre)
                ChoixIcone(choix: $p.iconeBarre)
                    .disabled(!p.afficherDansBarre)
                    .opacity(p.afficherDansBarre ? 1 : 0.45)
                Picker(L("While the sound plays", "Pendant que le son passe"), selection: $p.animationBarre) {
                    ForEach(AnimationBarre.allCases) { Text($0.nom).tag($0) }
                }
                .disabled(!p.afficherDansBarre)
            } header: {
                Text(L("Menu bar", "Barre des menus"))
            } footer: {
                Note(L("The icon fills while the session runs. Without it, Eko shows in the Dock instead.",
                       "L'icône se remplit pendant la session. Sans elle, Eko s'affiche dans le Dock à la place."))
            }
            Section {
                Toggle(L("Liquid Glass modules", "Modules en Liquid Glass"), isOn: $a.verre)
                LabeledContent(L("Opacity", "Opacité")) {
                    HStack(spacing: 8) {
                        // Curseur court (140 points), comme demandé.
                        Slider(value: $a.opacite, in: 0...1).controlSize(.small).frame(width: 140)
                            .accessibilityLabel(L("Opacity", "Opacité")).accessibilityValue("\(Int((a.opacite * 100).rounded())) %")
                        Text("\(Int((a.opacite * 100).rounded())) %").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
                LabeledContent(L("Blur", "Flou")) {
                    HStack(spacing: 8) {
                        Slider(value: $a.flou, in: 0...4, step: 1).controlSize(.small).frame(width: 140)
                            .accessibilityLabel(L("Blur", "Flou")).accessibilityValue("\(Int(a.flou.rounded()) + 1)/5")
                        Text("\(Int(a.flou.rounded()) + 1)/5").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            } header: {
                Text(L("Canvas", "Canevas"))
            } footer: {
                Text(L("macOS only offers five blur levels behind a window, from the lightest to the thickest.",
                       "macOS ne propose que cinq niveaux de flou derrière une fenêtre, du plus léger au plus épais."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct PiloteReglages: View {
    private let session = Session.shared
    var body: some View {
        Form {
            Section {
                let aMettreAJour = session.piloteInstalle && !session.piloteAJour
                HStack(spacing: 8) {
                    if aMettreAJour {
                        Circle().fill(Color.orange).frame(width: 8, height: 8)
                    } else if session.piloteInstalle {
                        Circle().fill(Color.green).frame(width: 8, height: 8)
                    } else {
                        PointPulsant()
                    }
                    Text(aMettreAJour ? L("Update available", "Mise à jour disponible")
                         : session.piloteInstalle ? L("Installed, up to date", "Installé, à jour") : L("Not installed", "Non installé"))
                    Spacer()
                    if aMettreAJour {
                        Button(L("Update", "Mettre à jour")) { session.installerPilote() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button(session.piloteInstalle ? L("Reinstall", "Réinstaller") : L("Install", "Installer")) { session.installerPilote() }
                    }
                    if session.piloteInstalle {
                        Button(L("Uninstall", "Désinstaller"), role: .destructive) { session.desinstallerPilote() }
                    }
                }
                HStack {
                    Text(L("A device stuck and silent (macOS: 'stop')?", "Une carte bloquée et muette (macOS : 'stop') ?"))
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Restart macOS Audio", "Relancer le son de macOS")) { session.relancerServiceAudio() }
                        .help(L("Restarts the macOS audio service (password asked, sound cuts out for a moment). No need to restart the Mac.",
                                "Relance le service audio de macOS (mot de passe demandé, le son se coupe un instant). Pas besoin de redémarrer le Mac."))
                }
                if aMettreAJour {
                    Text(L("This version lets you choose the channel layout, from stereo to 7.1.4 (Dolby Atmos), and makes the Mac's volume keys work.",
                           "Cette version laisse choisir la disposition des canaux, de la stéréo au 7.1.4 (Dolby Atmos), et fait marcher les touches de volume du Mac."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let actuelle = session.dispositionEnki {
                    Picker(L("Channels", "Canaux"), selection: Binding(get: { actuelle }, set: { session.choisirDisposition($0) })) {
                        ForEach(DispositionFilm.allCases) { d in
                            Text("\(d.rawValue)  \(d.detail)").tag(d)
                        }
                    }
                    .help(L("What macOS and film players see: one channel per speaker of this layout.",
                            "Ce que voient macOS et les lecteurs de films : un canal par enceinte de cette disposition."))
                }
                if let m = session.messagePilote {
                    Text(m).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text(L("Eko device", "Carte son Eko"))
            } footer: {
                Text(L("Eko's virtual device replaces BlackHole: what apps play on it arrives in Eko. Installing asks for your administrator password and restarts the macOS audio service (sound cuts out for a moment).",
                       "La carte virtuelle d'Eko remplace BlackHole : ce que les apps jouent dessus arrive dans Eko. L'installation demande ton mot de passe administrateur et relance le service audio de macOS (le son se coupe un instant)."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if session.piloteInstalle {
                CartesVirtuellesSection()
            }
        }
        .formStyle(.grouped)
    }
}

/// Les cartes virtuelles ajoutées (14/11) : une par usage, pour qu'OBS,
/// Discord et le casque reçoivent chacun leur mix. Jusqu'à 16, renommables.
private struct CartesVirtuellesSection: View {
    private var session = Session.shared

    var body: some View {
        Section {
            if let cartes = session.cartesVirtuelles {
                ForEach(cartes) { c in LigneCarteVirtuelle(carte: c) }
                if cartes.isEmpty {
                    Text(L("No extra device yet.", "Aucune carte en plus pour l'instant."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Menu {
                        ForEach(PropositionCarte.allCases) { p in
                            Button { session.ajouterCarte(p) } label: {
                                Text(p.nom)
                                Text(p.detail)
                            }
                        }
                    } label: {
                        Label(L("Add a Device", "Ajouter une carte"), systemImage: "plus")
                    }
                    .fixedSize()
                    .disabled(cartes.count >= CarteVirtuelle.emplacementsMax)
                    Spacer()
                    Text(L("\(cartes.count) of \(CarteVirtuelle.emplacementsMax)", "\(cartes.count) sur \(CarteVirtuelle.emplacementsMax)"))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            } else {
                Text(L("Update the driver above to get them.", "Mets à jour le pilote ci-dessus pour les avoir."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        } header: {
            Text(L("More virtual devices", "Cartes virtuelles en plus"))
        } footer: {
            Text(L("Each device appears in macOS and in every app. Send a mix to it with an Output block in Eko, then pick it as the microphone in OBS or Discord. Renaming keeps it selected in those apps.",
                   "Chaque carte apparaît dans macOS et dans toutes les apps. Envoie-lui un mix par un bloc Sortie d'Eko, puis choisis-la comme micro dans OBS ou Discord. La renommer la garde choisie dans ces apps."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Une carte ajoutée : son nom, modifiable sur place (Entrée ou clic
/// ailleurs pour valider, Échap pour annuler), ses canaux, et le retrait.
private struct LigneCarteVirtuelle: View {
    let carte: CarteVirtuelle
    private var session = Session.shared
    @State private var texte = ""
    @FocusState private var edition: Bool
    @State private var survol = false

    init(carte: CarteVirtuelle) { self.carte = carte }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: carte.canaux == 2 ? "hifispeaker.2" : "square.stack.3d.down.right")
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                TextField(L("Name", "Nom"), text: $texte)
                    .textFieldStyle(.plain)
                    .focused($edition)
                    .onSubmit(valider)
                    .onExitCommand { texte = carte.nom; edition = false }
                    .onChange(of: edition) { _, oui in if !oui { valider() } }
                    .onChange(of: texte) { _, t in if t.count > CarteVirtuelle.nomMax { texte = String(t.prefix(CarteVirtuelle.nomMax)) } }
                Text(carte.canaux == 2 ? L("Stereo", "Stéréo") : L("\(carte.canaux) channels, \(carte.canaux / 2) stereo pairs", "\(carte.canaux) canaux, \(carte.canaux / 2) paires stéréo"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) { session.retirerCarte(carte) } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .opacity(survol ? 1 : 0.35)
            .help(L("Remove this device from macOS", "Retirer cette carte de macOS"))
            .accessibilityLabel(L("Remove \(carte.nom)", "Retirer \(carte.nom)"))
        }
        .contentShape(Rectangle())
        .onHover { survol = $0 }
        .onAppear { texte = carte.nom }
        .onChange(of: carte.nom) { _, n in if !edition { texte = n } }
    }

    private func valider() {
        let propre = CarteVirtuelle.nettoyer(texte)
        if propre.isEmpty { texte = carte.nom; return }
        texte = propre
        session.renommerCarte(carte, propre)
    }
}

/// Les icônes proposées, chacune sur un bout de barre des menus, à l'arrêt
/// et en marche.
struct ChoixIcone: View {
    @Binding var choix: IconeBarre
    var body: some View {
        HStack(spacing: 8) {
            ForEach(IconeBarre.allCases) { i in
                let actif = i == choix
                Button { choix = i } label: {
                    HStack(spacing: 7) {
                        if i.estImage {
                            Image(nsImage: IconeNiveaux.enki(enMarche: false))
                            Image(nsImage: IconeNiveaux.enki(enMarche: true))
                        } else {
                            Image(systemName: i.symboles.arret)
                            Image(systemName: i.symboles.marche)
                        }
                    }
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(actif ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: actif ? 2 : 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(i.rawValue)
                .accessibilityAddTraits(actif ? .isSelected : [])
            }
        }
        .padding(.vertical, 2)
    }
}


/// Une ligne des logiciels tiers : nom, rôle, licence, et le texte de la
/// licence quand il est livré avec l'app.
private struct LigneLogiciel: View {
    let nom: String
    let role: String
    let licence: String
    let fichier: URL?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(nom)
                Text(role).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let fichier {
                Button(licence) { NSWorkspace.shared.open(fichier) }
                    .controlSize(.small)
                    .help(L("Show the license text", "Afficher le texte de la licence"))
            } else {
                Text(licence).foregroundStyle(.secondary)
            }
        }
    }
}


// MARK: Plugins (29/10)

/// Onglet Plugins : les effets Audio Unit installés, leur vérification,
/// l'installation par glisser-déposer. Les plugins d'Apple, toujours là,
/// sont repliés pour laisser voir ceux qu'on a ajoutés.
struct PluginsReglages: View {
    @Bindable private var plugins = Plugins.shared
    @State private var survol = false
    @State private var appleOuverts = false

    private var tiers: [FichePlugin] { plugins.fiches.filter { !$0.apple } }
    private var dApple: [FichePlugin] { plugins.fiches.filter(\.apple) }

    var body: some View {
        Form {
            Section {
                depot
            } footer: {
                if let m = plugins.message { Note(m) }
            }
            Section {
                if tiers.isEmpty {
                    Text(L("No plugin from another developer yet.", "Aucun plugin d'un autre éditeur pour l'instant."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(tiers) { LignePlugin(fiche: $0) }
                }
                DisclosureGroup(isExpanded: $appleOuverts) {
                    ForEach(dApple) { LignePlugin(fiche: $0) }
                } label: {
                    Text(L("Apple plugins (\(dApple.count))", "Plugins d'Apple (\(dApple.count))"))
                }
            } header: {
                Text(L("Installed", "Installés"))
            } footer: {
                Note(L("Each plugin from another developer is checked with Apple's tool (auval) before it can join a session. A hidden plugin stays installed but leaves the module library.",
                       "Chaque plugin d'un autre éditeur est vérifié par l'outil d'Apple (auval) avant de pouvoir entrer dans une session. Un plugin masqué reste installé mais quitte la bibliothèque de modules."))
            }
            Section {
                HStack {
                    Button(L("Show Plugins Folder", "Montrer le dossier des plugins")) {
                        try? FileManager.default.createDirectory(at: Plugins.dossier, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(Plugins.dossier)
                    }
                    Spacer()
                    Button(L("Search Again", "Rechercher de nouveau")) { plugins.rafraichir() }
                }
                Link(L("Make your own plugin (Apple guide)", "Créer ton propre plugin (guide d'Apple)"),
                     destination: URL(string: "https://developer.apple.com/documentation/avfaudio/creating-an-audio-unit-extension")!)
            } footer: {
                Note(L("Eko uses Audio Unit, Apple's format: the same plugins work in Logic and GarageBand.",
                       "Eko utilise Audio Unit, le format d'Apple : les mêmes plugins marchent dans Logic et GarageBand."))
            }
        }
        .formStyle(.grouped)
        .frame(maxHeight: 640)
    }

    /// Zone de dépôt : un .component, un installeur .pkg ou l'app d'un plugin.
    private var depot: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(survol ? Color.accentColor : .secondary)
            Text(L("Drop a plugin here", "Glisse un plugin ici"))
                .font(.callout.weight(.medium))
            Text(L(".component, installer (.pkg) or plugin app", ".component, installeur (.pkg) ou app de plugin"))
                .font(.caption).foregroundStyle(.secondary)
            Button(L("Choose…", "Choisir…")) { choisir() }
                .controlSize(.small)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(survol ? Color.accentColor : Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(survol ? Color.accentColor.opacity(0.06) : .clear))
        )
        .animation(.easeOut(duration: 0.15), value: survol)
        .dropDestination(for: URL.self) { urls, _ in
            plugins.installer(urls)
            return true
        } isTargeted: { survol = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Drop a plugin to install it", "Dépose un plugin pour l'installer"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { choisir() }
    }

    private func choisir() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        p.treatsFilePackagesAsDirectories = false
        p.allowedContentTypes = [UTType(filenameExtension: "component") ?? .bundle, UTType(filenameExtension: "pkg") ?? .data, .application]
        p.prompt = L("Install", "Installer")
        if p.runModal() == .OK { plugins.installer(p.urls) }
    }
}

private struct LignePlugin: View {
    let fiche: FichePlugin
    @Bindable private var plugins = Plugins.shared

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(fiche.identite.nom).lineLimit(1)
                Text([fiche.identite.marque, fiche.version, fiche.v3 ? "AUv3" : "AUv2"].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            pastille
            Toggle(L("Show in library", "Dans la bibliothèque"), isOn: Binding(get: { !plugins.masques.contains(fiche.id) },
                                                                               set: { plugins.masquer(fiche, !$0) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                .help(L("Show in the module library", "Montrer dans la bibliothèque de modules"))
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var pastille: some View {
        switch plugins.verifications[fiche.cle] ?? .aucune {
        case .enCours:
            ProgressView().controlSize(.small)
                .help(L("Checking…", "Vérification…"))
        case .ok:
            Label(L("Checked", "Vérifié"), systemImage: "checkmark.seal.fill")
                .labelStyle(.iconOnly).foregroundStyle(.green)
                .help(L("Passed Apple's auval check", "Accepté par la vérification d'Apple (auval)"))
        case .refuse(let r):
            Button { plugins.verifier(fiche) } label: {
                Label(L("Refused", "Refusé"), systemImage: "exclamationmark.octagon.fill").font(.caption)
            }
            .buttonStyle(.plain).foregroundStyle(.red)
            .help(L("Refused by auval: ", "Refusé par auval : ") + r + L(". Click to check again.", ". Clic pour vérifier de nouveau."))
        case .aucune:
            Button(L("Check", "Vérifier")) { plugins.verifier(fiche) }
                .controlSize(.small)
        }
    }
}


/// Trois vignettes de l'icône : Système (moitié claire, moitié sombre),
/// Clair, Sombre (29/10).
struct ChoixStyleIcone: View {
    @Binding var choix: StyleIcone
    var body: some View {
        HStack(spacing: 18) {
            ForEach(StyleIcone.allCases) { s in
                let actif = s == choix
                Button { choix = s } label: {
                    VStack(spacing: 6) {
                        vignette(s)
                            .frame(width: 52, height: 52)
                            .padding(3)
                            .overlay {
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(actif ? Color.accentColor : .clear, lineWidth: 2.5)
                            }
                        Text(s.nom).font(.caption).foregroundStyle(actif ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.nom)
                .accessibilityAddTraits(actif ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }

    @ViewBuilder private func vignette(_ s: StyleIcone) -> some View {
        if s == .systeme {
            // Moitié gauche claire, moitié droite sombre.
            ZStack {
                if let c = StyleIcone.claire.image(sombreActif: false) { Image(nsImage: c).resizable() }
                if let f = StyleIcone.sombre.image(sombreActif: true) {
                    Image(nsImage: f).resizable()
                        .mask(HStack(spacing: 0) { Color.clear; Color.black })
                }
            }
        } else if let i = s.image(sombreActif: false) {
            Image(nsImage: i).resizable()
        }
    }
}

/// Réglages › Avancé › Stream Deck : le plugin livré avec Eko, à installer
/// d'un clic. L'état est relu quand on revient dans Eko, puisque
/// l'installation se fait dans le logiciel Stream Deck.
struct StreamDeckReglages: View {
    let pilotageActif: Bool
    @State private var logiciel = StreamDeckEnki.logiciel
    @State private var installee = StreamDeckEnki.versionInstallee
    @State private var envoye = false

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Group {
                    if let l = logiciel {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: l.path))
                            .resizable()
                    } else {
                        Image(systemName: "square.grid.3x2.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Eko plug-in for Stream Deck", "Plugin Eko pour Stream Deck"))
                    Text(etat).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if logiciel != nil {
                    Button(installee == nil ? L("Install", "Installer") : L("Reinstall", "Réinstaller")) {
                        envoye = StreamDeckEnki.installer()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(StreamDeckEnki.fichier == nil)
                    .help(L("Opens the plug-in in the Stream Deck software, which installs it", "Ouvre le plugin dans le logiciel Stream Deck, qui l'installe"))
                } else {
                    Button(L("Get Stream Deck…", "Obtenir Stream Deck…")) {
                        NSWorkspace.shared.open(StreamDeckEnki.pageTelechargement)
                    }
                    .controlSize(.small)
                    .help(L("Elgato's download page", "La page de téléchargement d'Elgato"))
                }
            }
            if let f = StreamDeckEnki.fichier {
                HStack {
                    Text(L("Plug-in file", "Fichier du plugin"))
                    Spacer()
                    Button(L("Show in Finder", "Montrer dans le Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([f])
                    }
                    .controlSize(.small)
                    .help(L("To keep it, or give it to another Mac", "Pour le garder, ou le donner à un autre Mac"))
                }
            }
            if !pilotageActif {
                Label(L("Turn on control above: the plug-in talks to Eko through it.", "Active le pilotage ci-dessus : le plugin passe par lui pour parler à Eko."),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Stream Deck")
        } footer: {
            Note(L("9 actions: start and stop profiles, open a profile, live level meter, block settings, recording, switch scenes with a live preview, any Eko command, and the dials of Stream Deck +. No Stream Deck? The free Stream Deck Mobile app turns an iPhone into 6 keys.",
                   "9 actions : démarrer et arrêter les profils, ouvrir un profil, vumètre en direct, réglages des blocs, enregistrement, changer de scène avec son aperçu en direct, n'importe quelle commande d'Eko, et les molettes de la Stream Deck +. Pas de Stream Deck ? L'app gratuite Stream Deck Mobile transforme un iPhone en 6 touches."))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in relire() }
        .onAppear { relire() }
    }

    private var etat: String {
        if logiciel == nil { return L("The Stream Deck software is not installed", "Le logiciel Stream Deck n'est pas installé") }
        if let v = installee {
            return v == StreamDeckEnki.versionLivree
                ? L("Installed, version \(StreamDeckEnki.courte(v))", "Installé, version \(StreamDeckEnki.courte(v))")
                : L("Version \(StreamDeckEnki.courte(v)) installed, \(StreamDeckEnki.courte(StreamDeckEnki.versionLivree)) available", "Version \(StreamDeckEnki.courte(v)) installée, \(StreamDeckEnki.courte(StreamDeckEnki.versionLivree)) disponible")
        }
        return envoye ? L("Sent to Stream Deck, confirm there", "Envoyé à Stream Deck, confirme là-bas")
                      : L("Not installed yet", "Pas encore installé")
    }

    private func relire() {
        logiciel = StreamDeckEnki.logiciel
        installee = StreamDeckEnki.versionInstallee
    }
}
