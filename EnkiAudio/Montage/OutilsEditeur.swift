//
//  OutilsEditeur.swift
//  Eko
//
//  Moteurs de l'éditeur ajoutés le 28/10 : les effets du Studio appliqués
//  hors temps réel à une plage, et l'analyse d'un son (crête, niveau,
//  loudness intégrée selon l'UIT-R BS.1770-4, saturations, silences).
//

import Accelerate
import Foundation

// MARK: Effets hors temps réel

nonisolated enum EffetsHorsLigne {
    /// Fait passer `g` et `d` dans un traitement du Studio et rend le
    /// résultat aligné sur l'entrée. Certains traitements retardent le son
    /// (anticipation d'un limiteur, analyse d'une réduction de bruit) : on
    /// ajoute 200 ms de silence à la fin, on mesure le décalage par
    /// corrélation (100 ms au plus) et on le retire.
    static func traiter(_ t: Traitement, g: [Float], d: [Float], fe: Double) -> (g: [Float], d: [Float], decalage: Int) {
        let n = g.count
        let marge = Int(0.2 * fe)
        let total = n + marge
        var sg = [Float](repeating: 0, count: total), sd = [Float](repeating: 0, count: total)
        let bloc = 1024
        let tg = UnsafeMutablePointer<Float>.allocate(capacity: bloc), td = UnsafeMutablePointer<Float>.allocate(capacity: bloc)
        defer { tg.deallocate(); td.deallocate() }
        var i = 0
        g.withUnsafeBufferPointer { eg in d.withUnsafeBufferPointer { ed in
            while i < total {
                let m = min(bloc, total - i)
                for k in 0..<m {
                    tg[k] = i + k < n ? eg[i + k] : 0
                    td[k] = i + k < n ? ed[i + k] : 0
                }
                t.traiter(tg, td, m)
                for k in 0..<m { sg[i + k] = tg[k]; sd[i + k] = td[k] }
                i += m
            }
        } }
        let decalage = mesurerDecalage(entree: g, sortie: sg, fe: fe)
        return (Array(sg[decalage..<(decalage + n)]), Array(sd[decalage..<(decalage + n)]), decalage)
    }

    /// Décalage (en images, 0 à 100 ms) qui aligne le mieux la sortie sur
    /// l'entrée, sur la demi-seconde la plus forte de l'entrée.
    static func mesurerDecalage(entree: [Float], sortie: [Float], fe: Double) -> Int {
        let fenetre = min(entree.count, Int(0.5 * fe))
        let maxi = min(Int(0.1 * fe), sortie.count - entree.count)
        guard fenetre > 64, maxi > 0 else { return 0 }
        // La demi-seconde la plus forte, par pas de 0,25 s.
        var debut = 0, plusFort: Float = -1
        var a = 0
        let pas = max(1, Int(0.25 * fe))
        entree.withUnsafeBufferPointer { e in
            while a + fenetre <= entree.count {
                var ms: Float = 0
                vDSP_measqv(e.baseAddress! + a, 1, &ms, vDSP_Length(fenetre))
                if ms > plusFort { plusFort = ms; debut = a }
                a += pas
            }
        }
        guard plusFort > 1e-10, debut + fenetre + maxi <= sortie.count else { return 0 }
        var c = [Float](repeating: 0, count: maxi + 1)
        sortie.withUnsafeBufferPointer { s in entree.withUnsafeBufferPointer { e in
            c.withUnsafeMutableBufferPointer { r in
                vDSP_conv(s.baseAddress! + debut, 1, e.baseAddress! + debut, 1, r.baseAddress!, 1, vDSP_Length(maxi + 1), vDSP_Length(fenetre))
            }
        } }
        var m: Float = 0; var k: vDSP_Length = 0
        vDSP_maxvi(c, 1, &m, &k, vDSP_Length(c.count))
        // Corrélation trop faible (effet qui change tout le son) : pas de décalage.
        return m > 0.2 * c[0] && m > 0 ? Int(k) : 0
    }
}

// MARK: Analyse

