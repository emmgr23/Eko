//
//  ServeurPilotage.swift
//  Eko
//
//  L'interface de pilotage locale (29/10) : un serveur WebSocket sur le
//  Mac lui-même (127.0.0.1), que la Stream Deck, les plugins et n'importe
//  quel outil peuvent utiliser pour piloter Eko et suivre son état.
//
//  Protocole, version 1, en messages JSON (voir PILOTAGE.md) :
//    Eko → client à la connexion : {"op":"hello","api":"enki","version":1,…}
//    client → Eko : {"op":"request","id":7,"command":"session.start","params":{…}}
//    Eko → client : {"op":"response","id":7,"ok":true,"result":…}
//                ou  {"op":"response","id":7,"ok":false,"error":{"code":…,"message":…}}
//    Eko → client : {"op":"event","event":"session.state","data":{…}}
//  Les champs inconnus sont ignorés des deux côtés : une version plus
//  récente peut en ajouter sans casser les clients d'aujourd'hui.
//

import Foundation
import Network

@Observable @MainActor final class ServeurPilotage {
    static let shared = ServeurPilotage()

    /// 4470 : libre sur un Mac ordinaire, et voisin sans le prendre du 4455
    /// d'OBS (obs-websocket), gardé pour une compatibilité à venir.
    static let port: UInt16 = 4470
    /// Version du protocole, donnée dans « hello ». Elle ne monte que si un
    /// changement casse un client existant ; ajouter une commande ne la change pas.
    static let version = 1
    /// 10 vérifications par seconde de l'état à publier : une touche de Stream
    /// Deck suit en moins de 100 ms, sans charge mesurable.
    static let periode: Duration = .milliseconds(100)
    /// 1 Mo par message : bien au-delà de la plus grande réponse
    /// (api.describe fait environ 8 Ko), assez petit contre un abus.
    static let tailleMax = 1 << 20

    private(set) var actif = false
    private(set) var nombreClients = 0
    private(set) var erreur: String?
    /// Les commandes connues, ajoutables par un plugin.
    @ObservationIgnored private(set) var commandes: [String: CommandePilotage] = [:]

    @ObservationIgnored private var ecoute: NWListener?
    @ObservationIgnored private var clients: [ObjectIdentifier: ClientPilotage] = [:]
    @ObservationIgnored private var veille: Task<Void, Never>?
    /// Dernier état publié par événement, pour n'envoyer que les changements.
    @ObservationIgnored private var derniers: [String: String] = [:]

    private init() {
        for c in CommandesPilotage.toutes { commandes[c.nom] = c }
    }

    /// Ajoute ou remplace une commande (les plugins : « plugin.<id>.<nom> »).
    func enregistrer(_ c: CommandePilotage) { commandes[c.nom] = c }

    // MARK: Marche, arrêt

    private var essaisPort = 0

