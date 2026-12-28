//
//  CaptureProcessus.swift
//  Eko
//
//  Capter le son d'une application, ou de tout le Mac, sans carte virtuelle :
//  une « prise » Core Audio (process tap, macOS 14.4 et plus) sur les
//  processus voulus, lue à travers un appareil agrégé privé. macOS demande
//  l'autorisation « Enregistrement audio » et allume le rond violet.
//

import AppKit
import AudioToolbox
import CoreAudio
import Synchronization

/// Un processus qui a ouvert le son, vu par Core Audio.
nonisolated struct ProcessusAudio: Sendable {
    let objet: AudioObjectID
    let pid: pid_t
    let bundle: String
    let joue: Bool
    /// Nom du programme (systemsoundserverd, say…) : certains processus du
    /// système n'ont pas d'identifiant de bundle.
    var nom: String {
        var b = [CChar](repeating: 0, count: 256)
        return proc_name(pid, &b, UInt32(b.count)) > 0 ? String(cString: b) : ""
    }
}

/// Sources spéciales (29/10), comme dans Audio Hijack : les sons que le
/// système joue lui-même, hors de toute app. Chacune est un groupe de
/// processus, reconnus par bundle ou par nom de programme. Choisies dans le
/// module Application, comme une app.
enum SourceSpeciale: String, CaseIterable, Identifiable {
    case effetsSonores = "enki.special.effets"
    case notifications = "enki.special.notifications"
    case contenuEnonce = "enki.special.parole"
    case siri = "enki.special.siri"
    case voiceOver = "enki.special.voiceover"
    case sonsArrierePlan = "enki.special.arriereplan"
    case airPlay = "enki.special.airplay"

    var id: String { rawValue }

    var nom: String {
        switch self {
        case .effetsSonores: L("Sound Effects (alerts)", "Effets sonores (alertes)")
        case .notifications: L("Notification Center", "Centre de notifications")
        case .contenuEnonce: L("Spoken Content", "Contenu énoncé")
        case .siri: "Siri"
        case .voiceOver: "VoiceOver"
        case .sonsArrierePlan: L("Background Sounds", "Sons d'arrière-plan")
        case .airPlay: L("AirPlay Receiver", "Récepteur AirPlay")
        }
    }

    /// Bundles (et leurs auxiliaires) et noms de programme du groupe. Vus
    /// dans la liste des processus audio du Mac d'Emm le 29/10 :
    /// « systemsoundserverd » (bundle sans préfixe, nom de programme
    /// illisible), com.apple.PowerChime (son du chargeur),
    /// com.apple.assistantd (Siri), com.apple.accessibility.heard (sons
    /// d'arrière-plan), et say capté par « Contenu énoncé » (test). Pas
    /// encore vus, faute d'avoir joué : Centre de notifications, VoiceOver,
    /// récepteur AirPlay (identifiants de macOS, à confirmer au journal).
    nonisolated private var reperes: (bundles: [String], noms: [String]) {
        switch self {
        case .effetsSonores: (["systemsoundserverd", "com.apple.systemsoundserverd", "com.apple.PowerChime"], ["systemsoundserverd", "PowerChime"])
        case .notifications: (["com.apple.notificationcenterui", "com.apple.UserNotificationCenter"], ["NotificationCenter", "usernoted"])
        case .contenuEnonce: (["com.apple.speech.speechsynthesisd", "com.apple.SpeechSynthesisServerXPC", "com.apple.speech.synthesisserver"],
                              ["speechsynthesisd", "say", "SpeechSynthesisServerXPC"])
        case .siri: (["com.apple.siri", "com.apple.Siri", "com.apple.SiriNCService", "com.apple.assistantd"], ["Siri", "SiriNCService", "assistantd", "siriactionsd"])
        case .voiceOver: (["com.apple.VoiceOver"], ["VoiceOver"])
        case .sonsArrierePlan: (["com.apple.accessibility.heard"], ["heard"])
        case .airPlay: (["com.apple.AirPlayXPCHelper", "com.apple.airplay.receiver"], ["AirPlayXPCHelper", "AirPlayReceiver"])
        }
    }

