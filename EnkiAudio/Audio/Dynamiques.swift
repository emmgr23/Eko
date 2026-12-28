//
//  Dynamiques.swift
//  Eko
//
//  Porte de bruit, dé-esseur et mesure de loudness en direct (13/11) : les
//  trois outils de voix qui manquaient pour le stream.
//

import Foundation
import Synchronization

/// Porte de bruit : coupe (ou baisse) le micro quand personne ne parle, pour
/// ne pas envoyer le clavier, la respiration ou le ventilateur au stream.
/// Détection liée sur les deux canaux ; ouverture rapide, maintien, puis
/// fermeture lente, pour ne pas manger la fin des mots.
nonisolated final class PorteBruit: Traitement, @unchecked Sendable {
    let seuil = FlottantAtomique(-45)        // dB
    /// Baisse quand la porte est fermée (dB, positif) : 80 par défaut, un vrai silence.
    let plage = FlottantAtomique(80)
    /// Pas par échantillon, en dB : ouverture et fermeture se font à vitesse
    /// constante en décibels. Banc du 13/11 : avec un lissage linéaire, la
    /// porte n'était qu'à -72 dB 0,5 s après sa fermeture (80 voulus) ; une
    /// courbe exponentielle met 9 constantes de temps à descendre de 80 dB.
    let pasOuverture = FlottantAtomique(1)
    let pasFermeture = FlottantAtomique(0.01)
    let maintien = Atomic<Int>(9_600)        // échantillons
    /// Hystérésis : la porte se ferme 4 dB sous le seuil d'ouverture, sinon
    /// elle claque sur un son qui hésite autour du seuil.
    private let hysteresisDB: Float = 4
    /// Gain en dB, de -plage (fermée) à 0 (ouverte).
    private var gainDB: Float = -80
    private var ouverte = false
    private var compteur = 0
    /// Réduction appliquée (dB) et état, pour l'affichage.
    let reductionDB = FlottantAtomique(0)
    let estOuverte = Atomic<Bool>(false)
    /// Crête la plus forte des 10 ms écoulées (linéaire), pour la jauge du
    /// bloc : le seuil y est dessiné, on voit où tombent voix et clavier.
    let niveauTranche = FlottantAtomique(0)

    // Relevé pour le journal (14/11, 10 h 41 : clavier entendu porte
    // ouverte, sans savoir à quel niveau arrivaient le clavier et le
    // silence). Crête par tranche de 10 ms : la plus basse (le fond de la
    // pièce), la plus haute, et la part du temps porte ouverte.
    private var tranche = 441, dansTranche = 0, picTranche: Float = 0
    private var minTranche: Float = .greatestFiniteMagnitude, maxTranche: Float = 0
    private var echOuverts = 0, echTotal = 0
    private let releve = Mutex<(min: Float, max: Float, ouverts: Int, total: Int)>((0, 0, 0, 0))

    /// Apprentissage du silence : pendant ce nombre d'échantillons, la plus
    /// forte crête de 10 ms est gardée ; le seuil est posé au-dessus.
    let apprentissageRestant = Atomic<Int>(0)
    private var maxAppris: Float = 0
    /// Crête la plus forte du silence appris (dB), posée en fin d'apprentissage.
    let silenceAppris = Mutex<Float?>(nil)

    func apprendre(secondes: Double, fe: Double) {
        maxAppris = 0
        silenceAppris.withLock { $0 = nil }
        apprentissageRestant.store(Int(secondes * fe), ordering: .relaxed)
    }

    /// Fond, crête la plus haute (dB) et part du temps ouverte (%) depuis
    /// le dernier relevé.
    func relever() -> (fondDB: Float, hautDB: Float, ouverte: Double)? {
        releve.withLock { r in
            defer { r = (0, 0, 0, 0) }
            guard r.total > 0 else { return nil }
            func db(_ v: Float) -> Float { v > 1e-6 ? 20 * log10(v) : -120 }
            return (db(r.min), db(r.max), Double(r.ouverts) / Double(r.total) * 100)
        }
    }

    /// attaqueMs : temps pour s'ouvrir de toute la plage ; relacheMs : pour
    /// se fermer de toute la plage.
    func regler(seuilDB: Double, plageDB: Double, attaqueMs: Double, maintienMs: Double, relacheMs: Double, fe: Double) {
        let p = Float(abs(plageDB))
        seuil.valeur = Float(seuilDB)
        plage.valeur = p
        pasOuverture.valeur = p / Float(max(0.05, attaqueMs) / 1000 * fe)
        pasFermeture.valeur = p / Float(max(1, relacheMs) / 1000 * fe)
        maintien.store(Int(max(0, maintienMs) / 1000 * fe), ordering: .relaxed)
        tranche = max(1, Int(fe / 100))
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let ouvre = dbVersLineaireF(seuil.valeur), ferme = dbVersLineaireF(seuil.valeur - hysteresisDB)
        let bas = -plage.valeur, monte = pasOuverture.valeur, descend = pasFermeture.valeur
        let tenue = maintien.load(ordering: .relaxed)
        var gdb = max(bas, min(0, gainDB)), pire: Float = 0
        for i in 0..<n {
            let crete = max(abs(g[i]), abs(d[i]))
            picTranche = max(picTranche, crete)
            dansTranche += 1
            if dansTranche >= tranche {
                minTranche = min(minTranche, picTranche); maxTranche = max(maxTranche, picTranche)
                niveauTranche.valeur = max(niveauTranche.valeur, picTranche)
                if apprentissageRestant.load(ordering: .relaxed) > 0 { maxAppris = max(maxAppris, picTranche) }
                dansTranche = 0; picTranche = 0
            }
            if crete >= ouvre { ouverte = true; compteur = tenue }
            else if crete < ferme {
                if compteur > 0 { compteur -= 1 } else { ouverte = false }
            } else if ouverte { compteur = tenue }
            gdb = ouverte ? min(0, gdb + monte) : max(bas, gdb - descend)
            pire = min(pire, gdb)
            let k = gdb <= -120 ? 0 : dbVersLineaireF(gdb)
            g[i] *= k; d[i] *= k
        }
        gainDB = gdb
        reductionDB.valeur = -pire
        estOuverte.store(ouverte, ordering: .relaxed)
        if ouverte { echOuverts += n }
        echTotal += n
        // Relevé et fin d'apprentissage hors de la boucle, une fois par tampon.
        // Sans attendre : si le fil principal lit le relevé à cet instant,
        // les compteurs passent au tampon suivant.
        let pris: Bool? = minTranche < .greatestFiniteMagnitude ? releve.withLockIfAvailable { r -> Bool in
            r.min = r.total == 0 ? minTranche : min(r.min, minTranche)
            r.max = max(r.max, maxTranche); r.ouverts += echOuverts; r.total += echTotal
            return true
        } : nil
        if pris == true {
            minTranche = .greatestFiniteMagnitude; maxTranche = 0; echOuverts = 0; echTotal = 0
        }
        let reste = apprentissageRestant.load(ordering: .relaxed)
        if reste > 0 {
            apprentissageRestant.store(max(0, reste - n), ordering: .relaxed)
            if reste <= n {
                let v = maxAppris > 1e-6 ? 20 * log10(maxAppris) : -120
                silenceAppris.withLock { $0 = v }
            }
        }
    }
}

