//
//  Automatismes.swift
//  Eko
//
//  Programmation horaire des profils, raccourcis lancés au démarrage, à
//  l'arrêt et sur chaque enregistrement, et actions pour l'app Raccourcis.
//

import Foundation
import AppIntents

// MARK: Raccourcis lancés par Eko

enum Raccourcis {
    /// Les raccourcis de l'utilisateur, par l'outil « shortcuts » de macOS.
    nonisolated static func liste() -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = ["list"]
        let tuyau = Pipe()
        p.standardOutput = tuyau
        p.standardError = Pipe()
        do { try p.run() } catch { return [] }
        p.waitUntilExit()
        let texte = String(data: tuyau.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return texte.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Lance un raccourci sans attendre, avec un fichier en entrée si fourni.
    static func lancer(_ nom: String, fichier: URL? = nil, raison: String) {
        guard !nom.isEmpty else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = ["run", nom] + (fichier.map { ["-i", $0.path] } ?? [])
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        p.terminationHandler = { fin in
            let code = fin.terminationStatus
            Task { @MainActor in
                Journal.shared.log("Raccourci « \(nom) » (\(raison)) terminé, code \(code)")
            }
        }
        do { try p.run(); Journal.shared.log("Raccourci « \(nom) » lancé (\(raison))") }
        catch { Journal.shared.log("ERREUR : raccourci « \(nom) » non lancé, \(error.localizedDescription)") }
    }
}

// MARK: Règles de scripts

enum Scripts {
    /// Lance les règles actives du profil pour cet événement. Un fichier
    /// (enregistrement, transcription) est passé en entrée du raccourci, ou
    /// en premier argument et dans ENKI_FICHIER pour un script.
    /// Les règles du profil en cours, ou celles données (tests).
    /// Code : nombre de règles lancées.
    @discardableResult
    static func declencher(_ e: EvenementScript, fichier: URL? = nil, regles: [RegleScript]? = nil) -> Int {
        let session = Session.shared
        let toutes = (regles ?? session.graphe.automatismes.regles).filter { $0.actif && $0.evenement == e && !$0.cible.isEmpty }
        // Les actions intégrées ne lancent aucun code tiers : elles passent
        // même quand les scripts sont désactivés.
        let integrees = toutes.filter { $0.action == .integree }
        if let fichier { for r in integrees { if let a = ActionIntegree(rawValue: r.cible) { ActionsIntegrees.lancer(a, fichier: fichier, dossier: r.parametre) } } }
        let choisies = toutes.filter { $0.action != .integree }
        guard !choisies.isEmpty else { return integrees.count }
        guard Preferences.shared.scriptsAutorises else {
            Journal.shared.log("Scripts désactivés dans les réglages : \(choisies.count) règle(s) « \(e) » ignorée(s)")
            return integrees.count
        }
        for r in choisies {
            switch r.action {
            case .raccourci: Raccourcis.lancer(r.cible, fichier: fichier, raison: e.nom)
            case .script: lancer(URL(fileURLWithPath: r.cible), fichier: fichier, evenement: e, profil: session.profilActif)
            case .integree: break
            }
        }
        return integrees.count + choisies.count
    }

    /// .js : JavaScript (osascript), .scpt et .applescript : AppleScript,
    /// le reste : shell zsh.
    static func lancer(_ script: URL, fichier: URL?, evenement: EvenementScript, profil: String) {
        let p = Process()
        let ext = script.pathExtension.lowercased()
        switch ext {
        case "js":
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-l", "JavaScript", script.path] + (fichier.map { [$0.path] } ?? [])
        case "scpt", "applescript":
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = [script.path] + (fichier.map { [$0.path] } ?? [])
        default:
            p.executableURL = URL(fileURLWithPath: "/bin/zsh")
            p.arguments = [script.path] + (fichier.map { [$0.path] } ?? [])
        }
        var env = ProcessInfo.processInfo.environment
        env["ENKI_EVENEMENT"] = "\(evenement)"
        env["ENKI_PROFIL"] = profil
        if let f = fichier { env["ENKI_FICHIER"] = f.path }
        p.environment = env
        let sortie = Pipe()
        p.standardOutput = sortie
        p.standardError = sortie
        let nom = script.lastPathComponent
        p.terminationHandler = { fin in
            let texte = String(data: sortie.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let code = fin.terminationStatus
            Task { @MainActor in
                Journal.shared.log("Script « \(nom) » terminé, code \(code)" + (texte.isEmpty ? "" : " : \(texte.prefix(300))"))
            }
        }
        do { try p.run(); Journal.shared.log("Script « \(nom) » lancé (\(evenement))") }
        catch { Journal.shared.log("ERREUR : script « \(nom) » non lancé, \(error.localizedDescription)") }
    }
}

// MARK: Programmation horaire

/// Vérifie toutes les 20 s si un créneau commence ou finit. Eko doit être
/// ouvert (il vit dans la barre des menus) et le Mac éveillé.
final class Programmateur {
    static let shared = Programmateur()
    private var minuteur: Timer?
    /// Créneau en cours lancé par nous : profil et heure de fin.
    private var enCours: (profil: String, fin: Date)?
    /// Créneaux déjà lancés aujourd'hui : un arrêt à la main n'est pas
    /// suivi d'une relance 20 s plus tard.
    private var dejaLances: Set<String> = []