    func demarrer() {
        guard ecoute == nil else { return }
        let parametres = NWParameters.tcp
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = Self.tailleMax
        parametres.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        // Uniquement sur le Mac lui-même : rien n'écoute sur le réseau local.
        parametres.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: Self.port)!)
        parametres.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: parametres)
            l.newConnectionHandler = { c in MainActor.assumeIsolated { ServeurPilotage.shared.accueillir(c) } }
            l.stateUpdateHandler = { e in MainActor.assumeIsolated { ServeurPilotage.shared.etatEcoute(e) } }
            l.start(queue: .main)
            ecoute = l
        } catch {
            erreur = error.localizedDescription
            Journal.shared.log("Pilotage : serveur impossible à ouvrir sur le port \(Self.port) (\(error.localizedDescription))")
        }
    }

    func arreter() {
        for c in clients.values { c.fermer() }
        clients = [:]
        nombreClients = 0
        ecoute?.cancel()
        ecoute = nil
        actif = false
        veille?.cancel()
        veille = nil
        Journal.shared.log("Pilotage : serveur arrêté")
    }

    private func etatEcoute(_ e: NWListener.State) {
        switch e {
        case .ready:
            if essaisPort > 0 { Journal.shared.log("Pilotage : port libéré après \(essaisPort) nouvel(s) essai(s)") }
            essaisPort = 0
            actif = true
            erreur = nil
            Journal.shared.log("Pilotage : à l'écoute sur ws://127.0.0.1:\(Self.port), protocole v\(Self.version), \(commandes.count) commandes")
        case .failed(let err):
            actif = false
            erreur = err.localizedDescription
            ecoute?.cancel()
            ecoute = nil
            // Port encore tenu par la copie d'Eko qu'on vient de fermer
            // (14/11, 10 h 44 : refus à 23,5 s, l'ancienne copie partie à
            // 26,9 s, et le pilotage est resté fermé toute la session). On
            // réessaie toutes les 2 s, 15 fois (30 s).
            if case .posix(let code) = err, code == .EADDRINUSE, essaisPort < 15 {
                essaisPort += 1
                if essaisPort == 1 { Journal.shared.log("Pilotage : port \(Self.port) encore occupé, nouvel essai toutes les 2 s") }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ServeurPilotage.shared.demarrer() }
            } else {
                Journal.shared.log("Pilotage : échec du serveur (\(err.localizedDescription))")
            }
        case .cancelled:
            actif = false
        default: break
        }
    }

    // MARK: Clients

    private func accueillir(_ c: NWConnection) {
        let client = ClientPilotage(connexion: c)
        clients[ObjectIdentifier(client)] = client
        nombreClients = clients.count
        client.surFin = { [weak self, weak client] in
            guard let self, let client else { return }
            self.clients[ObjectIdentifier(client)] = nil
            self.nombreClients = self.clients.count
            Journal.shared.log("Pilotage : client parti (\(self.clients.count) connecté\(self.clients.count > 1 ? "s" : ""))")
        }
        client.surMessage = { [weak self, weak client] d in
            guard let self, let client else { return }
            self.traiter(d, de: client)
        }
        client.ouvrir()
        client.envoyer(["op": "hello", "api": "enki", "version": .nombre(Double(Self.version)),
                        "app": .texte(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"),
                        "commands": .nombre(Double(commandes.count))])
        Journal.shared.log("Pilotage : client connecté (\(clients.count) en tout)")
    }

    /// Réponse à un message, extraite pour le banc : sans réseau.
    func repondre(_ d: Data, client: ClientPilotage? = nil) -> JSON? {
        guard let m = JSON.lire(d), case .objet = m else {
            return ["op": "response", "id": .nul, "ok": false, "error": ["code": "bad_request", "message": "The message is not a JSON object."]]
        }
        let id = m["id"] ?? .nul
        guard m["op"]?.texte == "request" else {
            // Une autre sorte de message, d'une version plus récente : ignorée.
            return nil
        }
        func echec(_ e: ErreurPilotage) -> JSON {
            ["op": "response", "id": id, "ok": false, "error": ["code": .texte(e.code), "message": .texte(e.message)]]
        }
        guard let nom = m["command"]?.texte else { return echec(.manque("command")) }
        guard let commande = commandes[nom] else {
            return echec(.init(code: "unknown_command", message: "Unknown command “\(nom)”. “api.describe” lists them."))
        }
        let p = m["params"] ?? [:]
        do {
            let r: JSON
            switch nom {
            case "events.subscribe":
                guard let motifs = p["events"]?.liste?.compactMap(\.texte), !motifs.isEmpty else { throw ErreurPilotage.manque("events") }
                client?.abonnements.formUnion(motifs)
                r = .liste((client?.abonnements.sorted() ?? motifs).map { .texte($0) })
                if let client { envoyerEtatInitial(client, motifs) }
                lancerVeille()
            case "events.unsubscribe":
                if let motifs = p["events"]?.liste?.compactMap(\.texte) { client?.abonnements.subtract(motifs) } else { client?.abonnements = [] }
                r = .liste((client?.abonnements.sorted() ?? []).map { .texte($0) })
            default:
                r = try commande.executer(p)
            }
            return ["op": "response", "id": id, "ok": true, "result": r]
        } catch let e as ErreurPilotage {
            return echec(e)
        } catch {
            return echec(.init(code: "internal", message: error.localizedDescription))
        }
    }

    private func traiter(_ d: Data, de client: ClientPilotage) {
        if let r = repondre(d, client: client) { client.envoyer(r) }
    }

    // MARK: Événements

    /// Envoie un événement aux clients abonnés.
    func publier(_ evenement: String, _ donnees: JSON) {
        let m: JSON = ["op": "event", "event": .texte(evenement), "data": donnees]
        for c in clients.values where c.suit(evenement) { c.envoyer(m) }
    }

    private func etatCourant(_ evenement: String) -> JSON? {
        switch evenement {
        case "session.state": CommandesPilotage.etatSession()
        case "profiles.changed": CommandesPilotage.listeProfils()
        case "recorders.state": CommandesPilotage.etatEnregistreurs()
        default: nil
        }
    }

    /// À l'abonnement : l'état actuel tout de suite, pour qu'une touche de
    /// Stream Deck s'affiche juste sans attendre le prochain changement.
    private func envoyerEtatInitial(_ c: ClientPilotage, _ motifs: [String]) {
        // Référence des réglages prise tout de suite : un changement fait
        // juste après l'abonnement, avant la vérification suivante, est vu.
        if motifs.contains(where: { CommandesPilotage.correspond($0, "blocks.changed") }) { prendreReference() }
        for e in CommandesPilotage.evenements.map(\.nom) where motifs.contains(where: { CommandesPilotage.correspond($0, e) }) {
            if let d = etatCourant(e) { c.envoyer(["op": "event", "event": .texte(e), "data": d]) }
        }
    }

    /// Réglages vus à la dernière vérification, par bloc du profil de la fenêtre.
    @ObservationIgnored private var reglagesVus: [UUID: Reglages] = [:]
    @ObservationIgnored private var profilVu = ""

    private func prendreReference() {
        let s = Session.shared
        reglagesVus = Dictionary(uniqueKeysWithValues: s.graphe.noeuds.map { ($0.id, $0.reglages) })
        profilVu = s.profilActif
    }

    /// Compare les réglages des blocs à la dernière vérification (une
    /// comparaison de structures, sans encodage : moins de 0,1 ms pour 40
    /// blocs) et publie ceux qui ont changé. Un changement de profil remet
    /// la référence à zéro sans rien publier : session.state le dit déjà.
    private func publierBlocsChanges() {
        let s = Session.shared
        let noeuds = s.graphe.noeuds
        defer {
            reglagesVus = Dictionary(uniqueKeysWithValues: noeuds.map { ($0.id, $0.reglages) })
            profilVu = s.profilActif
        }
        guard profilVu == s.profilActif, !reglagesVus.isEmpty else { return }
        let changes = noeuds.filter { n in reglagesVus[n.id].map { $0 != n.reglages } ?? false }
        guard !changes.isEmpty else { return }
        publier("blocks.changed", ["blocks": .liste(changes.map { n in
            var b = CommandesPilotage.bloc(n)
            if case .objet(var o) = b { o["settings"] = JSON.depuis(n.reglages); b = .objet(o) }
            return b
        })])
    }

    /// Tant qu'un client suit un événement : regarde l'état 10 fois par
    /// seconde et ne publie que ce qui a changé.
    private func lancerVeille() {
        guard veille == nil else { return }
        veille = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.periode)
                guard let self else { return }
                let suivis = self.clients.values.filter { !$0.abonnements.isEmpty }
                if suivis.isEmpty { self.veille = nil; return }
                if suivis.contains(where: { $0.suit("blocks.changed") }) { self.publierBlocsChanges() }
                for e in ["session.state", "profiles.changed", "recorders.state"] where suivis.contains(where: { $0.suit(e) }) {
                    guard let d = self.etatCourant(e) else { continue }
                    let t = d.chaine
                    if self.derniers[e] != t { self.derniers[e] = t; self.publier(e, d) }
                }
                let s = Session.shared
                if s.enMarche, suivis.contains(where: { $0.suit("levels") }) {
                    let (g, d) = s.niveauProfil(s.profilActif)
                    self.publier("levels", ["left": .nombre(CommandesPilotage.dB(g)), "right": .nombre(CommandesPilotage.dB(d))])
                }
            }
        }
    }
}

