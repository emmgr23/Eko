//
//  Traitements.swift
//  Eko
//
//  Effets temps réel. Ils travaillent en place sur deux tampons (gauche,
//  droite), sans allocation ni verrou dans traiter(). Les réglages arrivent
//  du fil principal par des valeurs atomiques.
//

import Foundation
import Synchronization

nonisolated protocol Traitement: AnyObject {
    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int)
}

/// Flottant partagé entre fils, stocké en bits dans un atomique.
nonisolated final class FlottantAtomique: @unchecked Sendable {
    private let bits: Atomic<UInt32>
    init(_ v: Float) { bits = Atomic(v.bitPattern) }
    var valeur: Float {
        get { Float(bitPattern: bits.load(ordering: .relaxed)) }
        set { bits.store(newValue.bitPattern, ordering: .relaxed) }
    }
}

nonisolated func dbVersLineaire(_ db: Double) -> Float { Float(pow(10, db / 20)) }

// MARK: Volume

nonisolated final class Volume: Traitement, @unchecked Sendable {
    let gain = FlottantAtomique(1)
    /// Overdrive : un limiteur à anticipation après le gain, pour pousser le
    /// son sans jamais dépasser le plafond.
    let overdrive = Atomic<Bool>(false)
    /// Échantillons rattrapés par la sécurité finale (le limiteur n'a pas
    /// suffi), pour le banc.
    let rattrapes = Atomic<Int>(0)
    /// Gain réellement appliqué, qui rejoint la cible en douceur : un saut brutal
    /// de gain produit un clic audible.
    private var actuel: Float = 1
    /// 0,001 par échantillon : environ 1000 échantillons (23 ms à 44,1 kHz)
    /// pour atteindre la cible, sans clic ni retard perceptible.
    private let lissage: Float = 0.001

    /// -1 dBFS : la marge des plateformes de streaming et de podcast contre
    /// la saturation à la conversion en AAC ou MP3.
    static let plafond: Float = 0.8913
    /// 5 ms d'anticipation : le limiteur voit la crête arriver et baisse le
    /// gain avant elle. 1024 cases couvrent 5 ms jusqu'à 192 kHz (960 images).
    private static let taille = 1024
    private var anticipation = 220
    private let retardG = UnsafeMutablePointer<Float>.allocate(capacity: taille)
    private let retardD = UnsafeMutablePointer<Float>.allocate(capacity: taille)
    /// File monotone des crêtes de la fenêtre (indices et valeurs) : le
    /// maximum glissant en temps constant.
    private let fileIndices = UnsafeMutablePointer<Int>.allocate(capacity: taille)
    private let fileValeurs = UnsafeMutablePointer<Float>.allocate(capacity: taille)
    private var tete = 0, queue = 0, compteur = 0
    private var reduction: Float = 1
    private var attaque: Float = 0.018, relache: Float = 0.0002
    private var etaitActif = false

    init() {
        retardG.initialize(repeating: 0, count: Self.taille); retardD.initialize(repeating: 0, count: Self.taille)
        fileIndices.initialize(repeating: 0, count: Self.taille); fileValeurs.initialize(repeating: 0, count: Self.taille)
    }
    deinit { retardG.deallocate(); retardD.deallocate(); fileIndices.deallocate(); fileValeurs.deallocate() }

    func regler(gainDB: Double, muet: Bool, overdrive o: Bool = false, fe: Double = 44_100) {
        gain.valeur = muet ? 0 : dbVersLineaire(gainDB)
        overdrive.store(o, ordering: .relaxed)
        anticipation = min(Self.taille - 1, max(1, Int(0.005 * fe)))
        // Attaque : constante de temps d'un quart de l'anticipation, 98 % de
        // la baisse atteinte quand la crête sort (1 - e^-4). Relâche : 100 ms.
        attaque = Float(1 - exp(-4 / Double(anticipation)))
        relache = Float(1 - exp(-1 / (0.1 * fe)))
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let cible = gain.valeur
        var a = actuel
        for i in 0..<n {
            a += (cible - a) * lissage
            g[i] *= a; d[i] *= a
        }
        actuel = a
        let actif = overdrive.load(ordering: .relaxed)
        if actif != etaitActif {
            // Repart d'une ligne vide : pas de reste d'un ancien passage.
            retardG.update(repeating: 0, count: Self.taille); retardD.update(repeating: 0, count: Self.taille)
            tete = 0; queue = 0; reduction = 1; etaitActif = actif
        }
        if actif { limiter(g, d, n) }
    }

    private func limiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let L = anticipation, m = Self.taille - 1, p = Self.plafond
        for i in 0..<n {
            let x = max(abs(g[i]), abs(d[i]))
            let c = compteur
            // Maximum glissant sur les L + 1 dernières images.
            while queue != tete && fileValeurs[(queue - 1) & m] <= x { queue = (queue - 1) & m }
            fileIndices[queue] = c; fileValeurs[queue] = x; queue = (queue + 1) & m
            while fileIndices[tete] < c - L { tete = (tete + 1) & m }
            let crete = fileValeurs[tete]
            // Visé 0,001 dB sous le plafond (× 0,99989) : l'arrondi du produit
            // ne le dépasse jamais d'un pas.
            let voulu: Float = crete > p * 0.99989 ? p * 0.99989 / crete : 1
            reduction += (voulu - reduction) * (voulu < reduction ? attaque : relache)
            // L'image qui sort a L images de retard : la baisse est déjà là.
            let w = c & m, r = (c - L) & m
            retardG[w] = g[i]; retardD[w] = d[i]
            var yg = retardG[r] * reduction, yd = retardD[r] * reduction
            if abs(yg) > p || abs(yd) > p {
                _ = rattrapes.add(1, ordering: .relaxed)
                yg = min(p, max(-p, yg)); yd = min(p, max(-p, yd))
            }
            g[i] = yg; d[i] = yd
            compteur = c + 1
        }
    }
}

