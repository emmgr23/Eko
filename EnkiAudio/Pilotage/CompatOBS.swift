//
//  CompatOBS.swift
//  Eko
//
//  Compatibilité avec le protocole d'OBS (obs-websocket 5, 14/11, point 4) :
//  les touches « OBS Studio » du Stream Deck, Touch Portal, les applis de
//  téléphone faites pour OBS pilotent Eko sans rien installer. Eko se
//  présente sur le port d'OBS, 4455, en local seulement.
//
//  Correspondances :
//  - scènes = profils d'Eko (changer de scène ouvre le profil) ;
//  - entrées = blocs Volume du profil ouvert (couper, régler le volume) ;
//  - streaming et enregistrement = la session du profil ouvert ;
//  - pause d'enregistrement = pause des blocs Enregistreur.
//  Une requête inconnue reçoit le code 204 d'obs-websocket, comme OBS.
//

import Foundation
import Network

@MainActor @Observable
final class CompatOBS {
    static let shared = CompatOBS()
    /// Port d'obs-websocket 5 par défaut : celui que les applis visent.
    static let port: UInt16 = 4455
    /// Version annoncée : la 5.5 d'obs-websocket, livrée avec OBS 31.
    static let versionWS = "5.5.0"

    private(set) var actif = false
    private(set) var erreur: String?
    private(set) var nombreClients = 0
    @ObservationIgnored private var ecoute: NWListener?
    @ObservationIgnored private var clients: [ObjectIdentifier: ClientPilotage] = [:]
    @ObservationIgnored private var identifies: Set<ObjectIdentifier> = []
    @ObservationIgnored private var veille: Task<Void, Never>?
    @ObservationIgnored private var dernierEtat: (profil: String, marche: Bool, muets: [UUID: Bool])?
    @ObservationIgnored private var essaisPort = 0

