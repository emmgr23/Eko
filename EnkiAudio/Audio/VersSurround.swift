//
//  VersSurround.swift
//  Eko
//
//  Le module « Stéréo vers surround » : fabrique les canaux d'un film à
//  partir de la gauche et de la droite, pour que les modules Surround qui
//  suivent aient un centre, des basses, des côtés et un arrière à envoyer.
//
//  Centre : ce qui est pareil des deux côtés (la voix), mesuré par la
//  cohérence entre gauche et droite sur 50 ms. Arrière et côtés : la
//  différence entre gauche et droite (ambiance, réverbération, public),
//  retardée et adoucie pour que l'oreille la place derrière. Basses : le
//  mélange sous 80 Hz. Le son stéréo, lui, traverse le module sans changer.
//

import Foundation

nonisolated final class VersSurround: Traitement, @unchecked Sendable {
    /// Les canaux fabriqués, lus par les modules Surround qui suivent.
    let canaux = CanauxSource()
    /// Part de la voix envoyée au centre (0 à 1).
    let centre = FlottantAtomique(1)
    /// Niveau de l'ambiance à l'arrière et sur les côtés (0 à 1).
    let ambiance = FlottantAtomique(0.7)

    private let fe: Double
    private let plans: [CanalFilm: UnsafeMutablePointer<Float>]
    private let pG, pD, pC, pB, pArG, pArD, pCoG, pCoD: UnsafeMutablePointer<Float>

    /// Puissances lissées de la gauche, de la droite et de leur produit.
    private var puisG: Float = 0, puisD: Float = 0, puisGD: Float = 0
    /// 50 ms : assez court pour suivre une voix qui entre, assez long pour
    /// que la cohérence d'un bruit non corrélé reste près de zéro.
    private let alpha: Float

    /// Ligne à retard de la différence : 4096 cases couvrent 17 ms jusqu'à
    /// 192 kHz (3264 images).
    private static let taille = 4096
    private let ligne = UnsafeMutablePointer<Float>.allocate(capacity: taille)
    private var ecriture = 0
    /// Retards en images : arrière 12 et 17 ms (au-delà de 10 ms l'oreille
    /// place le son derrière, sans entendre d'écho sous 30 ms), côtés 6 et 8 ms.
    /// Deux retards différents par paire : gauche et droite ne sont pas
    /// identiques, le son ne se fige pas au milieu.
    private let rArG, rArD, rCoG, rCoD: Int

    /// Passe-bas à 7 kHz pour l'arrière : une ambiance moins brillante
    /// s'entend plus loin. Deux passe-bas à 80 Hz en série pour les basses :
    /// 24 dB par octave, la pente des caissons de home cinéma.
    private let coefArriere: Biquad, coefBasses: Biquad
    private var etatArG = EtatBiquad(), etatArD = EtatBiquad(), etatB1 = EtatBiquad(), etatB2 = EtatBiquad()

    init(fe: Double) {
        self.fe = fe
        alpha = Float(1 - exp(-1 / (0.05 * fe)))
        func ms(_ t: Double) -> Int { min(Self.taille - 1, Int(t / 1000 * fe)) }
        rArG = ms(12); rArD = ms(17); rCoG = ms(6); rCoD = ms(8)
        coefArriere = Biquad.passeBas(frequence: min(7000, fe * 0.45), q: 0.707, fe: fe)
        coefBasses = Biquad.passeBas(frequence: 80, q: 0.707, fe: fe)
        ligne.initialize(repeating: 0, count: Self.taille)
        func plan() -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
            p.initialize(repeating: 0, count: imagesMaxParTampon)
            return p
        }
        pG = plan(); pD = plan(); pC = plan(); pB = plan(); pArG = plan(); pArD = plan(); pCoG = plan(); pCoD = plan()
        plans = [.avantGauche: pG, .avantDroit: pD, .centre: pC, .basses: pB,
                 .surroundGauche: pArG, .surroundDroit: pArD, .coteGauche: pCoG, .coteDroit: pCoD]
        canaux.fixer(plans)
    }

    deinit {
        ligne.deallocate()
        for p in plans.values { p.deallocate() }
    }

    func regler(centre c: Double, ambiance a: Double) {
        centre.valeur = Float(min(1, max(0, c)))
        ambiance.valeur = Float(min(1, max(0, a)))
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let kc = centre.valeur, ka = ambiance.valeur
        let a = alpha
        // √2 : la voix au centre garde sa puissance (2 côtés à v devient
        // une enceinte à v √2) ; remise en stéréo à -3 dB des deux côtés,
        // on retrouve exactement v de chaque côté.
        let racine2: Float = 1.41421356
        var w = ecriture
        let masque = Self.taille - 1
        for i in 0..<n {
            let l = g[i], r = d[i]
            puisG += a * (l * l - puisG)
            puisD += a * (r * r - puisD)
            puisGD += a * (l * r - puisGD)
            // Cohérence de -1 à 1, et part commune : un son placé à gauche
            // (droite deux fois plus faible) ne garde que la moitié au centre.
            let produit = puisG * puisD
            var k: Float = 0
            if produit > 1e-14 {
                let coherence = max(0, puisGD / produit.squareRoot())
                let rapport = (min(puisG, puisD) / max(puisG, puisD)).squareRoot()
                k = min(1, coherence) * rapport * kc
            }
            let m = (l + r) * 0.5
            let commun = k * m
            pC[i] = commun * racine2
            pG[i] = l - commun
            pD[i] = r - commun
            pB[i] = etatB2.traiter(etatB1.traiter(m, coefBasses), coefBasses)
            let s = (l - r) * 0.5
            ligne[w] = s
            pArG[i] = etatArG.traiter(ka * ligne[(w - rArG) & masque], coefArriere)
            pArD[i] = etatArD.traiter(-ka * ligne[(w - rArD) & masque], coefArriere)
            // Côtés : entre l'avant et l'arrière, à -3 dB.
            pCoG[i] = 0.7071 * ka * ligne[(w - rCoG) & masque]
            pCoD[i] = -0.7071 * ka * ligne[(w - rCoD) & masque]
            w = (w + 1) & masque
        }
        ecriture = w
        canaux.publier(n)
    }
}