// MARK: Balance

nonisolated final class Balance: Traitement, @unchecked Sendable {
    let position = FlottantAtomique(0)   // -1 gauche, +1 droite

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let p = position.valeur
        // Balance classique : on n'atténue que le côté opposé.
        let gg = min(1, 1 - p), gd = min(1, 1 + p)
        for i in 0..<n { g[i] *= gg; d[i] *= gd }
    }
}

// MARK: Canaux

nonisolated final class Canaux: Traitement, @unchecked Sendable {
    let mode = Atomic<Int>(ModeCanaux.stereo.rawValue)

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        switch mode.load(ordering: .relaxed) {
        case ModeCanaux.mono.rawValue:
            for i in 0..<n { let m = (g[i] + d[i]) * 0.5; g[i] = m; d[i] = m }
        case ModeCanaux.inverser.rawValue:
            for i in 0..<n { let t = g[i]; g[i] = d[i]; d[i] = t }
        case ModeCanaux.gaucheSeul.rawValue:
            for i in 0..<n { d[i] = g[i] }
        case ModeCanaux.droiteSeul.rawValue:
            for i in 0..<n { g[i] = d[i] }
        default: break
        }
    }
}

// MARK: Biquads (égaliseur, filtre)

/// Coefficients normalisés (a0 = 1), formules de l'« Audio EQ Cookbook »
/// de Robert Bristow-Johnson.
nonisolated struct Biquad {
    var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0

    static func cloche(frequence f: Double, q: Double, gainDB: Double, fe: Double) -> Biquad {
        let A = pow(10, gainDB / 40), w = 2 * Double.pi * f / fe, alpha = sin(w) / (2 * q), c = cos(w)
        let a0 = 1 + alpha / A
        return Biquad(b0: Float((1 + alpha * A) / a0), b1: Float(-2 * c / a0), b2: Float((1 - alpha * A) / a0),
                      a1: Float(-2 * c / a0), a2: Float((1 - alpha / A) / a0))
    }

    static func passeBas(frequence f: Double, q: Double, fe: Double) -> Biquad {
        let w = 2 * Double.pi * f / fe, alpha = sin(w) / (2 * q), c = cos(w), a0 = 1 + alpha
        return Biquad(b0: Float((1 - c) / 2 / a0), b1: Float((1 - c) / a0), b2: Float((1 - c) / 2 / a0),
                      a1: Float(-2 * c / a0), a2: Float((1 - alpha) / a0))
    }

    static func passeHaut(frequence f: Double, q: Double, fe: Double) -> Biquad {
        let w = 2 * Double.pi * f / fe, alpha = sin(w) / (2 * q), c = cos(w), a0 = 1 + alpha
        return Biquad(b0: Float((1 + c) / 2 / a0), b1: Float(-(1 + c) / a0), b2: Float((1 + c) / 2 / a0),
                      a1: Float(-2 * c / a0), a2: Float((1 - alpha) / a0))
    }

    /// Plateau grave : gainDB sous f, rien au-dessus ; -gainDB/2 à f.
    static func plateauGrave(frequence f: Double, q: Double, gainDB: Double, fe: Double) -> Biquad {
        let A = pow(10, gainDB / 40), w = 2 * Double.pi * f / fe, c = cos(w), alpha = sin(w) / (2 * q)
        let r = 2 * A.squareRoot() * alpha
        let a0 = (A + 1) + (A - 1) * c + r
        return Biquad(b0: Float(A * ((A + 1) - (A - 1) * c + r) / a0),
                      b1: Float(2 * A * ((A - 1) - (A + 1) * c) / a0),
                      b2: Float(A * ((A + 1) - (A - 1) * c - r) / a0),
                      a1: Float(-2 * ((A - 1) + (A + 1) * c) / a0),
                      a2: Float(((A + 1) + (A - 1) * c - r) / a0))
    }

    /// Plateau aigu : gainDB au-dessus de f, rien en dessous.
    static func plateauAigu(frequence f: Double, q: Double, gainDB: Double, fe: Double) -> Biquad {
        let A = pow(10, gainDB / 40), w = 2 * Double.pi * f / fe, c = cos(w), alpha = sin(w) / (2 * q)
        let r = 2 * A.squareRoot() * alpha
        let a0 = (A + 1) - (A - 1) * c + r
        return Biquad(b0: Float(A * ((A + 1) + (A - 1) * c + r) / a0),
                      b1: Float(-2 * A * ((A - 1) + (A + 1) * c) / a0),
                      b2: Float(A * ((A + 1) + (A - 1) * c - r) / a0),
                      a1: Float(2 * ((A - 1) - (A + 1) * c) / a0),
                      a2: Float(((A + 1) - (A - 1) * c - r) / a0))
    }

    /// Réjecteur étroit : silence à f, rien ailleurs.
    static func rejecteur(frequence f: Double, q: Double, fe: Double) -> Biquad {
        let w = 2 * Double.pi * f / fe, alpha = sin(w) / (2 * q), c = cos(w), a0 = 1 + alpha
        return Biquad(b0: Float(1 / a0), b1: Float(-2 * c / a0), b2: Float(1 / a0),
                      a1: Float(-2 * c / a0), a2: Float((1 - alpha) / a0))
    }

    /// Une bande de l'égaliseur paramétrique.
    static func bande(_ b: BandeParam, fe: Double) -> Biquad {
        // Jamais au-delà de 45 % de la fréquence d'échantillonnage.
        let f = min(b.frequence, fe * 0.45), q = max(0.1, b.q)
        switch b.forme {
        case .graves: return plateauGrave(frequence: f, q: q, gainDB: b.gainDB, fe: fe)
        case .aigus: return plateauAigu(frequence: f, q: q, gainDB: b.gainDB, fe: fe)
        case .cloche: return cloche(frequence: f, q: q, gainDB: b.gainDB, fe: fe)
        }
    }
}

