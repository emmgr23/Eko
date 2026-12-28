//
//  Avances.swift
//  Eko
//
//  Traitements avancés : Time Shift (pause et retour arrière sur le direct),
//  Declick (retire les clics), Denoise (réduction de bruit spectrale) et
//  FIR (convolution par une réponse impulsionnelle chargée d'un fichier).
//

import Accelerate
import AudioToolbox
import Foundation
import Synchronization

// MARK: Time Shift

/// Garde les 5 dernières minutes du son. En pause, la sortie se tait et le
/// retard sur le direct grandit ; on peut reculer ou avancer de 10 s, ou
/// revenir au direct.
nonisolated final class TimeShift: Traitement, @unchecked Sendable {
    /// 5 minutes : de quoi reprendre un passage manqué d'un film ou d'une
    /// émission ; 115 Mo à 48 kHz en stéréo.
    static let secondes = 300.0
    let capacite: Int
    private let tg: UnsafeMutablePointer<Float>
    private let td: UnsafeMutablePointer<Float>
    private var ecriture = 0
    private var rempli = 0
    private var retard = 0
    let pause = Atomic<Bool>(false)
    /// Images à ajouter au retard (positif : reculer), consommé par le fil audio.
    let saut = Atomic<Int>(0)
    let auDirect = Atomic<Bool>(false)
    /// Retard sur le direct, en secondes, pour l'affichage.
    let retardSecondes = FlottantAtomique(0)
    let fe: Double

    init(fe: Double) {
        self.fe = fe
        capacite = Int(Self.secondes * fe)
        tg = .allocate(capacity: capacite); td = .allocate(capacity: capacite)
        tg.initialize(repeating: 0, count: capacite); td.initialize(repeating: 0, count: capacite)
    }
    deinit { tg.deallocate(); td.deallocate() }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        if auDirect.exchange(false, ordering: .relaxed) { retard = 0 }
        let s = saut.exchange(0, ordering: .relaxed)
        if s != 0 { retard = min(max(0, retard + s), max(0, rempli - 1)) }
        let enPause = pause.load(ordering: .relaxed)
        var w = ecriture
        for i in 0..<n {
            tg[w] = g[i]; td[w] = d[i]
            if enPause {
                g[i] = 0; d[i] = 0
                retard = min(retard + 1, capacite - 1)
            } else {
                var r = w - retard
                if r < 0 { r += capacite }
                g[i] = tg[r]; d[i] = td[r]
            }
            w += 1
            if w == capacite { w = 0 }
        }
        ecriture = w
        rempli = min(capacite, rempli + n)
        retardSecondes.valeur = Float(Double(retard) / fe)
    }
}

// MARK: Declick

/// Repère les clics (sauts brusques que le son voisin n'explique pas) et
/// les remplace par une droite entre les deux bords sains. Le son sort avec
/// 64 images de retard (1,3 ms à 48 kHz) : il faut voir après le clic pour
/// le réparer.
nonisolated final class Declick: Traitement, @unchecked Sendable {
    /// 64 images de contexte de chaque côté : un clic de disque dure moins de 1 ms.
    static let marge = 64
    /// Sensibilité : un saut plus de `seuil` fois plus fort que la moyenne
    /// récente est un clic. 10 par défaut ; 6 attrape plus, 20 moins.
    let seuil = FlottantAtomique(10)
    let clics = Atomic<Int>(0)
    private let canaux: [CanalDeclick]

    init() { canaux = [CanalDeclick(), CanalDeclick()] }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let s = seuil.valeur
        let k = canaux[0].traiter(g, n, seuil: s) + canaux[1].traiter(d, n, seuil: s)
        if k > 0 { _ = clics.add(k, ordering: .relaxed) }
    }
}

