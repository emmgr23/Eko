//
//  TestVolumeTouches.swift
//  Eko
//
//  Le volume et la sourdine de la carte Eko, comme les règlent les
//  touches du Mac : écrits par macOS, vus par Eko, puis remis comme avant.
//  Demande le pilote du 25/10 au soir (Réglages › Pilote › Installer).
//

#if DEBUG
import CoreAudio
import AudioToolbox
import Foundation

extension TestAudio {
    func testerVolumeTouches() async {
        let v = VolumeTouches.shared
        v.rafraichir()
        guard let carte = Peripheriques.trouver(uid: Pilote.uid) else {
            Journal.shared.log("TEST VOLUME DES TOUCHES : carte Eko absente"); return
        }
        guard v.disponible else {
            Journal.shared.log("TEST VOLUME DES TOUCHES : le pilote installé n'a pas encore de volume ; réinstalle-le (Réglages › Pilote › Installer) pour activer les touches")
            return
        }
        var bilan: [String] = []
        var ok = true
        let avant = VolumeCarte.lire(carte, sortie: true) ?? 1
        var adr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        func muet(_ m: UInt32) -> OSStatus { var x = m; return AudioObjectSetPropertyData(carte, &adr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &x) }

        let code = VolumeCarte.ecrire(carte, sortie: true, 0.5)
        try? await Task.sleep(for: .milliseconds(300))
        let vu = v.scalaire
        let bon1 = code == noErr && abs(vu - 0.5) < 0.01
        ok = ok && bon1
        bilan.append(String(format: "volume écrit à 50 %% (code %d), vu par Eko : %.0f %%, gain %.4f (attendu 0,0316 quand la sortie du Mac est Eko)",
                            code, vu * 100, VolumeTouches.gain(scalaire: vu, muet: false)))
        let codeM = muet(1)
        try? await Task.sleep(for: .milliseconds(300))
        let bon2 = codeM == noErr && v.muet
        ok = ok && bon2
        bilan.append("sourdine écrite (code \(codeM)), vue : \(v.muet ? "oui" : "non")")
        _ = muet(0)
        VolumeCarte.ecrire(carte, sortie: true, avant)
        try? await Task.sleep(for: .milliseconds(300))
        bilan.append(String(format: "remis à %.0f %%, sans sourdine", v.scalaire * 100))
        Journal.shared.log("TEST VOLUME DES TOUCHES \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }
}
#endif
