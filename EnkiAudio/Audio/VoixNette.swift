//
//  VoixNette.swift
//  Eko
//
//  Le module « Voix nette » : la réduction de bruit de la voix par le modèle
//  appris de macOS (Audio Unit AUSoundIsolation d'Apple, macOS 13 et plus).
//  Il garde la voix et retire le reste : ventilateur, clavier, rue, musique.
//

import AVFoundation
import AudioToolbox

nonisolated final class VoixNette: Traitement, @unchecked Sendable {
    /// 'vois' : kAudioUnitSubType_AUSoundIsolation.
    static let sousType: OSType = 0x766F_6973
    private let au: TraitementAU
    private let melange: AUParameter?
    var pret: Bool { true }

    init(fe: Double) throws {
        let d = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: Self.sousType,
                                          componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        let u = try AUAudioUnit(componentDescription: d, options: [])
        au = try TraitementAU(unite: u, fe: fe)
        // Paramètre 0 : part du son traité, en pourcentage (lu le 27/10 :
        // de -100 à 100, 100 par défaut ; 0 : le son tel quel).
        melange = u.parameterTree?.parameter(withAddress: 0)
    }

    /// Intensité de 0 à 1 : la part du son traité.
    func regler(intensite: Double) {
        guard let p = melange else { return }
        let v = Float(min(1, max(0, intensite)))
        p.value = max(p.minValue, 0) + (p.maxValue - max(p.minValue, 0)) * v
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        au.traiter(g, d, n)
    }
}