nonisolated struct AnalyseSon: Sendable {
    var crete: Float = 0
    var rms: Float = 0
    /// Loudness intégrée (LUFS), nil sous le seuil absolu de -70.
    var lufs: Double?
    var saturations = 0
    /// Silences d'au moins 1 s sous -50 dBFS, en images.
    var silences: [Range<Int>] = []
    var duree: Double = 0

    static func db(_ v: Float) -> Double { v > 0 ? 20 * log10(Double(v)) : -.infinity }

    /// Seuil du silence : -50 dBFS (le souffle d'un micro dans une pièce
    /// calme est autour de -60), durée minimale 1 s.
    static let seuilSilence: Float = 0.00316
    static let dureeSilence = 1.0
    /// Échantillon saturé : 0,9999 et plus (le plein échelle, à l'arrondi près).
    static let seuilSaturation: Float = 0.9999

    static func mesurer(_ p: Piste) -> AnalyseSon {
        var a = AnalyseSon()
        let n = p.images
        guard n > 0 else { return a }
        a.duree = p.duree
        a.crete = p.crete(0..<n)
        var msg: Float = 0, msd: Float = 0
        p.g.withUnsafeBufferPointer { vDSP_measqv($0.baseAddress!, 1, &msg, vDSP_Length(n)) }
        p.d.withUnsafeBufferPointer { vDSP_measqv($0.baseAddress!, 1, &msd, vDSP_Length(n)) }
        a.rms = sqrt((msg + msd) / 2)
        a.lufs = loudness(p)
        // Saturations : on ne compte qu'à l'intérieur des blocs de 4096
        // dont la crête atteint le seuil (rapide sur un long fichier).
        let bloc = 4096
        var i = 0
        while i < n {
            let r = i..<min(n, i + bloc)
            if p.crete(r) >= seuilSaturation {
                for k in r where abs(p.g[k]) >= seuilSaturation || abs(p.d[k]) >= seuilSaturation { a.saturations += 1 }
            }
            i += bloc
        }
        // Silences : fenêtres de 100 ms.
        let f = max(1, Int(p.fe / 10))
        var debut: Int?
        i = 0
        while i < n {
            let r = i..<min(n, i + f)
            let calme = p.crete(r) < seuilSilence
            if calme, debut == nil { debut = i }
            if !calme, let d0 = debut {
                if Double(i - d0) / p.fe >= dureeSilence { a.silences.append(d0..<i) }
                debut = nil
            }
            i += f
        }
        if let d0 = debut, Double(n - d0) / p.fe >= dureeSilence { a.silences.append(d0..<n) }
        return a
    }

    /// Loudness intégrée UIT-R BS.1770-4 : filtre K (plateau haut puis
    /// passe-haut), blocs de 400 ms avec 75 % de recouvrement, porte
    /// absolue à -70 LUFS puis relative à -10 LU. Coefficients recalculés
    /// pour la fréquence du fichier (formules de pyloudnorm).
    static func loudness(_ p: Piste) -> Double? {
        let fe = p.fe, n = p.images
        let bloc = Int(0.4 * fe), pas = Int(0.1 * fe)
        guard n >= bloc, bloc > 0 else { return nil }
        // Plateau haut : +4 dB au-dessus de 1,68 kHz.
        let f0 = 1681.974450955533, G = 3.999843853973347, Q = 0.7071752369554196
        var K = tan(Double.pi * f0 / fe)
        let Vh = pow(10, G / 20), Vb = pow(Vh, 0.4996667741545416)
        var a0 = 1 + K / Q + K * K
        let plateau = [(Vh + Vb * K / Q + K * K) / a0, 2 * (K * K - Vh) / a0, (Vh - Vb * K / Q + K * K) / a0,
                       2 * (K * K - 1) / a0, (1 - K / Q + K * K) / a0]
        // Passe-haut à 38 Hz.
        let f1 = 38.13547087602444, Q1 = 0.5003270373238773
        K = tan(Double.pi * f1 / fe)
        a0 = 1 + K / Q1 + K * K
        let passeHaut = [1.0, -2.0, 1.0, 2 * (K * K - 1) / a0, (1 - K / Q1 + K * K) / a0]
        func filtrer(_ x: [Float]) -> [Float] {
            guard let s = vDSP_biquad_CreateSetup(plateau + passeHaut, 2) else { return x }
            defer { vDSP_biquad_DestroySetup(s) }
            var retard = [Float](repeating: 0, count: 2 * 2 + 2)
            var y = [Float](repeating: 0, count: x.count)
            vDSP_biquad(s, &retard, x, 1, &y, 1, vDSP_Length(x.count))
            return y
        }
        let kg = filtrer(p.g), kd = filtrer(p.d)
        var z: [Double] = []
        var i = 0
        while i + bloc <= n {
            var mg: Float = 0, md: Float = 0
            kg.withUnsafeBufferPointer { vDSP_measqv($0.baseAddress! + i, 1, &mg, vDSP_Length(bloc)) }
            kd.withUnsafeBufferPointer { vDSP_measqv($0.baseAddress! + i, 1, &md, vDSP_Length(bloc)) }
            z.append(Double(mg + md))
            i += pas
        }
        func l(_ v: Double) -> Double { -0.691 + 10 * log10(max(v, 1e-12)) }
        let absolus = z.filter { l($0) > -70 }
        guard !absolus.isEmpty else { return nil }
        let porte = l(absolus.reduce(0, +) / Double(absolus.count)) - 10
        let gardes = absolus.filter { l($0) > porte }
        guard !gardes.isEmpty else { return nil }
        return l(gardes.reduce(0, +) / Double(gardes.count))
    }
}