    func demarrer() {
        guard minuteur == nil else { return }
        // 20 s : un créneau démarre au plus 20 s après son heure.
        let t = Timer(timeInterval: 20, repeats: true) { _ in MainActor.assumeIsolated { Programmateur.shared.verifier() } }
        RunLoop.main.add(t, forMode: .common)
        minuteur = t
        verifier()
    }

    /// Début et fin du créneau s'il couvre `date`.
    static func plage(_ c: Creneau, contenant date: Date, calendrier: Calendar = .current) -> (Date, Date)? {
        guard c.actif, c.dureeMinutes > 0 else { return nil }
        // Le créneau peut avoir commencé la veille (21 h + 4 h finit à 1 h).
        for decalage in [0, -1] {
            guard let jour = calendrier.date(byAdding: .day, value: decalage, to: date),
                  let debut = calendrier.date(bySettingHour: c.heure, minute: c.minute, second: 0, of: jour) else { continue }
            let fin = debut.addingTimeInterval(Double(c.dureeMinutes) * 60)
            if c.jours.contains(calendrier.component(.weekday, from: debut)) && date >= debut && date < fin { return (debut, fin) }
        }
        return nil
    }

    func verifier(maintenant: Date = .now) {
        let session = Session.shared
        if let e = enCours, maintenant >= e.fin {
            if session.enMarche && session.profilActif == e.profil {
                Journal.shared.log("Programmation : fin du créneau du profil « \(e.profil) », arrêt")
                session.arreter()
            }
            enCours = nil
        }
        guard enCours == nil else { return }
        for profil in session.profils {
            for c in session.automatismes(de: profil).creneaux {
                guard let (debut, fin) = Self.plage(c, contenant: maintenant) else { continue }
                let cle = "\(profil)|\(c.id)|\(debut.timeIntervalSince1970)"
                guard !dejaLances.contains(cle) else { continue }
                dejaLances.insert(cle)
                Journal.shared.log("Programmation : créneau du profil « \(profil) », jusqu'à \(fin.formatted(date: .omitted, time: .shortened))")
                session.choisirProfil(profil)
                if !session.enMarche { session.demarrer() }
                enCours = (profil, fin)
                return
            }
        }
    }
}

// MARK: Actions pour l'app Raccourcis

struct DemarrerSession: AppIntent {
    static let title: LocalizedStringResource = "Démarrer la session Eko"
    static let description = IntentDescription("Lance le routage du profil en cours.")
    func perform() async throws -> some IntentResult {
        await MainActor.run { Session.shared.demarrer() }
        return .result()
    }
}

struct ArreterSession: AppIntent {
    static let title: LocalizedStringResource = "Arrêter la session Eko"
    func perform() async throws -> some IntentResult {
        await MainActor.run { Session.shared.arreter() }
        return .result()
    }
}

struct ProfilsDisponibles: DynamicOptionsProvider {
    func results() async throws -> [String] { await MainActor.run { Session.shared.profils } }
}

struct ChoisirProfil: AppIntent {
    static let title: LocalizedStringResource = "Choisir un profil Eko"
    @Parameter(title: "Profil", optionsProvider: ProfilsDisponibles())
    var profil: String
    @Parameter(title: "Démarrer la session", default: true)
    var demarrer: Bool

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            Session.shared.choisirProfil(profil)
            if demarrer && !Session.shared.enMarche { Session.shared.demarrer() }
        }
        return .result()
    }
}