    nonisolated func correspond(_ p: ProcessusAudio) -> Bool {
        let r = reperes
        return r.bundles.contains { p.bundle == $0 || p.bundle.hasPrefix($0 + ".") } || (!p.nom.isEmpty && r.noms.contains(p.nom))
    }

    nonisolated static func depuis(_ valeur: String) -> SourceSpeciale? { SourceSpeciale(rawValue: valeur) }
}

enum Processus {
    nonisolated private static func adresse(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// Tous les processus qui ont ouvert le son depuis leur lancement.
    nonisolated static func tous() -> [ProcessusAudio] {
        var a = adresse(kAudioHardwarePropertyProcessObjectList)
        var taille: UInt32 = 0
        let systeme = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systeme, &a, 0, nil, &taille) == noErr, taille > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(taille) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(systeme, &a, 0, nil, &taille, &ids) == noErr else { return [] }
        return ids.map { id in
            var pid: pid_t = -1
            var t = UInt32(MemoryLayout<pid_t>.size)
            var ap = adresse(kAudioProcessPropertyPID)
            AudioObjectGetPropertyData(id, &ap, 0, nil, &t, &pid)
            var nom: Unmanaged<CFString>?
            var tn = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var ab = adresse(kAudioProcessPropertyBundleID)
            let bundle = AudioObjectGetPropertyData(id, &ab, 0, nil, &tn, &nom) == noErr ? (nom?.takeRetainedValue() as String? ?? "") : ""
            var joue: UInt32 = 0
            var tj = UInt32(MemoryLayout<UInt32>.size)
            var aj = adresse(kAudioProcessPropertyIsRunningOutput)
            AudioObjectGetPropertyData(id, &aj, 0, nil, &tj, &joue)
            return ProcessusAudio(objet: id, pid: pid, bundle: bundle, joue: joue != 0)
        }
    }

    /// Cartes de sortie qu'un processus utilise en ce moment.
    nonisolated static func cartesSortie(_ objet: AudioObjectID) -> [AudioDeviceID] {
        var a = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyDevices, mScope: kAudioObjectPropertyScopeOutput,
                                           mElement: kAudioObjectPropertyElementMain)
        var taille: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(objet, &a, 0, nil, &taille) == noErr, taille > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(taille) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(objet, &a, 0, nil, &taille, &ids) == noErr else { return [] }
        return ids
    }

    /// « Brave → MacBook Pro Speakers ; Music → Eko » : les apps qui
    /// jouent du son et vers quelle carte, pour le journal. Hors du fil
    /// principal : 52 à 69 ms le 30/10 (une question à Core Audio par
    /// processus), un arrêt de l'interface toutes les 5 s.
    nonisolated static func quiJoueOu() -> String {
        let moi = ProcessInfo.processInfo.processIdentifier
        let lignes = tous().filter { $0.joue && $0.pid != moi }.map { p in
            let nom = p.bundle.isEmpty ? "pid \(p.pid)" : p.bundle
            let cartes = cartesSortie(p.objet).map(Peripheriques.nom)
            return nom + " → " + (cartes.isEmpty ? "?" : cartes.joined(separator: ", "))
        }
        return lignes.isEmpty ? "aucune app ne joue de son" : lignes.joined(separator: " ; ")
    }

    /// L'objet Core Audio d'un processus, à partir de son PID.
    nonisolated static func objet(pid: pid_t) -> AudioObjectID? {
        var a = adresse(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var p = pid
        var id: AudioObjectID = 0
        var t = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<pid_t>.size), &p, &t, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    /// Les processus d'une app : elle-même et ses auxiliaires, dont le
    /// bundle commence pareil (com.google.Chrome.helper pour Chrome). Le son
    /// de Safari sort du processus GPU de WebKit, compté avec Safari.
    nonisolated static func pour(bundle: String) -> [ProcessusAudio] {
        if let s = SourceSpeciale.depuis(bundle) { return tous().filter { s.correspond($0) } }
        return tous().filter { p in
            p.bundle == bundle || p.bundle.hasPrefix(bundle + ".")
                || (bundle == "com.apple.Safari" && p.bundle == "com.apple.WebKit.GPU")
        }
    }
}