/// État d'un biquad pour un canal (forme directe II transposée).
nonisolated struct EtatBiquad {
    var z1: Float = 0, z2: Float = 0
    mutating func traiter(_ x: Float, _ c: Biquad) -> Float {
        let y = c.b0 * x + z1
        z1 = c.b1 * x - c.a1 * y + z2
        z2 = c.b2 * x - c.a2 * y
        return y
    }
}

/// Jeu de coefficients publié par le fil principal et lu par le fil audio :
/// deux emplacements dans une mémoire fixe, on écrit dans l'inactif puis on
/// bascule l'index. Aucune allocation ni libération pendant la lecture.
nonisolated final class CoefficientsPartages: @unchecked Sendable {
    private let nombre: Int
    private let stockage: UnsafeMutablePointer<Biquad>
    private let actif = Atomic<Int>(0)

    init(nombre: Int) {
        self.nombre = nombre
        stockage = .allocate(capacity: nombre * 2)
        stockage.initialize(repeating: Biquad(), count: nombre * 2)
    }
    deinit { stockage.deallocate() }

    func publier(_ c: [Biquad]) {
        let libre = 1 - actif.load(ordering: .relaxed)
        for i in 0..<min(nombre, c.count) { stockage[libre * nombre + i] = c[i] }
        actif.store(libre, ordering: .releasing)
    }

    func lire<R>(_ corps: (UnsafeBufferPointer<Biquad>) -> R) -> R {
        let i = actif.load(ordering: .acquiring)
        return corps(UnsafeBufferPointer(start: stockage + i * nombre, count: nombre))
    }
}