nonisolated final class CanalDeclick: @unchecked Sendable {
    private let m = Declick.marge
    /// Travail : 2 marges d'historique puis le tampon reçu.
    private let a: UnsafeMutablePointer<Float>
    private var moyenne: Float = 0
    /// Images vues : pas de détection avant 256, le temps d'apprendre la moyenne.
    private var vues = 0

    init() {
        a = .allocate(capacity: 2 * Declick.marge + imagesMaxParTampon)
        a.initialize(repeating: 0, count: 2 * Declick.marge + imagesMaxParTampon)
    }
    deinit { a.deallocate() }

    /// Traite x en place (sortie retardée de `marge`), renvoie le nombre de clics.
    func traiter(_ x: UnsafeMutablePointer<Float>, _ n: Int, seuil: Float) -> Int {
        (a + 2 * m).update(from: x, count: n)
        let total = 2 * m + n
        var clics = 0
        var i = m
        // On examine la zone [m, m + n) : elle a toujours m images de contexte
        // avant, et après si le clic est assez loin de la fin.
        while i < m + n {
            let d2 = abs(a[i] - 2 * a[i - 1] + a[i - 2])
            vues += 1
            if vues > 256 && d2 > seuil * moyenne + 1e-4 && i + 10 < total {
                // Zone réparée : 2 images avant, 8 après (un clic et sa queue).
                // Courbe d'Hermite entre les bords sains, avec leurs pentes :
                // une droite s'écartait de 0,08 d'un sinus de 440 Hz (banc du 25/10).
                let debut = i - 2, fin = i + 8
                let p0 = a[debut - 1], p1 = a[fin + 1]
                let longueur = Float(fin - debut + 2)
                let m0 = (a[debut - 1] - a[debut - 2]) * longueur, m1 = (a[fin + 2] - a[fin + 1]) * longueur
                for j in debut...fin {
                    let t = Float(j - debut + 1) / longueur, t2 = t * t, t3 = t2 * t
                    a[j] = (2 * t3 - 3 * t2 + 1) * p0 + (t3 - 2 * t2 + t) * m0 + (-2 * t3 + 3 * t2) * p1 + (t3 - t2) * m1
                }
                clics += 1
                i = fin + 1
                continue
            }
            // Moyenne du saut sur environ 256 images, chaque valeur bornée à
            // 4 fois la moyenne : un clic manqué ne la fait pas exploser.
            moyenne += ((vues > 256 ? min(d2, 4 * moyenne + 1e-5) : d2) - moyenne) / 256
            i += 1
        }
        x.update(from: a + m, count: n)
        // Les 2 marges de la fin deviennent l'historique du tampon suivant.
        memmove(a, a + n, 2 * m * MemoryLayout<Float>.size)
        return clics
    }
}

// MARK: Transformée de Fourier réelle

/// FFT réelle de vDSP, format « empaqueté » : réel[0] = continu,
/// imaginaire[0] = Nyquist. Aller-retour : facteur 2N à compenser.
nonisolated final class FFTReelle: @unchecked Sendable {
    let taille: Int
    private let log2n: vDSP_Length
    private let reglage: FFTSetup
    let re: UnsafeMutablePointer<Float>
    let im: UnsafeMutablePointer<Float>

    init(taille: Int) {
        self.taille = taille
        log2n = vDSP_Length(log2(Double(taille)))
        reglage = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        re = .allocate(capacity: taille / 2); im = .allocate(capacity: taille / 2)
        re.initialize(repeating: 0, count: taille / 2); im.initialize(repeating: 0, count: taille / 2)
    }
    deinit { vDSP_destroy_fftsetup(reglage); re.deallocate(); im.deallocate() }

    /// Signal réel → spectre empaqueté dans (re, im).
    func avant(_ x: UnsafePointer<Float>) {
        var s = DSPSplitComplex(realp: re, imagp: im)
        x.withMemoryRebound(to: DSPComplex.self, capacity: taille / 2) { vDSP_ctoz($0, 2, &s, 1, vDSP_Length(taille / 2)) }
        vDSP_fft_zrip(reglage, &s, 1, log2n, FFTDirection(FFT_FORWARD))
    }

    /// Spectre empaqueté dans (re, im) → signal réel (multiplié par 2N).
    func arriere(_ y: UnsafeMutablePointer<Float>) {
        var s = DSPSplitComplex(realp: re, imagp: im)
        vDSP_fft_zrip(reglage, &s, 1, log2n, FFTDirection(FFT_INVERSE))
        y.withMemoryRebound(to: DSPComplex.self, capacity: taille / 2) { vDSP_ztoc(&s, 1, $0, 2, vDSP_Length(taille / 2)) }
    }
}

// MARK: Denoise

