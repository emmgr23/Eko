//
//  Routeur.swift
//  Lit une carte son (BlackHole) et joue vers une autre, via un tampon
//  circulaire. Toutes les mesures sont des compteurs atomiques relevés
//  chaque seconde par le fil principal.
//

import AudioToolbox
import CoreAudio
import Synchronization

nonisolated struct MesuresRouteur {
    let imagesRecues: Int
    let imagesJouees: Int
    let remplissage: Int
    let sousAlimentations: Int
    let debordements: Int
    let rattrapages: Int
    let erreursEntree: Int
    let dernierStatutEntree: Int32
    let rmsRecu: Double
    let rmsJoue: Double

    var texte: String {
        "reçues=\(imagesRecues) jouées=\(imagesJouees) tampon=\(remplissage) "
            + "coupures=\(sousAlimentations) débordements=\(debordements) rattrapages=\(rattrapages) "
            + "erreurs=\(erreursEntree)\(erreursEntree > 0 ? " (statut \(dernierStatutEntree))" : "") "
            + "rms reçu=\(String(format: "%.4f", rmsRecu)) rms joué=\(String(format: "%.4f", rmsJoue))"
    }
}

nonisolated struct InfosRouteur {
    let texte: String
    let frequence: Double
    let latenceMs: Double
}

