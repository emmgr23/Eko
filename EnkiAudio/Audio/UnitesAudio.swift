//
//  UnitesAudio.swift
//  Unités d'entrée et de sortie Core Audio (AUHAL), sans AVAudioEngine :
//  AVAudioEngine refusait de lire BlackHole (erreur -10877, test du 25/10)
//  et plusieurs de ses fonctions sont obsolètes sur macOS 27.
//

import AudioToolbox
import CoreAudio
import Synchronization

nonisolated struct ErreurAudio: Error, CustomStringConvertible {
    let etape: String
    let statut: OSStatus
    var description: String { "\(etape) : statut \(Code.texte(statut))" }
}

/// Les statuts de Core Audio sont souvent quatre lettres : 1937010544 se lit
/// 'stop' (kAudioHardwareNotRunningError). On montre les deux.
nonisolated enum Code {
    static func texte(_ s: OSStatus) -> String {
        let u = UInt32(bitPattern: s)
        let octets = [UInt8(u >> 24), UInt8(u >> 16 & 0xFF), UInt8(u >> 8 & 0xFF), UInt8(u & 0xFF)]
        if octets.allSatisfy({ $0 >= 32 && $0 < 127 }) {
            return "'\(String(decoding: octets, as: UTF8.self))' (\(s))"
        }
        return "\(s)"
    }
}

nonisolated func verifier(_ statut: OSStatus, _ etape: String) throws {
    if statut != noErr { throw ErreurAudio(etape: etape, statut: statut) }
}

nonisolated enum FormatAudio {
    /// Flottants 32 bits, un tampon par canal : le format natif des unités Apple.
    static func client(frequence: Double, canaux: UInt32) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: frequence, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: canaux, mBitsPerChannel: 32, mReserved: 0)
    }

    static func nouvelleUnite() throws -> AudioUnit {
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Output,
                                             componentSubType: kAudioUnitSubType_HALOutput,
                                             componentManufacturer: kAudioUnitManufacturer_Apple,
                                             componentFlags: 0, componentFlagsMask: 0)
        guard let composant = AudioComponentFindNext(nil, &desc) else {
            throw ErreurAudio(etape: "composant AUHAL introuvable", statut: -1)
        }
        var unite: AudioUnit?
        try verifier(AudioComponentInstanceNew(composant, &unite), "création AUHAL")
        return unite!
    }

    static func choisir(_ peripherique: AudioDeviceID, _ unite: AudioUnit) throws {
        var id = peripherique
        try verifier(AudioUnitSetProperty(unite, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &id, UInt32(MemoryLayout<AudioDeviceID>.size)), "choix du périphérique")
    }
}

extension FormatAudio {
    /// Tampon de la carte demandé pour ce processus (macOS fait tourner la
    /// carte au plus petit tampon demandé par ses clients, et revient au
    /// sien quand on s'arrête). Sans effet si la carte refuse.
    nonisolated static func demanderTampon(_ u: AudioUnit, _ t: inout UInt32) {
        _ = AudioUnitSetProperty(u, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &t, UInt32(MemoryLayout<UInt32>.size))
    }
}

/// Lit une carte son et passe chaque tampon reçu au consommateur.
nonisolated final class UniteEntree: @unchecked Sendable {
    private var unite: AudioUnit?
    private var tampon: UnsafeMutableAudioBufferListPointer?
    private let consommateur: (UnsafeMutableAudioBufferListPointer, Int) -> Void
    let erreursRendu = Atomic<Int>(0)
    let dernierStatut = Atomic<Int32>(0)

    /// 4096 images : plus grand tampon que macOS demande en pratique
    /// (512 par défaut, 4096 au maximum réglable dans Configuration audio et MIDI).
    static let imagesMax = 4096

    init(consommateur: @escaping (UnsafeMutableAudioBufferListPointer, Int) -> Void) {
        self.consommateur = consommateur
    }

    func preparer(peripherique: AudioDeviceID, format: AudioStreamBasicDescription, tamponCarte: UInt32? = nil) throws {
        let u = try FormatAudio.nouvelleUnite()
        unite = u
        var un: UInt32 = 1, zero: UInt32 = 0
        let t32 = UInt32(MemoryLayout<UInt32>.size)
        // Élément 1 = entrée, élément 0 = sortie (convention AUHAL).
        try verifier(AudioUnitSetProperty(u, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &un, t32), "activer l'entrée")
        try verifier(AudioUnitSetProperty(u, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &zero, t32), "couper la sortie")
        try FormatAudio.choisir(peripherique, u)
        if var t = tamponCarte { FormatAudio.demanderTampon(u, &t) }
        var f = format
        try verifier(AudioUnitSetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &f,
                                          UInt32(MemoryLayout<AudioStreamBasicDescription>.size)), "format d'entrée")
        var maxi = UInt32(Self.imagesMax)
        try verifier(AudioUnitSetProperty(u, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maxi, t32), "taille max")

        let liste = AudioBufferList.allocate(maximumBuffers: Int(format.mChannelsPerFrame))
        for i in 0..<liste.count {
            // Mis à zéro (14/11) : alloués sans valeur, ils gardaient ce que
            // la mémoire contenait, et une carte à un canal ne remplit pas le
            // second ; crêtes de +18,1 et +19,5 dB dans les 5 premières
            // secondes avec le micro du MacBook (10 h 39 et 10 h 47).
            let p = UnsafeMutablePointer<Float>.allocate(capacity: Self.imagesMax)
            p.initialize(repeating: 0, count: Self.imagesMax)
            liste[i] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(Self.imagesMax * 4), mData: UnsafeMutableRawPointer(p))
        }
        tampon = liste

        var rappel = AURenderCallbackStruct(inputProc: UniteEntree.rappel,
                                            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        try verifier(AudioUnitSetProperty(u, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &rappel,
                                          UInt32(MemoryLayout<AURenderCallbackStruct>.size)), "rappel d'entrée")
        try verifier(AudioUnitInitialize(u), "initialisation entrée")
    }

    func demarrer() throws { if let u = unite { try verifier(AudioOutputUnitStart(u), "démarrage entrée") } }

    func arreter() {
        guard let u = unite else { return }
        AudioOutputUnitStop(u)
        AudioUnitUninitialize(u)
        AudioComponentInstanceDispose(u)
        unite = nil
        if let t = tampon {
            for b in t { b.mData?.deallocate() }
            t.unsafeMutablePointer.deallocate()
        }
        tampon = nil
    }

    private static let rappel: AURenderCallback = { refCon, drapeaux, horodatage, bus, nombre, _ in
        let moi = Unmanaged<UniteEntree>.fromOpaque(refCon).takeUnretainedValue()
        guard let u = moi.unite, let liste = moi.tampon, Int(nombre) <= imagesMax else { return noErr }
        for i in 0..<liste.count { liste[i].mDataByteSize = nombre * 4 }
        let statut = AudioUnitRender(u, drapeaux, horodatage, bus, nombre, liste.unsafeMutablePointer)
        guard statut == noErr else {
            _ = moi.erreursRendu.add(1, ordering: .relaxed)
            moi.dernierStatut.store(statut, ordering: .relaxed)
            return statut
        }
        moi.consommateur(liste, Int(nombre))
        return noErr
    }
}