/// Apps ouvertes, pour le menu du module Application.
struct AppOuverte: Hashable {
    let bundle: String
    let nom: String
}

enum AppsOuvertes {
    /// Les apps avec une fenêtre (pas les services d'arrière-plan), celles qui
    /// jouent du son d'abord.
    static func liste() -> [(app: AppOuverte, joue: Bool)] {
        let sonores = Set(Processus.tous().filter(\.joue).map(\.bundle))
        let moi = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != moi }
            .map { a -> (AppOuverte, Bool) in
                let b = a.bundleIdentifier!
                let joue = sonores.contains { $0 == b || $0.hasPrefix(b + ".") || (b == "com.apple.Safari" && $0 == "com.apple.WebKit.GPU") }
                return (AppOuverte(bundle: b, nom: a.localizedName ?? b), joue)
            }
            .sorted { a, b in a.1 != b.1 ? a.1 : a.0.nom.localizedStandardCompare(b.0.nom) == .orderedAscending }
    }
}

/// Une prise posée sur des processus, et l'appareil agrégé qui la lit.
/// Hors du fil principal possible (30/10) : la création de la prise et de
/// l'agrégat prend 76 ms (une app, 3 processus), le moteur la fait à côté.
nonisolated final class CaptureProcessus: @unchecked Sendable {
    let appareil: AudioDeviceID
    /// Processus captés au départ, pour savoir s'il faut recommencer quand
    /// l'app ouvre un nouveau processus audio.
    let objets: Set<AudioObjectID>
    private var prise: AudioObjectID = kAudioObjectUnknown

    /// - Parameters:
    ///   - bundle: l'app à capter ; nil pour tout le Mac, sauf Eko.
    ///   - couper: l'app (ou le Mac) n'est plus entendue directement, seul
    ///     le son passé par Eko sort. Sinon on entendrait les deux.
    init(bundle: String?, exclues: [String] = [], couper: Bool) throws {
        let description: CATapDescription
        if let bundle {
            let ids = Processus.pour(bundle: bundle).map(\.objet)
            objets = Set(ids)
            description = CATapDescription(stereoMixdownOfProcesses: ids)
        } else {
            // Tout le Mac, sauf nous : sans cette exception, le son qu'Eko
            // joue serait capté à nouveau et tournerait en boucle.
            let moi = Processus.objet(pid: ProcessInfo.processInfo.processIdentifier).map { [$0] } ?? []
            // Plus les apps exclues par l'utilisateur, avec leurs auxiliaires.
            let autres = exclues.flatMap { Processus.pour(bundle: $0).map(\.objet) }
            objets = Set(autres)
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: moi + autres)
        }
        description.name = "Eko"
        description.isPrivate = true
        description.muteBehavior = couper ? .mutedWhenTapped : .unmuted
        var p: AudioObjectID = kAudioObjectUnknown
        try verifier(AudioHardwareCreateProcessTap(description, &p), "création de la prise sur le processus")
        prise = p

        // Appareil agrégé privé : la prise comme entrée, la sortie du Mac comme
        // horloge de référence (montage recommandé par Apple pour les prises).
        // Une horloge sans entrée (29/10) : quand la sortie du Mac était la
        // carte Eko, ses 2 canaux d'entrée passaient avant ceux de la
        // prise (agrégat à 4 canaux) et Eko lisait ceux-là : silence, plus
        // un reste de son au démarrage (crête -11 dB à 14 h 26 m 32 s).
        let parDefaut = Peripheriques.sortieParDefaut()
        let horloge = Peripheriques.canaux(parDefaut, sortie: false) == 0 ? parDefaut
            : (Peripheriques.tous().first { Peripheriques.canaux($0, sortie: true) > 0 && Peripheriques.canaux($0, sortie: false) == 0 } ?? parDefaut)
        let sortie = Peripheriques.uid(horloge)
        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Eko Capture",
            kAudioAggregateDeviceUIDKey: "EnkiCapture-" + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: sortie,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: sortie]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var agregat: AudioObjectID = kAudioObjectUnknown
        let statut = AudioHardwareCreateAggregateDevice(config as CFDictionary, &agregat)
        guard statut == noErr else {
            AudioHardwareDestroyProcessTap(p)
            throw ErreurAudio(etape: "création de l'appareil de capture", statut: statut)
        }
        appareil = agregat
    }

    func detruire() {
        AudioHardwareDestroyAggregateDevice(appareil)
        if prise != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(prise) }
        prise = kAudioObjectUnknown
    }
}