nonisolated final class Egaliseur: Traitement, @unchecked Sendable {
    static let frequences: [Double] = [31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    /// Q de 1,41 : une octave de large par bande, les bandes se raccordent
    /// sans trou ni bosse.
    static let q = 1.41
    private let coefficients = CoefficientsPartages(nombre: 10)
    private var etatsG = [EtatBiquad](repeating: EtatBiquad(), count: 10)
    private var etatsD = [EtatBiquad](repeating: EtatBiquad(), count: 10)
    private let actifs = Atomic<Bool>(false)

    func regler(bandesDB: [Double], fe: Double) {
        let c = zip(Self.frequences, bandesDB).map { f, db in
            // Une bande ne peut pas dépasser 45 % de la fréquence d'échantillonnage.
            f < fe * 0.45 ? Biquad.cloche(frequence: f, q: Self.q, gainDB: db, fe: fe) : Biquad()
        }
        coefficients.publier(c)
        actifs.store(bandesDB.contains { $0 != 0 }, ordering: .relaxed)
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        guard actifs.load(ordering: .relaxed) else { return }
        coefficients.lire { c in
            for b in 0..<c.count {
                let k = c[b]
                for i in 0..<n {
                    g[i] = etatsG[b].traiter(g[i], k)
                    d[i] = etatsD[b].traiter(d[i], k)
                }
            }
        }
    }
}

nonisolated final class Filtre: Traitement, @unchecked Sendable {
    private let coefficients = CoefficientsPartages(nombre: 1)
    private var eg = EtatBiquad(), ed = EtatBiquad()

    /// Q de 0,707 : réponse de Butterworth, la plus plate dans la bande passante.
    func regler(type: TypeFiltre, frequence: Double, fe: Double) {
        let f = min(frequence, fe * 0.45)
        coefficients.publier([type == .passeHaut ? Biquad.passeHaut(frequence: f, q: 0.707, fe: fe)
                                                 : Biquad.passeBas(frequence: f, q: 0.707, fe: fe)])
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        coefficients.lire { c in
            let k = c[0]
            for i in 0..<n {
                g[i] = eg.traiter(g[i], k)
                d[i] = ed.traiter(d[i], k)
            }
        }
    }
}

/// Suite de biquads en série, réglée depuis le fil principal. Sert aux
/// graves et aigus, à l'anti-ronflement et à l'égaliseur paramétrique.
nonisolated class ChaineBiquads: Traitement, @unchecked Sendable {
    let capacite: Int
    private let coefficients: CoefficientsPartages
    private let nombre = Atomic<Int>(0)
    private var etatsG: [EtatBiquad]
    private var etatsD: [EtatBiquad]

    init(capacite: Int) {
        self.capacite = capacite
        coefficients = CoefficientsPartages(nombre: capacite)
        etatsG = Array(repeating: EtatBiquad(), count: capacite)
        etatsD = Array(repeating: EtatBiquad(), count: capacite)
    }

    /// Publie les filtres ; une liste vide laisse passer le son tel quel.
    func publier(_ c: [Biquad]) {
        coefficients.publier(c)
        nombre.store(min(capacite, c.count), ordering: .releasing)
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let k = nombre.load(ordering: .acquiring)
        guard k > 0 else { return }
        coefficients.lire { c in
            for b in 0..<k {
                let q = c[b]
                for i in 0..<n {
                    g[i] = etatsG[b].traiter(g[i], q)
                    d[i] = etatsD[b].traiter(d[i], q)
                }
            }
        }
    }
}

nonisolated final class GravesAigus: ChaineBiquads, @unchecked Sendable {
    /// 100 Hz et 10 kHz : les fréquences charnières des réglages de tonalité
    /// des amplis hi-fi (Baxandall). Pente douce, Q de 0,707.
    static let frequenceGraves = 100.0
    static let frequenceAigus = 10_000.0
    init() { super.init(capacite: 2) }

    static func filtres(gravesDB: Double, aigusDB: Double, fe: Double) -> [Biquad] {
        [Biquad.plateauGrave(frequence: frequenceGraves, q: 0.707, gainDB: gravesDB, fe: fe),
         Biquad.plateauAigu(frequence: min(frequenceAigus, fe * 0.45), q: 0.707, gainDB: aigusDB, fe: fe)]
    }
    func regler(gravesDB: Double, aigusDB: Double, fe: Double) {
        publier(gravesDB == 0 && aigusDB == 0 ? [] : Self.filtres(gravesDB: gravesDB, aigusDB: aigusDB, fe: fe))
    }
}

nonisolated final class AntiRonflement: ChaineBiquads, @unchecked Sendable {
    /// Q de 30 : à 50 Hz, le creux fait 1,7 Hz de large ; la voix et la
    /// musique autour ne perdent rien d'audible.
    static let q = 30.0
    init() { super.init(capacite: 8) }

    static func filtres(secteurHz: Double, harmoniques: Int, fe: Double) -> [Biquad] {
        (1...max(1, min(8, harmoniques))).map { Double($0) * secteurHz }.filter { $0 < fe * 0.45 }
            .map { Biquad.rejecteur(frequence: $0, q: q, fe: fe) }
    }
    func regler(secteurHz: Double, harmoniques: Int, fe: Double) {
        publier(Self.filtres(secteurHz: secteurHz, harmoniques: harmoniques, fe: fe))
    }
}

nonisolated final class EgaliseurParam: ChaineBiquads, @unchecked Sendable {
    init() { super.init(capacite: 8) }
    func regler(_ bandes: [BandeParam], fe: Double) {
        let actives = bandes.filter { $0.gainDB != 0 }
        publier(actives.map { Biquad.bande($0, fe: fe) })
    }
}

// MARK: Placement dans l'image stéréo

/// Panoramique : le son est ramené en mono puis placé entre gauche et droite
/// à puissance constante. Au centre, chaque côté reçoit le mono sans perte ;
/// tout à un côté, ce côté reçoit +3 dB. Contrairement à la balance, rien
/// ne disparaît : un son seul à gauche peut être envoyé à droite.
nonisolated final class Panoramique: Traitement, @unchecked Sendable {
    let position = FlottantAtomique(0)
    private var gg: Float = 1, gd: Float = 1
    /// Lissage sur environ 1000 échantillons, comme le volume : pas de clic.
    private let lissage: Float = 0.001

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let angle = Double(position.valeur + 1) * Double.pi / 4
        let cg = Float(cos(angle) * 2.0.squareRoot()), cd = Float(sin(angle) * 2.0.squareRoot())
        var a = gg, b = gd
        for i in 0..<n {
            a += (cg - a) * lissage; b += (cd - b) * lissage
            let m = (g[i] + d[i]) * 0.5
            g[i] = m * a; d[i] = m * b
        }
        gg = a; gd = b
    }
}

