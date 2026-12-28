//
//  AnneauAudio.swift
//  Tampon circulaire à un écrivain (fil d'entrée) et un lecteur (fil de
//  sortie), sans verrou : les deux fils audio temps réel ne doivent jamais
//  attendre l'un l'autre.
//

import Synchronization
import CoreAudio

nonisolated final class AnneauAudio: @unchecked Sendable {
    let capacite: Int
    let canaux: Int
    private let masque: Int
    private let donnees: [UnsafeMutablePointer<Float>]
    /// Totaux d'images écrites et lues depuis le début ; leur différence
    /// est le remplissage.
    private let ecrites = Atomic<Int>(0)
    private let lues = Atomic<Int>(0)
    let debordements = Atomic<Int>(0)

    /// La capacité doit être une puissance de deux (index par masque).
    init(capacite: Int, canaux: Int) {
        precondition(capacite > 0 && capacite & (capacite - 1) == 0)
        self.capacite = capacite
        self.canaux = canaux
        masque = capacite - 1
        donnees = (0..<canaux).map { _ in
            let p = UnsafeMutablePointer<Float>.allocate(capacity: capacite)
            p.initialize(repeating: 0, count: capacite)
            return p
        }
    }

    deinit { donnees.forEach { $0.deallocate() } }

    var remplissage: Int { ecrites.load(ordering: .acquiring) - lues.load(ordering: .acquiring) }

    func ecrire(_ liste: UnsafeMutableAudioBufferListPointer, images n: Int) {
        let e = ecrites.load(ordering: .relaxed)
        let l = lues.load(ordering: .acquiring)
        let aEcrire = min(n, capacite - (e - l))
        if aEcrire < n { _ = debordements.add(n - aEcrire, ordering: .relaxed) }
        guard aEcrire > 0, liste.count > 0 else { return }
        for c in 0..<canaux {
            guard let src = liste[min(c, liste.count - 1)].mData?.assumingMemoryBound(to: Float.self) else { continue }
            let dst = donnees[c]
            for i in 0..<aEcrire { dst[(e + i) & masque] = src[i] }
        }
        ecrites.store(e + aEcrire, ordering: .releasing)
    }

    /// Lit jusqu'à n images ; renvoie le nombre réellement lu.
    func lire(_ liste: UnsafeMutableAudioBufferListPointer, images n: Int) -> Int {
        let l = lues.load(ordering: .relaxed)
        let e = ecrites.load(ordering: .acquiring)
        let aLire = min(n, e - l)
        guard aLire > 0 else { return 0 }
        for b in 0..<liste.count {
            guard let dst = liste[b].mData?.assumingMemoryBound(to: Float.self) else { continue }
            let src = donnees[min(b, canaux - 1)]
            for i in 0..<aLire { dst[i] = src[(l + i) & masque] }
        }
        lues.store(l + aLire, ordering: .releasing)
        return aLire
    }

    /// Écriture depuis deux tampons gauche et droite (moteur de graphe).
    func ecrire(g: UnsafePointer<Float>, d: UnsafePointer<Float>, images n: Int) {
        let e = ecrites.load(ordering: .relaxed)
        let l = lues.load(ordering: .acquiring)
        let aEcrire = min(n, capacite - (e - l))
        if aEcrire < n { _ = debordements.add(n - aEcrire, ordering: .relaxed) }
        guard aEcrire > 0 else { return }
        let dg = donnees[0], dd = donnees[min(1, canaux - 1)]
        for i in 0..<aEcrire { dg[(e + i) & masque] = g[i]; dd[(e + i) & masque] = d[i] }
        ecrites.store(e + aEcrire, ordering: .releasing)
    }

    /// Lecture vers deux tampons gauche et droite ; renvoie le nombre lu.
    func lire(g: UnsafeMutablePointer<Float>, d: UnsafeMutablePointer<Float>, images n: Int) -> Int {
        let l = lues.load(ordering: .relaxed)
        let e = ecrites.load(ordering: .acquiring)
        let aLire = min(n, e - l)
        guard aLire > 0 else { return 0 }
        let sg = donnees[0], sd = donnees[min(1, canaux - 1)]
        for i in 0..<aLire { g[i] = sg[(l + i) & masque]; d[i] = sd[(l + i) & masque] }
        lues.store(l + aLire, ordering: .releasing)
        return aLire
    }

    /// Jette des images en tête (rattrapage quand l'écrivain va plus vite).
    func sauter(_ n: Int) {
        let l = lues.load(ordering: .relaxed)
        let e = ecrites.load(ordering: .acquiring)
        lues.store(l + min(n, e - l), ordering: .releasing)
    }
}
