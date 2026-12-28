//
//  TestRepartition.swift
//  Eko
//
//  Répartition des sorties, de bout en bout et sans bruit : une tonalité à
//  -20 dB mise tout à gauche par une Balance part dans la carte virtuelle
//  Eko (aucun haut-parleur), un second moteur la relit et
//  l'enregistre, on mesure la gauche et la droite pour chaque mode.
//  Attendu : tonalité seule 0,0707 efficace ; mélange G+D à moitié : 0,0354.
//

#if DEBUG
import Foundation

extension TestAudio {
    func testerRepartition() async {
        guard Peripheriques.trouver(uid: Pilote.uid) != nil else {
            Journal.shared.log("TEST RÉPARTITION : carte Eko absente"); return
        }
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-repartition", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let plein = 0.0707, moitie = 0.0354
        // Source, côtés allumés, volumes ; puis le niveau attendu à gauche et à droite.
        let cas: [(SourceHautParleurs, [Bool], [Double], Double, Double)] = [
            (.stereo, [true, true], [1, 1], plein, 0), (.mono, [true, true], [1, 1], moitie, moitie),
            (.gauche, [true, true], [1, 1], plein, plein), (.droite, [true, true], [1, 1], 0, 0),
            (.mono, [true, false], [1, 1], moitie, 0), (.mono, [false, true], [1, 1], 0, moitie),
            (.inversee, [true, true], [1, 1], 0, plein), (.gauche, [true, true], [0.5, 1], plein / 2, plein)]
        var bilan: [String] = []
        var ok = true
        for (mode, actifs, gains, ag, ad) in cas {
            var g = Graphe()
            var t = Noeud(type: .tonalite, x: 0, y: 0); t.reglages.tonaliteDB = -20
            var b = Noeud(type: .balance, x: 0, y: 0); b.reglages.balance = -1
            var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Pilote.uid; s.reglages.sourceHP = mode; s.reglages.hpActifs = actifs; s.reglages.hpGains = gains
            g.noeuds = [t, b, s]
            _ = g.relier(t.id, b.id); _ = g.relier(b.id, s.id)
            var h = Graphe()
            var e = Noeud(type: .entree, x: 0, y: 0); e.reglages.peripheriqueUID = Pilote.uid
            let r = Noeud(type: .enregistreur, x: 0, y: 0)
            h.noeuds = [e, r]
            _ = h.relier(e.id, r.id)
            let emetteur = Moteur(), ecoute = Moteur()
            do {
                _ = try emetteur.demarrer(g, dossierEnregistrements: dossier)
                _ = try ecoute.demarrer(h, dossierEnregistrements: dossier)
            } catch {
                emetteur.arreter(); ecoute.arreter()
                Journal.shared.log("TEST RÉPARTITION : ERREUR \(error)"); return
            }
            let url = ecoute.enregistreurs.first?.url
            try? await Task.sleep(for: .milliseconds(1500))
            ecoute.arreter(); emetteur.arreter()
            guard let url, let p = try? FichierMontage.lire(url) else { bilan.append("\(mode) illisible"); ok = false; continue }
            try? FileManager.default.removeItem(at: url)
            // La dernière seconde, après l'amorce des deux moteurs.
            let debut = max(0, p.images - Int(p.fe))
            func efficace(_ x: [Float]) -> Double {
                let n = p.images - debut
                guard n > 0 else { return 0 }
                return (x[debut...].reduce(0.0) { $0 + Double($1 * $1) } / Double(n)).squareRoot()
            }
            let mg = efficace(p.g), md = efficace(p.d)
            // ± 5 % du niveau plein : la tonalité et la carte sont exactes.
            let bon = abs(mg - ag) < plein * 0.05 && abs(md - ad) < plein * 0.05
            ok = ok && bon
            bilan.append(String(format: "%@ %@ %@ : G %.4f D %.4f (attendu %.4f et %.4f) %@", mode.nom, actifs.map { $0 ? "1" : "0" }.joined(), gains.map { String(format: "%.1f", $0) }.joined(separator: "/"), mg, md, ag, ad, bon ? "juste" : "FAUX"))
        }
        Journal.shared.log("TEST RÉPARTITION \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }
}
#endif
