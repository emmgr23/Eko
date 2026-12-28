//
//  VolumeTouches.swift
//  Eko
//
//  Les touches de volume du Mac quand sa sortie est la carte Eko.
//  Le pilote présente un volume et une sourdine (il ne touche pas au son) ;
//  Eko les lit et les applique à ses blocs Sortie vers de vrais
//  haut-parleurs, jamais aux enregistreurs ni aux sorties vers la carte
//  Eko elle-même (demande du 25/10, 21 h 28).
//

import CoreAudio
import AudioToolbox
import Foundation
import Observation

@Observable final class VolumeTouches {
    static let shared = VolumeTouches()

    /// 0 à 1, comme le curseur de macOS.
    private(set) var scalaire: Float = 1
    private(set) var muet = false
    /// Vrai si le pilote installé présente un volume (version du 25/10 au soir).
    private(set) var disponible = false
    /// Vrai quand la sortie du Mac est la carte Eko : les touches
    /// agissent alors sur elle, et Eko applique leur volume.
    private(set) var actif = false

    /// Appelée à chaque changement, avec le gain à donner aux sorties.
    @ObservationIgnored var appliquer: ((Float) -> Void)?
    @ObservationIgnored private var carte: AudioDeviceID = 0
    @ObservationIgnored private var ecoutes: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    /// Même courbe que le pilote : -60 dB à 0, linéaire en dB (3,75 dB par
    /// cran de touche). À zéro, ou en sourdine, le son est coupé.
    nonisolated static func gain(scalaire s: Float, muet: Bool) -> Float {
        if muet || s <= 0.0005 { return 0 }
        let dB = -60 * (1 - min(1, max(0, s)))
        return powf(10, dB / 20)
    }

    var gain: Float { actif ? Self.gain(scalaire: scalaire, muet: muet) : 1 }

    private static let adresseVolume = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                                  mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static let adresseMuet = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                                mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    /// À appeler au lancement et à chaque changement de cartes : retrouve la
    /// carte Eko, pose les écoutes, relit tout.
    /// enki : la carte Eko déjà cherchée à côté du fil principal
    /// (audit du 17/11 : « LENTE : touches de volume 429 à 464 ms »).
    func rafraichir(enki: AudioDeviceID?? = nil) {
        let id = (enki ?? Peripheriques.trouver(uid: Pilote.uid)) ?? 0
        if id != carte {
            retirerEcoutes()
            carte = id
            if id != 0 {
                for a in [Self.adresseVolume, Self.adresseMuet] {
                    var adr = a
                    guard AudioObjectHasProperty(id, &adr) else { continue }
                    let bloc: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                        MainActor.assumeIsolated { self?.relire(journal: true) }
                    }
                    if AudioObjectAddPropertyListenerBlock(id, &adr, DispatchQueue.main, bloc) == noErr { ecoutes.append((a, bloc)) }
                }
            }
        }
        relire(journal: false)
    }

    private func retirerEcoutes() {
        for (a, b) in ecoutes { var adr = a; AudioObjectRemovePropertyListenerBlock(carte, &adr, DispatchQueue.main, b) }
        ecoutes = []
    }

    private func relire(journal: Bool) {
        var adr = Self.adresseVolume
        disponible = carte != 0 && AudioObjectHasProperty(carte, &adr)
        actif = disponible && Peripheriques.sortieParDefaut() == carte
        let avant = (scalaire, muet)
        if disponible {
            scalaire = VolumeCarte.lire(carte, sortie: true) ?? 1
            var m: UInt32 = 0, t = UInt32(MemoryLayout<UInt32>.size)
            var am = Self.adresseMuet
            muet = AudioObjectGetPropertyData(carte, &am, 0, nil, &t, &m) == noErr && m != 0
        } else {
            scalaire = 1; muet = false
        }
        if journal && (avant.0 != scalaire || avant.1 != muet) {
            // dB de la courbe, même quand la sortie du Mac n'est pas Eko
            // (le gain appliqué vaut alors 1 : le journal affichait « 0,0 dB »).
            let g = Self.gain(scalaire: scalaire, muet: muet)
            Journal.shared.log(muet ? "Touches de volume : sourdine" :
                String(format: "Touches de volume : %.0f %% (%@), %@", scalaire * 100,
                       g == 0 ? "coupé" : String(format: "%.1f dB", 20 * log10(g)),
                       actif ? "appliqué aux sorties" : "appliqué quand la sortie du Mac sera Eko"))
        }
        appliquer?(gain)
    }
}
