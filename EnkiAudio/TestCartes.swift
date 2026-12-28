//
//  TestCartes.swift
//  Eko
//
//  Diagnostic du 25/10 (19 h 46) : « démarrage sortie : statut 1937010544 »
//  ('stop', kAudioHardwareNotRunningError) après 10 s de blocage. Chaque
//  sortie du Mac est ouverte à son tour, en silence, hors du fil principal :
//  on note le temps de démarrage et le statut de chacune.
//

#if DEBUG
import CoreAudio
import AudioToolbox
import Foundation
import AppKit

extension TestAudio {
    func testerCartesSortie() async {
        let ids = Peripheriques.tous().filter { Peripheriques.canaux($0, sortie: true) > 0 }
        var bilan: [String] = []
        // Pendant les essais, le fil principal doit rester libre : un tic
        // toutes les 50 ms, on note le plus long trou entre deux tics.
        var dernier = Date(), trouMax: TimeInterval = 0
        let tic = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                trouMax = max(trouMax, Date().timeIntervalSince(dernier)); dernier = Date()
            }
        }
        for id in ids {
            let nom = Peripheriques.nom(id)
            let r = await Task.detached { () -> String in
                var vivant: UInt32 = 0, t = UInt32(MemoryLayout<UInt32>.size)
                var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsAlive, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
                AudioObjectGetPropertyData(id, &a, 0, nil, &t, &vivant)
                var transport: UInt32 = 0
                a.mSelector = kAudioDevicePropertyTransportType
                AudioObjectGetPropertyData(id, &a, 0, nil, &t, &transport)
                let fe = Peripheriques.frequence(id)
                let t0 = Date()
                let erreur = UniteSortie.essayer(id)
                let etat = erreur.map { "\($0.etape) \(Code.texte($0.statut))" } ?? "OK"
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                return "\(etat) en \(ms) ms (vivante \(vivant), transport \(Code.texte(OSStatus(bitPattern: transport))), \(Int(fe)) Hz, \(Peripheriques.canaux(id, sortie: true)) canaux)"
            }.value
            bilan.append("« \(nom) » : \(r)")
        }
        tic.cancel()
        Journal.shared.log("TEST CARTES DE SORTIE : " + bilan.joined(separator: " ; ")
                           + " ; fil principal : plus long blocage \(Int(trouMax * 1000)) ms (un tic attendu toutes les 50 ms)")
    }
}
#endif

#if DEBUG
extension TestAudio {
    /// Réveil d'une carte bloquée en 'stop' : essai, réveil, nouvel essai.
    func testerReveil() async {
        guard let id = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "ARZOPA" }) else {
            Journal.shared.log("TEST RÉVEIL : ARZOPA absent"); return
        }
        let r = await Task.detached { () -> String in
            var t0 = Date()
            let e1 = UniteSortie.essayer(id)
            let ms1 = Int(Date().timeIntervalSince(t0) * 1000)
            guard let e1 else { return "ARZOPA démarre déjà (\(ms1) ms), rien à réveiller" }
            let compte = ReveilCarte.reveiller(id)
            t0 = Date()
            let e2 = UniteSortie.essayer(id)
            let ms2 = Int(Date().timeIntervalSince(t0) * 1000)
            return "avant : \(Code.texte(e1.statut)) en \(ms1) ms ; réveil : \(compte) ; après : \(e2.map { Code.texte($0.statut) } ?? "OK") en \(ms2) ms"
        }.value
        // État des écrans au même moment : un écran en veille ou éteint garde
        // souvent sa carte son visible, mais arrêtée.
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        let ecrans = ids.prefix(Int(n)).map { d -> String in
            let nom = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == d }?.localizedName ?? "sans écran actif"
            return "\(d) « \(nom) » \(CGDisplayIsAsleep(d) != 0 ? "en veille" : "éveillé"), \(CGDisplayIsActive(d) != 0 ? "actif" : "inactif"), \(CGDisplayIsBuiltin(d) != 0 ? "intégré" : "externe")"
        }
        Journal.shared.log("TEST RÉVEIL : " + r + " ; écrans : " + ecrans.joined(separator: " ; "))
    }
}
#endif

#if DEBUG
extension TestAudio {
    /// Une sortie en panne est laissée de côté, les autres démarrent : le
    /// moteur reçoit ARZOPA comme écartée, tonalité coupée vers ARZOPA et
    /// le MacBook. Attendu : 1 sortie ouverte, le MacBook.
    func testerSortieEcartee() async {
        let cartes = ["ARZOPA", "MacBook Pro Speakers"].compactMap { n in Peripheriques.tous().first { Peripheriques.nom($0) == n } }
        guard cartes.count == 2 else { Journal.shared.log("TEST SORTIE ÉCARTÉE : il faut ARZOPA et le MacBook"); return }
        var g = Graphe()
        let t = Noeud(type: .tonalite, x: 0, y: 0)
        var v = Noeud(type: .volume, x: 0, y: 0); v.reglages.muet = true
        g.noeuds = [t, v]
        _ = g.relier(t.id, v.id)
        for c in cartes {
            var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Peripheriques.uid(c)
            g.noeuds.append(s); _ = g.relier(v.id, s.id)
        }
        let m = Moteur()
        m.cartesEcartees = [cartes[0]]
        do { _ = try m.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory())) }
        catch { Journal.shared.log("TEST SORTIE ÉCARTÉE ÉCHEC : \(error)"); return }
        let ouvertes = m.sorties.map { Peripheriques.nom($0.peripherique) }
        m.arreter()
        let ok = ouvertes == ["MacBook Pro Speakers"]
        Journal.shared.log("TEST SORTIE ÉCARTÉE \(ok ? "OK" : "ÉCHEC") : sorties ouvertes \(ouvertes), ARZOPA laissée de côté")
    }
}
#endif