nonisolated final class Routeur: @unchecked Sendable {
    /// 16384 images : 0,37 s à 44,1 kHz, bien au-delà de la cible ; laisse
    /// de la marge si le fil de sortie est retardé un instant.
    let anneau = AnneauAudio(capacite: 16384, canaux: 2)

    /// Remplissage visé : 1024 images, 23 ms à 44,1 kHz, soit deux tampons de
    /// 512 (taille par défaut de macOS) d'avance contre les coupures.
    let cible = 1024
    /// Au-delà de 4 fois la cible (93 ms), on jette l'excédent : signe que la
    /// source va plus vite que la sortie (horloges différentes).
    private let seuilRattrapage = 4096

    private let gainBits = Atomic<UInt32>(Float(1).bitPattern)
    var gain: Float {
        get { Float(bitPattern: gainBits.load(ordering: .relaxed)) }
        set { gainBits.store(newValue.bitPattern, ordering: .relaxed) }
    }

    private let imagesRecues = Atomic<Int>(0)
    private let imagesJouees = Atomic<Int>(0)
    private let sousAlimentations = Atomic<Int>(0)
    private let rattrapages = Atomic<Int>(0)
    /// Sommes des carrés multipliées par 1e9 pour rester en entiers atomiques.
    /// 44 100 échantillons à 1,0 par seconde donnent 4,4e13 : loin de la limite de Int.
    private let carresRecus = Atomic<Int>(0)
    private let carresJoues = Atomic<Int>(0)

    /// Crête du dernier tampon joué, par canal, pour les vumètres.
    private let picGauche = Atomic<UInt32>(0)
    private let picDroit = Atomic<UInt32>(0)
    var pics: (gauche: Float, droit: Float) {
        (Float(bitPattern: picGauche.load(ordering: .relaxed)), Float(bitPattern: picDroit.load(ordering: .relaxed)))
    }

    private var entree: UniteEntree?
    private var sortie: UniteSortie?
    /// Lu et écrit uniquement par le fil de sortie.
    private var amorce = false

    private(set) var enMarche = false

    /// Démarre et renvoie une description des formats et latences mesurés.
    func demarrer(source: AudioDeviceID, destination: AudioDeviceID) throws -> InfosRouteur {
        arreter()
        let frequence = Peripheriques.frequence(source)
        let format = FormatAudio.client(frequence: frequence, canaux: 2)

        let e = UniteEntree { [unowned self] liste, n in self.recevoir(liste, n) }
        let s = UniteSortie { [unowned self] liste, n in self.jouer(liste, n) }
        try e.preparer(peripherique: source, format: format)
        try s.preparer(peripherique: destination, format: format)
        entree = e
        sortie = s
        amorce = false
        try e.demarrer()
        try s.demarrer()
        enMarche = true

        let latEntree = Peripheriques.latenceImages(source, sortie: false)
        let latSortie = Peripheriques.latenceImages(destination, sortie: true)
        let fDest = Peripheriques.frequence(destination)
        let ms = { (images: Int, f: Double) in f > 0 ? Double(images) / f * 1000 : 0 }
        let t = { (v: Double) in String(format: "%.1f", v) }
        let total = ms(latEntree, frequence) + ms(cible, frequence) + ms(latSortie, fDest)
        let texte = "source \(Peripheriques.description(source)) → destination \(Peripheriques.description(destination)) ; "
            + "format \(Int(frequence)) Hz 2 canaux ; latence estimée \(t(ms(latEntree, frequence))) ms (entrée) + "
            + "\(t(ms(cible, frequence))) ms (tampon) + \(t(ms(latSortie, fDest))) ms (sortie) = \(t(total)) ms"
        return InfosRouteur(texte: texte, frequence: frequence, latenceMs: total)
    }

    func arreter() {
        entree?.arreter(); entree = nil
        sortie?.arreter(); sortie = nil
        enMarche = false
        picGauche.store(0, ordering: .relaxed)
        picDroit.store(0, ordering: .relaxed)
    }

    /// Relève les compteurs depuis le dernier appel et les remet à zéro.
    func releverEtRemettre() -> MesuresRouteur {
        let recues = imagesRecues.exchange(0, ordering: .relaxed)
        let jouees = imagesJouees.exchange(0, ordering: .relaxed)
        let cr = carresRecus.exchange(0, ordering: .relaxed)
        let cj = carresJoues.exchange(0, ordering: .relaxed)
        // 2 canaux par image dans les sommes de carrés.
        let rms = { (somme: Int, images: Int) in images > 0 ? (Double(somme) / 1e9 / Double(images * 2)).squareRoot() : 0 }
        return MesuresRouteur(
            imagesRecues: recues, imagesJouees: jouees, remplissage: anneau.remplissage,
            sousAlimentations: sousAlimentations.exchange(0, ordering: .relaxed),
            debordements: anneau.debordements.exchange(0, ordering: .relaxed),
            rattrapages: rattrapages.exchange(0, ordering: .relaxed),
            erreursEntree: entree?.erreursRendu.exchange(0, ordering: .relaxed) ?? 0,
            dernierStatutEntree: entree?.dernierStatut.load(ordering: .relaxed) ?? 0,
            rmsRecu: rms(cr, recues), rmsJoue: rms(cj, jouees))
    }

    // MARK: Fils audio temps réel

    private func recevoir(_ liste: UnsafeMutableAudioBufferListPointer, _ n: Int) {
        anneau.ecrire(liste, images: n)
        _ = imagesRecues.add(n, ordering: .relaxed)
        _ = carresRecus.add(Routeur.sommeCarres(liste, n), ordering: .relaxed)
    }

    private func jouer(_ liste: UnsafeMutableAudioBufferListPointer, _ n: Int) {
        let dispo = anneau.remplissage
        if !amorce {
            guard dispo >= cible else { Routeur.silence(liste, depuis: 0, n); return }
            amorce = true
        }
        if dispo > seuilRattrapage {
            anneau.sauter(dispo - cible)
            _ = rattrapages.add(1, ordering: .relaxed)
        }
        let lues = anneau.lire(liste, images: n)
        if lues < n {
            Routeur.silence(liste, depuis: lues, n)
            _ = sousAlimentations.add(1, ordering: .relaxed)
            amorce = false
        }
        _ = carresJoues.add(Routeur.sommeCarres(liste, lues), ordering: .relaxed)
        _ = imagesJouees.add(lues, ordering: .relaxed)
        let g = gain
        for (c, b) in liste.enumerated() {
            guard let p = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
            var crete: Float = 0
            for i in 0..<n {
                if g != 1 { p[i] *= g }
                crete = max(crete, abs(p[i]))
            }
            if c == 0 { picGauche.store(crete.bitPattern, ordering: .relaxed) }
            if c == 1 { picDroit.store(crete.bitPattern, ordering: .relaxed) }
        }
    }

    private static func sommeCarres(_ liste: UnsafeMutableAudioBufferListPointer, _ n: Int) -> Int {
        var s: Float = 0
        for b in liste {
            guard let p = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for i in 0..<n { s += p[i] * p[i] }
        }
        return Int(s * 1e9)
    }

    private static func silence(_ liste: UnsafeMutableAudioBufferListPointer, depuis debut: Int, _ n: Int) {
        guard debut < n else { return }
        for b in liste {
            guard let p = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for i in debut..<n { p[i] = 0 }
        }
    }
}

/// Tonalité de test, jouée par une UniteSortie (vers BlackHole).
nonisolated final class Tonalite: @unchecked Sendable {
    private var phase: Double = 0
    private let pas: Double
    /// Amplitude 0,05 : valeur efficace attendue 0,05 / √2 = 0,0354, facile à
    /// reconnaître dans le journal.
    let amplitude: Float = 0.05

    /// 440 Hz : le la de référence, au milieu de la bande audio.
    init(frequenceEchantillonnage fe: Double, hertz: Double = 440) {
        pas = 2 * Double.pi * hertz / fe
    }

    func remplir(_ liste: UnsafeMutableAudioBufferListPointer, _ n: Int) {
        for i in 0..<n {
            let v = Float(sin(phase)) * amplitude
            phase += pas
            if phase > 2 * Double.pi { phase -= 2 * Double.pi }
            for b in liste { b.mData?.assumingMemoryBound(to: Float.self)[i] = v }
        }
    }
}
