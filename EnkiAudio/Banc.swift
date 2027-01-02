//
//  Banc.swift
//  Eko
//
//  Banc des effets, hors temps réel : chaque traitement reçoit un signal
//  connu et le résultat est comparé à la valeur théorique. Résultats dans le
//  journal. Lancé au démarrage en débogage, et depuis le panneau.
//

#if DEBUG
// Debug seulement : il se sert du plugin VST3 d'essai, absent en Release, et
// personne ne le lance dans une version publiée.
import Foundation
import CryptoKit
import AppKit
import Accelerate
import AudioToolbox
import AVFoundation
import CoreGraphics
import Synchronization
import Security

enum Banc {
    /// 48 kHz, 1 s de signal par essai : assez pour que les effets à
    /// constante de temps (volume lissé, compresseur) atteignent leur régime.
    static let fe = 48_000.0
    static let n = 48_000

    static func lancer() {
        VeilleFilPrincipal.occuper("banc des effets")
        defer { VeilleFilPrincipal.liberer() }
        let j = Journal.shared
        var reussis = 0, total = 0
        func verifier(_ nom: String, _ mesure: Double, _ attendu: Double, tolerance: Double, unite: String = "") {
            total += 1
            let ok = abs(mesure - attendu) <= tolerance
            if ok { reussis += 1 }
            let f = { (v: Double) in String(format: "%.3f", locale: .francais, v) }
            j.log("BANC \(ok ? "OK    " : "ÉCHEC ") \(nom) : mesuré \(f(mesure))\(unite), attendu \(f(attendu))\(unite) ± \(f(tolerance))")
        }
        /// Pour un seuil : la mesure doit rester sous le plafond.
        func verifierAuPlus(_ nom: String, _ mesure: Double, _ plafond: Double, unite: String = "") {
            total += 1
            let ok = mesure <= plafond
            if ok { reussis += 1 }
            let f = { (v: Double) in String(format: "%.3f", locale: .francais, v) }
            j.log("BANC \(ok ? "OK    " : "ÉCHEC ") \(nom) : mesuré \(f(mesure))\(unite), attendu au plus \(f(plafond))\(unite)")
        }

        // Volume -6 dB : rapport de niveau 10^(-6/20) = 0,501.
        do {
            let (g, d) = sinus(1000, 0.5)
            let t = Volume(); t.regler(gainDB: -6, muet: false)
            traiterParBlocs(t, g, d)
            verifier("Volume -6 dB, rapport de niveau", rms(g, fin: true) / (0.5 / 2.0.squareRoot()), 0.501, tolerance: 0.005)
        }
        // Volume coupé : silence.
        do {
            let (g, d) = sinus(1000, 0.5)
            let t = Volume(); t.regler(gainDB: 0, muet: true)
            traiterParBlocs(t, g, d)
            verifier("Volume coupé, niveau restant", rms(g, fin: true), 0, tolerance: 0.001)
        }
        // Balance tout à droite : gauche à 0, droite intacte.
        do {
            let (g, d) = sinus(1000, 0.5)
            let t = Balance(); t.position.valeur = 1
            traiterParBlocs(t, g, d)
            verifier("Balance à droite, niveau gauche", rms(g), 0, tolerance: 0.001)
            verifier("Balance à droite, niveau droit", rms(d), 0.354, tolerance: 0.002)
        }
        // Mono : gauche = sinus, droite = 0 → les deux valent la moitié.
        do {
            let (g, d) = sinus(1000, 0.5)
            d.update(repeating: 0, count: n)
            let t = Canaux(); t.mode.store(ModeCanaux.mono.rawValue, ordering: .relaxed)
            traiterParBlocs(t, g, d)
            verifier("Canaux mono, niveau droit", rms(d), 0.177, tolerance: 0.002)
        }
        // Égaliseur : +6 dB sur la bande 1 kHz, sinus de 1 kHz → +6 dB.
        do {
            let (g, d) = sinus(1000, 0.25)
            let t = Egaliseur()
            var bandes = [Double](repeating: 0, count: 10); bandes[5] = 6
            t.regler(bandesDB: bandes, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Égaliseur +6 dB à 1 kHz, gain à 1 kHz", db(rms(g, fin: true) / (0.25 / 2.0.squareRoot())), 6, tolerance: 0.3, unite: " dB")
        }
        do {
            // Même réglage, sinus de 63 Hz, quatre octaves plus bas : quasi intact.
            let (g, d) = sinus(63, 0.25)
            let t = Egaliseur()
            var bandes = [Double](repeating: 0, count: 10); bandes[5] = 6
            t.regler(bandesDB: bandes, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Égaliseur +6 dB à 1 kHz, gain à 63 Hz", db(rms(g, fin: true) / (0.25 / 2.0.squareRoot())), 0, tolerance: 0.3, unite: " dB")
        }
        // Passe-haut 1 kHz, 2e ordre : -40 dB une décade plus bas (100 Hz).
        do {
            let (g, d) = sinus(100, 0.5)
            let t = Filtre(); t.regler(type: .passeHaut, frequence: 1000, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Passe-haut 1 kHz, gain à 100 Hz", db(rms(g, fin: true) / (0.5 / 2.0.squareRoot())), -40, tolerance: 1, unite: " dB")
        }
        do {
            let (g, d) = sinus(10000, 0.5)
            let t = Filtre(); t.regler(type: .passeHaut, frequence: 1000, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Passe-haut 1 kHz, gain à 10 kHz", db(rms(g, fin: true) / (0.5 / 2.0.squareRoot())), 0, tolerance: 0.2, unite: " dB")
        }
        // Passe-bas 1 kHz : -3 dB à la fréquence de coupure (Butterworth).
        do {
            let (g, d) = sinus(1000, 0.5)
            let t = Filtre(); t.regler(type: .passeBas, frequence: 1000, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Passe-bas 1 kHz, gain à 1 kHz", db(rms(g, fin: true) / (0.5 / 2.0.squareRoot())), -3.01, tolerance: 0.2, unite: " dB")
        }
        // Limiteur, plafond -6 dB, sinus à 0 dBFS : la crête ne dépasse jamais 0,501.
        do {
            let (g, d) = sinus(1000, 1)
            let t = Limiteur(); t.regler(plafondDB: -6, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Limiteur -6 dB, crête maximale", Double(crete(g)), 0.501, tolerance: 0.001)
        }
        // Porte de bruit (13/11) : sinus à -20 dBFS pendant 0,3 s puis à
        // -60 dBFS (sous le seuil de -45) ; maintien 200 ms, fermeture 50 ms.
        // Ouverte : le son passe à 0,1 dB près. Fermée, sur les 100 dernières
        // ms : baissé de 80 dB (plage), à 3 dB près.
        do {
            let (g, d) = sinus(1000, 0.1)
            let bascule = Int(fe * 0.3)
            for i in bascule..<n { g[i] *= 0.01; d[i] *= 0.01 }
            let t = PorteBruit()
            t.regler(seuilDB: -45, plageDB: 80, attaqueMs: 1, maintienMs: 200, relacheMs: 50, fe: fe)
            traiterParBlocs(t, g, d)
            var s1 = 0.0
            for i in Int(fe * 0.1)..<Int(fe * 0.25) { s1 += Double(g[i] * g[i]) }
            let ouverte = db((s1 / (fe * 0.15)).squareRoot() / (0.1 / 2.0.squareRoot()))
            verifier("Porte de bruit ouverte sur une voix à -20 dBFS, gain", ouverte, 0, tolerance: 0.1, unite: " dB")
            let fermee = db(rms(g, fin: true) / (0.001 / 2.0.squareRoot()))
            verifier("Porte de bruit fermée sur un son à -60 dBFS, baisse", fermee, -80, tolerance: 3, unite: " dB")
        }
        // Silence appris (14/11) : un bruit de pièce figuré par un sinus de
        // crête -50 dBFS, 0,2 s d'apprentissage ; la crête apprise doit être
        // -50 dB à 0,1 dB près, et le relevé du journal le même fond.
        do {
            let (g, d) = sinus(1000, 0.003162)
            let t = PorteBruit()
            t.regler(seuilDB: -45, plageDB: 80, attaqueMs: 1, maintienMs: 200, relacheMs: 50, fe: fe)
            t.apprendre(secondes: 0.2, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Porte de bruit, silence appris (crête à -50 dBFS)", Double(t.silenceAppris.withLock { $0 } ?? -120), -50, tolerance: 0.1, unite: " dB")
            verifier("Porte de bruit, fond relevé pour le journal", Double(t.relever()?.fondDB ?? -120), -50, tolerance: 0.1, unite: " dB")
        }
        // Dé-esseur 6 kHz, seuil -30 dB, 12 dB au plus : un 1 kHz à -10 dBFS
        // (la voix) passe intact ; un 9 kHz au même niveau (un « s ») baisse
        // d'au moins 6 dB.
        do {
            let (g, d) = sinus(1000, 0.316)
            let t = DeEsseur(); t.regler(frequence: 6000, seuilDB: -30, reductionMaxDB: 12, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Dé-esseur, voix à 1 kHz gardée", db(rms(g, fin: true) / (0.316 / 2.0.squareRoot())), 0, tolerance: 0.3, unite: " dB")
            let (g2, d2) = sinus(9000, 0.316)
            let t2 = DeEsseur(); t2.regler(frequence: 6000, seuilDB: -30, reductionMaxDB: 12, fe: fe)
            traiterParBlocs(t2, g2, d2)
            verifierAuPlus("Dé-esseur, sifflante à 9 kHz baissée", db(rms(g2, fin: true) / (0.316 / 2.0.squareRoot())), -6, unite: " dB")
        }
        // Loudness en direct (13/11), EBU Tech 3341 cas 1 : sinus 997 Hz
        // stéréo à -23 dBFS pendant 10 s → -23,0 LUFS en court terme et en
        // intégrée, comme l'Éditeur.
        do {
            let t = MesureLoudness(); t.regler(fe: fe)
            let a = Float(pow(10, -23.0 / 20))
            var g = [Float](repeating: 0, count: 512), dd = [Float](repeating: 0, count: 512)
            var k = 0
            while k < Int(fe * 10) {
                for i in 0..<512 { let v = a * Float(sin(2 * .pi * 997 * Double(k + i) / fe)); g[i] = v; dd[i] = v }
                g.withUnsafeMutableBufferPointer { pg in dd.withUnsafeMutableBufferPointer { pd in t.traiter(pg.baseAddress!, pd.baseAddress!, 512) } }
                k += 512
            }
            t.remettre.store(false, ordering: .relaxed)
            verifier("Loudness en direct, court terme d'un sinus à -23 dBFS", Double(t.courtTerme.valeur), -23, tolerance: 0.1, unite: " LUFS")
            verifier("Loudness en direct, intégrée d'un sinus à -23 dBFS", Double(MesureLoudness.integrer(t.blocsPourBanc)), -23, tolerance: 0.1, unite: " LUFS")
        }
        // Compresseur seuil -20 dB, 4:1, crête d'entrée -6 dB : en régime, la
        // crête de sortie vaut -20 + (14 / 4) = -16,5 dB. Tolérance large : le
        // détecteur suit la crête instantanée d'un sinus, il ondule.
        do {
            let (g, d) = sinus(1000, 0.501)
            let t = Compresseur()
            t.regler(seuilDB: -20, ratio: 4, attaqueMs: 5, relacheMs: 100, compensationDB: 0, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Compresseur -20 dB 4:1, crête de sortie", db(Double(crete(g, fin: true))), -16.5, tolerance: 1.5, unite: " dB")
        }
        // Délai 10 ms à 48 kHz : une impulsion à l'échantillon 0 ressort à 480.
        do {
            let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
            g.initialize(repeating: 0, count: n); d.initialize(repeating: 0, count: n)
            g[0] = 1; d[0] = 1
            let t = Delai(); t.regler(ms: 10, fe: fe)
            traiterParBlocs(t, g, d)
            let position = (0..<n).first { g[$0] > 0.5 } ?? -1
            verifier("Délai 10 ms, position de l'impulsion", Double(position), 480, tolerance: 0, unite: " éch.")
            g.deallocate(); d.deallocate()
        }
        // Générateur -20 dB : amplitude 0,1, valeur efficace 0,0707.
        do {
            let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
            let t = Generateur(); t.frequence.valeur = 440; t.amplitude.valeur = dbVersLineaire(-20)
            t.remplir(g, d, n, fe: fe)
            verifier("Tonalité -20 dB, valeur efficace", rms(g), 0.0707, tolerance: 0.001)
            g.deallocate(); d.deallocate()
        }
        // Graves +6 dB : à 30 Hz, le son doit monter exactement comme la
        // courbe affichée ; à 1 kHz, rien ne change.
        do {
            let (g, d) = sinus(30, 0.25)
            let t = GravesAigus(); t.regler(gravesDB: 6, aigusDB: 0, fe: fe)
            traiterParBlocs(t, g, d)
            let attendu = Reponse.gainDB(GravesAigus.filtres(gravesDB: 6, aigusDB: 0, fe: fe)[0], 30)
            verifier("Graves +6 dB, gain à 30 Hz (selon la courbe)", db(rms(g, fin: true) / (0.25 / 2.0.squareRoot())), attendu, tolerance: 0.2, unite: " dB")
        }
        do {
            let (g, d) = sinus(1000, 0.25)
            let t = GravesAigus(); t.regler(gravesDB: 6, aigusDB: 6, fe: fe)
            traiterParBlocs(t, g, d)
            // À 1 kHz, une décade de chaque charnière : moins de 0,3 dB d'effet.
            verifier("Graves et aigus +6 dB, gain à 1 kHz", db(rms(g, fin: true) / (0.25 / 2.0.squareRoot())), 0, tolerance: 0.3, unite: " dB")
        }
        // Panoramique au centre : un son identique à gauche et à droite ne change pas.
        do {
            let (g, d) = sinus(1000, 0.5)
            let t = Panoramique()
            traiterParBlocs(t, g, d)
            verifier("Panoramique au centre, niveau gauche", rms(g, fin: true), 0.354, tolerance: 0.002)
        }
        // Panoramique tout à gauche : la droite se tait, la gauche prend +3 dB.
        do {
            let (g, d) = sinus(1000, 0.5)
            let t = Panoramique(); t.position.valeur = -1
            traiterParBlocs(t, g, d)
            verifier("Panoramique à gauche, niveau droit", rms(d, fin: true), 0, tolerance: 0.001)
            verifier("Panoramique à gauche, niveau gauche", rms(g, fin: true), 0.5, tolerance: 0.003)
        }
        // Largeur 0 % : gauche et droite deviennent identiques.
        do {
            let (g, d) = sinus(1000, 0.5)
            for i in 0..<n { d[i] *= 0.5 }
            let t = Stereo(); t.regler(largeur: 0, enrichir: 0, fe: fe)
            traiterParBlocs(t, g, d)
            var e = 0.0
            for i in 0..<n { e = max(e, Double(abs(g[i] - d[i]))) }
            verifier("Largeur 0 %, écart gauche droite", e, 0, tolerance: 0.0001)
        }
        // Enrichir le mono : de la largeur apparaît, mais la somme mono reste
        // exactement le son d'origine.
        do {
            let (g, d) = sinus(1000, 0.5)
            let (og, _) = sinus(1000, 0.5)
            let t = Stereo(); t.regler(largeur: 1, enrichir: 1, fe: fe)
            traiterParBlocs(t, g, d)
            var ecartMono = 0.0, cote = 0.0
            for i in 0..<n {
                ecartMono = max(ecartMono, Double(abs((g[i] + d[i]) * 0.5 - og[i])))
                cote += Double((g[i] - d[i]) * (g[i] - d[i])) / 4
            }
            verifier("Enrichir le mono, écart de la somme mono", ecartMono, 0, tolerance: 0.0001)
            // Côté de synthèse : moitié du milieu, retardé et sans graves. Un
            // sinus de 1 kHz passe le passe-haut de 300 Hz presque entier :
            // valeur efficace attendue 0,354 × 0,5 = 0,177.
            verifier("Enrichir le mono, valeur efficace du côté", (cote / Double(n)).squareRoot(), 0.177, tolerance: 0.01)
        }
        // Boost : sinus à -43 dBFS efficaces, cible -20, remontée maximale
        // 18 dB. Après 8 s, le gain a parcouru 1 - e^(-8/2) = 98,2 % du chemin
        // de 1 à 7,94 (gain linéaire) : 7,82, soit 17,9 dB.
        do {
            let t = Boost(); t.regler(cibleDB: -20, maxDB: 18, fe: fe)
            for _ in 0..<8 {
                let (g, d) = sinus(1000, 0.01)
                traiterParBlocs(t, g, d)
            }
            verifier("Boost d'un son faible après 8 s", Double(t.gainDB.valeur), 17.9, tolerance: 0.3, unite: " dB")
        }
        // Boost d'un son déjà fort (-9 dBFS efficaces) : aucun gain, et jamais
        // de crête au-dessus de -1 dBFS.
        do {
            let t = Boost(); t.regler(cibleDB: -20, maxDB: 18, fe: fe)
            let (g, d) = sinus(1000, 0.5)
            traiterParBlocs(t, g, d)
            verifier("Boost d'un son fort, gain", Double(t.gainDB.valeur), 0, tolerance: 0.1, unite: " dB")
            verifierAuPlus("Boost, crête maximale", Double(crete(g)), 0.891)
        }
        // Anti-ronflement 50 Hz : le 50 Hz disparaît, le 1 kHz passe intact.
        do {
            let (g, d) = sinus(50, 0.5)
            let t = AntiRonflement(); t.regler(secteurHz: 50, harmoniques: 4, fe: fe)
            traiterParBlocs(t, g, d)
            verifierAuPlus("Anti-ronflement, 50 Hz restant", db(rms(g, fin: true) / (0.5 / 2.0.squareRoot())), -30, unite: " dB")
        }
        do {
            let (g, d) = sinus(1000, 0.5)
            let t = AntiRonflement(); t.regler(secteurHz: 50, harmoniques: 4, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Anti-ronflement, gain à 1 kHz", db(rms(g, fin: true) / (0.5 / 2.0.squareRoot())), 0, tolerance: 0.1, unite: " dB")
        }
        // Égaliseur paramétrique : cloche +6 dB à 2 kHz, sinus de 2 kHz.
        do {
            let (g, d) = sinus(2000, 0.25)
            var bandes = BandeParam.parDefaut
            bandes[2] = BandeParam(forme: .cloche, frequence: 2000, gainDB: 6, q: 1)
            let t = EgaliseurParam(); t.regler(bandes, fe: fe)
            traiterParBlocs(t, g, d)
            verifier("Égaliseur paramétrique +6 dB à 2 kHz", db(rms(g, fin: true) / (0.25 / 2.0.squareRoot())), 6, tolerance: 0.3, unite: " dB")
        }
        // VU-mètre : sinus à -18 dBFS efficaces → 0 VU ; à 300 ms, l'aiguille
        // a fait 99 % de sa course (en amplitude).
        do {
            let (g, d) = sinus(1000, Float(0.1259 * 2.0.squareRoot()))
            let t = VuMetre(); t.regler(fe: fe)
            // 300 ms à 48 kHz : 14 400 images.
            var i = 0
            while i < 14_400 { t.traiter(g + i, d + i, min(512, 14_400 - i)); i += 512 }
            let a300 = Double(t.vuG.valeur)
            while i < n { t.traiter(g + i, d + i, min(512, n - i)); i += 512 }
            verifier("VU-mètre, sinus à -18 dBFS, lecture", Double(t.vuG.valeur), 0, tolerance: 0.2, unite: " VU")
            verifier("VU-mètre, course à 300 ms", pow(10, (a300 - Double(t.vuG.valeur)) / 20), 0.99, tolerance: 0.01)
        }
        // Aiguillage : le mélange des entrées, appelé directement.
        do {
            let (g0, d0) = sinus(1000, 0.25), (g1, d1) = sinus(1000, 0.25)
            let sg = UnsafeMutablePointer<Float>.allocate(capacity: n), sd = UnsafeMutablePointer<Float>.allocate(capacity: n)
            tampons += [sg, sd]
            let pg = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: 5)
            let pd = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: 5)
            let pr = UnsafeMutablePointer<Bool>.allocate(capacity: 5)
            defer { pg.deallocate(); pd.deallocate(); pr.deallocate() }
            for k in 0..<5 { (pg + k).initialize(to: k == 1 ? g1 : g0); (pd + k).initialize(to: k == 1 ? d1 : d0); (pr + k).initialize(to: k < 2) }
            let e = Entrees(g: pg, d: pd, presente: pr, nombre: 5)

            // Mixeur : deux sinus identiques d'amplitude 0,25 → 0,5, soit 0,354 efficaces.
            let m = Mixeur(); m.regler(gainsDB: [0, 0, 0, 0, 0], muets: [false, false, false, false, false])
            m.melanger(e, sg, sd, n)
            verifier("Mixeur, deux entrées à 0 dB", rms(sg, fin: true), 0.354, tolerance: 0.002)
            m.regler(gainsDB: [0, 0, 0, 0, 0], muets: [false, true, false, false, false])
            m.melanger(e, sg, sd, n)
            verifier("Mixeur, entrée 2 coupée", rms(sg, fin: true), 0.177, tolerance: 0.002)

            // Sélecteur : l'entrée 2 est muette ; la choisir donne le silence.
            for i in 0..<n { g1[i] = 0; d1[i] = 0 }
            let sel = Selecteur(); sel.regler(1, fe: fe)
            sel.melanger(e, sg, sd, n)
            verifier("Sélecteur sur l'entrée 2 (muette)", rms(sg, fin: true), 0, tolerance: 0.0005)
            sel.regler(0, fe: fe)
            sel.melanger(e, sg, sd, n)
            verifier("Sélecteur revenu sur l'entrée 1", rms(sg, fin: true), 0.177, tolerance: 0.002)

            // Ducking : musique à 0,5 crête, voix forte → musique baissée de
            // 15 dB : 0,354 × 10^(-15/20) = 0,0629 efficaces.
            for i in 0..<n { let v = Float(sin(2 * Double.pi * 300 * Double(i) / fe)) * 0.5; g1[i] = v; d1[i] = v }
            for i in 0..<n { g0[i] *= 2; d0[i] *= 2 }
            let duck = Ducking()
            duck.regler(seuilDB: -40, profondeurDB: -15, relacheMs: 600, melanger: false, fe: fe)
            duck.melanger(e, sg, sd, n)
            verifier("Ducking, musique sous la voix", rms(sg, fin: true), 0.0629, tolerance: 0.002)
            // Sans voix (rond 2 vide), la musique passe entière… après la
            // relâche de 600 ms et la remontée de 300 ms : on traite 2 s.
            pr[1] = false
            duck.melanger(e, sg, sd, n)
            duck.melanger(e, sg, sd, n)
            verifier("Ducking, musique seule", rms(sg, fin: true), 0.354, tolerance: 0.002)
        }
        // Hôte Audio Unit : le passe-bas d'Apple (AULowpass, coupure 6900 Hz
        // par défaut) branché par notre rendu. Un 100 Hz passe entier, un
        // 18 kHz, plus d'une octave au-dessus de la coupure, perd plus de 12 dB.
        do {
            let installes = CatalogueAU.installes
            j.log("BANC Audio Units installés : \(installes.count) (\(installes.filter { $0.fabricant == kAudioUnitManufacturer_Apple }.count) d'Apple)")
            let desc = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_LowPassFilter,
                                                 componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
            do {
                let u = try AUAudioUnit(componentDescription: desc, options: [])
                let t = try TraitementAU(unite: u, fe: fe)
                let (g, d) = sinus(100, 0.5)
                traiterParBlocs(t, g, d)
                verifier("Audio Unit AULowpass, gain à 100 Hz", db(rms(g, fin: true) / (0.5 / 2.0.squareRoot())), 0, tolerance: 0.3, unite: " dB")
                let (g2, d2) = sinus(18_000, 0.5)
                traiterParBlocs(t, g2, d2)
                verifierAuPlus("Audio Unit AULowpass, gain à 18 kHz", db(rms(g2, fin: true) / (0.5 / 2.0.squareRoot())), -12, unite: " dB")
                verifier("Audio Unit AULowpass, rendus refusés (dernier code \(t.dernierStatut.load(ordering: .relaxed)))", Double(t.erreurs.load(ordering: .relaxed)), 0, tolerance: 0)
            } catch {
                verifier("Audio Unit AULowpass chargé (\(error))", 0, 1, tolerance: 0)
            }
        }
        // Noms des enregistrements : le profil et la date se relisent.
        do {
            let a = Enregistrements.analyser("Film du soir 2026-10-25 13.30.12")
            let c = Calendar.current.dateComponents([.hour, .minute, .second], from: a?.date ?? .distantPast)
            let ok = a?.profil == "Film du soir" && c.hour == 13 && c.minute == 30 && c.second == 12
            verifier("Enregistrements, profil et date relus du nom", ok ? 1 : 0, 1, tolerance: 0)
        }
        // Préréglages : enregistré, retrouvé à l'identique, puis supprimé.
        do {
            var v = Noeud(type: .volume, x: 0, y: 0); v.reglages.gainDB = -7.5
            let p = Prereglages.shared
            p.enregistrer("Essai du banc", depuis: v)
            let retrouve = p.tous[Prereglages.cle(v)]?["Essai du banc"]?.gainDB
            p.supprimer("Essai du banc", pour: v)
            let ok = retrouve == -7.5 && !p.noms(v).contains("Essai du banc")
            verifier("Préréglage enregistré, relu puis supprimé", ok ? 1 : 0, 1, tolerance: 0)
        }
        // Programmation : lundi 20 h pendant 2 h ; vendredi 23 h pendant 3 h,
        // qui déborde sur samedi. Le 26/10/2026 est un lundi.
        do {
            let cal = Calendar.current
            func date(_ j: Int, _ h: Int, _ m: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 10, day: j, hour: h, minute: m))! }
            let lundi = Creneau(jours: [2], heure: 20, minute: 0, dureeMinutes: 120)
            let vendredi = Creneau(jours: [6], heure: 23, minute: 0, dureeMinutes: 180)
            let cas: [(Bool, Bool)] = [
                (Programmateur.plage(lundi, contenant: date(26, 21, 0)) != nil, true),
                (Programmateur.plage(lundi, contenant: date(26, 22, 30)) != nil, false),
                (Programmateur.plage(lundi, contenant: date(27, 21, 0)) != nil, false),
                (Programmateur.plage(vendredi, contenant: date(31, 1, 0)) != nil, true),
                (Programmateur.plage(vendredi, contenant: date(31, 2, 30)) != nil, false),
            ]
            verifier("Programmation, 5 cas de créneaux (dont minuit passé)", Double(cas.filter { $0.0 == $0.1 }.count), 5, tolerance: 0)
        }
        // Time Shift : le signal vaut son numéro d'image, on lit donc
        // directement où en est la lecture.
        do {
            let t = TimeShift(fe: fe)
            let g = UnsafeMutablePointer<Float>.allocate(capacity: 512), d = UnsafeMutablePointer<Float>.allocate(capacity: 512)
            defer { g.deallocate(); d.deallocate() }
            var compteur = 0
            func bloc() -> Float {
                for i in 0..<512 { g[i] = Float(compteur + i); d[i] = g[i] }
                compteur += 512
                t.traiter(g, d, 512)
                return g[511]
            }
            // 1 s en direct : la sortie égale l'entrée.
            var derniere: Float = 0
            for _ in 0..<93 { derniere = bloc() }
            verifier("Time Shift en direct, retard", Double(Float(compteur - 1) - derniere), 0, tolerance: 0, unite: " images")
            // 0,5 s de pause (47 blocs = 24 064 images), puis lecture.
            t.pause.store(true, ordering: .relaxed)
            for _ in 0..<47 { _ = bloc() }
            t.pause.store(false, ordering: .relaxed)
            derniere = bloc()
            verifier("Time Shift après 24 064 images de pause, retard", Double(Float(compteur - 1) - derniere), 24_064, tolerance: 0, unite: " images")
            // Reculer de 10 s n'est possible que dans ce qui a été gardé : 1,5 s.
            _ = t.saut.add(480_000, ordering: .relaxed)
            derniere = bloc()
            verifierAuPlus("Time Shift, recul borné au son gardé", Double(Float(compteur - 1) - derniere), Double(compteur))
            t.auDirect.store(true, ordering: .relaxed)
            derniere = bloc()
            verifier("Time Shift, retour au direct", Double(Float(compteur - 1) - derniere), 0, tolerance: 0, unite: " images")
        }
        // Anti-clics : 10 clics de 0,8 sur un sinus. Après réparation, plus
        // aucun écart de plus de 0,05 avec le sinus d'origine ; un sinus
        // propre ressort identique (aucun faux clic).
        do {
            let (g, d) = sinus(440, 0.5)
            let (og, _) = sinus(440, 0.5)
            for k in 0..<10 { let i = 4_000 + k * 4_000; g[i] += 0.8; d[i] += 0.8 }
            let t = Declick()
            traiterParBlocs(t, g, d)
            var ecart: Float = 0
            for i in 1_000..<n { ecart = max(ecart, abs(g[i] - og[i - Declick.marge])) }
            verifierAuPlus("Anti-clics, plus grand écart après réparation", Double(ecart), 0.05)
            verifier("Anti-clics, clics comptés", Double(t.clics.load(ordering: .relaxed)), 20, tolerance: 0)
            let (g2, d2) = sinus(440, 0.5)
            let t2 = Declick()
            traiterParBlocs(t2, g2, d2)
            verifier("Anti-clics sur un sinus propre, clics comptés", Double(t2.clics.load(ordering: .relaxed)), 0, tolerance: 0)
        }
        // Réduction de bruit à 0 dB : le son ressort intact, retardé de 1024 images.
        do {
            let (g, d) = sinus(1000, 0.5)
            let (og, _) = sinus(1000, 0.5)
            let t = Denoise(); t.regler(reductionDB: 0)
            traiterParBlocs(t, g, d)
            var ecart: Float = 0
            for i in 2_048..<n { ecart = max(ecart, abs(g[i] - og[i - 1024])) }
            verifierAuPlus("Réduction de bruit à 0 dB, écart avec l'original", Double(ecart), 0.001)
            if ecart > 0.001 {
                // Diagnostic : décalage qui colle le mieux, et rapport de niveau.
                var meilleur = (0, Float.infinity)
                for lag in 0..<2048 {
                    var e: Float = 0
                    for i in 4_096..<8_192 { e = max(e, abs(g[i] - og[i - lag])) }
                    if e < meilleur.1 { meilleur = (lag, e) }
                }
                j.log("BANC diagnostic réduction de bruit : meilleur décalage \(meilleur.0), écart \(meilleur.1), crête de sortie \(crete(g, fin: true))")
            }
        }
        // Réduction de bruit à 12 dB : salves de sinus 1 kHz à 0,3 plus bruit blanc
        // de 0,03 efficaces. Après 2 s d'apprentissage, le bruit restant doit
        // perdre au moins 6 dB, le sinus garder son niveau à 1 dB près.
        do {
            let t = Denoise(); t.regler(reductionDB: 12)
            var alea = SystemRandomNumberGenerator()
            let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
            let pur = UnsafeMutablePointer<Float>.allocate(capacity: n), bruit = UnsafeMutablePointer<Float>.allocate(capacity: n)
            tampons += [g, d, pur, bruit]
            for passe in 0..<3 {
                for i in 0..<n {
                    // Bruit uniforme ±0,052 : valeur efficace 0,052 / √3 = 0,03.
                    let b = Float.random(in: -0.052...0.052, using: &alea)
                    // Sinus par salves de 0,25 s séparées de 0,25 s de silence,
                    // comme une voix : un son continu serait pris pour du bruit
                    // de fond (c'est le principe de la méthode).
                    let salve = (i / 12_000) % 2 == 0
                    pur[i] = salve ? Float(sin(2 * Double.pi * 1000 * Double(passe * n + i) / fe)) * 0.3 : 0
                    bruit[i] = b
                    g[i] = pur[i] + b; d[i] = g[i]
                }
                traiterParBlocs(t, g, d)
            }
            // Dernière seconde : projection sur le sinus retardé de 1024 images
            // pour le niveau du sinus, et le reste pour le bruit.
            var proj = 0.0, ref = 0.0
            for i in 1024..<n {
                let s = Double(pur[i - 1024])
                proj += Double(g[i]) * s; ref += s * s
            }
            let a = proj / ref
            var reste = 0.0
            for i in 1024..<n { let r = Double(g[i]) - a * Double(pur[i - 1024]); reste += r * r }
            let bruitSortie = (reste / Double(n - 1024)).squareRoot()
            verifier("Réduction de bruit, niveau du sinus gardé", db(a), 0, tolerance: 1, unite: " dB")
            verifierAuPlus("Réduction de bruit, bruit restant", db(bruitSortie / 0.03), -6, unite: " dB")
        }
        // Filtre FIR : réponse = 0,5 à l'image 100 ; la sortie doit être
        // l'entrée × 0,5, retardée de 100 + 512 images (le bloc de calcul).
        do {
            var h = [Float](repeating: 0, count: 1_500); h[100] = 0.5
            let t = FiltreFIR(reponse: [h])
            let (g, d) = sinus(1000, 0.5)
            let (og, _) = sinus(1000, 0.5)
            traiterParBlocs(t, g, d)
            var ecart: Float = 0
            for i in 2_000..<n { ecart = max(ecart, abs(g[i] - 0.5 * og[i - 612])) }
            verifierAuPlus("Filtre FIR, écart avec l'attendu", Double(ecart), 0.0001)
        }
        // Files des modules Transcription et Diffusion : créées sans erreur
        // (une capacité qui n'est pas une puissance de deux arrête l'app).
        do {
            let a = CopieTranscription(), b = CopieDiffusion()
            verifier("Files de transcription et de diffusion, capacité en puissance de deux",
                     (a.anneau.capacite & (a.anneau.capacite - 1)) == 0 && (b.anneau.capacite & (b.anneau.capacite - 1)) == 0 ? 1 : 0, 1, tolerance: 0)
        }
        // Témoin de saturation : un sinus d'amplitude 1,2 dépasse 0 dBFS, un
        // sinus à 0,9 non. Le compte se fait à chaque tampon de 512 images.
        do {
            func compter(_ amplitude: Float) -> Int {
                let (g, d) = sinus(1000, amplitude)
                let m = Mesureur()
                var i = 0
                while i < n { let k = min(512, n - i); m.traiter(g + i, d + i, k); i += k }
                return m.satures.exchange(0, ordering: .relaxed)
            }
            verifier("Saturation, sinus à 0,9 : échantillons comptés", Double(compter(0.9)), 0, tolerance: 0)
            verifierAuPlus("Saturation, sinus à 1,2 : aucun échantillon manqué (0 si tous comptés)",
                           compter(1.2) > 20_000 ? 0 : 1, 0)
        }
        // Carte de macOS : le réglage « @macos » donne la carte du système.
        do {
            let sortie = Peripheriques.sortieParDefaut()
            let attendue = Peripheriques.uid(sortie) == Pilote.uid ? Peripheriques.resoudre(Peripheriques.uidSysteme, sortie: true) : sortie
            let bon = Peripheriques.resoudre(Peripheriques.uidSysteme, sortie: true) == attendue
                && Peripheriques.resoudre(Peripheriques.uidSysteme, sortie: false) == Peripheriques.entreeParDefaut()
                && Peripheriques.resoudre(Peripheriques.uidSysteme, sortie: true).map(Peripheriques.uid) != Pilote.uid
            verifier("Carte de macOS suivie, entrée et sortie", bon ? 1 : 0, 1, tolerance: 0)
        }
        // Titre de bloc : une session d'avant (sans « titre ») se relit, le
        // nom reste celui du module ; un titre donné le remplace.
        do {
            let ancien = #"{"id":"6D2B1C9E-1F2A-4B3C-9D4E-5F6A7B8C9D0E","type":"volume","x":0,"y":0,"reglages":{"gainDB":-3}}"#
            var n = try? JSONDecoder().decode(Noeud.self, from: Data(ancien.utf8))
            let avant = n?.nom == TypeModule.volume.nom && n?.reglages.gainDB == -3 && n?.reglages.appsExclues == []
            n?.reglages.titre = "Micro invité"
            verifier("Titre de bloc : ancienne session relue, puis titre affiché", avant && n?.nom == "Micro invité" ? 1 : 0, 1, tolerance: 0)
        }
        // Vumètre de la barre des menus : à 0 dBFS la barre gauche est pleine,
        // à -60 dBFS et moins la droite est vide (on compte les pixels opaques
        // de chaque barre, rail compris à 25 %).
        do {
            let img = IconeNiveaux.image(gauche: 1, droite: 0.0005)
            var plein = 0, vide = 0
            if let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let rep = NSBitmapImageRep(cgImage: cg)
                let w = rep.pixelsWide, h = rep.pixelsHigh
                for y in 0..<h {
                    for x in 0..<w {
                        let a = rep.colorAt(x: x, y: y)?.alphaComponent ?? 0
                        if x < w / 2 && a > 0.9 { plein += 1 }
                        if x >= w / 2 && a > 0.9 { vide += 1 }
                    }
                }
            }
            verifier("Vumètre de la barre des menus : barre pleine à 0 dB, vide à -66 dB",
                     plein > 40 && vide == 0 ? 1 : 0, 1, tolerance: 0)
        }
        // Pupitre : seules les apps réglées sont captées, avec leur volume en dB
        // (200 % = +6,02 dB) et leur sortie (vide : celle de macOS).
        do {
            var r: [String: ReglageApp] = [:]
            r["a"] = ReglageApp(volume: 2, muet: false, sortieUID: "")
            r["b"] = ReglageApp()                                  // neutre : rien
            r["c"] = ReglageApp(volume: 1, muet: false, sortieUID: "X")
            let (g, volumes, _) = Pupitre.graphe(r, noms: [:])
            let va = volumes["a"].flatMap { g.noeud($0) }
            let sa = g.noeuds.first { n in n.type == .sortie && g.liaisons.contains { l in l.de == volumes["a"] && l.vers == n.id } }
            let bon = g.noeuds.count == 6 && g.liaisons.count == 4 && volumes["b"] == nil
                && abs((va?.reglages.gainDB ?? 0) - 6.0206) < 0.001 && sa?.reglages.peripheriqueUID == Peripheriques.uidSysteme
            verifier("Pupitre : graphe des apps réglées", bon ? 1 : 0, 1, tolerance: 0)
            // Effets par app (29/10) : App → Égaliseur → Boost → Volume → Sortie,
            // bandes recopiées ; une app seulement épinglée n'est pas captée.
            var e: [String: ReglageApp] = [:]
            e["d"] = ReglageApp(egaliseur: [3, 0, 0, 0, 0, 0, 0, 0, 0, -3], boost: true)
            e["p"] = ReglageApp(epingle: true)
            let (h, vol2, eqs) = Pupitre.graphe(e, noms: [:])
            let types = h.noeuds.map(\.type)
            let eq = eqs["d"].flatMap { h.noeud($0) }
            let ordre = types == [.application, .egaliseur, .boost, .volume, .sortie] && h.liaisons.count == 4
            let bon2 = ordre && eq?.reglages.bandesDB.first == 3 && vol2["p"] == nil && e["p"]!.neutre && !e["d"]!.neutre
            verifier("Pupitre : effets par app (égaliseur, Boost) et app épinglée sans capture", bon2 ? 1 : 0, 1, tolerance: 0)
        }
        // Blocs agrandis : à la taille de départ rien ne change (172 × 132) ;
        // un bloc non agrandissable reste à 172 ; l'égaliseur s'arrête à 2
        // (344) même demandé à 5 ; les ronds suivent le bord.
        do {
            var vol = Noeud(type: .volume, x: 0, y: 0); vol.reglages.echelleBloc = 3
            var eq = Noeud(type: .egaliseurParam, x: 500, y: 300); eq.reglages.echelleBloc = 5
            let e2 = Mesures.taille(eq)
            let bon = Mesures.taille(Noeud(type: .volume, x: 0, y: 0)) == CGSize(width: 172, height: 132)
                && Mesures.taille(vol).width == 172
                && e2.width == 344 && Mesures.portSortie(eq).x == 500 + e2.width / 2
            if !bon { j.log("BANC tailles : volume \(Mesures.taille(vol)), égaliseur \(e2)") }
            verifier("Blocs agrandis : tailles et ronds", bon ? 1 : 0, 1, tolerance: 0)
        }
        // Profil d'avant l'app audio seule (24/11) : un bloc Écran et son
        // câble vers l'Enregistreur sont sautés, le reste se relit.
        do {
            let e = UUID(), v = UUID(), r = UUID()
            let texte = """
            {"noeuds":[{"id":"\(e)","type":"entree","x":0,"y":0,"reglages":{}},
                       {"id":"\(v)","type":"ecran","x":0,"y":200,"reglages":{"ecranID":1}},
                       {"id":"\(r)","type":"enregistreur","x":300,"y":0,"reglages":{}}],
             "liaisons":[{"id":"\(UUID())","de":"\(e)","vers":"\(r)","entree":0},
                         {"id":"\(UUID())","de":"\(v)","vers":"\(r)","entree":1}]}
            """
            let g = try? JSONDecoder().decode(Graphe.self, from: Data(texte.utf8))
            let bon = g?.noeuds.map(\.type) == [.entree, .enregistreur] && g?.liaisons.count == 1 && g?.liaisons.first?.de == e
            if !bon { j.log("BANC profil avec vidéo : \(g.map { "\($0.noeuds.map(\.type)) \($0.liaisons.count) câble(s)" } ?? "illisible")") }
            verifier("Profil d'avant l'app audio seule : bloc vidéo et son câble sautés, le reste relu", bon ? 1 : 0, 1, tolerance: 0)
        }
        // Mise à jour automatique (23/12) : l'archive trouvée dans une version
        // GitHub, et la signature exigée avant de remplacer l'app.
        do {
            let version: [String: Any] = ["assets": [["name": "Eko-1.1.dmg", "browser_download_url": "https://x/dmg"],
                                                     ["name": "Eko-1.1.zip", "browser_download_url": "https://x/zip"]]]
            let trouvee = InstallationMiseAJour.archive(version)?.absoluteString == "https://x/zip"
                && InstallationMiseAJour.archive(["assets": [["name": "notes.txt", "browser_download_url": "https://x/t"]]]) == nil
            let eko = InstallationMiseAJour.signatureValide(Bundle.main.bundleURL)
            let autre = InstallationMiseAJour.signatureValide(URL(fileURLWithPath: "/System/Applications/Calculator.app"))
            j.log("BANC info mise à jour : signature d'Eko \(eko), de Calculator \(autre) (0 = acceptée)")
            verifier("Mise à jour : archive .zip trouvée, Eko signé accepté, une autre app refusée (3 cas)",
                     Double([trouvee, eko == errSecSuccess, autre != errSecSuccess].filter { $0 }.count), 3, tolerance: 0)
        }
        // Mise à jour comme dans Vigyl (29/12), sans réseau : la version
        // lue sur GitHub, l'empreinte d'un fichier, l'échange de deux apps,
        // la cadence et la couleur de l'icône qui clignote, le menu du clic droit.
        do {
            // 1. La version : « v1.2 », l'archive Eko-1.2.zip de github.com,
            // sa taille et son empreinte. Refusées : une archive servie par un
            // autre site, une version sans taille.
            let bonne: [String: Any] = ["tag_name": "v1.2", "html_url": "https://github.com/emmgr23/Eko/releases/tag/v1.2", "body": "  Notes  ",
                                        "assets": [["name": "Eko-1.2.zip", "browser_download_url": "https://github.com/emmgr23/Eko/releases/download/v1.2/Eko-1.2.zip",
                                                    "size": 31_457_280, "digest": "sha256:ABCDEF"]]]
            var autreSite = bonne; autreSite["assets"] = [["name": "Eko-1.2.zip", "browser_download_url": "https://exemple.com/Eko-1.2.zip", "size": 10]]
            var sansTaille = bonne; sansTaille["assets"] = [["name": "Eko-1.2.zip", "browser_download_url": "https://github.com/a/Eko-1.2.zip"]]
            let p = InstallationMiseAJour.lire(bonne)
            let lue = p?.numero == "1.2" && p?.octets == 31_457_280 && p?.empreinte == "ABCDEF" && p?.notes == "Notes"
            verifier("Mise à jour : version GitHub lue (numéro, taille, empreinte, notes), autre site et taille absente refusés (3 cas)",
                     Double([lue, InstallationMiseAJour.lire(autreSite) == nil, InstallationMiseAJour.lire(sansTaille) == nil].filter { $0 }.count), 3, tolerance: 0)
            // 2. L'empreinte SHA-256 de « abc » (exemple officiel de la norme FIPS 180-2).
            let dossier = FileManager.default.temporaryDirectory.appending(path: "banc-maj-\(UUID().uuidString)", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dossier) }
            let f = dossier.appending(path: "abc.txt")
            try? Data("abc".utf8).write(to: f)
            let e = (try? InstallationMiseAJour.sha256(f)) ?? ""
            verifier("Mise à jour : empreinte SHA-256 de « abc » juste", e == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" ? 1 : 0, 1, tolerance: 0)
            // 3. L'échange d'un seul geste : deux dossiers « .app » avec chacun
            // sa marque ; après l'échange, chacun a celle de l'autre.
            let ancienne = dossier.appending(path: "Eko.app", directoryHint: .isDirectory), neuve = dossier.appending(path: "neuve/Eko.app", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: ancienne, withIntermediateDirectories: true)
            try? FileManager.default.createDirectory(at: neuve, withIntermediateDirectories: true)
            try? Data("1.0".utf8).write(to: ancienne.appending(path: "v")); try? Data("1.2".utf8).write(to: neuve.appending(path: "v"))
            let echange = (try? InstallationMiseAJour.echanger(neuve, avec: ancienne)) != nil
            let lu = { (u: URL) in (try? String(contentsOf: u.appending(path: "v"), encoding: .utf8)) ?? "" }
            verifier("Mise à jour : échange d'un seul geste, la neuve à la place, l'ancienne à côté", echange && lu(ancienne) == "1.2" && lu(neuve) == "1.0" ? 1 : 0, 1, tolerance: 0)
            // 4. Remplacer seulement dans un dossier Applications.
            let places = [InstallationMiseAJour.remplacable(URL(fileURLWithPath: "/Applications/Eko.app")),
                          InstallationMiseAJour.remplacable(URL(fileURLWithPath: "/Users/x/Applications/Eko.app")),
                          !InstallationMiseAJour.remplacable(URL(fileURLWithPath: "/Users/x/Library/Developer/Xcode/DerivedData/E/Build/Products/Debug/Eko.app"))]
            verifier("Mise à jour : remplacement permis dans Applications, refusé depuis Xcode (3 cas)", Double(places.filter { $0 }.count), 3, tolerance: 0)
            // 5. La cadence : 10 teintes par cycle de 3,92 s (2 × (1,4 + 4 × 0,14)),
            // rose tenu 1,4 s au départ, et le cycle revient sur lui-même.
            let t0 = Date(timeIntervalSinceReferenceDate: 3.92 * 1_000)
            var rangs = Set<Int>(), d = t0, pas = 0
            while d < t0.addingTimeInterval(3.92) - 0.0005 { rangs.insert(LueurMiseAJour.rang(d, calme: false).rang); d = LueurMiseAJour.rang(d, calme: false).suivant; pas += 1 }
            let premier = LueurMiseAJour.rang(t0, calme: false), retour = LueurMiseAJour.rang(t0.addingTimeInterval(3.92 + 0.7), calme: false).rang
            let tenue = premier.suivant.timeIntervalSince(t0)
            j.log("BANC info icône de mise à jour : \(rangs.count) teintes, \(pas) changements par cycle, rose tenu \(String(format: "%.3f", tenue)) s")
            verifier("Icône de mise à jour : 10 teintes par cycle de 3,92 s, rose tenu 1,4 s, cycle qui revient", rangs.count == 10 && premier.rang == 0 && abs(tenue - 1.401) < 0.002 && retour == 0 ? 1 : 0, 1, tolerance: 0)
            // 6. La couleur : une image modèle noire repeinte en rose, et plus
            // un modèle. Comparée à un carré de la même couleur dessiné par le
            // même chemin : la lecture en pixels passe par une conversion
            // d'espace de couleur (29/12 : FF5FA8 relu 0,95 0,51 0,71), la même
            // pour les deux.
            let modele = IconeNiveaux.enki(enMarche: true)
            let rose = LueurMiseAJour.teinte(0, sombre: true)
            let peinte = LueurMiseAJour.teinter(IconeNiveaux.egaliseur(niveau: 1, temps: 0), rose)
            let carre = NSImage(size: IconeNiveaux.taille, flipped: false) { r in rose.set(); r.fill(); return true }
            func plusOpaque(_ i: NSImage) -> NSColor? {
                guard let cg = i.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
                let rep = NSBitmapImageRep(cgImage: cg)
                var meilleur: NSColor?, a: CGFloat = 0
                for x in 0..<rep.pixelsWide { for y in 0..<rep.pixelsHigh { if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > a { a = c.alphaComponent; meilleur = c } } }
                return meilleur
            }
            var ecart = 1.0
            if let m = plusOpaque(peinte), let r = plusOpaque(carre) {
                ecart = Double(max(abs(m.redComponent - r.redComponent), abs(m.greenComponent - r.greenComponent), abs(m.blueComponent - r.blueComponent), 1 - m.alphaComponent))
                j.log(String(format: "BANC info icône de mise à jour : pixel %.3f %.3f %.3f, référence %.3f %.3f %.3f", m.redComponent, m.greenComponent, m.blueComponent, r.redComponent, r.greenComponent, r.blueComponent))
            }
            // 0,01 : moins d'un niveau sur 100, invisible.
            verifier("Icône de mise à jour : égaliseur peint exactement en rose, plus en image modèle", ecart < 0.01 && !peinte.isTemplate && modele.isTemplate ? 1 : 0, 1, tolerance: 0)
            // 7. Le menu du clic droit : avec une version prête, la ligne
            // « Mettre à jour vers Eko 1.2… » ; sans, « Chercher une mise à jour… ».
            let maj = MisesAJour.shared
            let avant = (maj.etat, maj.publiee)
            maj.montrerExemple(.disponible(version: "v1.2", page: URL(string: "https://github.com")!), publiee: p)
            let titresPrete = MenuBarre.shared.menu().items.map(\.title)
            maj.montrerExemple(.aJour, publiee: nil)
            let titresAJour = MenuBarre.shared.menu().items.map(\.title)
            maj.montrerExemple(avant.0, publiee: avant.1)
            j.log("BANC info clic droit : \(titresPrete.filter { !$0.isEmpty }.joined(separator: " | "))")
            verifier("Clic droit sur l'icône : Mettre à jour quand une version est prête, Chercher sinon (2 cas)",
                     Double([titresPrete.contains { $0.contains("1.2") }, titresAJour.contains { $0 == L("Check for Updates…", "Chercher une mise à jour…") }].filter { $0 }.count), 2, tolerance: 0)
        }
        // Modèles de session : chaque câble posé (relier refuse un câble
        // impossible) et le graphe se relit à l'identique.
        do {
            var justes = 0
            for m in ModeleSession.allCases {
                let g = Graphe.modele(m)
                let relu = (try? JSONEncoder().encode(g)).flatMap { try? JSONDecoder().decode(Graphe.self, from: $0) }
                if g.liaisons.count == m.nombreLiaisons && relu == g { justes += 1 }
                else { j.log("BANC modèle « \(m.rawValue) » : \(g.liaisons.count) câble(s) sur \(m.nombreLiaisons)") }
            }
            verifier("Modèles de session complets", Double(justes), Double(ModeleSession.allCases.count), tolerance: 0)
            var a = Automatismes(); a.demarrageAuto = true
            let b = (try? JSONEncoder().encode(a)).flatMap { try? JSONDecoder().decode(Automatismes.self, from: $0) }
            verifier("Démarrage automatique du profil gardé", b?.demarrageAuto == true ? 1 : 0, 1, tolerance: 0)
        }
        // Mises à jour : comparaison des versions nombre par nombre.
        do {
            let cas: [(String, String, Bool)] = [("1.10", "1.9", true), ("v1.0", "1.0", false), ("1.0.1", "1.0", true),
                                                  ("1.0", "1.0.1", false), ("v2", "1.9.9", true)]
            verifier("Mises à jour, 5 comparaisons de versions justes",
                     Double(cas.filter { MisesAJour.plusRecente($0.0, que: $0.1) == $0.2 }.count), 5, tolerance: 0)
        }
        // Programmateur installé : lundi et mercredi 21 h 30 deux fois (même
        // heure dans deux créneaux), plus un créneau désactivé. Attendu : 2
        // heures, jours 1 et 3 pour launchd (0 = dimanche).
        do {
            let a = Creneau(actif: true, jours: [2, 4], heure: 21, minute: 30, dureeMinutes: 60)
            let b = Creneau(actif: true, jours: [4], heure: 21, minute: 30, dureeMinutes: 30)
            let c = Creneau(actif: false, jours: [1], heure: 8, minute: 0, dureeMinutes: 60)
            let h = AgentLancement.heures([a, b, c])
            let justes = h.count == 2 && Set(h.compactMap { $0["Weekday"] }) == [1, 3] && h.allSatisfy { $0["Hour"] == 21 && $0["Minute"] == 30 }
            verifier("Programmateur, heures données à launchd", justes ? 1 : 0, 1, tolerance: 0)
        }
        // Icônes de la barre des menus : les 12 symboles existent.
        do {
            let noms = IconeBarre.allCases.filter { !$0.estImage }.flatMap { [$0.symboles.arret, $0.symboles.marche] }
            var manquants = noms.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
            // L'icône Eko : l'image du catalogue doit exister et être en modèle.
            if NSImage(named: "EnkiBarre") == nil { manquants.append("EnkiBarre") }
            // Rendue en vrai : des pixels opaques doivent sortir du dessin.
            let rendu = IconeNiveaux.enki(enMarche: true)
            // Rendu dans une image RGBA connue (2x : 38 × 32 pixels), puis on
            // compte les pixels à plus de 50 % d'opacité.
            var opaques = 0
            if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 38, pixelsHigh: 32, bitsPerSample: 8,
                                          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                          bytesPerRow: 38 * 4, bitsPerPixel: 32),
               let ctx = NSGraphicsContext(bitmapImageRep: rep) {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = ctx
                rendu.draw(in: NSRect(x: 0, y: 0, width: 38, height: 32))
                NSGraphicsContext.restoreGraphicsState()
                if let p = rep.bitmapData {
                    for k in stride(from: 3, to: 38 * 32 * 4, by: 4) where p[k] > 128 { opaques += 1 }
                }
            }
            let source = NSImage(named: "EnkiBarre")
            j.log("BANC info icône Eko : \(Int(rendu.size.width))×\(Int(rendu.size.height)) pt, modèle \(rendu.isTemplate), source \(source.map { "\(Int($0.size.width))×\(Int($0.size.height))" } ?? "absente"), \(opaques) pixels opaques sur 1216")
            if opaques == 0 { manquants.append("EnkiBarre (rendu vide)") }
            // Icône de l'app (EnkiAudioIcon.icon, 28/10) : nom inscrit dans
            // Info.plist par le compilateur du catalogue, et fichiers produits.
            let nomIcone = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String ?? "absent"
            let fichierIcone = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String ?? "absent"
            let ressources = (try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.resourcePath ?? "")) ?? []
            j.log("BANC info icône de l'app : CFBundleIconName \(nomIcone), CFBundleIconFile \(fichierIcone), ressources : \(ressources.filter { $0.hasSuffix(".icns") || $0.hasSuffix(".car") }.joined(separator: ", "))")
            verifier("Icône de l'app EnkiAudioIcon inscrite", nomIcone == "EnkiAudioIcon" ? 1 : 0, 1, tolerance: 0)
            if !manquants.isEmpty { j.log("BANC icônes manquantes : \(manquants.joined(separator: ", "))") }
            verifier("Icônes de la barre des menus introuvables", Double(manquants.count), 0, tolerance: 0)
        }
        // Chaque symbole de module existe dans la version de macOS en cours.
        do {
            let manquants = TypeModule.allCases.map(\.symbole).filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
                + Categorie.allCases.map(\.symbole).filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
            if !manquants.isEmpty { j.log("BANC symboles manquants : \(manquants.joined(separator: ", "))") }
            verifier("Symboles introuvables", Double(manquants.count), 0, tolerance: 0)
        }
        // Courbes affichées : elles doivent dire la même chose que le son.
        do {
            var bandes = [Double](repeating: 0, count: 10); bandes[5] = 6
            let c = Egaliseur.frequences[5]
            let gain = Reponse.egaliseur(bandes).enumerated().min { abs(Reponse.frequences[$0.offset] - c) < abs(Reponse.frequences[$1.offset] - c) }!
            // Le point de courbe le plus proche de 1 kHz est à quelques % près :
            // tolérance de 0,3 dB, comme pour la mesure sur le son.
            verifier("Courbe de l'égaliseur au plus près de 1 kHz", gain.element, 6, tolerance: 0.3, unite: " dB")
            verifier("Courbe du passe-bas 1 kHz à 1 kHz", Reponse.gainDB(Biquad.passeBas(frequence: 1000, q: 0.707, fe: Reponse.fe), 1000), -3.01, tolerance: 0.05, unite: " dB")
        }
        // Coupe au trait sur le canevas.
        do {
            let cable = Geometrie.courbeCable(depart: CGPoint(x: 100, y: 100), arrivee: CGPoint(x: 340, y: 100))
            let travers = [CGPoint(x: 220, y: 40), CGPoint(x: 220, y: 160)]
            let acote = [CGPoint(x: 400, y: 40), CGPoint(x: 400, y: 160)]
            verifier("Coupe : trait en travers d'un câble", Geometrie.croise(travers, cable) ? 1 : 0, 1, tolerance: 0)
            verifier("Coupe : trait à côté du câble", Geometrie.croise(acote, cable) ? 1 : 0, 0, tolerance: 0)
            // Câble en S entre deux blocs décalés (132,120) → (372,252) : le trait
            // vertical à x = 252 doit le toucher quelque part entre y = 120 et 252.
            let s = Geometrie.courbeCable(depart: CGPoint(x: 218, y: 120), arrivee: CGPoint(x: 286, y: 252))
            verifier("Coupe : trait avec un point répété, à côté", Geometrie.croise([CGPoint(x: 400, y: 100), CGPoint(x: 400, y: 100), CGPoint(x: 410, y: 120)], cable) ? 1 : 0, 0, tolerance: 0)
            verifier("Coupe : câble en S", Geometrie.croise([CGPoint(x: 252, y: 60), CGPoint(x: 252, y: 300)], s) ? 1 : 0, 1, tolerance: 0)
        }
        // Sources des haut-parleurs : gauche 0,3, droite 0,7, les 5 modes ;
        // et la conversion d'un profil enregistré avec l'ancien menu.
        do {
            let attendus: [(Float, Float)] = [(0.3, 0.7), (0.7, 0.3), (0.3, 0.3), (0.7, 0.7), (0.5, 0.5)]
            var justes = 0
            for (mode, a) in attendus.enumerated() {
                let g = UnsafeMutablePointer<Float>.allocate(capacity: 4), d = UnsafeMutablePointer<Float>.allocate(capacity: 4)
                g.update(repeating: 0.3, count: 4); d.update(repeating: 0.7, count: 4)
                SourceHautParleurs.appliquer(mode, g, d, 4)
                if (0..<4).allSatisfy({ abs(g[$0] - a.0) < 1e-6 && abs(d[$0] - a.1) < 1e-6 }) { justes += 1 }
                g.deallocate(); d.deallocate()
            }
            // Ancien profil : « haut-parleurs de droite seulement » (5).
            let ancien = #"{"repartition":5}"#.data(using: .utf8)!
            if let r = try? JSONDecoder().decode(Reglages.self, from: ancien),
               r.sourceHP == .mono, r.hpActifs == [false, true] { justes += 1 }
            verifier("Haut-parleurs : 5 sources et conversion d'un ancien profil", Double(justes), 6, tolerance: 0)
        }
        // Canaux 7.1 : canal k à 0,1 × (k+1). Avant : (0,1 ; 0,2). Centre :
        // 0,3 × 0,7071 des deux côtés. Côtés : (0,7 ; 0,8). Tout : gauche
        // 0,1 + 0,7071 × (0,3 + 0,4) + 0,5 + 0,7 = 1,7950.
        do {
            let cs = CanauxSource()
            cs.roles = DispositionFilm.d71.canaux
            let liste = AudioBufferList.allocate(maximumBuffers: 8)
            var plans: [UnsafeMutablePointer<Float>] = []
            for k in 0..<8 {
                let p = UnsafeMutablePointer<Float>.allocate(capacity: 4); p.update(repeating: 0.1 * Float(k + 1), count: 4)
                plans.append(p)
                liste[k] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 16, mData: UnsafeMutableRawPointer(p))
            }
            cs.annoncer(liste, 4)
            let g = UnsafeMutablePointer<Float>.allocate(capacity: 4), d = UnsafeMutablePointer<Float>.allocate(capacity: 4)
            func essai(_ m: UInt16, _ a: Float, _ b: Float) -> Bool { cs.mixer(m, g, d, 4); return abs(g[0] - a) < 1e-4 && abs(d[0] - b) < 1e-4 }
            let justes = [essai(0b11, 0.1, 0.2), essai(0b100, 0.2121, 0.2121), essai(0b1100_0000, 0.7, 0.8),
                          essai(CanauxSource.tous, 1.7950, 0.2 + 0.7071 * 0.7 + 0.6 + 0.8), essai(0, 0, 0)].filter { $0 }.count
            verifier("Canaux 7.1 : 5 mélanges justes (avant, centre, côtés, tout, rien)", Double(justes), 5, tolerance: 0)
            // 7.1.4 : 12 plans, canal k à 0,1 × (k+1). Hauteur : gauche 0,9 +
            // 1,1 = 2,0 ; droite 1,0 + 1,2 = 2,2. Arrière : (0,5 ; 0,6).
            let liste12 = AudioBufferList.allocate(maximumBuffers: 12)
            var plans12: [UnsafeMutablePointer<Float>] = []
            for k in 0..<12 {
                let p = UnsafeMutablePointer<Float>.allocate(capacity: 4); p.update(repeating: 0.1 * Float(k + 1), count: 4)
                plans12.append(p)
                liste12[k] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 16, mData: UnsafeMutableRawPointer(p))
            }
            cs.roles = DispositionFilm.d714.canaux
            cs.annoncer(liste12, 4)
            let hauteur = DispositionFilm.d714.masque & ~DispositionFilm.d71.masque
            let a714 = [essai(hauteur, 2.0, 2.2), essai(0b11_0000, 0.5, 0.6),
                        cs.presentsVus.load(ordering: .relaxed) == DispositionFilm.d714.masque]
            // 5.1 lu dans l'ordre du pilote (L R C LFE Ls Rs) : 6 plans, les
            // arrières sont les plans 5 et 6 → (0,5 ; 0,6) ; pas de côtés → 0.
            cs.roles = DispositionFilm.d51.canaux
            liste12.unsafeMutablePointer.pointee.mNumberBuffers = 6
            cs.annoncer(UnsafeMutableAudioBufferListPointer(liste12.unsafeMutablePointer), 4)
            let a51 = [essai(0b11_0000, 0.5, 0.6), essai(0b1100_0000, 0, 0)]
            let justes2 = (a714 + a51).filter { $0 }.count
            verifier("Dispositions : 7.1.4 (hauteur, arrière, canaux vus) et 5.1 (arrière, côtés absents)", Double(justes2), 5, tolerance: 0)
            plans12.forEach { $0.deallocate() }; liste12.unsafeMutablePointer.deallocate()
            plans.forEach { $0.deallocate() }; liste.unsafeMutablePointer.deallocate(); g.deallocate(); d.deallocate()
        }
        // Stéréo vers surround, à 48 kHz par tampons de 512 images pendant
        // 1 s ; valeurs efficaces mesurées sur la dernière demi-seconde.
        // Centre lu seul : il ressort à -3 dB (0,7071) de chaque côté.
        do {
            let fe = 48000.0, n = 512, blocs = Int(fe) / n
            func passer(_ gauche: (Int) -> Float, _ droite: (Int) -> Float)
                -> (avantG: Double, avantD: Double, centre: Double, basses: Double, arriere: Double, entree: Double) {
                let u = VersSurround(fe: fe)
                let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
                let x = UnsafeMutablePointer<Float>.allocate(capacity: n), y = UnsafeMutablePointer<Float>.allocate(capacity: n)
                defer { g.deallocate(); d.deallocate(); x.deallocate(); y.deallocate() }
                var s = [Double](repeating: 0, count: 6), compte = 0
                for b in 0..<blocs {
                    for i in 0..<n { g[i] = gauche(b * n + i); d[i] = droite(b * n + i) }
                    var e: Double = 0
                    for i in 0..<n { e += Double(g[i] * g[i]) }
                    u.traiter(g, d, n)
                    guard b >= blocs / 2 else { continue }
                    func carre(_ m: UInt16, droiteAussi: Bool = false) -> Double {
                        u.canaux.mixer(m, x, y, n)
                        var t: Double = 0
                        for i in 0..<n { t += Double(droiteAussi ? y[i] * y[i] : x[i] * x[i]) }
                        return t
                    }
                    s[0] += carre(CanalFilm.avantGauche.masque); s[1] += carre(CanalFilm.avantDroit.masque, droiteAussi: true)
                    s[2] += carre(CanalFilm.centre.masque) * 2; s[3] += carre(CanalFilm.basses.masque) * 2
                    s[4] += carre(CanalFilm.surroundGauche.masque); s[5] += e
                    compte += n
                }
                let v = s.map { ($0 / Double(compte)).squareRoot() }
                return (v[0], v[1], v[2], v[3], v[4], v[5])
            }
            let w1k = 2 * Float.pi * 1000 / Float(fe), w40 = 2 * Float.pi * 40 / Float(fe)
            // Voix au milieu (sinus 1 kHz à 0,5 des deux côtés) : tout au
            // centre, 0,5 efficace (0,5 × √2 crête / √2) ; avant et arrière vides.
            let voix = passer({ 0.5 * sin(w1k * Float($0)) }, { 0.5 * sin(w1k * Float($0)) })
            verifier("Stéréo vers surround, voix au centre", voix.centre, 0.5, tolerance: 0.01)
            verifierAuPlus("Stéréo vers surround, voix restée à l'avant (rapport)", voix.avantG / voix.centre, 0.01)
            verifierAuPlus("Stéréo vers surround, voix partie à l'arrière (rapport)", voix.arriere / voix.centre, 0.01)
            // Ambiance : deux bruits indépendants. Presque rien au centre,
            // l'avant intact, de l'ambiance à l'arrière.
            var graine: UInt64 = 0x2545F4914F6CDD1D
            func bruit() -> Float { graine ^= graine << 13; graine ^= graine >> 7; graine ^= graine << 17; return Float(Int64(bitPattern: graine) % 1000) / 2000 }
            let gauches = (0..<(blocs * n)).map { _ in bruit() }, droites = (0..<(blocs * n)).map { _ in bruit() }
            let amb = passer({ gauches[$0] }, { droites[$0] })
            verifierAuPlus("Stéréo vers surround, ambiance au centre (rapport)", amb.centre / amb.entree, 0.15)
            verifier("Stéréo vers surround, avant gardé avec une ambiance (rapport)", amb.avantG / amb.entree, 1, tolerance: 0.05)
            // Arrière : différence (0,7071 du bruit) × ambiance 0,7, puis le
            // passe-bas à 7 kHz ne garde d'un bruit blanc jusqu'à 24 kHz
            // qu'environ 31 % de la puissance (7000 × π / (2√2) / 24000),
            // soit 0,557 en efficace : 0,495 × 0,557 = 0,276.
            verifier("Stéréo vers surround, ambiance à l'arrière (rapport)", amb.arriere / amb.entree, 0.276, tolerance: 0.03)
            // Son placé tout à gauche : rien au centre, la gauche intacte.
            let aGauche = passer({ 0.5 * sin(w1k * Float($0)) }, { _ in 0 })
            verifierAuPlus("Stéréo vers surround, son à gauche envoyé au centre (rapport)", aGauche.centre / aGauche.entree, 0.01)
            verifier("Stéréo vers surround, son à gauche gardé (rapport)", aGauche.avantG / aGauche.entree, 1, tolerance: 0.01)
            // Basses : 40 Hz passe (deux passe-bas de 80 Hz : 0,97² = 0,94),
            // 1 kHz disparaît (sous -40 dB).
            let grave = passer({ 0.5 * sin(w40 * Float($0)) }, { 0.5 * sin(w40 * Float($0)) })
            verifier("Stéréo vers surround, basses à 40 Hz (rapport)", grave.basses / grave.entree, 0.94, tolerance: 0.04)
            verifierAuPlus("Stéréo vers surround, 1 kHz dans les basses (rapport)", voix.basses / voix.entree, 0.01)
        }
        // Duplication (⌥ glisser) : source → balance → sortie, on copie la
        // balance et la sortie. Attendu : 5 modules, le câble balance → sortie
        // recopié entre les copies, pas celui qui vient de la source.
        do {
            var g = Graphe()
            let a = Noeud(type: .tonalite, x: 0, y: 0)
            var b = Noeud(type: .balance, x: 200, y: 0); b.reglages.balance = 0.4
            let c = Noeud(type: .sortie, x: 400, y: 0)
            g.noeuds = [a, b, c]
            _ = g.relier(a.id, b.id); _ = g.relier(b.id, c.id)
            let m = g.dupliquer([b.id, c.id])
            let bon = g.noeuds.count == 5 && g.liaisons.count == 3
                && g.liaisons.contains { $0.de == m[b.id] && $0.vers == m[c.id] }
                && !g.liaisons.contains { $0.de == a.id && $0.vers == m[b.id] }
                && g.noeud(m[b.id]!)?.reglages.balance == 0.4
            verifier("Duplication : modules, réglages et câbles internes", bon ? 1 : 0, 1, tolerance: 0)
        }
        // Touches de volume : 100 % → 1, 50 % → -30 dB (0,0316), 0 → coupé,
        // sourdine → coupé ; un cran (1/16) vaut 3,75 dB.
        do {
            let v = VolumeTouches.self
            let cran = 20 * log10(Double(v.gain(scalaire: 1, muet: false) / v.gain(scalaire: 15.0 / 16, muet: false)))
            let bon = v.gain(scalaire: 1, muet: false) == 1 && abs(v.gain(scalaire: 0.5, muet: false) - 0.03162) < 0.0001
                && v.gain(scalaire: 0, muet: false) == 0 && v.gain(scalaire: 1, muet: true) == 0
            verifier("Touches de volume : courbe (un cran en dB)", bon ? cran : -1, 3.75, tolerance: 0.001, unite: " dB")
        }
        // Molette : 10 % par cran, aller-retour exact, bornes 10 % et 400 % (29/10).
        do {
            let z1 = Camera.zoomMolette(1, crans: 1)
            let retour = Camera.zoomMolette(z1, crans: -1)
            var z: CGFloat = 0.1, crans = 0
            while z < 4 { z = Camera.zoomMolette(z, crans: 1); crans += 1 }
            let bon = abs(z1 - 1.1) < 1e-9 && abs(retour - 1) < 1e-9 && Camera.zoomMolette(4, crans: 1) == 4 && Camera.zoomMolette(0.1, crans: -1) == 0.1
            // ln 40 / ln 1,1 = 38,7 : 39 crans de 10 % à 400 %.
            verifier("Molette : un cran = 10 %, crans de 10 à 400 %", bon ? Double(crans) : -1, 39, tolerance: 0)
            // Le point sous le pointeur ne bouge pas en zoomant, même loin.
            let cam = Camera()
            cam.decalage = CGSize(width: -40_000, height: 25_000)
            let v = CGPoint(x: 300, y: 200), avant = cam.versCanevas(vue: v)
            cam.zoomer(3, autour: v)
            let apres = cam.versCanevas(vue: v)
            cam.defiler(dx: -5_000_000, dy: 0, noeuds: [])
            verifier("Zoom autour du pointeur : point du canevas immobile, défilement sans bord",
                     Double(hypot(apres.x - avant.x, apres.y - avant.y)) + (cam.decalage.width < -5_000_000 ? 0 : 1), 0, tolerance: 1e-6, unite: " pt")
        }
        // Mixeur complet, 48 kHz : entrée 1 à 0,1, entrée 2 à 0,2 (constantes).
        do {
            let fe = 48_000.0, n = 48_000
            let a = UnsafeMutablePointer<Float>.allocate(capacity: n), b = UnsafeMutablePointer<Float>.allocate(capacity: n)
            let sg = UnsafeMutablePointer<Float>.allocate(capacity: n), sd = UnsafeMutablePointer<Float>.allocate(capacity: n)
            let pg = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: 5)
            let pr = UnsafeMutablePointer<Bool>.allocate(capacity: 5)
            defer { a.deallocate(); b.deallocate(); sg.deallocate(); sd.deallocate(); pg.deallocate(); pr.deallocate() }
            a.initialize(repeating: 0.1, count: n); b.initialize(repeating: 0.2, count: n)
            for k in 0..<5 { (pg + k).initialize(to: k == 1 ? b : a); (pr + k).initialize(to: k < 2) }
            let e = Entrees(g: pg, d: pg, presente: pr, nombre: 5)
            let zeros = [Double](repeating: 0, count: 5), non = [Bool](repeating: false, count: 5)
            // Solo sur l'entrée 2 : il ne reste qu'elle, 0,2 (le gain de
            // l'entrée 1 est retombé en 1 s de lissage).
            let m = Mixeur()
            m.regler(gainsDB: zeros, muets: non, solos: [false, true, false, false, false], fe: fe)
            m.melanger(e, sg, sd, n)
            verifier("Mixeur, solo sur l'entrée 2", Double(sg[n - 1]), 0.2, tolerance: 0.001)
            // Balance tout à gauche sur l'entrée 1, entrée 2 coupée : 0,1 à
            // gauche, rien à droite.
            let m2 = Mixeur()
            m2.regler(gainsDB: zeros, muets: [false, true, false, false, false], balances: [-1, 0, 0, 0, 0], fe: fe)
            m2.melanger(e, sg, sd, n)
            verifier("Mixeur, balance à gauche : gauche", Double(sg[n - 1]), 0.1, tolerance: 0.001)
            verifier("Mixeur, balance à gauche : droite", Double(sd[n - 1]), 0, tolerance: 0.001)
            // Fondu de 0,5 s sur l'entrée 1 (entrée 2 coupée) : moitié à
            // 0,25 s (0,05), rien à 0,5 s.
            let m3 = Mixeur()
            m3.regler(gainsDB: zeros, muets: [false, true, false, false, false], fondusBas: [true, false, false, false, false], dureeFondu: 0.5, fe: fe)
            m3.melanger(e, sg, sd, 12_000)
            let mi = Double(sg[11_999])
            m3.melanger(e, sg, sd, 12_000)
            verifier("Mixeur, fondu de 0,5 s : à mi-chemin", mi, 0.05, tolerance: 0.001)
            verifier("Mixeur, fondu de 0,5 s : au bout", Double(sg[11_999]), 0, tolerance: 0.0001)
        }
        // Overdrive : sinus 1 kHz à 0,5 poussé de +12 dB (crêtes à 2,0).
        // Attendu : jamais au-dessus de -1 dBFS (0,8913), crêtes près du
        // plafond, moins de 1 % d'échantillons rattrapés par la sécurité.
        do {
            let fe = 48_000.0, n = 512, blocs = Int(fe) / n
            let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
            defer { g.deallocate(); d.deallocate() }
            func passer(_ od: Bool) -> (crete: Float, rattrapes: Int) {
                let v = Volume(); v.regler(gainDB: 12, muet: false, overdrive: od, fe: fe)
                var crete: Float = 0
                for k in 0..<blocs {
                    for i in 0..<n { let x = 0.5 * sin(2 * Float.pi * 1000 * Float(k * n + i) / Float(fe)); g[i] = x; d[i] = x }
                    v.traiter(g, d, n)
                    if k == blocs / 2 - 1 { v.rattrapes.store(0, ordering: .relaxed) }
                    if k >= blocs / 2 { for i in 0..<n { crete = max(crete, abs(g[i])) } }
                }
                return (crete, v.rattrapes.load(ordering: .relaxed))
            }
            let sans = passer(false), avec = passer(true)
            verifier("Volume +12 dB sans Overdrive, crête (rien n'est limité)", Double(sans.crete), 2.0, tolerance: 0.01)
            verifierAuPlus("Volume +12 dB avec Overdrive, crête", Double(avec.crete), Double(Volume.plafond))
            verifier("Volume +12 dB avec Overdrive, crête près du plafond", Double(avec.crete), 0.88, tolerance: 0.02)
            verifierAuPlus("Volume avec Overdrive en régime établi, échantillons rattrapés par la sécurité (%)", Double(avec.rattrapes) / Double(blocs / 2 * n) * 100, 0.1)
        }
        // Profil exporté puis relu : les réglages ajoutés le 27/10 (mixeur,
        // Overdrive, découpage, surround) font l'aller-retour en JSON.
        do {
            var g = Graphe()
            var m = Noeud(type: .mixeur, x: 0, y: 0); m.reglages.solosMixeur[3] = true; m.reglages.balancesMixeur[1] = 0.5; m.reglages.fondusMixeur[4] = true
            var v = Noeud(type: .volume, x: 0, y: 0); v.reglages.overdrive = true; v.reglages.gainDB = 18
            var e = Noeud(type: .enregistreur, x: 0, y: 0); e.reglages.enrNouveauMinutes = 30; e.reglages.enrSilence = .nouveauFichier; e.reglages.enrArretMo = 500
            var s = Noeud(type: .surround, x: 0, y: 0); s.reglages.canauxChoisis = DispositionFilm.d714.masque
            var u = Noeud(type: .versSurround, x: 0, y: 0); u.reglages.upmixAmbiance = 0.3
            g.noeuds = [m, v, e, s, u]
            let relu = (try? JSONEncoder().encode(g)).flatMap { try? JSONDecoder().decode(Graphe.self, from: $0) }
            verifier("Profil exporté puis relu à l'identique (5 modules, réglages du 27/10)", relu?.noeuds == g.noeuds ? 1 : 0, 1, tolerance: 0)
        }
        // Réveil du Mac : créneau lundi et mercredi à 20 h 00, depuis le lundi
        // 26/10/2026 à 21 h. Attendu sur 8 jours : mercredi 28/10 et lundi
        // 2/11 à 19 h 59 (celui du 26 est passé, le 4/11 est hors fenêtre).
        do {
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Lisbon")!
            let depuis = cal.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 21))!
            var c = Creneau(); c.jours = [2, 4]; c.heure = 20; c.minute = 0
            let f = ReveilMac.formatPmset(); f.timeZone = cal.timeZone
            let dates = ReveilMac.prochains([c], depuis: depuis, calendrier: cal).map { f.string(from: $0) }
            verifier("Réveil du Mac : " + dates.joined(separator: ", "), dates == ["10/28/2026 19:59:00", "11/02/2026 19:59:00"] ? 1 : 0, 1, tolerance: 0)
            // Le script du service, vérifié par bash (syntaxe seulement).
            let s = FileManager.default.temporaryDirectory.appending(path: "enki-reveil-banc.sh")
            try? ReveilMac.texteScript(liste: "/tmp/liste").write(to: s, atomically: true, encoding: .utf8)
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/bash"); p.arguments = ["-n", s.path]
            try? p.run(); p.waitUntilExit()
            try? FileManager.default.removeItem(at: s)
            verifier("Réveil du Mac : script du service sans erreur de syntaxe", Double(p.terminationStatus), 0, tolerance: 0)
            // Le script en vrai, avec un faux pmset qui note ses appels :
            // 2 dates et une ligne piégée → 2 réveils ; puis 1 date retirée
            // → 1 annulation ; puis la même liste → aucun appel.
            let d = FileManager.default.temporaryDirectory.appending(path: "enki-reveil-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: d) }
            let liste = d.appending(path: "liste"), faux = d.appending(path: "pmset"), appels = d.appending(path: "appels")
            try? ReveilMac.texteScript(liste: liste.path).write(to: s, atomically: true, encoding: .utf8)
            try? "#!/bin/bash\necho \"$*\" >> '\(appels.path)'\n".write(to: faux, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: faux.path)
            func tourner(_ texte: String) -> [String] {
                try? texte.write(to: liste, atomically: true, encoding: .utf8)
                try? FileManager.default.removeItem(at: appels)
                let q = Process(); q.executableURL = URL(fileURLWithPath: "/bin/bash"); q.arguments = [s.path]
                q.environment = ["ENKI_FAITS": d.appending(path: "faits").path, "ENKI_PMSET": faux.path]
                try? q.run(); q.waitUntilExit()
                return ((try? String(contentsOf: appels, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
            }
            let a1 = tourner("10/28/2026 19:59:00\n11/02/2026 19:59:00\n10/29/2026 10:00:00; rm -rf /tmp/x\n")
            let a2 = tourner("11/02/2026 19:59:00\n")
            let a3 = tourner("11/02/2026 19:59:00\n")
            try? FileManager.default.removeItem(at: s)
            let bon = a1 == ["schedule wake 10/28/2026 19:59:00 EnkiAudio", "schedule wake 11/02/2026 19:59:00 EnkiAudio"]
                && a2 == ["schedule cancel wake 10/28/2026 19:59:00 EnkiAudio"] && a3.isEmpty
            verifier("Réveil du Mac : script réel (2 réveils, ligne piégée ignorée, 1 annulation, rien en double) : \(a1.count)/\(a2.count)/\(a3.count) appels",
                     bon ? 1 : 0, 1, tolerance: 0)
        }
        // Fréquence du fichier : 2 s de sinus 1 kHz à 0,5 reçus à 48 kHz,
        // écrits à 44,1 kHz puis à 96 kHz. Attendu : 88 200 et 192 000
        // images (± 1 %), valeur efficace 0,3536 (± 1 %), fréquence relue.
        do {
            let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-banc-fe-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
            defer { try? FileManager.default.removeItem(at: dossier) }
            let n = 480
            let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
            defer { g.deallocate(); d.deallocate() }
            for (cible, format) in [(44_100.0, FormatFichier.wav), (96_000.0, FormatFichier.flac)] {
                var r = ReglesEnregistrement(); r.frequence = cible
                let e = EnregistreurExec(dossier: dossier, fe: 48_000, format: format, prefixe: "banc fe", regles: r)
                guard (try? e.demarrer()) != nil else { verifier("Fréquence du fichier \(Int(cible)) Hz : création", 0, 1, tolerance: 0); continue }
                for b in 0..<200 {
                    for i in 0..<n { let v = 0.5 * sin(2 * Float.pi * 1000 * Float(b * n + i) / 48_000); g[i] = v; d[i] = v }
                    e.ecrire(g, d, n)
                }
                e.arreter()
                let p = try? FichierMontage.lire(e.url)
                let images = Double(p?.images ?? 0), attendu = 2 * cible
                let milieu = p.map { pp in Array(pp.g[(pp.images / 4)..<(pp.images * 3 / 4)]) } ?? []
                let efficace = milieu.isEmpty ? 0 : (milieu.reduce(0.0) { $0 + Double($1 * $1) } / Double(milieu.count)).squareRoot()
                verifier("Fréquence du fichier \(Int(cible)) Hz (\(format.nom)) : images", images, attendu, tolerance: attendu * 0.01)
                verifier("Fréquence du fichier \(Int(cible)) Hz (\(format.nom)) : fréquence relue", p?.fe ?? 0, cible, tolerance: 0)
                verifier("Fréquence du fichier \(Int(cible)) Hz (\(format.nom)) : valeur efficace", efficace, 0.3536, tolerance: 0.0036)
            }
        }
        // Enregistreur à 8 kHz en WAV : la réserve de 262 144 images tient
        // 32 s, tout passe sans le minuteur. Son : sinus 1 kHz à 0,5 ;
        // silence : zéros. Longueurs relues dans les fichiers écrits.
        do {
            let fe = 8000.0, n = 400
            let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-banc-enr-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
            let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
            defer { g.deallocate(); d.deallocate(); try? FileManager.default.removeItem(at: dossier) }
            var phase = 0
            /// Envoie des secondes de son (true) ou de silence (false).
            func envoyer(_ e: EnregistreurExec, _ parties: [(Double, Bool)], vider: Bool = false) {
                for (sec, son) in parties {
                    for _ in 0..<Int(sec * fe) / n {
                        for i in 0..<n { let v: Float = son ? 0.5 * sin(2 * .pi * 1000 * Float(phase + i) / Float(fe)) : 0; g[i] = v; d[i] = v }
                        phase += n
                        e.ecrire(g, d, n)
                    }
                    if vider { e.viderMaintenant() }
                }
            }
            func essai(_ nom: String, _ regles: ReglesEnregistrement, _ parties: [(Double, Bool)], attendu: [Int],
                       avant: ((EnregistreurExec) -> Void)? = nil) -> Bool {
                let e = EnregistreurExec(dossier: dossier, fe: fe, format: .wav, prefixe: "banc \(nom)", regles: regles)
                do { try e.demarrer() } catch { return false }
                if let avant { avant(e) } else { envoyer(e, parties) }
                e.arreter()
                let longueurs = e.fichiers.map { (try? FichierMontage.lire($0))?.images ?? -1 }
                verifier("Enregistreur, \(nom) : fichiers de " + longueurs.map(String.init).joined(separator: ", ") + " images (attendu " + attendu.map(String.init).joined(separator: ", ") + ")",
                         longueurs == attendu ? 1 : 0, 1, tolerance: 0)
                return longueurs == attendu
            }
            var r = ReglesEnregistrement()
            r.nouveauMinutes = 0.1
            _ = essai("nouveau fichier toutes les 6 s", r, [(15, true)], attendu: [48000, 48000, 24000])
            r = ReglesEnregistrement(); r.silence = .enlever; r.silenceSecondes = 1
            _ = essai("silence de 5 s enlevé, 1 s gardée", r, [(2, true), (5, false), (2, true)], attendu: [40000])
            r.silence = .nouveauFichier
            _ = essai("nouveau fichier après un silence", r, [(2, true), (5, false), (2, true)], attendu: [24000, 16000])
            r.silence = .arreter
            _ = essai("arrêt sur un silence", r, [(2, true), (5, false), (2, true)], attendu: [24000])
            r = ReglesEnregistrement(); r.arretMinutes = 0.05
            _ = essai("arrêt après 3 s", r, [(5, true)], attendu: [24000])
            _ = essai("pause de 2 s", ReglesEnregistrement(), [], attendu: [24000]) { e in
                envoyer(e, [(2, true)]); e.enPause.store(true, ordering: .relaxed)
                envoyer(e, [(2, true)]); e.enPause.store(false, ordering: .relaxed)
                envoyer(e, [(1, true)])
            }
            _ = essai("coupure à la main", ReglesEnregistrement(), [], attendu: [16000, 8000]) { e in
                envoyer(e, [(2, true)], vider: true); e.couper(); envoyer(e, [(1, true)])
            }
        }
        // Protection des haut-parleurs (28/10). Signal passé par tampons de
        // 512 images, comme une carte à 48 kHz ; renvoie l'instant de coupure
        // en secondes (nil si jamais coupé) et le niveau efficace après.
        do {
            func passer(_ p: ProtectionHP, secondes: Double, _ signal: (Int) -> Float) -> (coupure: Double?, apres: Double, tout: Double) {
                let bloc = 512
                let g = UnsafeMutablePointer<Float>.allocate(capacity: bloc), d = UnsafeMutablePointer<Float>.allocate(capacity: bloc)
                defer { g.deallocate(); d.deallocate() }
                var coupure: Double?, somme = 0.0, compte = 0, i = 0, total = 0.0
                while Double(i) < secondes * fe {
                    for k in 0..<bloc { let v = signal(i + k); g[k] = v; d[k] = v }
                    p.traiter(g, d, bloc)
                    for k in 0..<bloc { total += Double(g[k] * g[k]) }
                    i += bloc
                    if coupure == nil, p.coupee.load(ordering: .relaxed) { coupure = Double(i) / fe }
                    else if coupure != nil { for k in 0..<bloc { somme += Double(g[k] * g[k]) }; compte += bloc }
                }
                return (coupure, compte > 0 ? (somme / Double(compte)).squareRoot() : 0, (total / Double(max(1, i))).squareRoot())
            }
            // Bruit gaussien reproductible (Box-Muller sur un générateur fixe).
            var graine: UInt64 = 0x5EED
            func gauss() -> Float {
                func u() -> Double { graine = graine &* 6364136223846793005 &+ 1442695040888963407; return Double(graine >> 11) / Double(1 << 53) + 1e-12 }
                return Float((-2 * log(u())).squareRoot() * cos(2 * .pi * u()))
            }
            let w = 2 * Float.pi * 1000 / Float(fe)
            // Sinus à -1 dBFS puis à 0 dBFS, 5 s : un son de test fort reste.
            let a = passer(ProtectionHP(fe: fe), secondes: 5) { 0.891 * sin(w * Float($0)) }
            verifier("Protection, sinus à -1 dBFS pendant 5 s, coupures", a.coupure == nil ? 0 : 1, 0, tolerance: 0)
            let b = passer(ProtectionHP(fe: fe), secondes: 5) { sin(w * Float($0)) }
            verifier("Protection, sinus à 0 dBFS pendant 5 s, coupures", b.coupure == nil ? 0 : 1, 0, tolerance: 0)
            // Master très fort : bruit à -6 dBFS efficaces, écrêté à 0,99.
            let c = passer(ProtectionHP(fe: fe), secondes: 5) { _ in max(-0.99, min(0.99, 0.5 * gauss())) }
            verifier("Protection, master très fort (-6 dBFS écrêté) pendant 5 s, coupures", c.coupure == nil ? 0 : 1, 0, tolerance: 0)
            // Boucle : 1 s de musique normale (-20 dBFS), puis le son colle au
            // plafond (bruit 4 fois trop fort, écrêté à 1). Coupure attendue
            // 0,5 s après le début de la boucle, à une fenêtre près (0,25 s).
            let p = ProtectionHP(fe: fe)
            let e = passer(p, secondes: 3) { i in i < Int(fe) ? 0.1 * gauss() : max(-1, min(1, 2 * gauss())) }
            verifier("Protection, boucle à 0 dBFS, délai de coupure", (e.coupure ?? 99) - 1, 0.5, tolerance: 0.25, unite: " s")
            verifier("Protection, niveau efficace après la coupure", e.apres, 0, tolerance: 0.000001)
            p.retablir()
            // Remontée en 200 ms depuis le 14/11 (larsen) : 0,25 s pour la
            // laisser finir, puis le relevé.
            _ = passer(p, secondes: 0.25) { _ in 0.1 * gauss() }
            let r = passer(p, secondes: 0.3) { _ in 0.1 * gauss() }
            verifier("Protection rétablie, son rendu (efficace d'un bruit à 0,1)", r.tout, 0.1, tolerance: 0.01)
            // Larsen : le son revient 6 dB plus bas (atténuation 0,5).
            p.attenuation.valeur = 0.5
            _ = passer(p, secondes: 0.25) { _ in 0.1 * gauss() }
            let l = passer(p, secondes: 0.3) { _ in 0.1 * gauss() }
            verifier("Larsen évité, son rendu 6 dB plus bas (efficace)", l.tout, 0.05, tolerance: 0.005)
        // Anti-larsen anticipé (14/11) : un larsen figuré par un sinus à
        // 2 500 Hz qui monte de 60 dB par seconde (de -60 à 0 dBFS), dans un
        // bruit à -70 dBFS. Attendu : un filtre posé avant -20 dBFS (le cri
        // commence vers 0), puis le sinus baissé d'au moins 20 dB.
        do {
            let fe = 44_100.0
            let a = AntiLarsen(fe: fe)
            let bloc = 512
            var g = [Float](repeating: 0, count: bloc), d = [Float](repeating: 0, count: bloc)
            var t = 0, niveauPose: Double = 0
            var entree = 0.0, sortie = 0.0, nApres = 0
            while t < Int(fe) {
                for i in 0..<bloc {
                    let x = Double(t + i) / fe
                    let amp = 0.001 * pow(10, 3 * x)
                    g[i] = Float(amp * sin(2 * .pi * 2_500 * x)) + 0.0003 * Float.random(in: -1...1)
                    d[i] = g[i]
                }
                let avant = g
                let dejaPose = a.poses.load(ordering: .relaxed) > 0
                g.withUnsafeMutableBufferPointer { pg in d.withUnsafeMutableBufferPointer { pd in a.traiter(pg.baseAddress!, pd.baseAddress!, bloc) } }
                if !dejaPose && a.poses.load(ordering: .relaxed) > 0 { niveauPose = 20 * log10(0.001 * pow(10, 3 * Double(t) / fe)) }
                // 0,1 s après la pose : le creux est établi.
                if dejaPose && niveauPose != 0 && Double(t) / fe > (niveauPose / 60 + 1) + 0.1 {
                    for i in 0..<bloc { entree += Double(avant[i] * avant[i]); sortie += Double(g[i] * g[i]) }
                    nApres += bloc
                }
                t += bloc
            }
            verifierAuPlus("Anti-larsen, niveau du sinus au moment du filtre", niveauPose == 0 ? 0 : niveauPose, -20, unite: " dBFS")
            verifierAuPlus("Anti-larsen, sinus baissé après le filtre", nApres > 0 ? 10 * log10(max(sortie, 1e-20) / max(entree, 1e-20)) : 0, -20, unite: " dB")
            verifier("Anti-larsen, fréquence trouvée", Double(a.derniereFrequence.valeur), 2_500, tolerance: 15, unite: " Hz")
        }
        // Le cas du 14/11 à 14 h 09 : un larsen à 2 904 Hz qui naît pendant
        // qu'on parle (voix figurée à -12 dBFS, comme plus bas) et monte de
        // 60 dB par seconde depuis -70 dBFS. Attendu : filtre posé avant que
        // le sifflement atteigne -35 dBFS, très en dessous de la voix.
        do {
            let fe = 44_100.0
            let bloc = 512
            var g = [Float](repeating: 0, count: bloc)
            var f0 = 140.0, cible = 140.0, phase = [Double](repeating: 0, count: 20)
            // Cinq essais (la voix est tirée au hasard) : le plus tardif compte
            // (14/11, 14 h 36 : un essai sur deux tombait à -24 dBFS).
            var pire = -200.0, frequence = 0.0
            for _ in 0..<5 {
            let a = AntiLarsen(fe: fe)
            f0 = 140; cible = 140; phase = [Double](repeating: 0, count: 20)
            var niveauPose = 0.0
            for t in stride(from: 0, to: Int(fe * 1.5), by: bloc) {
                for i in 0..<bloc {
                    let n = t + i
                    let x = Double(n) / fe
                    if n % Int(fe * 0.08) == 0 { cible = Double.random(in: 100...220) }
                    f0 += (cible - f0) * 0.0005
                    let env = 0.5 * (1 - cos(2 * .pi * 4 * x))
                    var v = 0.0
                    for k in 0..<20 { phase[k] += 2 * .pi * f0 * Double(k + 1) / fe; v += sin(phase[k]) / Double(k + 1) }
                    let howl = 0.000316 * pow(10, 3 * x) * sin(2 * .pi * 2_904 * x)
                    g[i] = Float(0.08 * env * v + howl) + 0.003 * Float.random(in: -1...1)
                }
                let deja = a.poses.load(ordering: .relaxed) > 0
                g.withUnsafeMutableBufferPointer { p in a.traiter(p.baseAddress!, p.baseAddress!, bloc) }
                if !deja && a.poses.load(ordering: .relaxed) > 0 { niveauPose = -70 + 60 * Double(t) / fe }
            }
            pire = max(pire, niveauPose == 0 ? 0 : niveauPose)
            frequence = Double(a.derniereFrequence.valeur)
            }
            // -34 dBFS depuis le 28/12 (avant : -28, dépassé une fois sur deux
            // ou trois, jusqu'à -24) : une harmonique de voix à l'octave en
            // dessous du sifflement ne retient plus le filtre. Hors app, sur
            // 200 voix, pire -38,7 dBFS : 4,7 dB de marge, 22 dB sous la voix.
            verifierAuPlus("Anti-larsen pendant la voix, niveau du sifflement au moment du filtre (pire de 5)", pire, -34, unite: " dBFS")
            verifier("Anti-larsen pendant la voix, fréquence trouvée", frequence, 2_904, tolerance: 15, unite: " Hz")
        }
        // Cartes ajoutées (14/11) : le texte envoyé au pilote se relit à
        // l'identique ; tabulation et retour à la ligne (séparateurs) retirés
        // du nom ; 60 caractères au plus.
        do {
            let cartes = [CarteVirtuelle(emplacement: 3, canaux: 8, nom: "Pistes OBS"), CarteVirtuelle(emplacement: 1, canaux: 2, nom: "Mix Discord é")]
            let texte = CarteVirtuelle.texte(cartes)
            verifier("Cartes ajoutées, texte du pilote", texte == "1\t2\tMix Discord é\n3\t8\tPistes OBS" ? 1 : 0, 1, tolerance: 0)
            verifier("Cartes ajoutées, relecture à l'identique", CarteVirtuelle.lire(texte) == cartes.sorted { $0.emplacement < $1.emplacement } ? 1 : 0, 1, tolerance: 0)
            verifier("Cartes ajoutées, nom nettoyé", CarteVirtuelle.nettoyer("  A\tB\nC  ") == "A B C" ? 1 : 0, 1, tolerance: 0)
            verifier("Cartes ajoutées, nom limité à 60 caractères", Double(CarteVirtuelle.nettoyer(String(repeating: "é", count: 80)).count), 60, tolerance: 0)
        }
        // Hôte VST3 (14/11), sur le gain d'essai écrit dans l'app : sinus de
        // crête 0,5 ; paramètre à 0,5 (gain 1) puis à 0,25 (gain 0,5), posé
        // par la file du fil audio. Attendu : crêtes 0,5 puis 0,25, le nom
        // « Gain », un paramètre.
        do {
            var erreur = [CChar](repeating: 0, count: 256)
            if let p = enki_vst3_ouvrir_essai(48_000, Int32(imagesMaxParTampon), &erreur, 256) {
                defer { enki_vst3_fermer(p) }
                var g = [Float](repeating: 0, count: 512), d = [Float](repeating: 0, count: 512)
                func passe() -> Float {
                    for i in 0..<512 { g[i] = 0.5 * Float(sin(2 * Double.pi * 1000 * Double(i) / 48_000)); d[i] = g[i] }
                    g.withUnsafeMutableBufferPointer { pg in d.withUnsafeMutableBufferPointer { pd in enki_vst3_traiter(p, pg.baseAddress!, pd.baseAddress!, 512) } }
                    return max(g.map(abs).max() ?? 0, d.map(abs).max() ?? 0)
                }
                let c1 = passe()
                enki_vst3_regler(p, 0, 0.25)
                let c2 = passe()
                var nom = [CChar](repeating: 0, count: 64)
                _ = enki_vst3_parametre_nom(p, 0, &nom, 64)
                verifier("Hôte VST3, gain d'essai à 0,5 (gain 1), crête", Double(c1), 0.5, tolerance: 0.001)
                verifier("Hôte VST3, paramètre posé à 0,25 par la file (gain 0,5), crête", Double(c2), 0.25, tolerance: 0.001)
                verifier("Hôte VST3, un paramètre nommé « Gain »", String(cString: nom) == "Gain" && enki_vst3_parametres(p) == 1 ? 1 : 0, 1, tolerance: 0)
            } else {
                verifier("Hôte VST3, plugin d'essai ouvert (" + String(cString: erreur) + ")", 0, 1, tolerance: 0)
            }
        }
        // Silence complet (porte fermée) : ni plantage ni filtre (14/11,
        // 14 h 01 : Eko plantait au premier tampon silencieux).
        do {
            let a = AntiLarsen(fe: 44_100)
            var g = [Float](repeating: 0, count: 512)
            for _ in 0..<20 { g.withUnsafeMutableBufferPointer { p in a.traiter(p.baseAddress!, p.baseAddress!, 512) } }
            verifier("Anti-larsen, silence complet : filtres posés", Double(a.poses.load(ordering: .relaxed)), 0, tolerance: 0)
        }
        // Pas de filtre sur une voix figurée : fondamentale qui erre de 100 à
        // 220 Hz (nouvelle cible toutes les 80 ms, glissée), 20 harmoniques
        // en 1/k, syllabes à 4 Hz, souffle à -50 dBFS, 5 s à -12 dBFS.
        do {
            let fe = 44_100.0
            // Cinq voix tirées au hasard : aucune ne doit poser de filtre.
            var total = 0
            var faux: [String] = []
            for _ in 0..<5 {
            let a = AntiLarsen(fe: fe)
            let bloc = 512
            var g = [Float](repeating: 0, count: bloc)
            var f0 = 140.0, cible = 140.0, phase = [Double](repeating: 0, count: 20)
            var gen = SystemRandomNumberGenerator()
            for t in stride(from: 0, to: Int(fe * 5), by: bloc) {
                for i in 0..<bloc {
                    let n = t + i
                    if n % Int(fe * 0.08) == 0 { cible = Double.random(in: 100...220, using: &gen) }
                    f0 += (cible - f0) * 0.0005
                    let env = 0.5 * (1 - cos(2 * .pi * 4 * Double(n) / fe))
                    var x = 0.0
                    for k in 0..<20 { phase[k] += 2 * .pi * f0 * Double(k + 1) / fe; x += sin(phase[k]) / Double(k + 1) }
                    g[i] = Float(0.08 * env * x) + 0.003 * Float.random(in: -1...1)
                }
                g.withUnsafeMutableBufferPointer { p in a.traiter(p.baseAddress!, p.baseAddress!, bloc) }
            }
            total += a.poses.load(ordering: .relaxed)
            if a.poses.load(ordering: .relaxed) > 0 { faux.append(String(format: "%.0f Hz", a.derniereFrequence.valeur)) }
            }
            if !faux.isEmpty { Journal.shared.log("BANC info anti-larsen, filtres posés à tort sur la voix figurée à : " + faux.joined(separator: ", ")) }
            verifier("Anti-larsen, filtres posés sur 5 voix figurées", Double(total), 0, tolerance: 0)
        }
            let off = ProtectionHP(fe: fe); off.active.store(false, ordering: .relaxed)
            let f = passer(off, secondes: 3) { _ in max(-1, min(1, 2 * gauss())) }
            verifier("Protection désactivée, boucle pendant 3 s, coupures", f.coupure == nil ? 0 : 1, 0, tolerance: 0)
        }
        // Apprendre le bruit (28/10) : bruit blanc à -30 dBFS, sinus 440 Hz
        // à 0,3 une demi-seconde sur deux. Bruit appris sur 2 s de bruit
        // seul. Mesures au cœur des passages (100 ms de marge de chaque côté,
        // retard de 1024 images compensé) : baisse du bruit dans les blancs,
        // niveau du sinus gardé.
        do {
            var graine: UInt64 = 0xB0B
            func alea() -> Float {
                graine = graine &* 6364136223846793005 &+ 1442695040888963407
                return Float(Double(graine >> 11) / Double(1 << 53)) * 2 - 1
            }
            // Bruit uniforme de ±0,052 : efficace 0,03 (-30 dBFS).
            let total = 8 * Int(fe)
            var bruit = [Float](repeating: 0, count: total)
            for i in 0..<total { bruit[i] = 0.052 * alea() }
            let w = 2 * Float.pi * 440 / Float(fe)
            var melange = bruit
            let demi = Int(fe) / 2
            for i in 0..<total where (i / demi) % 2 == 1 { melange[i] += 0.3 * sin(w * Float(i)) }
            let profil = Denoise.apprendre(Array(bruit[0..<2 * Int(fe)]), Array(bruit[0..<2 * Int(fe)]), fe: fe)
            func passer(_ appris: Bool) -> (blancs: Double, sinus: Double) {
                let t = Denoise(); t.regler(reductionDB: 12)
                if appris { t.charger(profil) }
                var a = melange, b = melange
                a.withUnsafeMutableBufferPointer { pa in
                    b.withUnsafeMutableBufferPointer { pb in
                        var i = 0
                        while i < total { let n = min(512, total - i); t.traiter(pa.baseAddress! + i, pb.baseAddress! + i, n); i += n }
                    }
                }
                // Passages de 2 à 8 s (le suivi automatique a eu le temps d'apprendre).
                var sb = 0.0, nb = 0, ss = 0.0, ns = 0
                let marge = Int(fe) / 10, retard = Denoise.n
                for k in 4..<16 {
                    for i in (k * demi + marge)..<((k + 1) * demi - marge) {
                        let v = Double(a[i + retard < total ? i + retard : total - 1])
                        if k % 2 == 0 { sb += v * v; nb += 1 } else { ss += v * v; ns += 1 }
                    }
                }
                return ((sb / Double(nb)).squareRoot(), (ss / Double(ns)).squareRoot())
            }
            let auto = passer(false), appris = passer(true)
            let attenduSinus = (0.3 * 0.3 / 2 + 0.03 * 0.03).squareRoot()
            let baisseAuto = 20 * log10(0.03 / auto.blancs), baisseAppris = 20 * log10(0.03 / appris.blancs)
            Journal.shared.log("BANC info  Réduction de bruit : automatique \(String(format: "%.1f", baisseAuto)) dB, appris \(String(format: "%.1f", baisseAppris)) dB dans les blancs ; sinus \(String(format: "%.4f", auto.sinus)) et \(String(format: "%.4f", appris.sinus)) (avant \(String(format: "%.4f", attenduSinus)))")
            // Plancher réglé à 12 dB : le bruit appris doit l'atteindre à 1 dB près.
            verifier("Bruit appris, baisse du bruit dans les blancs", baisseAppris, 12, tolerance: 1, unite: " dB")
            verifier("Bruit appris, niveau du sinus gardé", 20 * log10(appris.sinus / attenduSinus), 0, tolerance: 1, unite: " dB")
        }
        // Conversation à deux orateurs (28/10) : passages mêlés remis dans
        // l'ordre du temps, heure tronquée à la seconde.
        do {
            let c = Transcriptions.conversation([
                ("Invité", SegmentTexte(debut: 3725.9, fin: 3727, texte: " Merci. ")),
                ("Emm", SegmentTexte(debut: 0.4, fin: 2, texte: "Bonjour")),
                ("Emm", SegmentTexte(debut: 61, fin: 62, texte: "On commence ?"))
            ])
            let attendu = "[0:00:00] Emm : Bonjour\n[0:01:01] Emm : On commence ?\n[1:02:05] Invité : Merci.\n"
            verifier("Conversation à deux orateurs, ordre et heures", c == attendu ? 1 : 0, 1, tolerance: 0)
        }
        // Modèle de nom des enregistreurs (28/10).
        do {
            var d = DateComponents(); d.year = 2026; d.month = 10; d.day = 28; d.hour = 9; d.minute = 5; d.second = 7
            let date = Calendar.current.date(from: d)!
            let cas: [(String, String)] = [
                ("{profil} {date} {heure}", "Film 2026-10-28 09.05.07"),
                ("{profile} - {block}", "Film - Voix"),
                ("{SOURCE}/{bloc}: essai", "Micro-Voix- essai"),
                ("{bloc} {source}", "Voix Micro"),
                ("   ", "Film 2026-10-28 09.05.07"),
                ("..{inconnu}", "{inconnu}")
            ]
            let justes = cas.filter { ModeleNom.resoudre($0.0, profil: "Film", bloc: "Voix", source: "Micro", date: date) == $0.1 }.count
            verifier("Modèle de nom : cas justes sur \(cas.count)", Double(justes), Double(cas.count), tolerance: 0)
        }
        // LAME (28/10) : la bibliothèque chargée est la 3.100, et le texte
        // de sa licence (LGPL) est livré dans l'app.
        do {
            let licence = Bundle(identifier: "com.emm.EnkiAudio.LAME")?.url(forResource: "COPYING-LAME", withExtension: "txt")
            let lisible = licence.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?.contains("GNU LIBRARY GENERAL PUBLIC LICENSE") == true
            verifier("LAME \(EncodeurMP3.version) chargé, licence livrée", EncodeurMP3.version == "3.100" && lisible ? 1 : 0, 1, tolerance: 0)
        }
        // Synchronisation des sorties : balayage noyé dans le bruit (-6 dB
        // sous lui en valeur efficace), plus un écho 7 ms après à 80 %. La
        // mesure doit tomber sur le son direct, à l'échantillon près.
        for fe in [48_000.0, 44_100.0] {
            let modele = SignalSynchro.balayage(fe: fe, amplitude: 0.25)
            var rec = [Float](repeating: 0, count: Int(2 * fe))
            var graine: UInt64 = 0x2545F4914F6CDD1D
            func bruit() -> Float {
                // Somme de 12 uniformes : quasi gaussien, écart type 1.
                var s: Float = 0
                for _ in 0..<12 { graine = graine &* 6364136223846793005 &+ 1442695040888963407; s += Float(graine >> 40) / Float(1 << 24) }
                return s - 6
            }
            // Le balayage vaut 0,25 / √2 = 0,177 efficace ; ×0,05 → 0,0088.
            // Bruit à 0,0177 efficace : 6 dB au-dessus du signal.
            for i in rec.indices { rec[i] = 0.0177 * bruit() }
            let position = Int(0.7 * fe) + 13, echo = Int(0.007 * fe)
            for (k, v) in modele.enumerated() {
                rec[position + k] += 0.05 * v
                if position + echo + k < rec.count { rec[position + echo + k] += 0.04 * v }
            }
            let a = AnalyseSynchro.trouver(rec, modele: modele, debut: Int(0.5 * fe), fin: Int(1.3 * fe), fe: fe)
            verifier("Synchro \(Int(fe)) Hz, son direct sous le bruit, position", Double((a?.index ?? 0) - position), 0, tolerance: 0, unite: " éch.")
            verifier("Synchro \(Int(fe)) Hz, netteté au-dessus du seuil de 12 dB", (a?.nettete ?? 0) >= AnalyseSynchro.netteteMin ? 1 : 0, 1, tolerance: 0)
            j.log(String(format: "BANC info synchro %d Hz : netteté %.1f dB", Int(fe), a?.nettete ?? 0))
        }
        // Bibliothèque en deux onglets (29/10) : pertinence de la recherche,
        // onglet qui suit la frappe, familles montrées de chaque côté.
        do {
            typealias R = RechercheModules
            let notes: [(Int?, Int?)] = [
                (R.note("ega", nom: "Égaliseur", famille: "Effets Audio", description: ""), 0),        // début du nom, accent ignoré
                (R.note("nette", nom: "Voix nette", famille: "Effets Audio", description: ""), 1),     // début d'un mot
                (R.note("liseur", nom: "Égaliseur", famille: "Effets Audio", description: ""), 2),     // dans le nom
                (R.note("effets", nom: "Volume", famille: "Effets Audio", description: ""), 3),        // la famille
                (R.note("micro", nom: "Entrée audio", famille: "Sources Audio", description: "Un micro ou une carte"), 4),
                (R.note("voix micro", nom: "Voix nette", famille: "Effets Audio", description: "Nettoie la voix du micro"), 4), // deux mots : le moins bien trouvé
                (R.note("zzz", nom: "Volume", famille: "Effets Audio", description: "Monte le son"), nil),
            ]
            verifier("Bibliothèque : notes de pertinence (7 cas)", Double(notes.filter { $0.0 == $0.1 }.count), Double(notes.count), tolerance: 0)
            // Un seul onglet depuis le 24/11 : la recherche y reste, la barre est cachée.
            let onglets: [(OngletBibliotheque, [OngletBibliotheque: Int], OngletBibliotheque)] = [
                (.audio, [.audio: 2], .audio),
                (.audio, [:], .audio),
            ]
            verifier("Bibliothèque : un seul onglet, la recherche y reste (2 cas)",
                     Double(onglets.filter { R.ongletPrefere(actuel: $0.0, meilleures: $0.1) == $0.2 }.count),
                     Double(onglets.count), tolerance: 0)
            let familles = famillesBibliotheque(.audio) == [.sources, .effets, .mesure, .routage, .plugins, .sorties] && !OngletBibliotheque.plusieurs ? 1 : 0
            verifier("Bibliothèque : 6 familles, sans barre d'onglets", Double(familles), 1, tolerance: 0)
        }
        // Recherche sur le canevas (29/10) : seuls les modules qui se branchent.
        do {
            let suites = ["entree>voixNette": 3, "entree>compresseur": 1]
            let au = IdentiteAU(type: 0, sousType: 1, fabricant: 2, nom: "AUDelay", marque: "Apple")
            let apresSon = Insertion.candidats(texte: "", apres: .entree, avant: nil, suites: suites, recents: [], plugins: [au])
            let avantSortie = Insertion.candidats(texte: "", apres: nil, avant: (.sortie, 0), suites: [:], recents: [], plugins: [au])
            let cas = [
                apresSon.prefix(2).map(\.type) == [.voixNette, .compresseur],                   // l'habitude d'abord
                apresSon.allSatisfy { $0.type.categorie != .sources },                           // pas de source après un module
                avantSortie.allSatisfy { $0.type.mediaSortie == .son && $0.type.categorie != .sorties },
                Insertion.candidats(texte: "", apres: .sortie, avant: nil, suites: [:], recents: [], plugins: [au]).isEmpty, // rien ne sort d'une Sortie
                Insertion.candidats(texte: "audelay", apres: .entree, avant: nil, suites: [:], recents: [], plugins: [au]).first == .plugin(au),
            ]
            verifier("Recherche du canevas : suggestions compatibles et classées (5 cas)", Double(cas.filter { $0 }.count), Double(cas.count), tolerance: 0)
        }
        // Pose depuis la recherche du canevas (29/10) : entre deux, après, avant.
        do {
            var g = Graphe()
            let e = Noeud(type: .entree, x: 0, y: 0), so = Noeud(type: .sortie, x: 480, y: 0)
            g.noeuds = [e, so]
            _ = g.relier(e.id, so.id)
            let v = Noeud(type: .voixNette, x: 240, y: 0)
            g.noeuds.append(v)
            let entre = g.brancher(v.id, demande: DemandeInsertion(point: .zero, depuis: e.id, vers: so.id, rond: 0))
            let centre = DemandeInsertion(point: CGPoint(x: 100, y: 50), depuis: e.id).centre(pour: .volume)
            let cas = [
                entre == (true, true),
                g.entreeDe(v.id)?.de == e.id && g.entreeDe(so.id)?.de == v.id,          // l'ancien câble remplacé
                g.liaisons.count == 2,
                centre.x == Mesures.aimanter(100 + Mesures.taille(.volume).width / 2),   // son rond d'entrée au point lâché
            ]
            verifier("Recherche du canevas : pose entre deux, à la bonne place (4 cas)", Double(cas.filter { $0 }.count), Double(cas.count), tolerance: 0)
        }
        // Interface de pilotage (29/10), sans réseau : JSON, motifs, messages.
        do {
            let j: JSON = ["a": 3, "b": [true, nil, "é"], "c": 0.5]
            let relu = JSON.lire(Data(j.chaine.utf8))
            let motifs = [("*", "levels", true), ("session.*", "session.state", true), ("session.*", "levels", false),
                          ("levels", "levels", true), ("level", "levels", false)]
            let s = ServeurPilotage.shared
            let illisible = s.repondre(Data("pas du json".utf8))
            let inconnue = s.repondre(Data(#"{"op":"request","id":1,"command":"x.y"}"#.utf8))
            let futur = s.repondre(Data(#"{"op":"ping-v9","id":2}"#.utf8))
            let echo = s.repondre(Data(#"{"op":"request","id":"z","command":"api.echo","params":{"k":[1,2]},"champFutur":true}"#.utf8))
            let media = try? JSONDecoder().decode([Media].self, from: Data(#"["sound","image","hologramme"]"#.utf8))
            let cas = [
                relu == j && j.chaine == #"{"a":3,"b":[true,null,"é"],"c":0.5}"#,
                motifs.allSatisfy { CommandesPilotage.correspond($0.0, $0.1) == $0.2 },
                illisible?["error"]?["code"]?.texte == "bad_request",
                inconnue?["error"]?["code"]?.texte == "unknown_command" && inconnue?["id"] == 1,
                futur == nil,                                                  // sorte de message inconnue : ignorée
                echo?["ok"] == true && echo?["id"] == "z" && echo?["result"] == ["k": [1, 2]],   // champ inconnu ignoré
                media == [.son, .image, Media(rawValue: "hologramme")],          // câble inconnu relu sans erreur
            ]
            verifier("Pilotage : JSON, motifs d'événements, messages et versions futures (7 cas)", Double(cas.filter { $0 }.count), Double(cas.count), tolerance: 0)
        }
        // Plugin Stream Deck livré dans l'app (29/10) : présent, et à la version annoncée.
        do {
            var version = "absent"
            if let f = StreamDeckEnki.fichier {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
                p.arguments = ["-p", f.path, "\(StreamDeckEnki.identifiant).sdPlugin/manifest.json"]
                let tuyau = Pipe()
                p.standardOutput = tuyau
                try? p.run()
                let d = tuyau.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                version = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["Version"] as? String ?? "illisible"
            }
            j.log("BANC info Stream Deck : plugin livré \(version), logiciel \(StreamDeckEnki.logiciel?.lastPathComponent ?? "absent"), installé \(StreamDeckEnki.versionInstallee ?? "non")")
            verifier("Stream Deck : plugin livré dans l'app, à la version annoncée", version == StreamDeckEnki.versionLivree ? 1 : 0, 1, tolerance: 0)
        }
        // Profils du panneau de la barre des menus (29/10).
        do {
            let tous = (1...10).map { "P\($0)" }
            let sansEpingle = Session.profilsDuPanneau(actif: "P1", arrierePlan: [], epingles: [], recents: ["P5", "P1", "P7", "P2", "P9"], profils: tous)
            let avecEpingles = Session.profilsDuPanneau(actif: "P3", arrierePlan: ["P8"], epingles: ["P2", "P8", "Supprimé"], recents: ["P5"], profils: tous)
            let justes = (sansEpingle == ["P1", "P5", "P7", "P2"] ? 1 : 0) + (avecEpingles == ["P3", "P8", "P2"] ? 1 : 0)
            verifier("Profils du panneau : derniers ouverts sans épinglé (4 lignes), puis fenêtre, arrière-plan et épinglés", Double(justes), 2, tolerance: 0)
        }
        // Profil choisi par la carte branchée (29/10).
        do {
            let parProfil: [String: Set<String>] = ["JMGO": ["hdmi-jmgo"], "ARZOPA": ["dp-arzopa"],
                                                    "Film": ["hdmi-jmgo", "bt-enceinte"], "Main": []]
            let cas: [(String, [String], String?)] = [
                ("dp-arzopa", [], "ARZOPA"),                 // un seul profil
                ("hdmi-jmgo", ["Film", "JMGO"], "Film"),     // deux : le plus récent
                ("hdmi-jmgo", ["JMGO", "Film"], "JMGO"),
                ("hdmi-jmgo", [], "Film"),                   // jamais choisis : ordre alphabétique
                ("usb-inconnue", ["Main"], nil),             // aucune Sortie dessus : rien
            ]
            let justes = cas.filter { Session.profilPourCarte($0.0, cartesParProfil: parProfil, recents: $0.1) == $0.2 }.count
            verifier("Profil d'une carte branchée : 5 cas (un, plusieurs, aucun)", Double(justes), Double(cas.count), tolerance: 0)
        }
        // Décalage des sorties (29/10) : avancer une sortie retarde les autres.
        do {
            let cas: [([Double], [Double])] = [
                ([0, 130], [0, 130]),          // réglage d'avant le 29/10 : inchangé
                ([-130, 0], [0, 130]),         // JMGO avancé = MacBook retardé
                ([300], [300]),                // sortie seule retardée (vidéo) : gardé
                ([-1000, 1000], [0, 2000]),    // extrêmes
                ([-50, -20, 40], [0, 30, 90]),
            ]
            let justes = cas.filter { Moteur.retardsAppliques($0.0) == $0.1 }.count
            verifier("Décalage des sorties : retards appliqués (5 cas, dont réglages d'avant)", Double(justes), Double(cas.count), tolerance: 0)
        }
        // Éditeur (28/10) : loudness, effets hors temps réel, silences, .srt.
        do {
            func sinus(_ fe: Double, _ secondes: Double, _ a: Float, hz: Double = 997) -> [Float] {
                (0..<Int(fe * secondes)).map { a * Float(sin(2 * .pi * hz * Double($0) / fe)) }
            }
            // EBU Tech 3341, cas 1 : sinus 1 kHz stéréo à -23 dBFS → -23,0 LUFS.
            for fe in [48_000.0, 44_100.0] {
                let s = sinus(fe, 10, Float(pow(10, -23.0 / 20)))
                let p = Piste(g: s, d: s, fe: fe)
                verifier("Loudness d'un sinus 1 kHz à -23 dBFS (\(Int(fe)) Hz)", AnalyseSon.loudness(p) ?? 0, -23, tolerance: 0.1, unite: " LUFS")
            }
            // Limiteur hors temps réel : son sous le plafond, rendu aligné et intact.
            let fe = 48_000.0
            let x = sinus(fe, 2, 0.1, hz: 440)
            var rl = Reglages(); rl.plafondDB = -1
            if let t = try? Moteur.traitementHorsLigne(.limiteur, rl, fe: fe) {
                let r = EffetsHorsLigne.traiter(t, g: x, d: x, fe: fe)
                var ecart: Float = 0
                for i in Int(fe * 0.1)..<x.count { ecart = max(ecart, abs(r.g[i] - x[i])) }
                verifierAuPlus("Éditeur, limiteur hors temps réel : écart avec l'entrée après recalage (décalage \(r.decalage) images)", Double(ecart), 0.002)
            }
            // Égaliseur +6 dB à 1 kHz hors temps réel : même gain qu'en direct.
            var re = Reglages(); re.bandesDB = [0, 0, 0, 0, 0, 6, 0, 0, 0, 0]
            if let t = try? Moteur.traitementHorsLigne(.egaliseur, re, fe: fe) {
                let y = sinus(fe, 1, 0.25, hz: 1000)
                let r = EffetsHorsLigne.traiter(t, g: y, d: y, fe: fe)
                var a: Float = 0, b: Float = 0
                vDSP_rmsqv(Array(y[24000...]), 1, &a, 24000); vDSP_rmsqv(Array(r.g[24000...]), 1, &b, 24000)
                verifier("Éditeur, égaliseur +6 dB à 1 kHz hors temps réel", 20 * log10(Double(b / a)), 6, tolerance: 0.3, unite: " dB")
            }
            // Silences : 3 s de son, 2 s de silence, 3 s de son.
            let son = sinus(fe, 3, 0.3, hz: 440)
            let trou = [Float](repeating: 0, count: Int(fe * 2))
            let a = AnalyseSon.mesurer(Piste(g: son + trou + son, d: son + trou + son, fe: fe))
            verifier("Éditeur, silences trouvés (1 attendu, 2 s)", Double(a.silences.count) + (a.silences.first.map { abs(Double($0.count) / fe - 2) < 0.15 ? 0 : 10 } ?? 10), 1, tolerance: 0)
            // Sous-titres : un passage de 30 mots en 3 sous-titres, relus à l'identique.
            let seg = [SegmentTexte(debut: 1.5, fin: 10.5, texte: (1...30).map { "mot\($0)" }.joined(separator: " "))]
            let relus = SousTitres.lire(SousTitres.srt(seg))
            let justes = relus.count == 3 && abs(relus[0].debut - 1.5) < 0.001 && abs(relus[2].fin - 10.5) < 0.002
                && relus.map(\.texte).joined(separator: " ") == seg[0].texte
            verifier("Éditeur, sous-titres .srt écrits puis relus (3 morceaux, temps et texte)", justes ? 1 : 0, 1, tolerance: 0)
        }
        // Demandes (30/10) : les règles pures, sans iCloud.
        do {
            let cle = Curve25519.Signing.PrivateKey()
            let autre = Curve25519.Signing.PrivateKey()
            func signee(_ d: DecisionDemande, _ k: Curve25519.Signing.PrivateKey) -> (doc: Data, sig: Data) {
                (d.canonique, (try? k.signature(for: d.canonique)) ?? Data())
            }
            let vraie = DecisionDemande(cible: "a", statut: .prevue, quand: 100)
            let fausse = DecisionDemande(cible: "a", statut: .refusee, quand: 200)
            let dec = ReglesDemandes.decisions([signee(vraie, cle), signee(fausse, autre)], cle: cle.publicKey)
            verifier("Demandes, décision d'un autre compte ignorée (statut Prévue gardé)", dec["a"]?.statut == .prevue ? 1 : 0, 1, tolerance: 0)
            let plusTard = DecisionDemande(cible: "a", statut: .livree, version: "1.2", quand: 300)
            let dec2 = ReglesDemandes.decisions([signee(plusTard, cle), signee(vraie, cle)], cle: cle.publicKey)
            verifier("Demandes, la décision signée la plus récente l'emporte", dec2["a"]?.statut == .livree ? 1 : 0, 1, tolerance: 0)
            // Fusion de b dans a : x vote pour les deux, compté une fois ; y pour b seulement.
            let c = ReglesDemandes.compter(voix: [("a", "x"), ("b", "x"), ("b", "y"), ("a", "x")], fusions: ["b": "a"], moi: "y")
            verifier("Demandes, voix comptées par personne après fusion (2)", Double(c["a"]?.nombre ?? 0), 2, tolerance: 0)
            verifier("Demandes, ma voix reconnue après fusion", c["a"]?.votee == true ? 1 : 0, 1, tolerance: 0)
            let d0 = Date(timeIntervalSince1970: 0)
            let liste = ReglesDemandes.construire(
                demandes: [Demande(id: "a", titre: "Clavier MIDI", detail: "", auteur: "x", date: d0, createur: "x"),
                           Demande(id: "b", titre: "MIDI clavier", detail: "", auteur: "y", date: d0, createur: "y"),
                           Demande(id: "c", titre: "Masquée", detail: "", auteur: "z", date: d0, createur: "z")],
                voix: [("a", "x"), ("b", "y")], commentaires: [],
                decisions: ["b": DecisionDemande(cible: "b", fusionneeDans: "a", quand: 1)], moi: nil, masquees: ["c"])
            verifier("Demandes, fusionnée et masquée retirées de la liste (1 reste, 2 voix)",
                     liste.count == 1 && liste.first?.voix == 2 ? 1 : 0, 1, tolerance: 0)
            verifier("Demandes, filtre : lien et insulte refusés, phrase normale acceptée",
                     !ReglesDemandes.accepte("voir www.truc.com") && !ReglesDemandes.accepte("c'est de la merde")
                        && ReglesDemandes.accepte("Ajouter un module MIDI") ? 1 : 0, 1, tolerance: 0)
            verifier("Demandes, pseudo « Eko Officiel » refusé, « Marie » accepté",
                     !ReglesDemandes.pseudoValable("Eko Officiel") && ReglesDemandes.pseudoValable("Marie") ? 1 : 0, 1, tolerance: 0)
            let sem = ReglesDemandes.semblables(a: "module midi clavier", dans: liste)
            verifier("Demandes, doublon proposé pendant qu'on tape", sem.first?.id == "a" ? 1 : 0, 1, tolerance: 0)
            let t = Date(timeIntervalSince1970: 1_000_000)
            verifier("Demandes, limite du jour (3, une envoyée il y a 1 h, une il y a 25 h)",
                     Double(ReglesDemandes.restant(envois: [t.timeIntervalSince1970 - 3600, t.timeIntervalSince1970 - 90_000], limite: 3, maintenant: t)),
                     2, tolerance: 0)
        }
        j.log("BANC terminé : \(reussis) sur \(total) réussis")
        tampons.forEach { $0.deallocate() }
        tampons = []
    }

    // MARK: Outils

    /// Tampons des sinus de test, libérés à la fin de lancer().
    private static var tampons: [UnsafeMutablePointer<Float>] = []

    /// Sinus sur les deux canaux.
    private static func sinus(_ hz: Double, _ amplitude: Float) -> (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>) {
        let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
        tampons += [g, d]
        for i in 0..<n {
            let v = Float(sin(2 * Double.pi * hz * Double(i) / fe)) * amplitude
            g[i] = v; d[i] = v
        }
        return (g, d)
    }

    /// Par blocs de 512 images, comme le fait macOS en temps réel.
    private static func traiterParBlocs(_ t: Traitement, _ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>) {
        var i = 0
        while i < n {
            let k = min(512, n - i)
            t.traiter(g + i, d + i, k)
            i += k
        }
    }

    /// Valeur efficace, sur tout le signal ou sur les 100 derniers ms (régime établi).
    private static func rms(_ p: UnsafeMutablePointer<Float>, fin: Bool = false) -> Double {
        let debut = fin ? n - 4800 : 0
        var s = 0.0
        for i in debut..<n { s += Double(p[i] * p[i]) }
        return (s / Double(n - debut)).squareRoot()
    }

    private static func crete(_ p: UnsafeMutablePointer<Float>, fin: Bool = false) -> Float {
        let debut = fin ? n - 4800 : 0
        var c: Float = 0
        for i in debut..<n { c = max(c, abs(p[i])) }
        return c
    }

    private static func db(_ v: Double) -> Double { v > 0 ? 20 * log10(v) : -120 }
}
#endif
