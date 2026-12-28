//
//  Reponse.swift
//  Eko
//
//  Courbes de réponse en fréquence des égaliseurs et filtres, calculées à
//  partir des mêmes coefficients que le traitement du son : la courbe
//  affichée est exactement ce que le module fait.
//

import Foundation

enum Reponse {
    /// 48 kHz pour l'affichage : la courbe ne dépend presque pas de la
    /// fréquence d'échantillonnage dans la bande audible.
    static let fe = 48_000.0

    /// 64 fréquences réparties en échelle logarithmique de 20 Hz à 20 kHz.
    static let frequences: [Double] = (0..<64).map { 20 * pow(1000, Double($0) / 63) }

    /// Gain en dB d'un biquad à la fréquence f : |H(e^jw)|.
    static func gainDB(_ c: Biquad, _ f: Double) -> Double {
        let w = 2 * Double.pi * f / fe
        let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
        let nr = Double(c.b0) + Double(c.b1) * c1 + Double(c.b2) * c2
        let ni = -(Double(c.b1) * s1 + Double(c.b2) * s2)
        let dr = 1 + Double(c.a1) * c1 + Double(c.a2) * c2
        let di = -(Double(c.a1) * s1 + Double(c.a2) * s2)
        let m = ((nr * nr + ni * ni) / max(1e-12, dr * dr + di * di)).squareRoot()
        return 20 * log10(max(1e-9, m))
    }

    static func egaliseur(_ bandesDB: [Double]) -> [Double] {
        let filtres = zip(Egaliseur.frequences, bandesDB).map { Biquad.cloche(frequence: $0, q: Egaliseur.q, gainDB: $1, fe: fe) }
        return frequences.map { f in filtres.reduce(0) { $0 + gainDB($1, f) } }
    }

    static func filtre(_ type: TypeFiltre, _ coupure: Double) -> [Double] {
        let c = type == .passeHaut ? Biquad.passeHaut(frequence: coupure, q: 0.707, fe: fe)
                                   : Biquad.passeBas(frequence: coupure, q: 0.707, fe: fe)
        return frequences.map { gainDB(c, $0) }
    }

    /// Gain total d'une suite de biquads.
    static func chaine(_ filtres: [Biquad]) -> [Double] {
        frequences.map { f in filtres.reduce(0) { $0 + gainDB($1, f) } }
    }

    static func gravesAigus(_ gravesDB: Double, _ aigusDB: Double) -> [Double] {
        chaine(GravesAigus.filtres(gravesDB: gravesDB, aigusDB: aigusDB, fe: fe))
    }

    static func parametrique(_ bandes: [BandeParam]) -> [Double] {
        chaine(bandes.map { Biquad.bande($0, fe: fe) })
    }
}