/// Réduction de bruit spectrale : le bruit de fond est appris en continu
/// (le niveau le plus bas atteint par chaque fréquence), puis chaque
/// fréquence est baissée d'autant qu'elle n'est que du bruit. Fenêtres de
/// 1024 images (21 ms à 48 kHz) avec 75 % de recouvrement ; retard 1024
/// images (mesuré au banc le 25/10).
nonisolated final class Denoise: Traitement, @unchecked Sendable {
    static let n = 1024
    static let pas = 256
    /// Baisse maximale du bruit, linéaire (12 dB par défaut : net sans son « sous l'eau »).
    let plancher = FlottantAtomique(0.251)
    private let canaux: [CanalDenoise]

    /// Bruit appris (28/10, « Apprendre le bruit » comme Audio Hijack) :
    /// utilisé à la place du suivi automatique quand un profil est chargé.
    let appris = Atomic<Bool>(false)
    /// Trames d'apprentissage demandées par le fil principal (0 : aucune).
    let demande = Atomic<Int>(0)
    /// Apprentissage fini : le profil est prêt à être lu.
    let termine = Atomic<Bool>(false)
    static var cases: Int { n / 2 + 1 }

    init() { canaux = [CanalDenoise(), CanalDenoise()] }

    func regler(reductionDB: Double) { plancher.valeur = dbVersLineaire(-max(0, reductionDB)) }

    /// Charge un profil enregistré, avant le démarrage (puissance par case
    /// de fréquence, 513 cases).
    func charger(_ profil: [Float]) {
        guard profil.count == Self.cases else { return }
        for c in canaux { c.charger(profil) }
        appris.store(true, ordering: .releasing)
    }

    /// Demande l'apprentissage sur `secondes` de son à venir.
    func apprendre(secondes: Double, fe: Double) {
        termine.store(false, ordering: .relaxed)
        demande.store(max(1, Int(secondes * fe) / Self.pas), ordering: .releasing)
    }

    /// Le profil appris : moyenne des deux canaux.
    func profil() -> [Float] {
        let a = canaux[0].profilAppris(), b = canaux[1].profilAppris()
        return zip(a, b).map { ($0 + $1) / 2 }
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let trames = demande.exchange(0, ordering: .acquiring)
        if trames > 0 { for c in canaux { c.commencerApprentissage(trames) } }
        let p = plancher.valeur
        let a = appris.load(ordering: .relaxed)
        canaux[0].traiter(g, n, plancher: p, appris: a)
        canaux[1].traiter(d, n, plancher: p, appris: a)
        if canaux[0].vientDeFinir && canaux[1].vientDeFinir {
            canaux[0].vientDeFinir = false; canaux[1].vientDeFinir = false
            appris.store(true, ordering: .relaxed)
            termine.store(true, ordering: .releasing)
        }
    }
}

extension Denoise {
    /// Apprend le bruit d'un passage : 1024 images d'amorce (la fenêtre se
    /// remplit), puis toutes les trames entières qui suivent.
    nonisolated static func apprendre(_ g: [Float], _ d: [Float], fe: Double) -> [Float] {
        // Enregistrement vide : profil à zéro plutôt qu'un arrêt (audit du 17/11).
        guard !g.isEmpty, g.count == d.count else { return [Float](repeating: 0, count: Denoise.n / 2 + 1) }
        let t = Denoise()
        var a = g, b = d
        let amorce = min(Denoise.n, a.count)
        a.withUnsafeMutableBufferPointer { pa in
            b.withUnsafeMutableBufferPointer { pb in
                t.traiter(pa.baseAddress!, pb.baseAddress!, amorce)
                let reste = pa.count - amorce
                t.demande.store(max(1, reste / Denoise.pas), ordering: .relaxed)
                var i = amorce
                while i < pa.count {
                    let n = min(4096, pa.count - i)
                    t.traiter(pa.baseAddress! + i, pb.baseAddress! + i, n)
                    i += n
                }
            }
        }
        return t.profil()
    }
}

