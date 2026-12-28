//
//  ProtectionHP.swift
//  Eko
//
//  Protection des haut-parleurs (demande du 25/10 après le son bouclé à
//  0 dBFS de 21 h 10, faite le 28/10) : une sortie dont le son reste collé
//  au maximum est coupée en douceur, jusqu'à ce que l'utilisateur la rétablisse.
//

import Foundation
import Synchronization

/// Détecteur temps réel, sans allocation : appelé par la carte à chaque tampon.
///
/// Une boucle de retour (une sortie qui revient dans une entrée) monte en
/// quelques dixièmes de seconde jusqu'à l'écrêtage : le signal passe alors une
/// grande part du temps au plafond. La musique, même très compressée, n'y
/// touche que par instants. Les deux critères, tenus sur une demi-seconde :
/// - niveau efficace au-dessus de -3 dBFS : c'est celui d'un sinus à 0 dBFS
///   (crête 1, efficace 0,707) ; un master très fort tourne vers -6 à -8 ;
/// - plus de 25 % des échantillons à 0,98 ou plus (-0,18 dBFS) : un sinus à
///   0 dBFS n'y passe que 12,7 % du temps, un son écrêté plus de 50 %.
nonisolated final class ProtectionHP: @unchecked Sendable {
    /// Seuil efficace : -3 dBFS, au carré (10^(-3/10)).
    static let seuilPuissance: Float = 0.501
    static let seuilCrete: Float = 0.98
    static let partMin: Float = 0.25
    /// Fenêtre de 250 ms, deux de suite : coupure au bout de 0,5 s, assez vite
    /// pour une enceinte, assez long pour ignorer un coup de batterie.
    static let fenetreSecondes = 0.25
    static let fenetresAvantCoupure = 2

    /// Protection voulue (réglage Général, active par défaut).
    let active = Atomic<Bool>(true)
    /// Coupée : la sortie joue du silence jusqu'à `retablir()`.
    let coupee = Atomic<Bool>(false)
    /// Nombre de coupures depuis le lancement, pour le journal.
    let coupures = Atomic<Int>(0)
    /// Coupée dès le départ parce qu'elle renvoie dans une entrée de la
    /// session (même carte virtuelle) : la boucle est certaine.
    let boucle = Atomic<Bool>(false)

    // Relevé pour le journal (28/10, la boucle d'Emm de 14 h 36 n'a pas été
    // coupée : crête à +2,5 dB, mais ni le niveau ni la part au plafond
    // n'étaient connus). Cumulés à chaque fenêtre, relus toutes les 5 s.
    let statEchantillons = Atomic<Int>(0)
    let statPlafond = Atomic<Int>(0)
    let statAuDela = Atomic<Int>(0)
    let statPuissance = FlottantAtomique(0)
    private var auDela = 0

    private let tailleFenetre: Int
    private var puissance: Float = 0
    private var auPlafond = 0
    private var vus = 0
    private var echantillons = 0
    private var suite = 0
    /// Gain de sortie qui glisse vers 0 à la coupure (et vers 1 au retour),
    /// sur un tampon : pas de claquement.
    private var gain: Float = 1
    /// Baisse posée après un larsen (14/11) : 1 = rien, 0,5 = -6 dB. Le son
    /// revient à ce niveau après la coupure, en 200 ms.
    let attenuation = FlottantAtomique(1)
    /// Baisse de la garde anti-larsen : compense le volume de macOS au-delà
    /// du volume sûr (1 = rien).
    let garde = FlottantAtomique(1)
    /// Pas de remontée par échantillon : 200 ms pour tout le chemin.
    private let pasRetour: Float

    init(fe: Double) {
        tailleFenetre = max(1, Int(fe * Self.fenetreSecondes))
        pasRetour = Float(1 / (0.2 * fe))
    }

    /// Fil principal : l'utilisateur rétablit le son.
    func retablir() { coupee.store(false, ordering: .releasing) }

    /// Mesure puis coupe : pour le banc et les cas simples.
    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        analyser(g, d, n)
        appliquer(g, d, n)
    }

    /// Mesure le son avant les volumes de la sortie : une boucle à 0 dBFS
    /// reste dangereuse même avec un côté baissé à 50 % (-6 dB seulement).
    /// `d` peut être égal à `g` (carte à un canal).
    func analyser(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        if active.load(ordering: .relaxed) && !coupee.load(ordering: .relaxed) {
            mesurer(g, d, n)
        } else if !active.load(ordering: .relaxed) {
            remettreAZero()
        }
    }

    /// Fondu vers le silence (ou retour) sur un tampon, après tous les gains.
    func appliquer(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let cible: Float = coupee.load(ordering: .acquiring) ? 0 : attenuation.valeur * garde.valeur
        guard cible != 1 || gain != 1 else { return }
        if cible < gain {
            // Vers le bas : sur un tampon, la coupure doit être immédiate.
            let pas = (cible - gain) / Float(max(1, n))
            var a = gain
            for i in 0..<n {
                a += pas
                g[i] *= a
                if d != g { d[i] *= a }
            }
            gain = cible
        } else {
            // Vers le haut : 200 ms, pour ne pas relancer le larsen d'un coup.
            var a = gain
            for i in 0..<n {
                a = min(cible, a + pasRetour)
                g[i] *= a
                if d != g { d[i] *= a }
            }
            gain = a
        }
    }

    private func mesurer(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        // Les deux canaux comptent : la part au plafond est rapportée au
        // nombre d'échantillons des deux côtés, la fenêtre aux images.
        let canaux = d == g ? 1 : 2
        for i in 0..<n {
            let x = g[i]
            puissance += x * x
            if abs(x) >= Self.seuilCrete { auPlafond += 1; if abs(x) > 1 { auDela += 1 } }
        }
        if canaux == 2 {
            for i in 0..<n {
                let x = d[i]
                puissance += x * x
                if abs(x) >= Self.seuilCrete { auPlafond += 1; if abs(x) > 1 { auDela += 1 } }
            }
        }
        vus += n
        echantillons += n * canaux
        guard vus >= tailleFenetre else { return }
        let moyenne = puissance / Float(echantillons)
        let part = Float(auPlafond) / Float(echantillons)
        _ = statEchantillons.add(echantillons, ordering: .relaxed)
        _ = statPlafond.add(auPlafond, ordering: .relaxed)
        _ = statAuDela.add(auDela, ordering: .relaxed)
        statPuissance.valeur += puissance
        if moyenne >= Self.seuilPuissance && part >= Self.partMin {
            suite += 1
            if suite >= Self.fenetresAvantCoupure {
                coupee.store(true, ordering: .releasing)
                _ = coupures.add(1, ordering: .relaxed)
                suite = 0
            }
        } else {
            suite = 0
        }
        puissance = 0; auPlafond = 0; auDela = 0; vus = 0; echantillons = 0
    }

    private func remettreAZero() { puissance = 0; auPlafond = 0; auDela = 0; vus = 0; echantillons = 0; suite = 0 }

    /// Fil principal : niveau efficace (dBFS), part au plafond et au-delà
    /// de 0 dBFS depuis le dernier relevé, puis remise à zéro.
    func releverStats() -> (efficaceDB: Double, plafond: Double, auDela: Double)? {
        let n = statEchantillons.exchange(0, ordering: .relaxed)
        let p = statPlafond.exchange(0, ordering: .relaxed), a = statAuDela.exchange(0, ordering: .relaxed)
        let w = statPuissance.valeur; statPuissance.valeur = 0
        guard n > 0 else { return nil }
        return (10 * log10(max(Double(w) / Double(n), 1e-12)), Double(p) / Double(n) * 100, Double(a) / Double(n) * 100)
    }
}
