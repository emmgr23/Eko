//
//  DecoupeurVoix.swift
//  Eko
//
//  Découpe le son 16 kHz en morceaux de 8 à 25 s, coupés au 100 ms le plus
//  calme après 5 s, pour Whisper et Qwen. Avant le 28/10, chaque tampon de
//  100 ms recalculait l'énergie de toutes les fenêtres depuis 5 s : mesuré
//  3,76 s de calcul pour 24 s de son, jusqu'à 39 ms par tampon sur le fil
//  principal (TEST DÉCOUPAGE), et l'app ralentissait pendant les longs
//  passages sans silence (musique). Ici l'énergie de chaque fenêtre est
//  calculée une seule fois, à son arrivée.
//

import Accelerate

struct DecoupeurVoix {
    static let fe = 16_000
    /// 100 ms : la plus petite pause qu'on cherche entre deux mots.
    static let fenetre = 1_600
    /// 8 s au moins par morceau, recherche du calme après 5 s, coupe forcée
    /// à 25 s (Whisper lit 30 s au plus).
    static let minimum = 8 * fe, debutRecherche = 5 * fe, maximum = 25 * fe
    /// Énergie moyenne sous laquelle 100 ms comptent comme une pause.
    static let seuilCalme: Float = 1e-4

    private(set) var tampon: [Float] = []
    /// Énergie (somme des carrés) de chaque fenêtre complète depuis le début du tampon.
    private var energies: [Float] = []

    mutating func ajouter(_ p: UnsafePointer<Float>, _ n: Int) {
        tampon.append(contentsOf: UnsafeBufferPointer(start: p, count: n))
        calculer()
    }

    private mutating func calculer() {
        let f = Self.fenetre
        tampon.withUnsafeBufferPointer { b in
            while (energies.count + 1) * f <= b.count {
                var e: Float = 0
                vDSP_svesq(b.baseAddress! + energies.count * f, 1, &e, vDSP_Length(f))
                energies.append(e)
            }
        }
    }

    /// Le prochain morceau prêt, ou nil. `final` : tout ce qui reste (plus de 250 ms).
    mutating func prendre(final: Bool) -> [Float]? {
        if final {
            defer { tampon = []; energies = [] }
            return tampon.count > Self.fe / 4 ? tampon : nil
        }
        guard tampon.count >= Self.minimum else { return nil }
        let f = Self.fenetre
        // Fenêtres entières entre 5 s et min(tampon, 25 s).
        let premiere = Self.debutRecherche / f
        let fin = min(tampon.count, Self.maximum) / f
        var meilleure = -1, plusBas = Float.greatestFiniteMagnitude
        if fin > premiere {
            for k in premiere..<min(fin, energies.count) where energies[k] < plusBas { plusBas = energies[k]; meilleure = k }
        }
        let calme = meilleure >= 0 && plusBas / Float(f) < Self.seuilCalme
        guard calme || tampon.count >= Self.maximum else { return nil }
        let coupe = calme ? meilleure * f + f / 2 : Self.maximum
        let morceau = Array(tampon[0..<coupe])
        tampon.removeFirst(coupe)
        // Le reste n'est plus aligné sur les fenêtres : on les recalcule
        // (17 s au plus, une fois par morceau).
        energies = []
        calculer()
        return morceau
    }
}