nonisolated final class CanalDenoise: @unchecked Sendable {
    private let n = Denoise.n, pas = Denoise.pas
    private let latence = Denoise.n - Denoise.pas
    private let fft = FFTReelle(taille: Denoise.n)
    private let fenetre: UnsafeMutablePointer<Float>
    private let entree, sortie, cumul, trame: UnsafeMutablePointer<Float>
    private let puissance, bruit, gain: UnsafeMutablePointer<Float>
    /// Profil appris (puissance moyenne du bruit seul) et son accumulation.
    private let profil, somme: UnsafeMutablePointer<Float>
    private var aProfil = false
    private var aApprendre = 0
    private var apprises = 0
    var vientDeFinir = false
    private var curseur: Int
    private var trames = 0

    init() {
        let n = Denoise.n
        fenetre = .allocate(capacity: n)
        for i in 0..<n { fenetre[i] = Float(0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(n))) }
        entree = .allocate(capacity: n); sortie = .allocate(capacity: n); cumul = .allocate(capacity: 2 * n); trame = .allocate(capacity: n)
        entree.initialize(repeating: 0, count: n); sortie.initialize(repeating: 0, count: n)
        cumul.initialize(repeating: 0, count: 2 * n); trame.initialize(repeating: 0, count: n)
        puissance = .allocate(capacity: n / 2 + 1); bruit = .allocate(capacity: n / 2 + 1); gain = .allocate(capacity: n / 2 + 1)
        puissance.initialize(repeating: 0, count: n / 2 + 1)
        // Bruit de départ très haut : il descend vers le vrai plancher en quelques trames.
        bruit.initialize(repeating: 1e9, count: n / 2 + 1)
        gain.initialize(repeating: 1, count: n / 2 + 1)
        profil = .allocate(capacity: n / 2 + 1); somme = .allocate(capacity: n / 2 + 1)
        profil.initialize(repeating: 0, count: n / 2 + 1); somme.initialize(repeating: 0, count: n / 2 + 1)
        curseur = Denoise.n - Denoise.pas
    }
    deinit {
        fenetre.deallocate(); entree.deallocate(); sortie.deallocate(); cumul.deallocate(); trame.deallocate()
        puissance.deallocate(); bruit.deallocate(); gain.deallocate(); profil.deallocate(); somme.deallocate()
    }

    func charger(_ p: [Float]) {
        p.withUnsafeBufferPointer { profil.update(from: $0.baseAddress!, count: n / 2 + 1) }
        aProfil = true
    }

    func profilAppris() -> [Float] { Array(UnsafeBufferPointer(start: profil, count: n / 2 + 1)) }

    func commencerApprentissage(_ t: Int) {
        somme.update(repeating: 0, count: n / 2 + 1)
        apprises = 0
        aApprendre = t
    }

    private var apprisDemande = false

    func traiter(_ x: UnsafeMutablePointer<Float>, _ m: Int, plancher: Float, appris: Bool = false) {
        apprisDemande = appris
        for i in 0..<m {
            entree[curseur] = x[i]
            x[i] = sortie[curseur - latence]
            curseur += 1
            if curseur >= n {
                curseur = latence
                trameSuivante(plancher)
            }
        }
    }

    private func trameSuivante(_ plancher: Float) {
        // Profil appris seulement s'il est chargé (l'éditeur peut demander le
        // mode appris sans profil : il garde le suivi automatique).
        let fixe = apprisDemande && aProfil
        vDSP_vmul(entree, 1, fenetre, 1, trame, 1, vDSP_Length(n))
        fft.avant(trame)
        let re = fft.re, im = fft.im, moitie = n / 2
        for k in 0...moitie {
            // Continu et Nyquist sont rangés dans re[0] et im[0].
            let p: Float = k == 0 ? re[0] * re[0] : (k == moitie ? im[0] * im[0] : re[k] * re[k] + im[k] * im[k])
            puissance[k] = 0.8 * puissance[k] + 0.2 * p
            if aApprendre > 0 { somme[k] += p }
            // 20 premières trames (0,1 s) : le bruit vaut la puissance, le
            // temps qu'elle se lisse. Ensuite, suivi du minimum : il descend
            // tout de suite et remonte de 0,5 % par trame (4 dB par seconde à
            // 48 kHz). À 0,2 %, parti trop bas, il mettait 4 s à rattraper.
            if trames < 20 { bruit[k] = puissance[k] }
            else { bruit[k] = puissance[k] < bruit[k] ? puissance[k] : bruit[k] * 1.005 }
            // Le minimum suivi sous-estime le bruit moyen (la puissance d'un
            // bruit fluctue) : facteur 3 pour le ramener à sa moyenne, puis
            // soustraction appuyée de 1,5. Avec 2 et sans facteur, le bruit
            // ne baissait que de 0,7 dB (banc du 25/10). Gain lissé d'une
            // trame à l'autre pour éviter les « bulles » musicales.
            // Profil appris : c'est déjà la puissance moyenne du bruit, on
            // garde seulement la soustraction appuyée de 1,5.
            let voulu = fixe
                ? max(plancher, 1 - 1.5 * profil[k] / max(puissance[k], 1e-12))
                : max(plancher, 1 - 4.5 * bruit[k] / max(puissance[k], 1e-12))
            gain[k] = 0.6 * gain[k] + 0.4 * voulu
        }
        trames += 1
        if aApprendre > 0 {
            apprises += 1; aApprendre -= 1
            if aApprendre == 0 {
                let k = Float(max(1, apprises))
                for i in 0...moitie { profil[i] = somme[i] / k }
                aProfil = true
                vientDeFinir = true
            }
        }
        re[0] *= gain[0]; im[0] *= gain[moitie]
        for k in 1..<moitie { re[k] *= gain[k]; im[k] *= gain[k] }
        fft.arriere(trame)
        // 1 / 2N pour l'aller-retour vDSP, 1 / 1,5 pour la somme des fenêtres
        // de Hann au carré à 75 % de recouvrement.
        var echelle = Float(1.0 / (2.0 * Double(n) * 1.5))
        vDSP_vmul(trame, 1, fenetre, 1, trame, 1, vDSP_Length(n))
        vDSP_vsma(trame, 1, &echelle, cumul, 1, cumul, 1, vDSP_Length(n))
        sortie.update(from: cumul, count: pas)
        // Décalage du cumul et de l'entrée d'un pas. memmove : les deux zones
        // se chevauchent, ce que la copie de Swift ne garantit pas.
        memmove(cumul, cumul + pas, n * MemoryLayout<Float>.size)
        (cumul + n).update(repeating: 0, count: n)
        memmove(entree, entree + pas, latence * MemoryLayout<Float>.size)
    }
}

