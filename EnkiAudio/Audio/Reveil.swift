//
//  Reveil.swift
//  Eko
//
//  Une carte que macOS dit « pas en marche » ('stop') : l'écran ARZOPA en
//  DisplayPort, le 25/10 au soir puis le 26/10 au matin, alors qu'il marchait
//  la veille après un redémarrage. On tente de la réveiller en lui faisant
//  changer de fréquence puis revenir, ce qui oblige macOS à la reconfigurer.
//

import CoreAudio
import Foundation

nonisolated enum ReveilCarte {
    private static func adresse(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static func frequencesPossibles(_ id: AudioDeviceID) -> [Double] {
        var a = adresse(kAudioDevicePropertyAvailableNominalSampleRates)
        var t: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &t) == noErr, t > 0 else { return [] }
        var plages = [AudioValueRange](repeating: AudioValueRange(), count: Int(t) / MemoryLayout<AudioValueRange>.size)
        AudioObjectGetPropertyData(id, &a, 0, nil, &t, &plages)
        return plages.map(\.mMinimum)
    }

    static func regler(_ id: AudioDeviceID, _ fe: Double) -> OSStatus {
        var a = adresse(kAudioDevicePropertyNominalSampleRate)
        var v = fe
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<Double>.size), &v)
    }

    /// Change la fréquence pour une autre possible, attend, puis remet
    /// l'ancienne. Rend un compte rendu pour le journal. Hors du fil principal.
    static func reveiller(_ id: AudioDeviceID) -> String {
        let avant = Peripheriques.frequence(id)
        guard let autre = frequencesPossibles(id).first(where: { $0 != avant }) else {
            return "une seule fréquence possible, rien à essayer"
        }
        let c1 = regler(id, autre)
        // 500 ms : le temps que macOS reconfigure la liaison (mesure à venir).
        usleep(500_000)
        let c2 = regler(id, avant)
        usleep(500_000)
        return String(format: "fréquence passée à %.0f Hz (code %d) puis remise à %.0f Hz (code %d)", autre, c1, avant, c2)
    }

    /// Ce que fait le choix d'une carte dans Réglages Système › Son : macOS
    /// en fait la sortie par défaut et la reconfigure. On la choisit 1 s,
    /// puis on remet la sortie d'avant. Hors du fil principal.
    static func choisirUnInstant(_ id: AudioDeviceID) -> String {
        let avant = Peripheriques.sortieParDefaut()
        guard avant != id else { return "déjà sortie du Mac" }
        let c1 = Peripheriques.definirSortieParDefaut(id)
        usleep(1_000_000)
        let c2 = Peripheriques.definirSortieParDefaut(avant)
        let remise = Peripheriques.sortieParDefaut() == avant
        return "choisie comme sortie du Mac (code \(c1)) 1 s, puis « \(Peripheriques.nom(avant)) » remise (code \(c2), \(remise ? "vérifié" : "NON REMISE"))"
    }

    /// Essaie de débloquer une carte qui refuse de démarrer : d'abord en
    /// changeant sa fréquence, puis en la choisissant un instant comme sortie
    /// du Mac. Rend vrai si elle démarre, et le compte rendu de chaque étape.
    static func reanimer(_ id: AudioDeviceID) -> (ok: Bool, compte: [String]) {
        var compte: [String] = []
        compte.append("fréquence : " + reveiller(id))
        if let e = UniteSortie.essayer(id) { compte.append("puis toujours \(Code.texte(e.statut))") } else { compte.append("puis démarre"); return (true, compte) }
        compte.append(choisirUnInstant(id))
        if let e = UniteSortie.essayer(id) { compte.append("puis toujours \(Code.texte(e.statut))"); return (false, compte) }
        compte.append("puis démarre")
        return (true, compte)
    }
}