    func demarrer() {
        guard ecoute == nil else { return }
        let parametres = NWParameters.tcp
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = ServeurPilotage.tailleMax
        // Les clients d'OBS demandent le sous-protocole « obswebsocket.json ».
        ws.setClientRequestHandler(.main) { protocoles, _ in
            .init(status: .accept, subprotocol: protocoles.contains("obswebsocket.json") ? "obswebsocket.json" : nil)
        }
        parametres.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        parametres.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: Self.port)!)
        parametres.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: parametres)
            l.newConnectionHandler = { c in MainActor.assumeIsolated { CompatOBS.shared.accueillir(c) } }
            l.stateUpdateHandler = { e in MainActor.assumeIsolated { CompatOBS.shared.etat(e) } }
            l.start(queue: .main)
            ecoute = l
        } catch {
            erreur = error.localizedDescription
            Journal.shared.log("Compatibilité OBS : port \(Self.port) impossible à ouvrir (\(error.localizedDescription))")
        }
    }

    func arreter() {
        for c in clients.values { c.fermer() }
        clients = [:]; identifies = []; nombreClients = 0
        ecoute?.cancel(); ecoute = nil
        veille?.cancel(); veille = nil
        actif = false
    }

    private func etat(_ e: NWListener.State) {
        switch e {
        case .ready:
            actif = true; erreur = nil; essaisPort = 0
            Journal.shared.log("Compatibilité OBS : à l'écoute sur ws://127.0.0.1:\(Self.port) (obs-websocket \(Self.versionWS))")
        case .failed(let err):
            actif = false
            ecoute?.cancel(); ecoute = nil
            // OBS lui-même ouvert tient le port : on le dit, sans insister
            // au-delà de 15 essais (30 s), comme pour le pilotage.
            if case .posix(let code) = err, code == .EADDRINUSE {
                erreur = L("Port 4455 is used by OBS or another app.", "Le port 4455 est pris par OBS ou une autre app.")
                if essaisPort < 15 {
                    essaisPort += 1
                    if essaisPort == 1 { Journal.shared.log("Compatibilité OBS : port 4455 occupé (OBS ouvert ?), nouvel essai toutes les 2 s") }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { CompatOBS.shared.demarrer() }
                }
            } else {
                erreur = err.localizedDescription
                Journal.shared.log("Compatibilité OBS : échec (\(err.localizedDescription))")
            }
        case .cancelled: actif = false
        default: break
        }
    }

    // MARK: Clients

    private func accueillir(_ c: NWConnection) {
        let client = ClientPilotage(connexion: c)
        let id = ObjectIdentifier(client)
        clients[id] = client
        nombreClients = clients.count
        client.surFin = { [weak self] in
            self?.clients[id] = nil; self?.identifies.remove(id)
            self?.nombreClients = self?.clients.count ?? 0
            Journal.shared.log("Compatibilité OBS : client parti")
        }
        client.surMessage = { [weak self, weak client] d in
            guard let self, let client, let r = self.traiter(d, client: client) else { return }
            client.envoyer(r)
        }
        client.ouvrir()
        // Hello (op 0), sans mot de passe : le serveur n'écoute que sur le Mac.
        client.envoyer(["op": 0, "d": ["obsWebSocketVersion": .texte(Self.versionWS), "rpcVersion": 1]])
        Journal.shared.log("Compatibilité OBS : client connecté")
        lancerVeille()
    }

    /// Un message reçu ; la réponse à envoyer, s'il y en a une.
    func traiter(_ d: Data, client: ClientPilotage?) -> JSON? {
        guard let m = JSON.lire(d), let op = m["op"]?.nombre else { return nil }
        let corps = m["d"] ?? [:]
        switch Int(op) {
        case 1: // Identify
            if let client { identifies.insert(ObjectIdentifier(client)) }
            return ["op": 2, "d": ["negotiatedRpcVersion": 1]]
        case 3: // Reidentify
            return ["op": 2, "d": ["negotiatedRpcVersion": 1]]
        case 6: // Request
            return ["op": 7, "d": repondre(corps)]
        case 8: // RequestBatch
            let liste = corps["requests"]?.liste ?? []
            return ["op": 9, "d": ["requestId": corps["requestId"] ?? .nul, "results": .liste(liste.map(repondre))]]
        default:
            return nil
        }
    }

    private func repondre(_ r: JSON) -> JSON {
        let type = r["requestType"]?.texte ?? ""
        let donnees = r["requestData"] ?? [:]
        var reponse: JSON = ["requestType": .texte(type), "requestId": r["requestId"] ?? .nul]
        func poser(_ ok: Bool, _ code: Int, _ commentaire: String? = nil, _ resultat: JSON? = nil) {
            if case .objet(var o) = reponse {
                var statut: [String: JSON] = ["result": .bool(ok), "code": .nombre(Double(code))]
                if let commentaire { statut["comment"] = .texte(commentaire) }
                o["requestStatus"] = .objet(statut)
                if let resultat { o["responseData"] = resultat }
                reponse = .objet(o)
            }
        }
        do {
            if let resultat = try executer(type, donnees) { poser(true, 100, nil, resultat) } else { poser(true, 100) }
        } catch let e as ErreurOBS {
            poser(false, e.code, e.message)
        } catch {
            poser(false, 702, error.localizedDescription)
        }
        return reponse
    }

    struct ErreurOBS: Error { let code: Int; let message: String }

    /// Requêtes reconnues, dans le vocabulaire d'OBS.
    static let requetes = ["GetVersion", "GetStats", "GetSceneList", "GetCurrentProgramScene", "SetCurrentProgramScene",
                           "GetInputList", "GetInputMute", "SetInputMute", "ToggleInputMute", "GetInputVolume", "SetInputVolume",
                           "GetStreamStatus", "StartStream", "StopStream", "ToggleStream",
                           "GetRecordStatus", "StartRecord", "StopRecord", "ToggleRecord", "PauseRecord", "ResumeRecord", "ToggleRecordPause",
                           "GetSceneItemList", "GetSpecialInputs", "GetProfileList", "GetCurrentProfile", "GetSceneCollectionList", "GetHotkeyList",
                           "GetStudioModeEnabled", "GetVirtualCamStatus", "GetReplayBufferStatus"]

    private func executer(_ type: String, _ p: JSON) throws -> JSON? {
        let s = Session.shared
        func scene(_ nom: String) -> JSON { ["sceneName": .texte(nom), "sceneUuid": .texte(Self.uuid(nom))] }
        func etatSortie() -> JSON {
            ["outputActive": .bool(s.enMarche), "outputReconnecting": false, "outputTimecode": "00:00:00.000",
             "outputDuration": 0, "outputCongestion": 0, "outputBytes": 0, "outputSkippedFrames": 0, "outputTotalFrames": 0]
        }
        switch type {
        case "GetVersion":
            return ["obsVersion": "31.0.0", "obsWebSocketVersion": .texte(Self.versionWS), "rpcVersion": 1,
                    "availableRequests": .liste(Self.requetes.map { .texte($0) }), "supportedImageFormats": .liste([]),
                    "platform": "macos", "platformDescription": "Eko"]
        case "GetStats":
            return ["cpuUsage": 0, "memoryUsage": 0, "availableDiskSpace": 0, "activeFps": 0, "averageFrameRenderTime": 0,
                    "renderSkippedFrames": 0, "renderTotalFrames": 0, "outputSkippedFrames": 0, "outputTotalFrames": 0,
                    "webSocketSessionIncomingMessages": 0, "webSocketSessionOutgoingMessages": 0]
        case "GetSceneList":
            // OBS liste ses scènes du bas vers le haut : index 0 = la dernière.
            let profils = s.profils
            return ["currentProgramSceneName": .texte(s.profilActif), "currentProgramSceneUuid": .texte(Self.uuid(s.profilActif)),
                    "currentPreviewSceneName": .nul, "currentPreviewSceneUuid": .nul,
                    "scenes": .liste(profils.reversed().enumerated().map { i, nom in
                        ["sceneIndex": .nombre(Double(i)), "sceneName": .texte(nom), "sceneUuid": .texte(Self.uuid(nom))] })]
        case "GetCurrentProgramScene":
            var r = scene(s.profilActif)
            if case .objet(var o) = r { o["currentProgramSceneName"] = .texte(s.profilActif); o["currentProgramSceneUuid"] = .texte(Self.uuid(s.profilActif)); r = .objet(o) }
            return r
        case "SetCurrentProgramScene":
            let nom = try profil(p)
            if nom != s.profilActif { s.choisirProfil(nom) }
            return nil
        case "GetInputList":
            return ["inputs": .liste(entrees().map { n in
                ["inputName": .texte(n.nom), "inputUuid": .texte(n.id.uuidString.lowercased()), "inputKind": "enki_volume",
                 "unversionedInputKind": "enki_volume"] })]
        case "GetInputMute":
            return ["inputMuted": .bool(try entree(p).reglages.muet)]
        case "SetInputMute":
            guard let v = p["inputMuted"]?.bool else { throw ErreurOBS(code: 300, message: "inputMuted manquant") }
            let n = try entree(p)
            s.modifier(n.id) { $0.muet = v }
            return nil
        case "ToggleInputMute":
            let n = try entree(p)
            let v = !n.reglages.muet
            s.modifier(n.id) { $0.muet = v }
            return ["inputMuted": .bool(v)]
        case "GetInputVolume":
            let db = try entree(p).reglages.gainDB
            return ["inputVolumeDb": .nombre(db), "inputVolumeMul": .nombre(pow(10, db / 20))]
        case "SetInputVolume":
            let n = try entree(p)
            // OBS : de -100 à +26 dB ; le bloc Volume va de -60 à +24 dB.
            let db: Double
            if let d = p["inputVolumeDb"]?.nombre { db = d }
            else if let m = p["inputVolumeMul"]?.nombre { db = m > 0 ? 20 * log10(m) : -60 }
            else { throw ErreurOBS(code: 300, message: "inputVolumeDb ou inputVolumeMul manquant") }
            s.modifier(n.id) { $0.gainDB = min(24, max(-60, db)) }
            return nil
        case "GetStreamStatus":
            return etatSortie()
        case "StartStream", "StartRecord":
            guard !s.enMarche else { throw ErreurOBS(code: 500, message: "Déjà en marche") }
            s.demarrer(); return nil
        case "StopStream", "StopRecord":
            guard s.enMarche else { throw ErreurOBS(code: 501, message: "Déjà arrêté") }
            s.arreter(); return nil
        case "ToggleStream", "ToggleRecord":
            let avant = s.enMarche
            s.basculer()
            return ["outputActive": .bool(!avant)]
        case "GetRecordStatus":
            let (actifs, enPause) = s.etatEnregistreurs()
            return ["outputActive": .bool(s.enMarche && actifs > 0), "outputPaused": .bool(enPause > 0 && enPause == actifs),
                    "outputTimecode": "00:00:00.000", "outputDuration": 0, "outputBytes": 0]
        case "PauseRecord", "ResumeRecord", "ToggleRecordPause":
            guard let c = ServeurPilotage.shared.commandes["recorders.pause"] else { return nil }
            let params: JSON = type == "ToggleRecordPause" ? [:] : ["paused": .bool(type == "PauseRecord")]
            _ = try c.executer(params)
            return nil
        case "GetSceneItemList":
            return ["sceneItems": .liste([])]
        case "GetSpecialInputs":
            return ["desktop1": .nul, "desktop2": .nul, "mic1": .nul, "mic2": .nul, "mic3": .nul, "mic4": .nul]
        case "GetProfileList":
            return ["currentProfileName": .texte(s.profilActif), "profiles": .liste(s.profils.map { .texte($0) })]
        case "GetCurrentProfile":
            return ["currentProfileName": .texte(s.profilActif)]
        case "GetSceneCollectionList":
            return ["currentSceneCollectionName": "Eko", "sceneCollections": .liste(["Eko"])]
        case "GetHotkeyList":
            return ["hotkeys": .liste([])]
        case "GetStudioModeEnabled":
            return ["studioModeEnabled": false]
        case "GetVirtualCamStatus", "GetReplayBufferStatus":
            return ["outputActive": false]
        default:
            throw ErreurOBS(code: 204, message: "Requête « \(type) » inconnue d'Eko")
        }
    }

    /// Identifiant stable d'un profil, comme les UUID de scène d'OBS.
    static func uuid(_ nom: String) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for o in nom.utf8 { h = (h ^ UInt64(o)) &* 0x100_0000_01b3 }
        let x = String(format: "%016llx", h)
        return "\(x.prefix(8))-\(x.dropFirst(8).prefix(4))-4\(x.dropFirst(13).prefix(3))-8\(x.suffix(3))-\(x.prefix(12))"
    }

    private func profil(_ p: JSON) throws -> String {
        let s = Session.shared
        if let nom = p["sceneName"]?.texte, let t = s.profils.first(where: { $0.caseInsensitiveCompare(nom) == .orderedSame }) { return t }
        if let u = p["sceneUuid"]?.texte, let t = s.profils.first(where: { Self.uuid($0) == u }) { return t }
        throw ErreurOBS(code: 600, message: "Scène (profil) introuvable")
    }

    private func entrees() -> [Noeud] { Session.shared.graphe.noeuds.filter { $0.type == .volume } }

    private func entree(_ p: JSON) throws -> Noeud {
        let liste = entrees()
        if let u = p["inputUuid"]?.texte, let n = liste.first(where: { $0.id.uuidString.caseInsensitiveCompare(u) == .orderedSame }) { return n }
        if let nom = p["inputName"]?.texte, let n = liste.first(where: { $0.nom.caseInsensitiveCompare(nom) == .orderedSame }) { return n }
        throw ErreurOBS(code: 600, message: "Entrée introuvable (les entrées sont les blocs Volume du profil ouvert)")
    }

    // MARK: Événements (op 5)

    /// 4 fois par seconde : scène, session et coupures changées sont
    /// annoncées, pour qu'une touche du Stream Deck suive l'état d'Eko.
    private func lancerVeille() {
        guard veille == nil else { return }
        veille = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                self?.publier()
            }
        }
    }

    private func publier() {
        guard !identifies.isEmpty else { return }
        let s = Session.shared
        let muets = Dictionary(uniqueKeysWithValues: entrees().map { ($0.id, $0.reglages.muet) })
        defer { dernierEtat = (s.profilActif, s.enMarche, muets) }
        guard let avant = dernierEtat else { return }
        var evenements: [(String, Int, JSON)] = []
        // Intentions d'obs-websocket : Scenes 1 << 2, Outputs 1 << 6, Inputs 1 << 3.
        if avant.profil != s.profilActif {
            evenements.append(("CurrentProgramSceneChanged", 1 << 2, ["sceneName": .texte(s.profilActif), "sceneUuid": .texte(Self.uuid(s.profilActif))]))
        }
        if avant.marche != s.enMarche {
            for t in ["StreamStateChanged", "RecordStateChanged"] {
                evenements.append((t, 1 << 6, ["outputActive": .bool(s.enMarche), "outputState": .texte(s.enMarche ? "OBS_WEBSOCKET_OUTPUT_STARTED" : "OBS_WEBSOCKET_OUTPUT_STOPPED")]))
            }
        }
        for n in entrees() where avant.muets[n.id] != nil && avant.muets[n.id] != n.reglages.muet {
            evenements.append(("InputMuteStateChanged", 1 << 3, ["inputName": .texte(n.nom), "inputUuid": .texte(n.id.uuidString.lowercased()), "inputMuted": .bool(n.reglages.muet)]))
        }
        for (type, intention, donnees) in evenements {
            let m: JSON = ["op": 5, "d": ["eventType": .texte(type), "eventIntent": .nombre(Double(intention)), "eventData": donnees]]
            for (id, c) in clients where identifies.contains(id) { c.envoyer(m) }
        }
    }
}