// MARK: Filtre FIR

/// Convolution par une réponse impulsionnelle (un fichier audio : une salle,
/// une enceinte, une correction de casque). Convolution partitionnée par
/// FFT, blocs de 512 images : retard de 512 images (11 ms à 48 kHz), quelle
/// que soit la longueur de la réponse.
nonisolated final class FiltreFIR: Traitement, @unchecked Sendable {
    static let bloc = 512
    let melange = FlottantAtomique(1)
    let gain = FlottantAtomique(1)
    private let canaux: [CanalFIR]
    let longueur: Int

    /// - Parameter reponse: une réponse par canal (une seule : la même pour les deux).
    init(reponse: [[Float]]) {
        let g = reponse.first ?? [1], d = reponse.count > 1 ? reponse[1] : g
        longueur = max(g.count, d.count)
        canaux = [CanalFIR(g), CanalFIR(d)]
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        let m = melange.valeur, k = gain.valeur
        canaux[0].traiter(g, n, melange: m, gain: k)
        canaux[1].traiter(d, n, melange: m, gain: k)
    }

    /// Lit une réponse impulsionnelle dans un fichier audio, à la fréquence
    /// voulue (Core Audio convertit), 10 s au plus.
    static func lire(_ url: URL, fe: Double) -> [[Float]]? {
        var ref: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &ref) == noErr, let f = ref else { return nil }
        defer { ExtAudioFileDispose(f) }
        var source = AudioStreamBasicDescription(), t = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileDataFormat, &t, &source)
        let canaux = min(2, max(1, Int(source.mChannelsPerFrame)))
        var client = FormatAudio.client(frequence: fe, canaux: UInt32(canaux))
        ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client)
        let maxi = Int(10 * fe)
        var sortie = [[Float]](repeating: [], count: canaux)
        let morceau = 4096
        let tampons = (0..<canaux).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: morceau) }
        defer { tampons.forEach { $0.deallocate() } }
        while sortie[0].count < maxi {
            let liste = AudioBufferList.allocate(maximumBuffers: canaux)
            for c in 0..<canaux { liste[c] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(morceau * 4), mData: UnsafeMutableRawPointer(tampons[c])) }
            var lu = UInt32(morceau)
            ExtAudioFileRead(f, &lu, liste.unsafeMutablePointer)
            liste.unsafeMutablePointer.deallocate()
            if lu == 0 { break }
            for c in 0..<canaux { sortie[c] += Array(UnsafeBufferPointer(start: tampons[c], count: Int(lu))) }
        }
        return sortie[0].isEmpty ? nil : sortie.map { Array($0.prefix(maxi)) }
    }
}