/// Une connexion WebSocket ouverte.
@MainActor final class ClientPilotage {
    let connexion: NWConnection
    var abonnements: Set<String> = []
    var surMessage: ((Data) -> Void)?
    var surFin: (() -> Void)?
    private var fini = false

    init(connexion: NWConnection) { self.connexion = connexion }

    func suit(_ evenement: String) -> Bool {
        abonnements.contains { CommandesPilotage.correspond($0, evenement) }
    }

    func ouvrir() {
        connexion.stateUpdateHandler = { [weak self] e in
            MainActor.assumeIsolated {
                switch e {
                case .failed, .cancelled: self?.terminer()
                default: break
                }
            }
        }
        connexion.start(queue: .main)
        recevoir()
    }

    private func recevoir() {
        connexion.receiveMessage { [weak self] donnees, contexte, _, erreur in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let erreur {
                    Journal.shared.log("Pilotage : lecture interrompue (\(erreur.localizedDescription))")
                    self.terminer(); return
                }
                let meta = contexte?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
                if meta?.opcode == .close { self.terminer(); return }
                if let donnees, !donnees.isEmpty, meta?.opcode == .text || meta?.opcode == .binary { self.surMessage?(donnees) }
                self.recevoir()
            }
        }
    }

    func envoyer(_ m: JSON) {
        guard !fini, let d = m.chaine.data(using: .utf8) else { return }
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let contexte = NWConnection.ContentContext(identifier: "message", metadata: [meta])
        connexion.send(content: d, contentContext: contexte, isComplete: true, completion: .contentProcessed { _ in })
    }

    func fermer() {
        fini = true
        connexion.cancel()
    }

    private func terminer() {
        guard !fini else { return }
        fini = true
        connexion.cancel()
        surFin?()
    }
}