/// Joue vers une carte son ce que le fournisseur remplit.
nonisolated final class UniteSortie: @unchecked Sendable {
    private var unite: AudioUnit?
    private let fournisseur: (UnsafeMutableAudioBufferListPointer, Int) -> Void

    init(fournisseur: @escaping (UnsafeMutableAudioBufferListPointer, Int) -> Void) {
        self.fournisseur = fournisseur
    }

    func preparer(peripherique: AudioDeviceID, format: AudioStreamBasicDescription, paire: Int = 0, tampon: UInt32? = nil) throws {
        let u = try FormatAudio.nouvelleUnite()
        unite = u
        try FormatAudio.choisir(peripherique, u)
        if var t = tampon { FormatAudio.demanderTampon(u, &t) }
        var f = format
        // Côté client de la sortie : AUHAL convertit vers le format du
        // périphérique, fréquence comprise.
        try verifier(AudioUnitSetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f,
                                          UInt32(MemoryLayout<AudioStreamBasicDescription>.size)), "format de sortie")
        // Paire de canaux choisie (29/10) : les canaux 1 et 2 du client vont
        // sur les canaux `paire` et `paire + 1` de la carte, les autres se
        // taisent. Sans choix, AUHAL suit la paire stéréo de macOS.
        if paire > 0 {
            let nb = Peripheriques.canaux(peripherique, sortie: true)
            if paire + 1 <= nb {
                var carte = [Int32](repeating: -1, count: nb)
                carte[paire - 1] = 0; carte[paire] = 1
                try verifier(AudioUnitSetProperty(u, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 0, &carte,
                                                  UInt32(MemoryLayout<Int32>.size * nb)), "canaux de la carte")
            }
        }
        var rappel = AURenderCallbackStruct(inputProc: UniteSortie.rappel,
                                            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        try verifier(AudioUnitSetProperty(u, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &rappel,
                                          UInt32(MemoryLayout<AURenderCallbackStruct>.size)), "rappel de sortie")
        try verifier(AudioUnitInitialize(u), "initialisation sortie")
    }

    func demarrer() throws { if let u = unite { try verifier(AudioOutputUnitStart(u), "démarrage sortie") } }

    /// Taille du tampon de la carte, en images, demandée par cette unité.
    func tamponCarte(_ images: UInt32) throws {
        guard let u = unite else { return }
        var v = images
        try verifier(AudioUnitSetProperty(u, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &v,
                                          UInt32(MemoryLayout<UInt32>.size)), "tampon de la carte")
    }

    func arreter() {
        guard let u = unite else { return }
        AudioOutputUnitStop(u)
        AudioUnitUninitialize(u)
        AudioComponentInstanceDispose(u)
        unite = nil
    }

    /// Ouvre la carte en silence puis la referme : nil si elle démarre.
    /// Hors du fil principal : une carte qui refuse peut bloquer 10 s
    /// (écran ARZOPA en DisplayPort, 'stop' après 10 094 ms le 25/10).
    static func essayer(_ id: AudioDeviceID) -> ErreurAudio? {
        let fe = Peripheriques.frequence(id)
        let u = UniteSortie { liste, n in
            for b in liste { memset(b.mData, 0, n * 4) }
        }
        defer { u.arreter() }
        do {
            try u.preparer(peripherique: id, format: FormatAudio.client(frequence: fe > 0 ? fe : 48_000, canaux: 2))
            try u.demarrer()
            return nil
        } catch let e as ErreurAudio {
            return e
        } catch {
            return ErreurAudio(etape: "\(error)", statut: 0)
        }
    }

    private static let rappel: AURenderCallback = { refCon, _, _, _, nombre, donnees in
        let moi = Unmanaged<UniteSortie>.fromOpaque(refCon).takeUnretainedValue()
        guard let d = donnees else { return noErr }
        moi.fournisseur(UnsafeMutableAudioBufferListPointer(d), Int(nombre))
        return noErr
    }
}
