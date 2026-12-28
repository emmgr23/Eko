//
//  SpatialCasque.swift
//  Eko
//
//  Le module « 3D au casque » : chaque canal du son (2 en stéréo, jusqu'à
//  12 en 7.1.4, ou ceux fabriqués par « Stéréo vers surround ») devient une
//  enceinte virtuelle placée autour de la tête, rendue pour un casque par le
//  moteur 3D de macOS (AVAudioEnvironmentNode, filtres HRTF haute qualité).
//  Le moteur tourne en rendu manuel temps réel, dans le fil audio d'Eko :
//  aucune file ni retard ajouté en dehors du calcul lui-même.
//

import AVFoundation
import Synchronization

nonisolated final class SpatialCasque: Traitement, @unchecked Sendable {
    private let source: CanauxSource
    private let moteur = AVAudioEngine()
    private let environnement = AVAudioEnvironmentNode()
    private var rendu: AVAudioEngineManualRenderingBlock?
    private let liste = AudioBufferList.allocate(maximumBuffers: 2)
    /// Pièce virtuelle (0 à 1) : un peu de réverbération sort le son de la
    /// tête ; sans elle, on l'entend souvent « dans » la tête.
    let piece = FlottantAtomique(0.2)
    /// Gain de sortie : le rendu HRTF baisse un son stéréo au milieu de
    /// 2,2 dB (mesuré le 27/10 : 0,0546 pour 0,0707 à 1 kHz) ; × 1,3 (+2,3 dB)
    /// le ramène au niveau d'entrée.
    let gain = FlottantAtomique(1.3)
    private(set) var pret = false

    /// Place de chaque canal : angle horizontal (0 devant, positif à droite)
    /// et hauteur, en degrés. Angles de la norme ITU-R BS.775 (avant à 30°,
    /// arrière du 5.1 à 110°) et de Dolby pour le 7.1 (côtés à 90°, arrière
    /// à 135°) et les enceintes en hauteur (45° au-dessus).
    static func place(_ c: CanalFilm, sept: Bool) -> (angle: Double, hauteur: Double) {
        switch c {
        case .avantGauche: (-30, 0)
        case .avantDroit: (30, 0)
        case .centre, .basses: (0, 0)
        case .surroundGauche: (sept ? -135 : -110, 0)
        case .surroundDroit: (sept ? 135 : 110, 0)
        case .coteGauche: (-90, 0)
        case .coteDroit: (90, 0)
        case .arriereCentre: (180, 0)
        case .hautAvantGauche: (-30, 45)
        case .hautAvantDroit: (30, 45)
        case .hautArriereGauche: (-135, 45)
        case .hautArriereDroit: (135, 45)
        }
    }

    init(source: CanauxSource, fe: Double) {
        self.source = source
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: fe, channels: 2),
              let mono = AVAudioFormat(standardFormatWithSampleRate: fe, channels: 1) else { return }
        do {
            try moteur.enableManualRenderingMode(.realtime, format: stereo, maximumFrameCount: AVAudioFrameCount(imagesMaxParTampon))
        } catch { let e = "\(error)"; Task { @MainActor in Journal.shared.log("3D au casque : ERREUR rendu manuel \(e)") }; return }
        moteur.attach(environnement)
        // connectNode(_:to:format:) qui lance une erreur : connect(_:to:format:)
        // est déprécié depuis macOS 27.
        do { try moteur.connectNode(environnement, to: moteur.mainMixerNode, format: stereo) }
        catch { let e = "\(error)"; Task { @MainActor in Journal.shared.log("3D au casque : ERREUR liaison \(e)") }; return }
        // L'auditeur au centre, tourné vers -z ; enceintes à 1 m, distance
        // de référence 1 m : aucune atténuation par la distance.
        environnement.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
        environnement.distanceAttenuationParameters.referenceDistance = 1
        environnement.reverbParameters.enable = true
        environnement.reverbParameters.loadFactoryReverbPreset(.mediumRoom)
        regler(piece: 0.2)
        // Le 7.1 place ses arrières à 135°, le 5.1 à 110°.
        let sept = source.presentsVus.load(ordering: .relaxed) & (CanalFilm.coteGauche.masque | CanalFilm.coteDroit.masque) != 0
        for c in CanalFilm.allCases {
            let canal = c
            let noeud = AVAudioSourceNode(format: mono) { [unowned self] silence, _, nombre, sortie in
                let abl = UnsafeMutableAudioBufferListPointer(sortie)
                guard let p = self.source.plan(canal), let dest = abl[0].mData?.assumingMemoryBound(to: Float.self) else {
                    silence.pointee = true
                    if let dest = abl[0].mData { memset(dest, 0, Int(abl[0].mDataByteSize)) }
                    return noErr
                }
                dest.update(from: p, count: Int(nombre))
                return noErr
            }
            moteur.attach(noeud)
            do { try moteur.connectNode(noeud, to: environnement, format: mono) }
            catch { let e = "\(error)"; Task { @MainActor in Journal.shared.log("3D au casque : ERREUR liaison d'un canal \(e)") }; continue }
            let (a, h) = Self.place(c, sept: sept)
            let ra = a * .pi / 180, rh = h * .pi / 180
            noeud.position = AVAudio3DPoint(x: Float(sin(ra) * cos(rh)), y: Float(sin(rh)), z: Float(-cos(ra) * cos(rh)))
            // Les basses ne se localisent pas : un simple panoramique au milieu.
            noeud.renderingAlgorithm = c == .basses ? .equalPowerPanning : .HRTFHQ
            noeud.reverbBlend = 0.2
        }
        do { try moteur.start() } catch { let e = "\(error)"; Task { @MainActor in Journal.shared.log("3D au casque : ERREUR démarrage \(e)") }; return }
        rendu = moteur.manualRenderingBlock
        pret = true
    }

    deinit {
        moteur.stop()
        liste.unsafeMutablePointer.deallocate()
    }

    func regler(piece p: Double) {
        let v = Float(min(1, max(0, p)))
        piece.valeur = v
        // -30 dB à 0 %, 0 dB à 100 % : la réverbération du préréglage, plus
        // ou moins forte ; à 20 %, -24 dB, une pièce discrète.
        environnement.reverbParameters.level = v == 0 ? -96 : -30 + 30 * v
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        // Sans moteur 3D (macOS l'a refusé), le son passe tel quel.
        guard let rendu, pret, n <= imagesMaxParTampon else { return }
        let octets = UInt32(n * MemoryLayout<Float>.size)
        liste[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: octets, mData: UnsafeMutableRawPointer(g))
        liste[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: octets, mData: UnsafeMutableRawPointer(d))
        var erreur: OSStatus = noErr
        let statut = rendu(AVAudioFrameCount(n), liste.unsafeMutablePointer, &erreur)
        guard statut == .success else { return }
        let k = gain.valeur
        if k != 1 { for i in 0..<n { g[i] *= k; d[i] *= k } }
    }
}