/// Lecture directe d'un appareil par une IOProc, sans AUHAL. Pour l'agrégat
/// d'une prise, AUHAL refusait chaque rendu (code -10863, « impossible dans
/// ce contexte », 170 refus en 2 s le 25/10) ; l'IOProc lit les tampons de
/// la prise tels quels. Accepte un tampon entrelacé ou un tampon par canal.
nonisolated final class LecteurAppareil: @unchecked Sendable {
    private let appareil: AudioDeviceID
    private var proc: AudioDeviceIOProcID?
    private let consommateur: (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, Int) -> Void
    private let g = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
    private let d = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
    let tampons = Atomic<Int>(0)

    init(appareil: AudioDeviceID, consommateur: @escaping (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, Int) -> Void) {
        self.appareil = appareil
        self.consommateur = consommateur
        g.initialize(repeating: 0, count: imagesMaxParTampon)
        d.initialize(repeating: 0, count: imagesMaxParTampon)
    }
    deinit { g.deallocate(); d.deallocate() }

    func demarrer() throws {
        var id: AudioDeviceIOProcID?
        try verifier(AudioDeviceCreateIOProcIDWithBlock(&id, appareil, nil) { [unowned self] _, entree, _, _, _ in
            self.lire(entree)
        }, "IOProc de capture")
        proc = id
        try verifier(AudioDeviceStart(appareil, id), "démarrage de la capture")
    }

    func arreter() {
        guard let p = proc else { return }
        AudioDeviceStop(appareil, p)
        AudioDeviceDestroyIOProcID(appareil, p)
        proc = nil
    }

    /// La prise est toujours la dernière entrée de l'agrégat (après les
    /// entrées de la carte d'horloge, s'il y en a) : on lit les deux
    /// derniers canaux, pas les deux premiers (29/10).
    private func lire(_ entree: UnsafePointer<AudioBufferList>) {
        let liste = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: entree))
        guard let dernier = liste.last, let pd = dernier.mData?.assumingMemoryBound(to: Float.self) else { return }
        _ = tampons.add(1, ordering: .relaxed)
        let canaux = max(1, Int(dernier.mNumberChannels))
        let images = Int(dernier.mDataByteSize) / 4 / canaux
        // Tampons d'un canal chacun : les deux derniers tampons.
        let pg = canaux == 1 && liste.count > 1 ? (liste[liste.count - 2].mData?.assumingMemoryBound(to: Float.self) ?? pd) : pd
        var fait = 0
        while fait < images {
            let n = min(imagesMaxParTampon, images - fait)
            if canaux >= 2 {
                // Un tampon entrelacé : ses deux derniers canaux.
                for i in 0..<n { g[i] = pd[(fait + i) * canaux + canaux - 2]; d[i] = pd[(fait + i) * canaux + canaux - 1] }
            } else {
                g.update(from: pg + fait, count: n)
                d.update(from: pd + fait, count: n)
            }
            consommateur(g, d, n)
            fait += n
        }
    }
}
