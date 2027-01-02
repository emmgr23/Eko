//
//  AntiLarsen.swift
//  Eko
//
//  Anti-larsen anticipé (14/11, 13 h 53 : malgré la protection, un cri
//  dans les haut-parleurs du MacBook avant la coupure, qui attend 0,5 s au
//  plafond). Un larsen naissant est une seule fréquence qui monte : le son
//  de la sortie est analysé toutes les 512 images (11,6 ms à 44,1 kHz) ;
//  quand un pic domine nettement son voisinage, sans harmoniques, pendant
//  5 analyses de suite (58 ms) en montant, un filtre très étroit est posé. La
//  voix, qui change de hauteur sans cesse, passe ; le sifflement s'éteint
//  avant de crier. Comme les « feedback destroyers » des sonos de concert.
//

import Foundation
import Accelerate
import Synchronization

nonisolated final class AntiLarsen: @unchecked Sendable {
    /// 2 048 points : 21,5 Hz par case à 44,1 kHz, assez fin pour poser un
    /// filtre sans toucher les harmoniques voisines de la voix.
    static let taille = 2048
    /// Une analyse toutes les 512 images (11,6 ms à 44,1 kHz).
    static let pas = 512
    /// Un pic doit dépasser son voisinage de 15 dB (×31,6 en puissance) ;
    /// une harmonique de voix a d'autres harmoniques dans son voisinage et
    /// reste vers 5 à 10 dB.
    static let rapportMin: Float = 31.6
    /// Et peser au moins -55 dBFS : un larsen y est encore inaudible.
    static let niveauMin: Float = 0.0018
    /// 5 analyses de suite (58 ms) sur la même case, à une case près.
    static let suiteMin = 5
    /// Montée d'au moins 2 dB sur ces 5 analyses, sauf son très pur
    /// (au-delà de 30 dB sur son voisinage, un sifflement même stable).
    static let monteeMin: Float = 2
    static let rapportPur: Float = 1000
    /// Filtres posés au plus (au-delà, la protection classique prend le relais).
    static let filtresMax = 6
    /// Creux de -24 dB, Q 12 : environ 200 Hz de large à 2,5 kHz.
    static let creuxDB = -24.0
    static let q = 12.0

    let fe: Double
    /// Filtres posés depuis le départ, et fréquence du dernier, pour le journal.
    let poses = Atomic<Int>(0)
    let derniereFrequence = FlottantAtomique(0)

    private let setup: vDSP_DFT_Setup
    private let fenetre: UnsafeMutablePointer<Float>
    private let tampon: UnsafeMutablePointer<Float>
    private var rempli = 0
    private let re: UnsafeMutablePointer<Float>, im: UnsafeMutablePointer<Float>
    private let sre: UnsafeMutablePointer<Float>, sim: UnsafeMutablePointer<Float>
    private var filtres = [Biquad](repeating: Biquad(), count: filtresMax)
    private var etatsG = [EtatBiquad](repeating: EtatBiquad(), count: filtresMax)
    private var etatsD = [EtatBiquad](repeating: EtatBiquad(), count: filtresMax)
    private var frequences = [Double](repeating: 0, count: filtresMax)
    private var nombre = 0
    /// Puissance par case, et pour chaque case le nombre d'analyses de suite
    /// où elle a été un pic suspect, avec son niveau au départ.
    private let p: UnsafeMutablePointer<Float>
    private var suites: [Int], nouvelles: [Int], departs: [Float]
    /// Fréquence affinée au départ de chaque suite : un larsen ne bouge pas
    /// de plus de 3 Hz ; une harmonique de voix suit la hauteur qui varie
    /// (14/11 : 5 filtres posés à tort sur 25 s de voix figurée sans ce
    /// critère, une fois le critère des harmoniques assoupli).
    private var frequencesDepart: [Double]
    static let derivMax = 3.0
    private let caseMin: Int, caseMax: Int
    private let sommeFenetre: Float

    init(fe: Double) {
        self.fe = fe
        let n = Self.taille
        setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(n), .FORWARD)!
        fenetre = .allocate(capacity: n); vDSP_hann_window(fenetre, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        var s: Float = 0; vDSP_sve(fenetre, 1, &s, vDSP_Length(n)); sommeFenetre = s
        tampon = .allocate(capacity: n); tampon.initialize(repeating: 0, count: n)
        re = .allocate(capacity: n); im = .allocate(capacity: n); sre = .allocate(capacity: n); sim = .allocate(capacity: n)
        im.initialize(repeating: 0, count: n)
        p = .allocate(capacity: n / 2); p.initialize(repeating: 0, count: n / 2)
        suites = [Int](repeating: 0, count: n / 2); nouvelles = suites
        departs = [Float](repeating: 0, count: n / 2)
        frequencesDepart = [Double](repeating: 0, count: n / 2)
        // De 150 Hz à 8 kHz : là où naissent les larsens de micros et
        // haut-parleurs ; sous 150 Hz, un filtre étroit couperait la voix.
        caseMin = max(2, Int(150 / fe * Double(n)))
        caseMax = min(n / 2 - 2, Int(8_000 / fe * Double(n)))
    }

    deinit {
        vDSP_DFT_DestroySetup(setup)
        for q in [fenetre, tampon, re, im, sre, sim, p] { q.deallocate() }
    }

    /// Filtre la sortie, puis l'analyse. `d` peut être égal à `g`.
    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        for k in 0..<nombre {
            let c = filtres[k]
            for i in 0..<n { g[i] = etatsG[k].traiter(g[i], c) }
            if d != g { for i in 0..<n { d[i] = etatsD[k].traiter(d[i], c) } }
        }
        // Le mélange des deux côtés, glissé dans la fenêtre d'analyse.
        var i = 0
        while i < n {
            let m = min(n - i, Self.taille - rempli)
            for j in 0..<m { tampon[rempli + j] = d == g ? g[i + j] : 0.5 * (g[i + j] + d[i + j]) }
            rempli += m; i += m
            if rempli == Self.taille {
                analyser()
                // Recouvrement de 75 % : on garde les 1 536 dernières images.
                (tampon).update(from: tampon + Self.pas, count: Self.taille - Self.pas)
                rempli = Self.taille - Self.pas
            }
        }
    }

    private func analyser() {
        let n = Self.taille
        vDSP_vmul(tampon, 1, fenetre, 1, re, 1, vDSP_Length(n))
        im.update(repeating: 0, count: n)
        vDSP_DFT_Execute(setup, re, im, sre, sim)
        for k in 0..<(n / 2) { p[k] = sre[k] * sre[k] + sim[k] * sim[k] }
        // Chaque pic du spectre est jugé à part, contre son voisinage
        // (14/11, 14 h 09 : jugé contre la moyenne de tout le spectre, le
        // larsen à 2 904 Hz restait noyé sous les harmoniques graves de la
        // voix et n'a été vu qu'après 1,7 s de sifflement).
        var poseIci = -1
        for k in caseMin...caseMax {
            nouvelles[k] = 0
            let pk = p[k]
            guard pk > 0, pk >= p[k - 1], pk >= p[k + 1] else { continue }
            // Voisinage : de 3 à 16 cases de chaque côté (le pic lui-même en
            // occupe 2 de part et d'autre avec la fenêtre de Hann).
            var somme: Float = 0, nb: Float = 0
            for j in (k - 16)...(k - 3) where j >= 1 { somme += p[j]; nb += 1 }
            for j in (k + 3)...(k + 16) where j < n / 2 { somme += p[j]; nb += 1 }
            let voisinage = somme / max(1, nb)
            let rapport = voisinage > 0 ? pk / voisinage : Self.rapportPur * 10
            let niveau = 2 * pk.squareRoot() / sommeFenetre
            guard rapport >= Self.rapportMin, niveau >= Self.niveauMin, sansHarmoniques(k, pk) else { continue }
            // La même fréquence, à une case près, à l'analyse d'avant.
            let avant = max(suites[k - 1], suites[k], suites[k + 1])
            let fk = frequenceAffinee(k)
            if avant == 0 {
                departs[k] = niveau; frequencesDepart[k] = fk
            } else {
                let j = k - 1 + [suites[k - 1], suites[k], suites[k + 1]].firstIndex(of: avant)!
                departs[k] = departs[j]; frequencesDepart[k] = frequencesDepart[j]
                // La hauteur a bougé : ce n'est pas un larsen, la suite repart.
                if abs(fk - frequencesDepart[k]) > Self.derivMax { departs[k] = niveau; frequencesDepart[k] = fk; nouvelles[k] = 1; continue }
            }
            nouvelles[k] = avant + 1
            guard nouvelles[k] >= Self.suiteMin, poseIci < 0 else { continue }
            let monteeDB = 20 * log10(niveau / max(departs[k], 1e-9))
            guard monteeDB >= Self.monteeMin || rapport >= Self.rapportPur else { continue }
            poseIci = k
        }
        swap(&suites, &nouvelles)
        guard poseIci >= 0 else { return }
        let k = poseIci
        poser(frequenceAffinee(k))
        for j in max(0, k - 2)...min(n / 2 - 1, k + 2) { suites[j] = 0 }
    }

    /// Fréquence entre les cases, par interpolation parabolique.
    private func frequenceAffinee(_ k: Int) -> Double {
        let a = p[k - 1].squareRoot(), b = p[k].squareRoot(), c = p[k + 1].squareRoot()
        let den = a - 2 * b + c
        let decalage = den != 0 ? min(0.5, max(-0.5, 0.5 * (a - c) / den)) : 0
        return (Double(k) + Double(decalage)) * fe / Double(Self.taille)
    }

    /// Un larsen naissant est un sinus pur : rien à l'octave au-dessus, à
    /// la quinte de l'octave (3 f) ni à l'octave en dessous. Une voix, une
    /// note chantée ou un instrument ont des harmoniques à 6 à 20 dB sous la
    /// plus forte (banc du 14/11 : 4 filtres posés à tort sur une voix
    /// figurée tant que ce critère manquait). 25 dB d'écart demandés.
    private func sansHarmoniques(_ k: Int, _ pic: Float) -> Bool {
        // Une harmonique ne compte que si elle est elle-même un pic net
        // (10 dB au-dessus de son voisinage) : le 14/11, la voix de fond
        // remplissait l'octave du larsen naissant, et le filtre attendait
        // que le sifflement monte à -24 dBFS pour la dépasser de 25 dB.
        func harmonique(_ centre: Int) -> Bool {
            // Près du bas du spectre, le voisinage s'arrête à la case 1 au
            // lieu de faire renoncer : le 29/12, une voix grave à 172 Hz (case
            // 8) avait son harmonique 2 à la case 16, 4,7 dB sous le pic, et
            // le contrôle rendait « pas d'harmonique » faute de 16 cases à
            // gauche ; un filtre se posait sur la voix (1 voix sur 400 hors
            // app, 0 sur 500 avec ce voisinage raccourci).
            guard centre - 3 >= 1, centre + 3 < Self.taille / 2 else { return false }
            let bas = max(1, centre - 16), haut = min(Self.taille / 2 - 1, centre + 16)
            var m: Float = 0
            for j in (centre - 1)...(centre + 1) { m = max(m, p[j]) }
            // Fond du voisinage : la moyenne des cases sous la moyenne (les
            // creux entre harmoniques). La moyenne simple comptait le pic
            // principal lui-même, 9 cases plus bas pour une voix à 200 Hz,
            // et l'octave de la fondamentale passait inaperçue (14/11 :
            // filtres posés à tort à 192, 194 et 210 Hz).
            var somme: Float = 0, compte: Float = 0
            for j in bas...(centre - 3) { somme += p[j]; compte += 1 }
            for j in (centre + 3)...haut { somme += p[j]; compte += 1 }
            let moyenne = somme / max(1, compte)
            var creux: Float = 0, nb: Float = 0
            for j in bas...(centre - 3) where p[j] <= moyenne { creux += p[j]; nb += 1 }
            for j in (centre + 3)...haut where p[j] <= moyenne { creux += p[j]; nb += 1 }
            let fond = nb > 0 ? creux / nb : moyenne
            return m >= pic / Self.ecartHarmoniques && m >= 10 * fond
        }
        // L'octave en dessous ne compte que si elle pèse au moins autant que
        // le pic moins 6 dB : la fondamentale d'une vraie note est plus forte
        // que son harmonique 2 (+6 dB pour une série en 1/k). Une harmonique
        // de voix tombée par hasard sous un sifflement en est bien plus
        // faible ; comptée quand même, elle retardait le filtre jusqu'à
        // -24 dBFS (banc du 28/12 hors app, 200 voix : 5 au-delà de -28 dBFS ;
        // avec ce seuil, pire -38,7 dBFS et 0 faux filtre sur 60 voix de 5 s).
        let c = k / 2
        let sousOctave = c - 1 >= 0 && harmonique(c) && max(p[c - 1], p[c], p[c + 1]) >= pic / Self.ecartSousOctave
        return !harmonique(2 * k) && !harmonique(3 * k) && !sousOctave
    }
    /// 25 dB en puissance (10^2,5).
    static let ecartHarmoniques: Float = 316
    /// 6 dB en puissance (10^0,6).
    static let ecartSousOctave: Float = 3.98

    private func poser(_ f: Double) {
        // Déjà un filtre à 3 % près : on le creuse de 6 dB de plus.
        if let k = frequences.prefix(nombre).firstIndex(where: { abs($0 - f) / f < 0.03 }) {
            filtres[k] = Biquad.cloche(frequence: frequences[k], q: Self.q, gainDB: Self.creuxDB - 12, fe: fe)
        } else if nombre < Self.filtresMax {
            frequences[nombre] = f
            filtres[nombre] = Biquad.cloche(frequence: f, q: Self.q, gainDB: Self.creuxDB, fe: fe)
            etatsG[nombre] = EtatBiquad(); etatsD[nombre] = EtatBiquad()
            nombre += 1
        } else { return }
        derniereFrequence.valeur = Float(f)
        _ = poses.add(1, ordering: .relaxed)
    }
}