/// Largeur stéréo en milieu et côtés (M/S). Pour un son mono, qui n'a pas de
/// côtés, un côté de synthèse est recréé à partir du milieu retardé de
/// 12 ms et privé de ses graves : la somme mono reste exactement le son
/// d'origine, seule la différence gauche moins droite est ajoutée.
nonisolated final class Stereo: Traitement, @unchecked Sendable {
    let largeur = FlottantAtomique(1)
    let enrichir = FlottantAtomique(0)
    /// 12 ms : assez pour que l'oreille entende de l'espace (effet Haas, au-dessus
    /// de 5 ms), pas assez pour un écho (au-dessous de 30 ms). 4096 cases
    /// couvrent 12 ms jusqu'à 192 kHz (2304 images).
    private static let taille = 4096
    private let ligne = UnsafeMutablePointer<Float>.allocate(capacity: taille)
    private var ecriture = 0
    private let retard = Atomic<Int>(576)
    private var passeHaut = EtatBiquad()
    private let coefPasseHaut = CoefficientsPartages(nombre: 1)

    init() { ligne.initialize(repeating: 0, count: Self.taille) }
    deinit { ligne.deallocate() }

    func regler(largeur l: Double, enrichir e: Double, fe: Double) {
        largeur.valeur = Float(min(2, max(0, l)))
        enrichir.valeur = Float(min(1, max(0, e)))
        retard.store(min(Self.taille - 1, Int(0.012 * fe)), ordering: .relaxed)
        // Passe-haut à 300 Hz : un grave décorrélé brouille le centre de l'image.
        coefPasseHaut.publier([Biquad.passeHaut(frequence: 300, q: 0.707, fe: fe)])
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let l = largeur.valeur, e = enrichir.valeur, r = retard.load(ordering: .relaxed)
        let k = coefPasseHaut.lire { $0[0] }
        var w = ecriture
        for i in 0..<n {
            let m = (g[i] + d[i]) * 0.5
            var c = (g[i] - d[i]) * 0.5 * l
            ligne[w] = m
            if e > 0 {
                var lecture = w - r
                if lecture < 0 { lecture += Self.taille }
                // 0,5 au plus : un côté de synthèse plus fort que la moitié du
                // milieu donne un son creux, en dehors de la tête.
                c += passeHaut.traiter(ligne[lecture], k) * e * 0.5
            }
            w += 1
            if w == Self.taille { w = 0 }
            g[i] = m + c; d[i] = m - c
        }
        ecriture = w
    }
}

// MARK: Dynamique

nonisolated final class Compresseur: Traitement, @unchecked Sendable {
    let seuil = FlottantAtomique(-18)       // dB
    let ratio = FlottantAtomique(3)
    let attaque = FlottantAtomique(0.99)    // coefficient par échantillon
    let relache = FlottantAtomique(0.999)
    let compensation = FlottantAtomique(1)  // linéaire
    private var enveloppeDB: Float = -120
    let reductionDB = FlottantAtomique(0)   // pour l'affichage

    func regler(seuilDB: Double, ratio r: Double, attaqueMs: Double, relacheMs: Double, compensationDB: Double, fe: Double) {
        seuil.valeur = Float(seuilDB)
        ratio.valeur = Float(max(1, r))
        attaque.valeur = Float(exp(-1 / (max(0.1, attaqueMs) / 1000 * fe)))
        relache.valeur = Float(exp(-1 / (max(1, relacheMs) / 1000 * fe)))
        compensation.valeur = dbVersLineaire(compensationDB)
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let s = seuil.valeur, r = ratio.valeur, ca = attaque.valeur, cr = relache.valeur, comp = compensation.valeur
        var env = enveloppeDB
        var reductionMax: Float = 0
        for i in 0..<n {
            // Détection liée sur les deux canaux, pour ne pas décaler l'image stéréo.
            let crete = max(abs(g[i]), abs(d[i]))
            let db = crete > 1e-6 ? 20 * log10(crete) : -120
            let coef = db > env ? ca : cr
            env = coef * env + (1 - coef) * db
            let depassement = env - s
            let reduction: Float = depassement > 0 ? depassement * (1 - 1 / r) : 0
            reductionMax = max(reductionMax, reduction)
            let gain = pow(10, -reduction / 20) * comp
            g[i] *= gain; d[i] *= gain
        }
        enveloppeDB = env
        reductionDB.valeur = reductionMax
    }
}

nonisolated final class Limiteur: Traitement, @unchecked Sendable {
    let plafond = FlottantAtomique(dbVersLineaire(-1))
    /// Retour à l'unité en 50 ms : assez lent pour ne pas faire pomper le son.
    let relache = FlottantAtomique(0.9995)
    private var gain: Float = 1
    /// Plus forte réduction du dernier tampon, en dB, pour l'affichage.
    let reductionDB = FlottantAtomique(0)

    func regler(plafondDB: Double, fe: Double) {
        plafond.valeur = dbVersLineaire(plafondDB)
        relache.valeur = Float(exp(-1 / (0.050 * fe)))
    }

    /// Attaque instantanée : le gain est ramené dès l'échantillon qui dépasse,
    /// la sortie ne peut donc jamais dépasser le plafond.
    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let p = plafond.valeur, r = relache.valeur
        var k = gain
        var kMin: Float = 1
        for i in 0..<n {
            let crete = max(abs(g[i]), abs(d[i]))
            k = 1 - (1 - k) * r              // remontée progressive vers 1
            if crete * k > p { k = p / crete }
            kMin = min(kMin, k)
            g[i] *= k; d[i] *= k
        }
        gain = k
        reductionDB.valeur = kMin < 1 ? -20 * log10(kMin) : 0
    }
}

