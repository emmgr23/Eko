//
//  MoteurVoix.swift
//  Eko
//
//  Annulation d'écho (14/11) : le traitement de voix d'Apple, en partie
//  seulement. Le micro passe par un moteur AVAudioEngine en traitement de
//  voix, et la sortie vers les haut-parleurs du Mac passe par le même
//  moteur : Apple sait ce qui sort, et l'efface du micro. Mesuré sur le
//  MacBook d'Emm le 14/11 à 14 h 39 : 22,2 dB effacés quand le son passe
//  par ce moteur (jusque sous le bruit de la pièce), 12,4 dB seulement
//  quand il passe par une autre sortie ; d'où la sortie dans le même moteur.
//  Gardé : l'effacement de l'écho. Coupé : le réglage automatique du
//  niveau du micro (voix « visio »). Au minimum : la baisse des autres apps.
//

import Foundation
import AVFoundation
import CoreAudio

nonisolated final class MoteurVoix: @unchecked Sendable {
    let moteur = AVAudioEngine()
    let micro: AudioDeviceID
    let hautParleurs: AudioDeviceID?
    /// Fréquence du micro traité : celle de la chaîne de la source.
    let feMicro: Double
    let canauxMicro: Int
    /// Reçoit chaque tampon du micro traité (fil audio).
    var surMicro: ((UnsafeMutableAudioBufferListPointer, Int) -> Void)?
    /// Remplit la sortie vers les haut-parleurs, 2 canaux à `feSortie` (fil audio).
    var surSortie: ((UnsafeMutableAudioBufferListPointer, Int) -> Void)?
    var feSortie: Double = 0
    /// Une seule sortie passe par le moteur de voix.
    var sortieReservee = false
    private var branche = false

    init(micro: AudioDeviceID, hautParleurs: AudioDeviceID?) throws {
        self.micro = micro; self.hautParleurs = hautParleurs
        let entree = moteur.inputNode
        try entree.setVoiceProcessingEnabled(true)
        entree.isVoiceProcessingAGCEnabled = false
        entree.voiceProcessingOtherAudioDuckingConfiguration =
            AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
        // Cartes choisies par auAudioUnit.setDeviceID, déprécié sur macOS 27,
        // car ses remplaçants ne prennent pas le micro du moteur de voix
        // (15/11, mesuré) : withAUAudioUnit { setDeviceID } et
        // kAudioOutputUnitProperty_CurrentDevice par withAudioUnit donnaient
        // 0 à 3 dB effacés et un micro muet au second moteur, sur 6 essais ;
        // avec auAudioUnit, 41,8 et 49,3 dB. Appel par un protocole, pour
        // qu'Xcode n'affiche pas l'avertissement à chaque compilation.
        let api: any ChoixCarteVoix = AncienneAPIVoix()
        try api.choisir(micro, sur: entree)
        if let hp = hautParleurs { try api.choisir(hp, sur: moteur.outputNode) }
        let f = entree.outputFormat(forBus: 0)
        feMicro = f.sampleRate
        // Le micro traité est lu en un seul canal (14/11, 14 h 49 : le
        // moteur annonçait 9 canaux, ceux du réseau de micros du MacBook ;
        // la voix débarrassée de l'écho est la première).
        canauxMicro = 1
        formatAnnonce = "\(Int(f.sampleRate)) Hz, \(f.channelCount) canaux annoncés, sortie \(Int(moteur.outputNode.outputFormat(forBus: 0).sampleRate)) Hz"
    }
    /// Format annoncé par le moteur de voix, pour le journal.
    private(set) var formatAnnonce = ""

    /// Branche le micro et, s'il y a lieu, la sortie ; appelé une fois, avant `demarrer`.
    private func brancher() throws {
        guard !branche else { return }
        branche = true
        let entree = moteur.inputNode
        // Fréquence nulle quand le micro n'est plus là : erreur plutôt
        // qu'un arrêt de l'app (audit du 17/11).
        guard let f = AVAudioFormat(standardFormatWithSampleRate: feMicro, channels: 1) else {
            throw NSError(domain: "EnkiAudio", code: 1, userInfo: [NSLocalizedDescriptionKey: "micro sans fréquence (\(feMicro) Hz)"])
        }
        let puits = AVAudioSinkNode { [weak self] _, n, liste in
            self?.surMicro?(UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: liste)), Int(n))
            return noErr
        }
        moteur.attach(puits)
        try moteur.connectNode(entree, to: puits, format: f)
        if surSortie != nil, feSortie > 0, let format = AVAudioFormat(standardFormatWithSampleRate: feSortie, channels: 2) {
            let source = AVAudioSourceNode(format: format) { [weak self] _, _, n, liste in
                self?.surSortie?(UnsafeMutableAudioBufferListPointer(liste), Int(n))
                return noErr
            }
            moteur.attach(source)
            try moteur.connectNode(source, to: moteur.mainMixerNode, format: format)
        } else {
            // Sans sortie par ce moteur : le mélangeur principal reste muet.
            moteur.mainMixerNode.outputVolume = 0
        }
    }

    func demarrer() throws {
        try brancher()
        moteur.prepare()
        do {
            try moteur.start()
        } catch let e as NSError where e.code == -10875 {
            // -10875 (kAUInitialize refusé sur la sortie) vu une fois le 14/11 à
            // 19 h 57, juste après 30 changements de cartes signalés par macOS
            // en une minute. Un second essai 0,5 s plus tard, noté au journal.
            Task { @MainActor in Journal.shared.log("Annulation d'écho : démarrage refusé (-10875), nouvel essai dans 0,5 s") }
            moteur.stop()
            Thread.sleep(forTimeInterval: 0.5)
            moteur.prepare()
            try moteur.start()
            Task { @MainActor in Journal.shared.log("Annulation d'écho : démarrée au second essai") }
        }
    }

    /// Arrête et rend le traitement de voix à macOS (audit du 17/11) : un
    /// simple stop le gardait pris, et le moteur suivant du même lancement
    /// était refusé (-10875 à l'initialisation de la sortie) ou n'entendait
    /// rien (micro à -140 dB). Le moteur ne resert pas : une nouvelle
    /// session en crée un neuf.
    func arreter() {
        moteur.stop()
        try? moteur.inputNode.setVoiceProcessingEnabled(false)
        moteur.reset()
    }

    /// Traitement en pause (micro brut) ou actif.
    var enPause: Bool {
        get { moteur.inputNode.isVoiceProcessingBypassed }
        set { moteur.inputNode.isVoiceProcessingBypassed = newValue }
    }
}

/// Choix de la carte d'un nœud d'entrée ou de sortie du moteur de voix.
nonisolated protocol ChoixCarteVoix {
    func choisir(_ carte: AudioDeviceID, sur noeud: AVAudioNode) throws
}

/// L'ancienne façon, la seule qui marche avec le moteur de voix (15/11).
nonisolated struct AncienneAPIVoix: ChoixCarteVoix {
    @available(macOS, deprecated: 27.0, message: "remplaçants mesurés sans effet sur le moteur de voix le 15/11")
    func choisir(_ carte: AudioDeviceID, sur noeud: AVAudioNode) throws {
        try noeud.auAudioUnit.setDeviceID(carte)
    }
}