nonisolated final class CanalFIR: @unchecked Sendable {
    private let b = FiltreFIR.bloc
    private let fft = FFTReelle(taille: 2 * FiltreFIR.bloc)
    private let parties: Int
    /// Spectres de la réponse, partie par partie (empaquetés).
    private let hRe, hIm: UnsafeMutablePointer<Float>
    /// Spectres des derniers blocs d'entrée, en anneau.
    private let xRe, xIm: UnsafeMutablePointer<Float>
    private var tete = 0
    private let fenetre: UnsafeMutablePointer<Float>   // 2 blocs d'entrée
    private let accRe, accIm: UnsafeMutablePointer<Float>
    private let resultat: UnsafeMutablePointer<Float>
    private let entree, sortie: UnsafeMutablePointer<Float>
    private let sec: UnsafeMutablePointer<Float>
    private var curseur = 0

    init(_ h: [Float]) {
        let b = FiltreFIR.bloc, moitie = b   // 2b réels → b complexes empaquetés
        parties = max(1, (h.count + b - 1) / b)
        hRe = .allocate(capacity: parties * moitie); hIm = .allocate(capacity: parties * moitie)
        xRe = .allocate(capacity: parties * moitie); xIm = .allocate(capacity: parties * moitie)
        xRe.initialize(repeating: 0, count: parties * moitie); xIm.initialize(repeating: 0, count: parties * moitie)
        fenetre = .allocate(capacity: 2 * b); fenetre.initialize(repeating: 0, count: 2 * b)
        accRe = .allocate(capacity: moitie); accIm = .allocate(capacity: moitie)
        resultat = .allocate(capacity: 2 * b)
        entree = .allocate(capacity: b); sortie = .allocate(capacity: b); sec = .allocate(capacity: b)
        entree.initialize(repeating: 0, count: b); sortie.initialize(repeating: 0, count: b); sec.initialize(repeating: 0, count: b)
        let tmp = UnsafeMutablePointer<Float>.allocate(capacity: 2 * b)
        defer { tmp.deallocate() }
        for p in 0..<parties {
            // Partie p de la réponse, complétée de zéros sur 2b.
            tmp.initialize(repeating: 0, count: 2 * b)
            for i in 0..<b where p * b + i < h.count { tmp[i] = h[p * b + i] }
            fft.avant(tmp)
            (hRe + p * moitie).update(from: fft.re, count: moitie)
            (hIm + p * moitie).update(from: fft.im, count: moitie)
        }
    }
    deinit {
        [hRe, hIm, xRe, xIm, fenetre, accRe, accIm, resultat, entree, sortie, sec].forEach { $0.deallocate() }
    }

    func traiter(_ x: UnsafeMutablePointer<Float>, _ n: Int, melange: Float, gain: Float) {
        for i in 0..<n {
            entree[curseur] = x[i]
            let humide = sortie[curseur], s = sec[curseur]
            sec[curseur] = x[i]
            // Le son sec est retardé d'un bloc comme le son filtré, pour rester aligné.
            x[i] = (s * (1 - melange) + humide * melange) * gain
            curseur += 1
            if curseur == b { curseur = 0; blocSuivant() }
        }
    }

    /// Recouvrement-sélection : FFT des 2 derniers blocs, somme des produits
    /// avec chaque partie de la réponse, la seconde moitié est le résultat.
    private func blocSuivant() {
        let moitie = b
        fenetre.update(from: fenetre + b, count: b)
        (fenetre + b).update(from: entree, count: b)
        fft.avant(fenetre)
        tete = (tete + parties - 1) % parties
        (xRe + tete * moitie).update(from: fft.re, count: moitie)
        (xIm + tete * moitie).update(from: fft.im, count: moitie)
        accRe.update(repeating: 0, count: moitie); accIm.update(repeating: 0, count: moitie)
        for p in 0..<parties {
            let q = (tete + p) % parties
            let hr = hRe + p * moitie, hi = hIm + p * moitie, xr = xRe + q * moitie, xi = xIm + q * moitie
            // Case 0 : continu (re) et Nyquist (im) sont réels, à multiplier à part.
            accRe[0] += hr[0] * xr[0]
            accIm[0] += hi[0] * xi[0]
            for k in 1..<moitie {
                accRe[k] += hr[k] * xr[k] - hi[k] * xi[k]
                accIm[k] += hr[k] * xi[k] + hi[k] * xr[k]
            }
        }
        fft.re.update(from: accRe, count: moitie)
        fft.im.update(from: accIm, count: moitie)
        fft.arriere(resultat)
        // Chaque spectre porte un facteur 2 (vDSP), le retour un facteur N = 2b : 1 / (4 × 2b).
        var echelle = Float(1.0 / (8.0 * Double(b)))
        vDSP_vsmul(resultat + b, 1, &echelle, sortie, 1, vDSP_Length(b))
    }
}