/// Boost : remonte un son trop faible vers un niveau cible, sans jamais
/// baisser un son déjà assez fort (compression vers le haut). Le gain monte
/// lentement (2 s) pour ne pas faire respirer le bruit de fond, et redescend
/// vite (50 ms) dès que le son forcit. Une garde empêche toute crête de
/// dépasser -1 dBFS.
nonisolated final class Boost: Traitement, @unchecked Sendable {
    let cibleDB = FlottantAtomique(-20)
    let maxDB = FlottantAtomique(18)
    /// Gain appliqué en direct, en dB, pour l'affichage.
    let gainDB = FlottantAtomique(0)
    private var puissance: Float = 0
    private var gain: Float = 1
    private var coefMesure: Float = 0.9999
    private var coefMonte: Float = 0.99999
    private var coefDescend: Float = 0.9995
    /// -1 dBFS : la même marge que le limiteur.
    private let plafond: Float = 0.891

    func regler(cibleDB c: Double, maxDB m: Double, fe: Double) {
        cibleDB.valeur = Float(c); maxDB.valeur = Float(max(0, m))
        // Mesure du niveau sur 300 ms, montée du gain en 2 s, descente en 50 ms.
        coefMesure = Float(exp(-1 / (0.3 * fe)))
        coefMonte = Float(exp(-1 / (2.0 * fe)))
        coefDescend = Float(exp(-1 / (0.05 * fe)))
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let cible = cibleDB.valeur, gmax = pow(10, maxDB.valeur / 20)
        var p = puissance, k = gain
        for i in 0..<n {
            let x = (g[i] * g[i] + d[i] * d[i]) * 0.5
            p = coefMesure * p + (1 - coefMesure) * x
            // Sous -70 dBFS, c'est du silence : on ne le remonte pas.
            let niveauDB = p > 1e-7 ? 10 * log10(p) : -70
            var voulu: Float = niveauDB > -70 ? min(gmax, max(1, pow(10, (cible - niveauDB) / 20))) : 1
            let crete = max(abs(g[i]), abs(d[i]))
            if crete * voulu > plafond { voulu = max(1, plafond / max(crete, 1e-9)) }
            let coef = voulu < k ? coefDescend : coefMonte
            k = coef * k + (1 - coef) * voulu
            if crete * k > plafond && k > 1 { k = max(1, plafond / crete) }
            g[i] *= k; d[i] *= k
        }
        puissance = p; gain = k
        gainDB.valeur = 20 * log10(k)
    }
}

// MARK: Délai

nonisolated final class Delai: Traitement, @unchecked Sendable {
    /// 2 s au maximum à 96 kHz : largement de quoi caler une enceinte
    /// Bluetooth (200 à 300 ms de retard typique).
    static let maxImages = 192_000
    private let tamponG = UnsafeMutablePointer<Float>.allocate(capacity: maxImages)
    private let tamponD = UnsafeMutablePointer<Float>.allocate(capacity: maxImages)
    private var ecriture = 0
    let retard = Atomic<Int>(0)

    init() {
        tamponG.initialize(repeating: 0, count: Self.maxImages)
        tamponD.initialize(repeating: 0, count: Self.maxImages)
    }
    deinit { tamponG.deallocate(); tamponD.deallocate() }

    func regler(ms: Double, fe: Double) {
        retard.store(min(Self.maxImages - 1, max(0, Int(ms / 1000 * fe))), ordering: .relaxed)
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let r = retard.load(ordering: .relaxed)
        guard r > 0 else { return }
        var w = ecriture
        for i in 0..<n {
            tamponG[w] = g[i]; tamponD[w] = d[i]
            var lecture = w - r
            if lecture < 0 { lecture += Self.maxImages }
            g[i] = tamponG[lecture]; d[i] = tamponD[lecture]
            w += 1
            if w == Self.maxImages { w = 0 }
        }
        ecriture = w
    }
}

// MARK: Mesure

/// Ne modifie pas le son : relève crête et niveau moyen pour l'affichage.
nonisolated final class Mesureur: Traitement, @unchecked Sendable {
    let creteG = FlottantAtomique(0), creteD = FlottantAtomique(0)
    let rms = FlottantAtomique(0)
    /// Échantillons à 0 dBFS ou plus depuis le dernier relevé : ils seront
    /// écrêtés à la sortie ou dans un fichier entier. Compté à chaque tampon,
    /// alors que la crête affichée n'est lue que tous les 50 ms.
    let satures = Atomic<Int>(0)

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        var cg: Float = 0, cd: Float = 0, s: Float = 0, k = 0
        for i in 0..<n {
            let a = abs(g[i]), b = abs(d[i])
            cg = max(cg, a); cd = max(cd, b)
            if a >= 1 { k += 1 }
            if b >= 1 { k += 1 }
            s += g[i] * g[i] + d[i] * d[i]
        }
        if k > 0 { _ = satures.add(k, ordering: .relaxed) }
        creteG.valeur = cg; creteD.valeur = cd
        rms.valeur = n > 0 ? (s / Float(2 * n)).squareRoot() : 0
    }
}

