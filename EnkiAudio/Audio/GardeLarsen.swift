//
//  GardeLarsen.swift
//  Eko
//
//  Garde du volume contre le larsen (14/11, 14 h 18 : « le son me perce les
//  oreilles pendant au moins trois secondes »). Le micro qui joue dans les
//  haut-parleurs du même Mac fait un larsen dès que le volume dépasse un
//  certain point : dans les journaux du jour, aucun à 31 %, des larsens à
//  50, 56 et 69 %. Au lieu d'attendre le sifflement, Eko suit le volume de
//  macOS sur cette sortie, à l'instant où il change : au-dessus du volume
//  sûr, il baisse sa propre sortie d'autant, si bien que la voix ne monte
//  plus dans la pièce, et il le dit. Le volume sûr part de 40 % et descend
//  10 points sous chaque volume où un larsen a quand même été entendu ; il
//  est gardé pour chaque carte.
//

import Foundation
import CoreAudio
import AudioToolbox

@MainActor final class GardeLarsen {
    /// Simple filet depuis le 14/11 (14 h 25 : volume figé à 40 % dès le
    /// départ, les touches ne servaient plus à rien) : aucune limite tant
    /// qu'aucun larsen n'a été entendu sur cette carte (100 %).
    static let volumeSurDepart: Float = 1.0
    /// 10 points sous le volume d'un larsen entendu, jamais sous 10 %.
    static let marge: Float = 0.10
    static let plancher: Float = 0.10

    let bloc: UUID
    let nom: String
    let carte: AudioDeviceID
    let protection: ProtectionHP
    private let cle: String
    private(set) var volumeSur: Float
    private var ecoute: AudioObjectPropertyListenerBlock?
    private var annonce = false
    /// Faux pour le test du lancement : pas de bandeau pendant les tests.
    private let bandeau: Bool

    init(bloc: UUID, nom: String, carte: AudioDeviceID, protection: ProtectionHP, bandeau: Bool = true) {
        self.bloc = bloc; self.nom = nom; self.carte = carte; self.protection = protection; self.bandeau = bandeau
        cle = "volumeSurLarsen." + Peripheriques.uid(carte)
        let garde = UserDefaults.standard.object(forKey: cle) as? Float
        volumeSur = garde ?? Self.volumeSurDepart
        var a = Self.adresse
        let b: AudioObjectPropertyListenerBlock = { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { Session.shared.gardeLarsen(bloc)?.appliquer() } }
        }
        if AudioObjectAddPropertyListenerBlock(carte, &a, .main, b) == noErr { ecoute = b }
        let v = VolumeCarte.lire(carte, sortie: true) ?? 0
        Journal.shared.log(String(format: "Garde anti-larsen sur « %@ » : %@, volume du Mac %.0f %% (%.1f dB)",
                                  nom, garde == nil ? "aucune limite tant qu'aucun larsen n'est entendu" : String(format: "volume sûr appris %.0f %%", volumeSur * 100),
                                  v * 100, Self.decibels(carte, v)))
        appliquer()
    }

    func arreter() {
        if let b = ecoute { var a = Self.adresse; AudioObjectRemovePropertyListenerBlock(carte, &a, .main, b); ecoute = nil }
        protection.garde.valeur = 1
    }

    private static var adresse = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                          mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    /// Le volume vient de changer (ou la session démarre) : la sortie
    /// d'Eko compense ce qui dépasse le volume sûr.
    func appliquer() {
        guard let v = VolumeCarte.lire(carte, sortie: true) else { return }
        let depasse = v > volumeSur
        let baisseDB = depasse ? Self.decibels(carte, v) - Self.decibels(carte, volumeSur) : 0
        protection.garde.valeur = depasse ? pow(10, -baisseDB / 20) : 1
        if depasse && !annonce {
            annonce = true
            Journal.shared.log(String(format: "Garde anti-larsen : volume du Mac %.0f %% au-dessus du volume sûr %.0f %%, « %@ » baissée de %.1f dB",
                                      v * 100, volumeSur * 100, nom, baisseDB))
            if bandeau { Session.shared.signaler(L("Above \(Int((volumeSur * 100).rounded())) %, the microphone would hear the speakers and whistle: Eko keeps your voice at the same level. Use headphones to go louder.",
                                      "Au-delà de \(Int((volumeSur * 100).rounded())) %, le micro entendrait les haut-parleurs et sifflerait : Eko garde ta voix au même niveau. Mets un casque pour monter plus fort.")) }
        } else if !depasse && annonce {
            annonce = false
        }
    }

    /// Pour le test du lancement : un volume sûr posé sans être gardé.
    func essai(volumeSur v: Float) { volumeSur = v; appliquer() }

    /// Un larsen a quand même été entendu : le volume sûr descend 10 points
    /// sous le volume actuel, et c'est gardé pour la prochaine fois.
    func apprendre() {
        guard let v = VolumeCarte.lire(carte, sortie: true) else { return }
        let nouveau = max(Self.plancher, min(volumeSur, v - Self.marge))
        guard nouveau < volumeSur else { appliquer(); return }
        volumeSur = nouveau
        UserDefaults.standard.set(nouveau, forKey: cle)
        Journal.shared.log(String(format: "Garde anti-larsen : larsen à %.0f %% de volume, volume sûr abaissé à %.0f %% pour « %@ »",
                                  v * 100, nouveau * 100, Peripheriques.nom(carte)))
        annonce = false
        appliquer()
    }

    /// Volume de macOS en décibels, par la conversion de la carte ; à
    /// défaut, une courbe en carré du volume (40 log10), proche de celles
    /// des Mac.
    static func decibels(_ carte: AudioDeviceID, _ v: Float) -> Float {
        for element in [kAudioObjectPropertyElementMain, 1] {
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalarToDecibels,
                                               mScope: kAudioObjectPropertyScopeOutput, mElement: element)
            guard AudioObjectHasProperty(carte, &a) else { continue }
            var x: Float32 = max(0.001, v), t = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(carte, &a, 0, nil, &t, &x) == noErr { return x }
        }
        return 40 * log10(max(0.001, v))
    }
}