struct ProfilEnArrierePlan: AppIntent {
    static let title: LocalizedStringResource = "Profil Eko en arrière-plan"
    static let description = IntentDescription("Démarre ou arrête un profil qui tourne à côté de celui de la fenêtre.")
    @Parameter(title: "Profil", optionsProvider: ProfilsDisponibles())
    var profil: String
    @Parameter(title: "En marche", default: true)
    var marche: Bool

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            if marche { Session.shared.demarrerArrierePlan(profil) } else { Session.shared.arreterArrierePlan(profil) }
        }
        return .result()
    }
}

enum ActionPause: String, AppEnum {
    case basculer, pause, reprendre
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Action"
    static let caseDisplayRepresentations: [ActionPause: DisplayRepresentation] = [
        .basculer: "Basculer", .pause: "Mettre en pause", .reprendre: "Reprendre"
    ]
}

struct PauseEnregistrement: AppIntent {
    static let title: LocalizedStringResource = "Pause de l'enregistrement Eko"
    static let description = IntentDescription("Met en pause ou reprend les enregistreurs, sans fermer les fichiers.")
    @Parameter(title: "Action", default: .basculer)
    var action: ActionPause

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            _ = Session.shared.pauseEnregistreurs(action == .basculer ? nil : action == .pause)
        }
        return .result()
    }
}

struct NouveauFichierEnregistrement: AppIntent {
    static let title: LocalizedStringResource = "Nouveau fichier d'enregistrement Eko"
    static let description = IntentDescription("Ferme le fichier en cours de chaque enregistreur et en commence un autre.")
    func perform() async throws -> some IntentResult {
        await MainActor.run { _ = Session.shared.couperEnregistreurs() }
        return .result()
    }
}

struct VolumesDisponibles: DynamicOptionsProvider {
    func results() async throws -> [String] {
        await MainActor.run { Session.shared.graphe.noeuds.filter { $0.type == .volume }.map(\.nom) }
    }
}

struct ReglerVolume: AppIntent {
    static let title: LocalizedStringResource = "Régler un Volume d'Eko"
    static let description = IntentDescription("Change le gain d'un bloc Volume du profil en cours, en dB.")
    @Parameter(title: "Bloc", optionsProvider: VolumesDisponibles())
    var bloc: String
    @Parameter(title: "Gain (dB)", default: 0, inclusiveRange: (-40, 24))
    var gain: Double

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let s = Session.shared
            for n in s.graphe.noeuds where n.type == .volume && n.nom == bloc {
                s.modifier(n.id) { $0.gainDB = min(n.reglages.overdrive ? 24 : 12, max(-40, gain)) }
            }
        }
        return .result()
    }
}

struct EtatEnki: AppIntent {
    static let title: LocalizedStringResource = "État d'Eko"
    static let description = IntentDescription("En marche ou non, profil en cours et profils en arrière-plan.")
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: await MainActor.run { Session.shared.resumeEtat })
    }
}

struct RaccourcisEnki: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DemarrerSession(), phrases: ["Démarrer \(.applicationName)", "Start \(.applicationName)"],
                    shortTitle: "Démarrer", systemImageName: "play.fill")
        AppShortcut(intent: ArreterSession(), phrases: ["Arrêter \(.applicationName)", "Stop \(.applicationName)"],
                    shortTitle: "Arrêter", systemImageName: "stop.fill")
        AppShortcut(intent: ChoisirProfil(), phrases: ["Choisir un profil \(.applicationName)"],
                    shortTitle: "Profil", systemImageName: "square.stack.3d.up")
        AppShortcut(intent: PauseEnregistrement(), phrases: ["Pause \(.applicationName)", "Pause de l'enregistrement \(.applicationName)"],
                    shortTitle: "Pause", systemImageName: "pause.fill")
        AppShortcut(intent: NouveauFichierEnregistrement(), phrases: ["Nouveau fichier \(.applicationName)"],
                    shortTitle: "Nouveau fichier", systemImageName: "scissors")
    }
}