/// VU-mètre : moyenne du signal redressé, temps d'intégration de 300 ms
/// (norme IEC 60268-17 : 99 % de la déviation en 300 ms). Lecture en VU,
/// 0 VU = -18 dBFS efficaces, l'alignement EBU des studios numériques.
nonisolated final class VuMetre: Traitement, @unchecked Sendable {
    /// Calage : -18 dBFS efficaces = 0,1259 ; un sinus redressé vaut 0,9003
    /// fois sa valeur efficace (2√2/π), d'où 0,1133 pour 0 VU.
    static let reference: Float = 0.1259 * 0.9003
    let vuG = FlottantAtomique(-40), vuD = FlottantAtomique(-40)
    private var mg: Float = 0, md: Float = 0
    private var coef: Float = 0.9999

    func regler(fe: Double) {
        // 99 % en 300 ms : constante de temps 300 / ln(100) = 65 ms.
        coef = Float(exp(-1 / (0.3 / log(100) * fe)))
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        var a = mg, b = md
        for i in 0..<n {
            a = coef * a + (1 - coef) * abs(g[i])
            b = coef * b + (1 - coef) * abs(d[i])
        }
        mg = a; md = b
        vuG.valeur = a > 1e-6 ? 20 * log10(a / Self.reference) : -40
        vuD.valeur = b > 1e-6 ? 20 * log10(b / Self.reference) : -40
    }
}

// MARK: Aiguillage (plusieurs entrées)

/// Entrées d'un module d'aiguillage pour un tampon : une paire de tampons
/// par rond, et `presente[k]` faux quand rien n'arrive sur ce rond.
nonisolated struct Entrees {
    let g: UnsafeMutablePointer<UnsafeMutablePointer<Float>>
    let d: UnsafeMutablePointer<UnsafeMutablePointer<Float>>
    let presente: UnsafeMutablePointer<Bool>
    let nombre: Int
}

nonisolated protocol Melangeur: AnyObject {
    /// Écrit dans (sg, sd) le résultat des entrées, sur n images.
    func melanger(_ e: Entrees, _ sg: UnsafeMutablePointer<Float>, _ sd: UnsafeMutablePointer<Float>, _ n: Int)
}

/// Mixeur : somme des entrées, chacune avec son gain (lissé, sans clic),
/// sa balance, son solo et son fondu.
nonisolated final class Mixeur: Melangeur, @unchecked Sendable {
    static let voies = 5
    let gains = (0..<voies).map { _ in FlottantAtomique(1) }
    /// Balance de chaque entrée, de -1 (gauche) à 1 (droite).
    let balances = (0..<voies).map { _ in FlottantAtomique(0) }
    /// Fondu de chaque entrée : 1 entendue, 0 baissée.
    let fondus = (0..<voies).map { _ in FlottantAtomique(1) }
    /// Pas du fondu par image : 1 / (durée × fréquence).
    let pasFondu = FlottantAtomique(1.0 / (0.5 * 44_100))
    private var actuels = [Float](repeating: 1, count: voies)
    private var niveaux = [Float](repeating: 1, count: voies)
    private var balancesActuelles = [Float](repeating: 0, count: voies)
    /// Même lissage que le module Volume : environ 1000 échantillons.
    private let lissage: Float = 0.001

    /// Un solo coupe toutes les entrées sans solo ; plusieurs solos s'ajoutent.
    func regler(gainsDB: [Double], muets: [Bool], solos: [Bool] = [], balances b: [Double] = [],
                fondusBas: [Bool] = [], dureeFondu: Double = 0.5, fe: Double = 44_100) {
        let unSolo = solos.contains(true)
        for k in 0..<Self.voies {
            let muet = (k < muets.count && muets[k]) || (unSolo && !(k < solos.count && solos[k]))
            gains[k].valeur = muet ? 0 : dbVersLineaire(k < gainsDB.count ? gainsDB[k] : 0)
            balances[k].valeur = Float(k < b.count ? min(1, max(-1, b[k])) : 0)
            fondus[k].valeur = (k < fondusBas.count && fondusBas[k]) ? 0 : 1
        }
        pasFondu.valeur = Float(1 / (max(0.01, dureeFondu) * fe))
    }

    func melanger(_ e: Entrees, _ sg: UnsafeMutablePointer<Float>, _ sd: UnsafeMutablePointer<Float>, _ n: Int) {
        sg.update(repeating: 0, count: n); sd.update(repeating: 0, count: n)
        let pas = pasFondu.valeur
        for k in 0..<min(e.nombre, Self.voies) {
            let cible = gains[k].valeur, cibleFondu = fondus[k].valeur, cibleBalance = balances[k].valeur
            var a = actuels[k], f = niveaux[k], b = balancesActuelles[k]
            if e.presente[k] {
                let g = e.g[k], d = e.d[k]
                for i in 0..<n {
                    a += (cible - a) * lissage
                    b += (cibleBalance - b) * lissage
                    // Fondu linéaire : la durée choisie, exactement.
                    f = f < cibleFondu ? min(cibleFondu, f + pas) : max(cibleFondu, f - pas)
                    // Balance classique : on n'atténue que le côté opposé.
                    let x = a * f
                    sg[i] += g[i] * x * min(1, 1 - b); sd[i] += d[i] * x * min(1, 1 + b)
                }
            } else {
                a = cible; f = cibleFondu; b = cibleBalance
            }
            actuels[k] = a; niveaux[k] = f; balancesActuelles[k] = b
        }
    }
}