nonisolated func dbVersLineaireF(_ db: Float) -> Float { pow(10, db / 20) }

/// Dé-esseur : baisse seulement les sifflantes (« s », « ch ») au-dessus
/// d'une fréquence, le reste de la voix n'est pas touché. Le son est coupé
/// en deux bandes Linkwitz-Riley d'ordre 4 (deux biquads de Q 0,707 chacune),
/// dont la somme garde le niveau à toutes les fréquences ; seule la bande
/// aiguë est baissée. Banc du 13/11 : retirer une part du passe-haut au son
/// d'origine le déphasait et remontait un 9 kHz de 2,7 dB.
nonisolated final class DeEsseur: Traitement, @unchecked Sendable {
    let seuil = FlottantAtomique(-30)       // dB, mesuré dans la bande aiguë
    let reductionMax = FlottantAtomique(12) // dB
    private let coefs = Mutex<(haut: Biquad, bas: Biquad)>((Biquad(), Biquad()))
    private var hg = (EtatBiquad(), EtatBiquad()), hd = (EtatBiquad(), EtatBiquad())
    private var bg = (EtatBiquad(), EtatBiquad()), bd = (EtatBiquad(), EtatBiquad())
    private var enveloppe: Float = 0
    /// 1 ms d'attaque, 60 ms de relâchement : une sifflante dure 50 à 150 ms.
    private var ca: Float = 0.98, cr: Float = 0.9996
    let reductionDB = FlottantAtomique(0)

    func regler(frequence: Double, seuilDB: Double, reductionMaxDB: Double, fe: Double) {
        let f = min(max(2_000, frequence), fe * 0.45)
        coefs.withLock { $0 = (Biquad.passeHaut(frequence: f, q: 0.7071, fe: fe), Biquad.passeBas(frequence: f, q: 0.7071, fe: fe)) }
        seuil.valeur = Float(seuilDB)
        reductionMax.valeur = Float(abs(reductionMaxDB))
        ca = Float(exp(-1 / (0.001 * fe)))
        cr = Float(exp(-1 / (0.060 * fe)))
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let (h, b) = coefs.withLock { ($0.haut, $0.bas) }
        let s = seuil.valeur, rmax = reductionMax.valeur
        var env = enveloppe, pire: Float = 0
        for i in 0..<n {
            let ag = hg.1.traiter(hg.0.traiter(g[i], h), h), ad = hd.1.traiter(hd.0.traiter(d[i], h), h)
            let lg = bg.1.traiter(bg.0.traiter(g[i], b), b), ld = bd.1.traiter(bd.0.traiter(d[i], b), b)
            let crete = max(abs(ag), abs(ad))
            let c = crete > env ? ca : cr
            env = c * env + (1 - c) * crete
            let db = env > 1e-6 ? 20 * log10(env) : -120
            // Taux 4:1 au-dessus du seuil, borné à la réduction maximale.
            let red = min(rmax, max(0, (db - s) * 0.75))
            pire = max(pire, red)
            let k = red > 0 ? pow(10, -red / 20) : 1
            g[i] = lg + k * ag; d[i] = ld + k * ad
        }
        enveloppe = env
        reductionDB.valeur = pire
    }
}

