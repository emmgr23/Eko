//
//  TestAgregat.swift
//  Eko
//
//  Hypothèse du 27/10 : l'agrégat de capture (blocs Application, Tout le Mac,
//  Pupitre) embarque la sortie du Mac comme horloge et ouvre donc cette
//  carte une seconde fois ; quand c'est ARZOPA (DisplayPort), elle se
//  bloquerait en « stop ». On mesure, sans rien jouer :
//  A. ARZOPA seule ; B. ARZOPA pendant qu'un agrégat de capture l'a pour
//  horloge ; C. ARZOPA seule après ; D. un agrégat de capture sans aucune
//  carte réelle : reçoit-il bien le son au bon rythme ?
//

#if DEBUG
import CoreAudio
import AudioToolbox
import Foundation
import Synchronization

extension TestAudio {
    /// Agrégat de capture de tout le Mac (sauf nous), muet pour personne.
    /// `horloge` : UID de la carte embarquée, nil pour aucune.
    private func creerAgregat(horloge: String?) throws -> (agregat: AudioObjectID, prise: AudioObjectID) {
        let moi = Processus.objet(pid: ProcessInfo.processInfo.processIdentifier).map { [$0] } ?? []
        let d = CATapDescription(stereoGlobalTapButExcludeProcesses: moi)
        d.name = "Eko test"; d.isPrivate = true; d.muteBehavior = .unmuted
        var p: AudioObjectID = kAudioObjectUnknown
        try verifier(AudioHardwareCreateProcessTap(d, &p), "prise")
        var config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Eko test",
            kAudioAggregateDeviceUIDKey: "EnkiTest-" + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: d.uuid.uuidString]],
        ]
        if let h = horloge {
            config[kAudioAggregateDeviceMainSubDeviceKey] = h
            config[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: h]]
        }
        var a: AudioObjectID = kAudioObjectUnknown
        let s = AudioHardwareCreateAggregateDevice(config as CFDictionary, &a)
        guard s == noErr else { AudioHardwareDestroyProcessTap(p); throw ErreurAudio(etape: "agrégat", statut: s) }
        return (a, p)
    }

    func testerAgregat() async {
        guard let arzopa = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "ARZOPA" }) else {
            Journal.shared.log("TEST AGRÉGAT : ARZOPA absente"); return
        }
        let uid = Peripheriques.uid(arzopa)
        func essai() async -> String {
            await Task.detached { () -> String in
                let t0 = Date()
                let e = UniteSortie.essayer(arzopa)
                return "\(e.map { Code.texte($0.statut) } ?? "OK") en \(Int(Date().timeIntervalSince(t0) * 1000)) ms"
            }.value
        }
        var bilan = ["Écrans : \(Session.etatEcrans())", "A. ARZOPA seule : \(await essai())"]

        for (nom, horloge) in [("B. agrégat avec ARZOPA pour horloge", Optional(uid)), ("D. agrégat sans carte réelle", nil)] {
            do {
                let (a, p) = try creerAgregat(horloge: horloge)
                let fe = Peripheriques.frequence(a)
                let c = Compteur()
                let l = LecteurAppareil(appareil: a) { _, _, n in _ = c.images.add(n, ordering: .relaxed) }
                do { try l.demarrer() } catch { bilan.append("\(nom) : lecture impossible \(error)") }
                try? await Task.sleep(for: .seconds(1))
                let r0 = c.images.load(ordering: .relaxed), t0 = Date()
                try? await Task.sleep(for: .seconds(3))
                let parSeconde = Double(c.images.load(ordering: .relaxed) - r0) / Date().timeIntervalSince(t0)
                var ligne = String(format: "%@ : agrégat à %.0f Hz, %.0f images/s reçues", nom, fe, parSeconde)
                if horloge != nil {
                    ligne += String(format: ", fréquence d'ARZOPA pendant : %.0f Hz", Peripheriques.frequence(arzopa))
                    ligne += ", ARZOPA ouverte en même temps : \(await essai())"
                }
                l.arreter()
                AudioHardwareDestroyAggregateDevice(a)
                AudioHardwareDestroyProcessTap(p)
                bilan.append(ligne)
                if horloge != nil {
                    try? await Task.sleep(for: .milliseconds(500))
                    bilan.append("C. ARZOPA seule après : \(await essai()), fréquence \(Int(Peripheriques.frequence(arzopa))) Hz")
                }
            } catch {
                bilan.append("\(nom) : ERREUR \(error)")
            }
        }
        Journal.shared.log("TEST AGRÉGAT : " + bilan.joined(separator: " ; "))
    }
}
#endif

#if DEBUG
extension TestAudio {
    /// La réanimation sur une ARZOPA en bonne santé : elle ne doit rien
    /// casser, et la sortie du Mac doit revenir telle quelle.
    func testerReanimation() async {
        guard let arzopa = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "ARZOPA" }) else {
            Journal.shared.log("TEST RÉANIMATION : ARZOPA absente"); return
        }
        let avant = Peripheriques.sortieParDefaut()
        let t0 = Date()
        let r = await Task.detached { ReveilCarte.reanimer(arzopa) }.value
        // La seconde étape ne sert que si la première échoue : on l'essaie à part.
        let choix = await Task.detached { ReveilCarte.choisirUnInstant(arzopa) }.value
        let apres = Peripheriques.sortieParDefaut()
        let ok = apres == avant && Peripheriques.frequence(arzopa) > 0
        Journal.shared.log("TEST RÉANIMATION \(ok ? "OK" : "ÉCHEC") : \(r.compte.joined(separator: ", ")) ; seconde étape seule : \(choix) ; démarre : \(r.ok ? "oui" : "non") ; sortie du Mac avant « \(Peripheriques.nom(avant)) », après « \(Peripheriques.nom(apres)) » ; \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
    }
}
#endif