/// Sélecteur : une seule entrée passe ; changer d'entrée fait un fondu de
/// 20 ms, assez court pour être instantané à l'oreille, assez long pour
/// éviter le clic d'une coupure franche.
nonisolated final class Selecteur: Melangeur, @unchecked Sendable {
    let choisie = Atomic<Int>(0)
    private var actuelle = 0
    private var precedente = 0
    private var fondu: Float = 1
    private var pas: Float = 1.0 / 960

    func regler(_ k: Int, fe: Double) {
        choisie.store(max(0, k), ordering: .relaxed)
        pas = Float(1 / (0.020 * fe))
    }

    func melanger(_ e: Entrees, _ sg: UnsafeMutablePointer<Float>, _ sd: UnsafeMutablePointer<Float>, _ n: Int) {
        let voulue = min(choisie.load(ordering: .relaxed), e.nombre - 1)
        if voulue != actuelle { precedente = actuelle; actuelle = voulue; fondu = 0 }
        let a = actuelle, p = precedente
        let ag = e.presente[a] ? e.g[a] : nil, ad = e.presente[a] ? e.d[a] : nil
        let pg = e.presente[p] ? e.g[p] : nil, pd = e.presente[p] ? e.d[p] : nil
        var f = fondu
        for i in 0..<n {
            f = min(1, f + pas)
            let x = (ag?[i] ?? 0) * f + (pg?[i] ?? 0) * (1 - f)
            let y = (ad?[i] ?? 0) * f + (pd?[i] ?? 0) * (1 - f)
            sg[i] = x; sd[i] = y
        }
        fondu = f
    }
}

/// Ducking : quand la voix (rond 2) dépasse le seuil, la musique (rond 1)
/// baisse de la profondeur choisie, en 50 ms ; elle remonte une fois la
/// voix tue depuis le temps de relâche. Avec « mélanger », la voix est
/// ajoutée à la sortie.
nonisolated final class Ducking: Melangeur, @unchecked Sendable {
    let seuil = FlottantAtomique(0.01)
    let profondeur = FlottantAtomique(0.178)
    let melangerVoix = Atomic<Bool>(true)
    /// Réduction appliquée à la musique, en dB, pour l'affichage.
    let reductionDB = FlottantAtomique(0)
    private var enveloppe: Float = 0
    private var gain: Float = 1
    private var maintien = 0
    private var coefEnveloppe: Float = 0.999
    private var coefDescente: Float = 0.9995
    private var coefMontee: Float = 0.9999
    private var imagesRelache = 28_800

    func regler(seuilDB: Double, profondeurDB: Double, relacheMs: Double, melanger: Bool, fe: Double) {
        seuil.valeur = dbVersLineaire(seuilDB)
        profondeur.valeur = dbVersLineaire(min(0, profondeurDB))
        melangerVoix.store(melanger, ordering: .relaxed)
        // Suivi de la voix en 10 ms. Musique baissée à 99 % en 50 ms et remontée
        // à 99 % en 300 ms : constantes de temps de 50 / ln(100) et 300 / ln(100).
        // Avec 300 ms en constante de temps, la musique restait 0,1 dB sous son
        // niveau 2 s après la voix (banc du 25/10).
        coefEnveloppe = Float(exp(-1 / (0.010 * fe)))
        coefDescente = Float(exp(-1 / (0.050 / log(100) * fe)))
        coefMontee = Float(exp(-1 / (0.300 / log(100) * fe)))
        imagesRelache = Int(max(0, relacheMs) / 1000 * fe)
    }

    func melanger(_ e: Entrees, _ sg: UnsafeMutablePointer<Float>, _ sd: UnsafeMutablePointer<Float>, _ n: Int) {
        let s = seuil.valeur, prof = profondeur.valeur, avecVoix = melangerVoix.load(ordering: .relaxed)
        let musique = e.nombre > 0 && e.presente[0], voix = e.nombre > 1 && e.presente[1]
        var env = enveloppe, k = gain, m = maintien
        var kMin: Float = 1
        for i in 0..<n {
            let v = voix ? max(abs(e.g[1][i]), abs(e.d[1][i])) : 0
            env = max(v, coefEnveloppe * env)
            if env > s { m = imagesRelache }
            let cible: Float = m > 0 ? prof : 1
            if m > 0 { m -= 1 }
            let c = cible < k ? coefDescente : coefMontee
            k = c * k + (1 - c) * cible
            kMin = min(kMin, k)
            var x: Float = musique ? e.g[0][i] * k : 0
            var y: Float = musique ? e.d[0][i] * k : 0
            if avecVoix && voix { x += e.g[1][i]; y += e.d[1][i] }
            sg[i] = x; sd[i] = y
        }
        enveloppe = env; gain = k; maintien = m
        reductionDB.valeur = -20 * log10(max(kMin, 1e-6))
    }
}

// MARK: Source de test

nonisolated final class Generateur: @unchecked Sendable {
    let frequence = FlottantAtomique(440)
    let amplitude = FlottantAtomique(0.1)
    private var phase: Double = 0

    func remplir(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int, fe: Double) {
        let pas = 2 * Double.pi * Double(frequence.valeur) / fe
        let a = amplitude.valeur
        for i in 0..<n {
            let v = Float(sin(phase)) * a
            g[i] = v; d[i] = v
            phase += pas
            if phase > 2 * Double.pi { phase -= 2 * Double.pi }
        }
    }
}