/// Loudness en direct, UIT-R BS.1770-4 (comme l'Éditeur, en temps réel) :
/// filtre K, carrés moyens par tranches de 100 ms ; instantanée sur 400 ms,
/// court terme sur 3 s, intégrée depuis le dernier remise à zéro (portes
/// absolue -70 LUFS et relative -10 LU, blocs de 400 ms toutes les 100 ms).
/// Le son passe sans changement.
nonisolated final class MesureLoudness: Traitement, @unchecked Sendable {
    let instantanee = FlottantAtomique(-120)
    let courtTerme = FlottantAtomique(-120)
    let integree = FlottantAtomique(-120)
    let remettre = Atomic<Bool>(false)
    private var plateau = Biquad(), passeHaut = Biquad()
    private var eg = (EtatBiquad(), EtatBiquad()), ed = (EtatBiquad(), EtatBiquad())
    private var tranche = 100 * 48, dansTranche = 0
    private var somme: Double = 0
    /// Les 30 dernières tranches de 100 ms (3 s), en anneau.
    private var tranches = [Double](repeating: 0, count: 30)
    private var tete = 0, remplies = 0
    /// Blocs de 400 ms gardés pour l'intégrée : 1 par 100 ms, 6 h au plus
    /// (216 000 blocs, 1,7 Mo) ; au-delà, les plus anciens sont jetés.
    private var blocs: [Double] = []
    private let maxBlocs = 216_000
    /// Pour le banc : les blocs gardés (lus hors du fil audio, son arrêté).
    var blocsPourBanc: [Double] { blocs }

    func regler(fe: Double) {
        // Mêmes formules que AnalyseSon.loudness (pyloudnorm).
        let f0 = 1681.974450955533, G = 3.999843853973347, Q = 0.7071752369554196
        var K = tan(Double.pi * f0 / fe)
        let Vh = pow(10, G / 20), Vb = pow(Vh, 0.4996667741545416)
        var a0 = 1 + K / Q + K * K
        plateau = Biquad(b0: Float((Vh + Vb * K / Q + K * K) / a0), b1: Float(2 * (K * K - Vh) / a0), b2: Float((Vh - Vb * K / Q + K * K) / a0),
                         a1: Float(2 * (K * K - 1) / a0), a2: Float((1 - K / Q + K * K) / a0))
        let f1 = 38.13547087602444, Q1 = 0.5003270373238773
        K = tan(Double.pi * f1 / fe)
        a0 = 1 + K / Q1 + K * K
        passeHaut = Biquad(b0: 1, b1: -2, b2: 1, a1: Float(2 * (K * K - 1) / a0), a2: Float((1 - K / Q1 + K * K) / a0))
        tranche = Int(fe * 0.1)
        blocs.reserveCapacity(4096)
    }

    private func l(_ v: Double) -> Float { Float(-0.691 + 10 * log10(max(v, 1e-12))) }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        if remettre.exchange(false, ordering: .relaxed) {
            blocs.removeAll(keepingCapacity: true)
            integree.valeur = -120
        }
        for i in 0..<n {
            let kg = eg.1.traiter(eg.0.traiter(g[i], plateau), passeHaut)
            let kd = ed.1.traiter(ed.0.traiter(d[i], plateau), passeHaut)
            somme += Double(kg * kg + kd * kd)
            dansTranche += 1
            if dansTranche >= tranche { finirTranche() }
        }
    }

    private func finirTranche() {
        tranches[tete] = somme / Double(dansTranche)
        tete = (tete + 1) % tranches.count
        remplies = min(remplies + 1, tranches.count)
        somme = 0; dansTranche = 0
        func moyenne(_ k: Int) -> Double {
            var s = 0.0
            for j in 1...k { s += tranches[(tete - j + tranches.count) % tranches.count] }
            return s / Double(k)
        }
        if remplies >= 4 {
            let m = moyenne(4)
            instantanee.valeur = l(m)
            if blocs.count >= maxBlocs { blocs.removeFirst(blocs.count / 10) }
            blocs.append(m)
            // Intégrée recalculée toutes les secondes (10 tranches) : au plus
            // 216 000 additions, 0,2 ms, hors du chemin à chaque échantillon.
            if blocs.count % 10 == 0 { integree.valeur = Self.integrer(blocs) }
        }
        courtTerme.valeur = remplies >= tranches.count ? l(moyenne(tranches.count)) : (remplies >= 4 ? l(moyenne(remplies)) : -120)
    }

    static func integrer(_ z: [Double]) -> Float {
        func l(_ v: Double) -> Double { -0.691 + 10 * log10(max(v, 1e-12)) }
        var s = 0.0, k = 0
        for v in z where l(v) > -70 { s += v; k += 1 }
        guard k > 0 else { return -120 }
        let porte = l(s / Double(k)) - 10
        var s2 = 0.0, k2 = 0
        for v in z where l(v) > -70 && l(v) > porte { s2 += v; k2 += 1 }
        return k2 > 0 ? Float(l(s2 / Double(k2))) : -120
    }
}
