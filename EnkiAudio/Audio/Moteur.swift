//
//  Moteur.swift
//  Eko
//
//  Compile le graphe en arbres d'exécution (un par source) et les fait
//  tourner. Le son est traité sur le fil de la source ; chaque sortie a sa
//  propre file circulaire, lue par le fil de sa carte son.
//

import AudioToolbox
import CoreAudio
import Foundation
import Synchronization

/// 4096 images : plus grand tampon que macOS demande en pratique.
nonisolated let imagesMaxParTampon = 4096

// MARK: Nœud d'exécution

nonisolated final class NoeudExec: @unchecked Sendable {
    let id: UUID
    let type: TypeModule
    let traitement: Traitement?
    /// Relevé du niveau après le traitement, pour le canevas.
    let mesure = Mesureur()
    var enfants: [NoeudExec] = []
    var sortie: SortieExec?
    var enregistreur: EnregistreurExec?
    /// Nœud relais : ce qu'il reçoit part vers le rond `rond` d'un module
    /// d'aiguillage, au lieu d'être traité ici.
    var jonction: JonctionExec?
    var rond = 0
    /// Fin de chaîne autre qu'une carte ou un fichier (diffusion).
    var estFinal = false
    let fe: Double
    /// Tampons de travail, utilisés quand un nœud reçoit une copie (embranchement).
    let g = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
    let d = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)

    init(id: UUID, type: TypeModule, traitement: Traitement?, fe: Double) {
        self.id = id; self.type = type; self.traitement = traitement; self.fe = fe
        g.initialize(repeating: 0, count: imagesMaxParTampon)
        d.initialize(repeating: 0, count: imagesMaxParTampon)
    }
    deinit { g.deallocate(); d.deallocate() }

    /// Traite puis transmet aux enfants. Un seul enfant : on continue en place.
    /// Plusieurs : chacun reçoit sa copie, pour que les branches ne se gênent pas.
    static func propager(_ n: NoeudExec, _ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ nb: Int) {
        if let j = n.jonction { j.recevoir(n.rond, g, d, nb); return }
        n.traitement?.traiter(g, d, nb)
        n.mesure.traiter(g, d, nb)
        n.sortie?.ecrire(g, d, nb)
        n.enregistreur?.ecrire(g, d, nb)
        if n.enfants.count == 1 {
            propager(n.enfants[0], g, d, nb)
        } else {
            for e in n.enfants {
                e.g.update(from: g, count: nb)
                e.d.update(from: d, count: nb)
                propager(e, e.g, e.d, nb)
            }
        }
    }
}

// MARK: Module d'aiguillage (plusieurs entrées)

/// Un module à plusieurs ronds d'entrée (mixeur, sélecteur, ducking). Ses
/// entrées peuvent venir de sources différentes, donc de fils et d'horloges
/// différents. Le rond « principal » (le premier branché) cadence le module :
/// à chaque tampon reçu sur ce rond, on lit autant d'images dans la file
/// circulaire de chaque autre rond, on mélange, et la suite part sur le fil
/// du principal. Même gestion d'amorce et de rattrapage que les sorties.
nonisolated final class JonctionExec: @unchecked Sendable {
    let noeud: NoeudExec
    let melangeur: Melangeur
    let nombre: Int
    var principal = 0
    var branches: [Bool]
    /// 16 384 images de réserve par rond : 0,34 s à 48 kHz.
    private let anneaux: [AnneauAudio]
    private var amorce: [Bool]
    /// Amorce et rattrapage du réglage Latence (1024 et 4096 par défaut,
    /// les valeurs mesurées sans coupure pour les sorties le 25/10).
    private let cible: Int
    private let seuilRattrapage: Int
    private let tg: UnsafeMutablePointer<UnsafeMutablePointer<Float>>
    private let td: UnsafeMutablePointer<UnsafeMutablePointer<Float>>
    private let presente: UnsafeMutablePointer<Bool>
    /// Crête de chaque rond, pour les vumètres du bloc.
    let niveaux: [FlottantAtomique]

    init(noeud: NoeudExec, melangeur: Melangeur, nombre: Int, latence: Latence = .equilibree) {
        self.noeud = noeud; self.melangeur = melangeur; self.nombre = nombre
        cible = latence.cible; seuilRattrapage = latence.seuilRattrapage
        branches = Array(repeating: false, count: nombre)
        amorce = Array(repeating: false, count: nombre)
        anneaux = (0..<nombre).map { _ in AnneauAudio(capacite: 16384, canaux: 2) }
        niveaux = (0..<nombre).map { _ in FlottantAtomique(0) }
        tg = .allocate(capacity: nombre); td = .allocate(capacity: nombre)
        presente = .allocate(capacity: nombre)
        for k in 0..<nombre {
            let a = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
            let b = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
            a.initialize(repeating: 0, count: imagesMaxParTampon); b.initialize(repeating: 0, count: imagesMaxParTampon)
            (tg + k).initialize(to: a); (td + k).initialize(to: b)
            (presente + k).initialize(to: false)
        }
    }
    deinit {
        for k in 0..<nombre { tg[k].deallocate(); td[k].deallocate() }
        tg.deallocate(); td.deallocate(); presente.deallocate()
    }

    func recevoir(_ k: Int, _ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ nb: Int) {
        guard k < nombre else { return }
        if k != principal { anneaux[k].ecrire(g: g, d: d, images: nb); return }
        tg[k].update(from: g, count: nb); td[k].update(from: d, count: nb)
        presente[k] = true
        for p in 0..<nombre where p != k {
            presente[p] = false
            guard branches[p] else { continue }
            let dispo = anneaux[p].remplissage
            if !amorce[p] {
                guard dispo >= cible else { continue }
                amorce[p] = true
            }
            if dispo > seuilRattrapage { anneaux[p].sauter(dispo - cible) }
            let lues = anneaux[p].lire(g: tg[p], d: td[p], images: nb)
            if lues < nb {
                (tg[p] + lues).update(repeating: 0, count: nb - lues)
                (td[p] + lues).update(repeating: 0, count: nb - lues)
                amorce[p] = false
            }
            presente[p] = true
        }
        for p in 0..<nombre {
            var c: Float = 0
            if presente[p] { for i in 0..<nb { c = max(c, abs(tg[p][i]), abs(td[p][i])) } }
            niveaux[p].valeur = c
        }
        melangeur.melanger(Entrees(g: tg, d: td, presente: presente, nombre: nombre), noeud.g, noeud.d, nb)
        NoeudExec.propager(noeud, noeud.g, noeud.d, nb)
    }
}

// MARK: Sortie vers une carte son

nonisolated final class SortieExec: @unchecked Sendable {
    let peripherique: AudioDeviceID
    let fe: Double
    /// 262 144 images : 5,5 s à 48 kHz, 2,7 s à 96 kHz. La place pour le
    /// plus grand retard appliqué (2 s depuis le 29/10 : une sortie avancée
    /// de 1 s retarde les autres jusqu'à 2 s) et la réserve habituelle.
    /// 131 072 avant le 29/10, 16 384 avant le 27/10. 2 Mo par sortie.
    let anneau = AnneauAudio(capacite: 262_144, canaux: 2)
    /// Retard voulu pour cette sortie, en images (réglage Retard du bloc) :
    /// aligne une carte rapide sur une enceinte Bluetooth plus lente.
    let retard = Atomic<Int>(0)
    /// Cible du réglage Latence : 1024 images par défaut (23 ms à 44,1 kHz),
    /// mesurée sans coupure sur 15 s le 25/10 avec le premier moteur.
    let cible: Int
    private var unite: UniteSortie?
    private var amorce = false

    let coupures = Atomic<Int>(0)
    let rattrapages = Atomic<Int>(0)
    let imagesJouees = Atomic<Int>(0)
    /// Images demandées par la carte, relevées toutes les 5 s pour chaque
    /// sortie à part : une carte qui saute des cycles en demande moins que
    /// la source n'en produit (écran ARZOPA en DisplayPort : -4 à -10 %).
    let imagesDemandees = Atomic<Int>(0)
    /// SourceHautParleurs, changée en direct depuis l'inspecteur.
    let source = Atomic<Int>(0)
    /// Volume de chaque côté (0 s'il est éteint), en bits de Float.
    let gainGauche = Atomic<UInt32>(Float(1).bitPattern)
    let gainDroite = Atomic<UInt32>(Float(1).bitPattern)
    /// Gain des touches de volume du Mac (bits d'un Float, 1 par défaut).
    let gainTouches = Atomic<UInt32>(Float(1).bitPattern)
    /// Plus forte crête réellement envoyée à la carte depuis le dernier
    /// relevé, après tous les gains : le journal dit si le son part vraiment.
    let creteJouee = FlottantAtomique(0)
    /// Coupe la sortie si son son reste collé au maximum (boucle de retour).
    let protection: ProtectionHP
    /// Gains réellement appliqués, qui glissent vers leur cible sur un
    /// tampon : sans cette rampe, chaque cran ferait un petit clic.
    /// Partent de 0 (29/10) : le premier tampon joué monte en fondu, au lieu
    /// d'attaquer d'un coup (« pop » entendu au démarrage le 29/10).
    private var courantG: Float = 0
    private var courantD: Float = 0
    /// Arrêt demandé : le son descend en fondu sur un tampon (11,6 ms à
    /// 44,1 kHz) avant que la carte soit fermée, au lieu d'être coupé net.
    let fermeture = Atomic<Bool>(false)

    /// `base` : le décalage le plus bas des sorties branchées, 0 ou moins
    /// (voir Moteur.baseRetards). Une sortie réglée à -130 ms fait retarder
    /// toutes les autres de 130 ms : un son ne peut pas partir avant d'arriver.
    func regler(_ r: Reglages, base: Double = 0) {
        source.store(r.sourceHP.rawValue, ordering: .relaxed)
        gainGauche.store(Float(r.hpActifs[0] ? r.hpGains[0] : 0).bitPattern, ordering: .relaxed)
        gainDroite.store(Float(r.hpActifs[1] ? r.hpGains[1] : 0).bitPattern, ordering: .relaxed)
        let ms = max(0, min(Moteur.retardAppliqueMax, Moteur.decalage(r.retardMs) - base))
        // Jamais plus que l'anneau ne peut garder, réserve comprise (2 s à
        // 192 kHz dépasseraient ses 262 144 images).
        let images = min(Int(ms / 1000 * fe), anneau.capacite - 4 * cible)
        retard.store(max(0, images), ordering: .relaxed)
    }

    // Journal de debug par sortie (demande du 25/10, 20 h 50), relevé et
    // remis à zéro toutes les 5 s par Session.surveillerSorties.
    let appels = Atomic<Int>(0)
    /// Plus long écart entre deux appels de la carte, en microsecondes :
    /// 10,7 ms attendues pour 512 images à 48 kHz.
    let ecartMaxUs = Atomic<Int>(0)
    let remplissageMin = Atomic<Int>(Int.max)
    let remplissageMax = Atomic<Int>(0)
    /// Images jetées par les rattrapages.
    let imagesJetees = Atomic<Int>(0)
    /// Alertes de surcharge envoyées par macOS pour cette carte
    /// (kAudioDeviceProcessorOverload : un cycle n'a pas pu être servi).
    let surcharges = Atomic<Int>(0)
    private var dernierAppel: UInt64 = 0
    private let unitesParUs: Double = {
        var i = mach_timebase_info_data_t(); mach_timebase_info(&i)
        return Double(i.denom) * 1000 / Double(i.numer)
    }()
    private var ecouteSurcharge: AudioObjectPropertyListenerBlock?

    // Synchronisation des sorties (demande du 28/10) : pendant la mesure, la
    // sortie joue le balayage de SignalSynchro à la place du son, à partir de
    // l'image `synchroDebut` comptée depuis le premier appel de la carte
    // après l'armement. `synchroHeure` garde l'heure (mach) de cet appel :
    // c'est la référence d'émission que l'analyse compare au micro. La
    // réserve (cible) n'est pas traversée : l'analyse l'ajoute.
    let synchroActive = Atomic<Bool>(false)
    let synchroDebut = Atomic<Int>(0)
    let synchroHeure = Atomic<UInt64>(0)
    /// Niveau du balayage (bits d'un Float), choisi par la mesure.
    let synchroNiveau = Atomic<UInt32>(Float(0.5).bitPattern)
    private var synchroPosition = 0
    /// Visée (réserve + retard, en images) en vigueur, et hausse en cours :
    /// lus seulement sur le fil de la carte.
    private var viserApplique = 0
    private var remplissage = false
    private let balayage: [Float]

    // Réserve ancrée (2/11, désynchronisation du projecteur d'un jour à
    // l'autre). La lecture démarrait dès que la réserve dépassait la visée,
    // avec ce qui dépassait : le surplus restait toute la session. Journal
    // du 2/11 : MacBook à 1 024 images pour 1 024 visées, ARZOPA de 1 312 à
    // 1 847, soit 6,5 à 18,7 ms de plus, au hasard de chaque démarrage ou
    // reprise. Le plus bas de la réserve est maintenant ramené sur la visée
    // à chaque fenêtre de 0,5 s, et la moyenne au dessus est mesurée pour
    // la synchronisation, qui supposait la réserve égale à la visée.
    /// Fenêtre d'observation : 0,5 s d'images (une vingtaine d'appels à
    /// 44,1 kHz, assez pour que les phases de la source et de la carte se
    /// mélangent, quand leurs tampons diffèrent : 512 et 470 le 2/11).
    private let longueurFenetre: Int
    /// Écart toléré au plus bas avant de recaler : 1 ms à la première
    /// fenêtre (le recalage est fait sous le fondu d'entrée), puis 5 ms
    /// (une dérive d'horloge de 5 ms ne s'entend pas, un recalage si).
    private let toleranceDepart: Int
    private let toleranceEnRoute: Int
    private var fenetreMin = Int.max
    private var fenetreSomme = 0
    private var fenetreAppels = 0
    private var fenetreImages = 0
    private var ancree = false
    /// Images à sauter (positif) ou de silence à insérer (négatif) au
    /// prochain appel : ce tampon descend en fondu d'abord, le suivant
    /// remonte, pour que le recalage ne claque pas.
    private var sautPrevu = 0
    /// Silence restant à jouer avant de reprendre la lecture.
    private var silenceRestant = 0
    /// Réserve moyenne au dessus de la visée, en images, mesurée après
    /// l'ancrage (-1 tant qu'aucun son n'est passé) : lue par la synchro.
    let excesMoyen = Atomic<Int>(-1)
    /// Recalages faits depuis le dernier relevé.
    let recalages = Atomic<Int>(0)
    /// Heure (mach) du dernier relevé de cette sortie, sur le fil principal :
    /// la durée d'un relevé se mesure ici, au moment où les compteurs sont
    /// remis à zéro (2/11, 15 h 42 : relevé en retard de 313 ms, durée prise
    /// ailleurs, -2,3 puis -6,8 % annoncés à tort).
    var dernierReleve: UInt64 = 0

    /// La réserve que le son traverse vraiment : la visée de base plus la
    /// moyenne mesurée au dessus, ou la visée seule si rien n'est encore
    /// passé.
    var reserveReelle: Int { cible + max(0, excesMoyen.load(ordering: .relaxed)) }

    private func remettreFenetre() {
        fenetreMin = Int.max; fenetreSomme = 0; fenetreAppels = 0; fenetreImages = 0
    }

    /// Arme la mesure : le balayage partira `debut` images après le prochain
    /// tampon. Appelé sur le fil principal.
    func armerSynchro(debut: Int, niveau: Float) {
        synchroNiveau.store(niveau.bitPattern, ordering: .relaxed)
        synchroDebut.store(debut, ordering: .relaxed)
        synchroHeure.store(0, ordering: .relaxed)
        synchroActive.store(true, ordering: .releasing)
    }
    func desarmerSynchro() { synchroActive.store(false, ordering: .releasing) }

    /// Premier canal de la carte où jouer (0 : paire de macOS).
    let paire: Int

    /// Tampon de carte demandé (écoute directe), nil : celui de la carte.
    let tamponCarte: Int?
    /// Anti-larsen, posé quand la sortie est nourrie par un vrai micro.
    var antiLarsen: AntiLarsen?

    init(peripherique: AudioDeviceID, fe: Double, latence: Latence = .equilibree, paire: Int = 0, tamponCarte: Int? = nil) {
        self.peripherique = peripherique; self.fe = fe; self.paire = paire; self.tamponCarte = tamponCarte
        balayage = SignalSynchro.balayage(fe: fe)
        protection = ProtectionHP(fe: fe)
        // Jamais moins que ce que la carte demande à chaque appel : avec 256
        // images de réserve et une carte à 512, 6 à 8 coupures en 3 s
        // (mesures du 25/10, 14:29 et 14:36).
        if let t = tamponCarte {
            // Écoute directe : deux tampons et demi, 320 images pour 128
            // (6,7 ms à 48 kHz) : un pour la carte d'entrée, un pour la
            // sortie, un demi de marge contre l'écart entre leurs rappels.
            cible = 2 * t + t / 2
            toleranceEnRoute = min(Int(fe * 0.005), t)
        } else {
            cible = max(latence.cible, Peripheriques.tailleTampon(peripherique))
            toleranceEnRoute = Int(fe * 0.005)
        }
        longueurFenetre = Int(fe * 0.5)
        toleranceDepart = Int(fe * 0.001)
    }

    /// Moteur de voix (annulation d'écho) qui joue cette sortie à la place
    /// de son unité : Apple sait alors ce qui sort et l'efface du micro.
    var voix: MoteurVoix?

    func preparer() throws {
        if let v = voix {
            v.feSortie = fe
            v.surSortie = { [unowned self] liste, n in self.jouer(liste, n) }
            return
        }
        let u = UniteSortie { [unowned self] liste, n in self.jouer(liste, n) }
        try u.preparer(peripherique: peripherique, format: FormatAudio.client(frequence: fe, canaux: 2), paire: paire, tampon: tamponCarte.map(UInt32.init))
        unite = u
    }
    func demarrer() throws {
        try unite?.demarrer()
        var a = AudioObjectPropertyAddress(mSelector: kAudioDeviceProcessorOverload, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let bloc: AudioObjectPropertyListenerBlock = { [weak self] _, _ in _ = self?.surcharges.add(1, ordering: .relaxed) }
        if AudioObjectAddPropertyListenerBlock(peripherique, &a, nil, bloc) == noErr { ecouteSurcharge = bloc }
    }
    func arreter() {
        if let b = ecouteSurcharge {
            var a = AudioObjectPropertyAddress(mSelector: kAudioDeviceProcessorOverload, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectRemovePropertyListenerBlock(peripherique, &a, nil, b)
            ecouteSurcharge = nil
        }
        unite?.arreter(); unite = nil
    }

    func ecrire(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        anneau.ecrire(g: g, d: d, images: n)
    }

    private func jouer(_ liste: UnsafeMutableAudioBufferListPointer, _ n: Int) {
        guard liste.count >= 1, let pg = liste[0].mData?.assumingMemoryBound(to: Float.self) else { return }
        _ = imagesDemandees.add(n, ordering: .relaxed)
        _ = appels.add(1, ordering: .relaxed)
        let maintenant = mach_absolute_time()
        if dernierAppel != 0 {
            let us = Int(Double(maintenant &- dernierAppel) / unitesParUs)
            if us > ecartMaxUs.load(ordering: .relaxed) { ecartMaxUs.store(us, ordering: .relaxed) }
        }
        dernierAppel = maintenant
        let pd = liste.count > 1 ? (liste[1].mData?.assumingMemoryBound(to: Float.self) ?? pg) : pg
        let dispo = anneau.remplissage
        if dispo < remplissageMin.load(ordering: .relaxed) { remplissageMin.store(dispo, ordering: .relaxed) }
        if dispo > remplissageMax.load(ordering: .relaxed) { remplissageMax.store(dispo, ordering: .relaxed) }
        let viser = cible + retard.load(ordering: .relaxed)
        let lues: Int
        var attenuerCeTampon = false
        if synchroActive.load(ordering: .acquiring) {
            // Mesure en cours (29/10) : le balayage est joué ici, sur le fil
            // de la carte, et plus dans ecrire. Avant, il passait par la
            // source : une app qui ne jouait rien (Brave en pause, 10 h 00)
            // n'envoyait aucun tampon, donc aucun balayage, et la mesure
            // échouait (« une sortie n'a rien reçu »). Le son de la session
            // est jeté ; la réserve se reremplit après la mesure.
            if dispo > 0 { anneau.sauter(dispo) }
            amorce = false
            if synchroHeure.load(ordering: .relaxed) == 0 {
                synchroHeure.store(maintenant, ordering: .relaxed)
                synchroPosition = 0
            }
            let debut = synchroDebut.load(ordering: .relaxed)
            let niveau = Float(bitPattern: synchroNiveau.load(ordering: .relaxed))
            balayage.withUnsafeBufferPointer { b in
                for k in 0..<n {
                    let p = synchroPosition + k - debut
                    pg[k] = p >= 0 && p < b.count ? b[p] * niveau : 0
                    if pd != pg { pd[k] = pg[k] }
                }
            }
            synchroPosition += n
            lues = n
        } else {
            if !amorce {
                guard dispo >= viser else { pg.update(repeating: 0, count: n); pd.update(repeating: 0, count: n); return }
                amorce = true
                viserApplique = viser
                // Le surplus du départ est jeté tout de suite : le son part
                // de zéro en fondu sur ce tampon, le saut ne s'entend pas.
                // La fenêtre qui suit règle le reste, dans les deux sens.
                if dispo > viser { anneau.sauter(dispo - viser) }
                ancree = false; sautPrevu = 0; silenceRestant = 0
                courantG = 0; courantD = 0
                remettreFenetre()
            }
            // Retard changé en direct (29/10) : réglé à l'image près. Avant,
            // une hausse s'arrêtait 2 cibles sous la visée (46 ms à 44,1 kHz :
            // 133 ms demandées, 93 ms jouées au MacBook, réserve figée à
            // 5 120 images pour 6 889 visées), et une baisse de moins de
            // 3 cibles (70 ms) n'était jamais rattrapée.
            if viser != viserApplique {
                if dispo > viser {
                    anneau.sauter(dispo - viser)
                    _ = imagesJetees.add(dispo - viser, ordering: .relaxed)
                }
                remplissage = dispo < viser
                viserApplique = viser
                ancree = false; sautPrevu = 0; silenceRestant = 0
                remettreFenetre()
            }
            // Hausse : silence jusqu'à ce que la réserve atteigne la visée.
            if remplissage {
                guard dispo >= viser else { pg.update(repeating: 0, count: n); pd.update(repeating: 0, count: n); return }
                remplissage = false
            }
            // Recalage préparé au tampon d'avant (descendu en fondu) : fait
            // ici, ce tampon remonte en fondu depuis zéro.
            if sautPrevu > 0 {
                let k = min(sautPrevu, max(0, anneau.remplissage - n))
                if k > 0 {
                    anneau.sauter(k)
                    _ = imagesJetees.add(k, ordering: .relaxed)
                }
                _ = recalages.add(1, ordering: .relaxed)
                sautPrevu = 0
            } else if sautPrevu < 0 {
                silenceRestant = -sautPrevu
                _ = recalages.add(1, ordering: .relaxed)
                sautPrevu = 0
            } else if silenceRestant == 0 {
                // Le plus bas de la fenêtre est ramené sur la visée, vers le
                // haut comme vers le bas. Mesuré le 2/11 (TEST RÉSERVE
                // ANCRÉE, premier essai) : après le seul retrait du surplus,
                // le plus bas retombait de 4 à 8 ms sous la visée, au hasard
                // de la phase entre la source et la carte.
                let d = anneau.remplissage
                fenetreMin = min(fenetreMin, d)
                fenetreSomme += d; fenetreAppels += 1; fenetreImages += n
                if fenetreImages >= longueurFenetre {
                    let ecart = fenetreMin - viser
                    let moyenne = fenetreSomme / max(1, fenetreAppels)
                    // Ce qui sépare la moyenne du plus bas ne dépend que des
                    // tailles de tampon : c'est ce que la synchro ajoute.
                    excesMoyen.store(max(0, moyenne - fenetreMin), ordering: .relaxed)
                    if abs(ecart) > (ancree ? toleranceEnRoute : toleranceDepart) {
                        sautPrevu = ecart
                        attenuerCeTampon = true
                    }
                    ancree = true
                    remettreFenetre()
                }
            }
            // Relue : un recalage vient peut-être d'avancer la lecture.
            let present = anneau.remplissage
            if present > viser + 3 * cible {
                anneau.sauter(present - viser)
                _ = rattrapages.add(1, ordering: .relaxed)
                _ = imagesJetees.add(present - viser, ordering: .relaxed)
            }
            var l: Int
            if silenceRestant > 0 {
                // Retard ajouté pour recaler : du silence, puis la lecture.
                let k = min(silenceRestant, n)
                pg.update(repeating: 0, count: k); pd.update(repeating: 0, count: k)
                silenceRestant -= k
                l = k + (k < n ? anneau.lire(g: pg + k, d: pd + k, images: n - k) : 0)
            } else {
                l = anneau.lire(g: pg, d: pd, images: n)
            }
            if l < n {
                (pg + l).update(repeating: 0, count: n - l)
                (pd + l).update(repeating: 0, count: n - l)
                _ = coupures.add(1, ordering: .relaxed)
                amorce = false
                // Le son reprendra en fondu, pas d'un coup.
                courantG = 0; courantD = 0
            }
            lues = l
        }
        // Une carte à un seul canal (pd == pg) : ni source ni côté droit.
        if pd != pg { SourceHautParleurs.appliquer(source.load(ordering: .relaxed), pg, pd, n) }
        antiLarsen?.traiter(pg, pd, n)
        protection.analyser(pg, pd, n)
        let touches = Float(bitPattern: gainTouches.load(ordering: .relaxed))
        // Fermeture : le gain descend à 0 sur ce tampon, puis silence.
        let ferme: Float = fermeture.load(ordering: .relaxed) || attenuerCeTampon ? 0 : 1
        let cibleG = Float(bitPattern: gainGauche.load(ordering: .relaxed)) * touches * ferme
        let cibleD = Float(bitPattern: gainDroite.load(ordering: .relaxed)) * touches * ferme
        if cibleG != 1 || courantG != 1 || cibleD != 1 || courantD != 1 {
            let k = Float(max(1, n))
            let pasG = (cibleG - courantG) / k, pasD = (cibleD - courantD) / k
            var a = courantG, b = courantD
            for i in 0..<n {
                a += pasG; b += pasD
                pg[i] *= a
                if pd != pg { pd[i] *= b }
            }
            courantG = cibleG; courantD = cibleD
        }
        protection.appliquer(pg, pd, n)
        var c = creteJouee.valeur
        for i in 0..<n { c = max(c, abs(pg[i])) }
        if pd != pg { for i in 0..<n { c = max(c, abs(pd[i])) } }
        creteJouee.valeur = c
        _ = imagesJouees.add(lues, ordering: .relaxed)
    }
}

// MARK: Enregistreur

/// Ce que fait l'enregistreur d'un silence plus long que la durée choisie.
enum ActionSilence: Int, Codable, CaseIterable, Identifiable, Sendable {
    case rien, enlever, nouveauFichier, arreter
    var id: Int { rawValue }
    var nom: String {
        switch self {
        case .rien: L("Keep it", "Le garder")
        case .enlever: L("Remove it", "L'enlever")
        case .nouveauFichier: L("Start a new file", "Nouveau fichier")
        case .arreter: L("Stop recording", "Arrêter l'enregistrement")
        }
    }
}

/// Découpage d'un enregistrement : 0 veut dire jamais.
nonisolated struct ReglesEnregistrement: Sendable, Equatable {
    var nouveauMinutes = 0.0
    var nouveauMo = 0.0
    var arretMinutes = 0.0
    var arretMo = 0.0
    var silence = ActionSilence.rien
    var silenceSeuilDB = -50.0
    var silenceSecondes = 2.0
    /// Fréquence du fichier en Hz ; 0 : celle de la source, sans conversion.
    var frequence = 0.0
}

nonisolated final class EnregistreurExec: @unchecked Sendable {
    let fe: Double
    let format: FormatFichier
    /// WAV et AIFF : 16, 24 ou 32 bits (32 : virgule flottante, garde même
    /// ce qui dépasse 0 dBFS). Les autres formats ignorent ce réglage.
    let bits: Int
    /// Tramage TPDF en 16 bits : un bruit de ±1 pas ajouté avant l'arrondi,
    /// qui garde audibles les sons plus faibles que le dernier bit (-96 dBFS).
    let tramage: Bool
    private let dossier: URL
    private let prefixe: String
    /// Modèle de nom du bloc (nil : « profil date heure », le nom d'avant),
    /// avec le titre du bloc et la source qui l'alimente.
    private let modeleNom: String?
    private let bloc: String
    private let source: String
    /// Les fichiers du moteur vont au registre (pas ceux des tests).
    private let registre: Bool
    private var alea: UInt32 = 0x9E37_79B9
    /// 262 144 images : 5,9 s à 44,1 kHz de réserve si le disque traîne.
    private let anneau = AnneauAudio(capacite: 262_144, canaux: 2)
    private var fichier: ExtAudioFileRef?
    /// MP3 : écrit par LAME, pas par Core Audio (macOS n'encode pas le MP3).
    private var mp3: EncodeurMP3?
    let qualiteMP3: QualiteMP3
    private var ouvert: Bool { fichier != nil || mp3 != nil }
    private var minuteur: DispatchSourceTimer?
    // Qualité de service « userInitiated », pas « utility » (14/11, alerte
    // « Hang Risk » de Xcode, deux fois) : le fil principal attend cette file
    // (viderMaintenant, arreter), et attendre une file moins prioritaire que
    // soi est une inversion de priorité qui peut figer l'interface.
    private let file = DispatchQueue(label: "enki.enregistreur", qos: .userInitiated)
    private let tg = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
    private let td = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
    /// Images écrites depuis le départ, tous fichiers confondus.
    let imagesEcrites = Atomic<Int>(0)
    /// En pause : le son n'entre plus dans le fichier, qui reste ouvert.
    let enPause = Atomic<Bool>(false)
    /// Arrêté par une limite ou un silence ; la session continue.
    let termine = Atomic<Bool>(false)
    private let demandeCoupure = Atomic<Bool>(false)
    private let regles: Mutex<ReglesEnregistrement>
    private let etat: Mutex<(courant: URL, tous: [URL])>
    /// Fréquence écrite dans le fichier : Core Audio convertit à l'écriture.
    /// L'AAC s'arrête à 48 kHz (l'encodeur d'Apple refuse au-delà).
    let feFichier: Double

    /// Images du fichier en cours, et état du silence (fil d'écriture).
    private var imagesFichier = 0
    private var silencieux = 0
    private var dansSilence = false

    /// Fichier en cours d'écriture.
    var url: URL { etat.withLock { $0.courant } }
    /// Tous les fichiers écrits par cet enregistrement, dans l'ordre.
    var fichiers: [URL] { etat.withLock { $0.tous } }

    /// Nom du fichier : le profil puis la date, pour les regrouper par profil
    /// dans l'onglet Enregistrements.
    init(dossier: URL, fe: Double, format: FormatFichier = .wav, prefixe: String = "Eko", bits: Int = 24, tramage: Bool = true,
         regles: ReglesEnregistrement = ReglesEnregistrement(), qualiteMP3: QualiteMP3 = .v2,
         modeleNom: String? = nil, bloc: String = "", source: String = "", registre: Bool = false) {
        self.qualiteMP3 = qualiteMP3
        self.modeleNom = modeleNom
        self.bloc = bloc
        self.source = source
        self.registre = registre
        self.bits = [16, 24, 32].contains(bits) ? bits : 24
        self.tramage = tramage
        self.dossier = dossier
        self.prefixe = prefixe
        self.fe = fe
        self.format = format
        self.regles = Mutex(regles)
        let voulue = regles.frequence > 0 ? regles.frequence : fe
        // AAC (encodeur d'Apple) et MP3 (MPEG-1) s'arrêtent à 48 kHz.
        feFichier = format.compresse ? min(voulue, 48_000) : voulue
        let base: String
        if let modeleNom {
            base = ModeleNom.resoudre(modeleNom, profil: prefixe, bloc: bloc, source: source)
        } else {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
            base = "\(prefixe) \(f.string(from: .now))"
        }
        let premier = Self.libre(dossier: dossier, base: base, format: format)
        etat = Mutex((premier, [premier]))
    }
    deinit { tg.deallocate(); td.deallocate() }

    /// Nom du fichier suivant (découpage, silence) : le modèle relu à l'heure
    /// du nouveau fichier.
    private func nomSuivant() -> URL {
        let base: String
        if let modeleNom {
            base = ModeleNom.resoudre(modeleNom, profil: prefixe, bloc: bloc, source: source)
        } else {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
            base = "\(prefixe) \(f.string(from: .now))"
        }
        return Self.libre(dossier: dossier, base: base, format: format)
    }

    /// « Profil 2026-10-27 18.04.12.wav », puis « … (2).wav » si ce nom existe
    /// déjà (deux fichiers commencés dans la même seconde, ou un modèle sans
    /// heure).
    private static func libre(dossier: URL, base: String, format: FormatFichier) -> URL {
        var u = dossier.appending(path: "\(base).\(format.extensionFichier)")
        var k = 2
        while FileManager.default.fileExists(atPath: u.path) {
            u = dossier.appending(path: "\(base) (\(k)).\(format.extensionFichier)"); k += 1
        }
        return u
    }

    func regler(_ r: ReglesEnregistrement) { regles.withLock { $0 = r } }

    func demarrer() throws {
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        try ouvrir(url)
        if registre { RegistreEnregistrements.ajouter(url, profil: prefixe) }
        // Vidage toutes les 100 ms : la réserve de 5,9 s laisse une large marge.
        let t = DispatchSource.makeTimerSource(queue: file)
        t.schedule(deadline: .now() + 0.1, repeating: 0.1)
        t.setEventHandler { [weak self] in self?.vider() }
        t.resume()
        minuteur = t
    }

    private func ouvrir(_ u: URL) throws {
        if format == .mp3 {
            mp3 = try EncodeurMP3(url: u, fe: fe, feFichier: feFichier, qualite: qualiteMP3)
            imagesFichier = 0
            return
        }
        var (formatFichier, typeFichier) = format.descriptionFichier(fe: feFichier, bits: bits)
        var ref: ExtAudioFileRef?
        try verifier(ExtAudioFileCreateWithURL(u as CFURL, typeFichier, &formatFichier, nil,
                                               AudioFileFlags.eraseFile.rawValue, &ref), "création du fichier \(format.nom)")
        var client = FormatAudio.client(frequence: fe, canaux: 2)
        try verifier(ExtAudioFileSetProperty(ref!, kExtAudioFileProperty_ClientDataFormat,
                                             UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client), "format client du fichier")
        if format == .aac, let r = ref {
            // 256 kbit/s en stéréo : transparent pour la plupart des oreilles,
            // le débit des achats sur l'iTunes Store.
            var convertisseur: AudioConverterRef?
            var t = UInt32(MemoryLayout<AudioConverterRef?>.size)
            if ExtAudioFileGetProperty(r, kExtAudioFileProperty_AudioConverter, &t, &convertisseur) == noErr, let c = convertisseur {
                var debit: UInt32 = 256_000
                AudioConverterSetProperty(c, kAudioConverterEncodeBitRate, UInt32(MemoryLayout<UInt32>.size), &debit)
                // Configuration vide (pointeur nul) : le convertisseur reprend
                // ses propriétés, débit compris.
                var vide: UnsafeRawPointer? = nil
                ExtAudioFileSetProperty(r, kExtAudioFileProperty_ConverterConfig, UInt32(MemoryLayout<UnsafeRawPointer?>.size), &vide)
            }
        }
        fichier = ref
        imagesFichier = 0
    }

    func ecrire(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        if enPause.load(ordering: .relaxed) || termine.load(ordering: .relaxed) { return }
        anneau.ecrire(g: g, d: d, images: n)
    }

    /// Ferme le fichier en cours et en commence un autre, au prochain vidage.
    func couper() { demandeCoupure.store(true, ordering: .relaxed) }

    /// Pour le banc : vide la réserve tout de suite.
    func viderMaintenant() { file.sync { vider() } }

    private func fermer() {
        if let f = fichier { ExtAudioFileDispose(f) }
        fichier = nil
        mp3?.terminer()
        mp3 = nil
    }

    private func nouveauFichier() {
        fermer()
        let u = nomSuivant()
        etat.withLock { $0.courant = u; $0.tous.append(u) }
        if registre { RegistreEnregistrements.ajouter(u, profil: prefixe) }
        do { try ouvrir(u) } catch {
            let texte = "Enregistreur : ERREUR nouveau fichier \(error)"
            Task { @MainActor in Journal.shared.log(texte) }
            termine.store(true, ordering: .relaxed)
        }
    }

    private func terminer(_ raison: String) {
        fermer()
        termine.store(true, ordering: .relaxed)
        let texte = "Enregistreur : arrêté (\(raison)), \(fichiers.count) fichier(s)"
        Task { @MainActor in Journal.shared.log(texte) }
    }

    /// Octets par image : exact en WAV et AIFF, mesuré sur le fichier pour
    /// les formats compressés (au moins 1 s écrite), nil sinon.
    private func octetsParImage() -> Double? {
        if format == .wav || format == .aiff { return Double(2 * bits / 8) * feFichier / fe }
        guard imagesFichier > Int(fe),
              let o = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber, o.intValue > 0 else { return nil }
        return o.doubleValue / Double(imagesFichier)
    }

    private func vider() {
        guard ouvert, !termine.load(ordering: .relaxed) else {
            while anneau.lire(g: tg, d: td, images: imagesMaxParTampon) > 0 {}
            return
        }
        if demandeCoupure.exchange(false, ordering: .relaxed) { nouveauFichier() }
        let r = regles.withLock { $0 }
        let parImage = octetsParImage()
        // 2 Go au plus par fichier en WAV et AIFF : au-delà, des lecteurs et
        // éditeurs refusent le fichier (taille sur 32 bits signés).
        let plafondPCM = (format == .wav || format == .aiff) ? Int(2_000_000_000 / (Double(2 * bits / 8) * feFichier / fe)) : Int.max
        var limiteFichier = plafondPCM
        if r.nouveauMinutes > 0 { limiteFichier = min(limiteFichier, max(1, Int(r.nouveauMinutes * 60 * fe))) }
        if r.nouveauMo > 0, let o = parImage { limiteFichier = min(limiteFichier, max(1, Int(r.nouveauMo * 1_000_000 / o))) }
        var limiteTotale = Int.max
        if r.arretMinutes > 0 { limiteTotale = min(limiteTotale, max(1, Int(r.arretMinutes * 60 * fe))) }
        if r.arretMo > 0, let o = parImage { limiteTotale = min(limiteTotale, max(1, Int(r.arretMo * 1_000_000 / o))) }
        let seuil = Float(pow(10, r.silenceSeuilDB / 20))
        let dureeSilence = max(1, Int(r.silenceSecondes * fe))

        while true {
            let n = anneau.lire(g: tg, d: td, images: imagesMaxParTampon)
            if n == 0 { break }
            if bits == 16 && tramage && (format == .wav || format == .aiff) { tramer(n) }
            var debut = 0
            var k = 0
            while k < n {
                if r.silence != .rien {
                    let a = max(abs(tg[k]), abs(td[k]))
                    if a < seuil {
                        silencieux += 1
                    } else {
                        if dansSilence {
                            dansSilence = false
                            if r.silence == .nouveauFichier { nouveauFichier() }
                        }
                        silencieux = 0
                    }
                    // Le silence dure plus que prévu : la suite n'est pas écrite.
                    if silencieux > dureeSilence {
                        ecrireBloc(debut, k)
                        if !dansSilence {
                            dansSilence = true
                            if r.silence == .arreter { terminer("silence de \(r.silenceSecondes) s"); return }
                        }
                        k += 1; debut = k
                        continue
                    }
                }
                let ecrites = imagesEcrites.load(ordering: .relaxed) + (k - debut)
                if ecrites >= limiteTotale {
                    ecrireBloc(debut, k)
                    terminer("limite atteinte"); return
                }
                if imagesFichier + (k - debut) >= limiteFichier {
                    ecrireBloc(debut, k); debut = k
                    nouveauFichier()
                }
                k += 1
            }
            ecrireBloc(debut, n)
        }
    }

    private func ecrireBloc(_ a: Int, _ b: Int) {
        guard b > a else { return }
        let m = b - a
        if let e = mp3 {
            e.encoder(tg + a, td + a, m)
            imagesFichier += m
            _ = imagesEcrites.add(m, ordering: .relaxed)
            return
        }
        guard let f = fichier else { return }
        let liste = AudioBufferList.allocate(maximumBuffers: 2)
        liste[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(m * 4), mData: UnsafeMutableRawPointer(tg + a))
        liste[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(m * 4), mData: UnsafeMutableRawPointer(td + a))
        ExtAudioFileWrite(f, UInt32(m), liste.unsafeMutablePointer)
        liste.unsafeMutablePointer.deallocate()
        imagesFichier += m
        _ = imagesEcrites.add(m, ordering: .relaxed)
    }

    /// Bruit TPDF : somme de deux tirages uniformes d'un pas de 16 bits
    /// (1/32 768), soit un bruit triangulaire de ±1 pas, à -101 dBFS efficaces.
    private func tramer(_ n: Int) {
        let pas: Float = 1 / 32_768
        func tirage() -> Float {
            // xorshift32 : rapide, sans allocation, assez blanc pour du tramage.
            alea ^= alea << 13; alea ^= alea >> 17; alea ^= alea << 5
            return Float(alea) / Float(UInt32.max) - 0.5
        }
        for i in 0..<n {
            tg[i] += (tirage() + tirage()) * pas
            td[i] += (tirage() + tirage()) * pas
        }
    }

    func arreter() {
        minuteur?.cancel(); minuteur = nil
        file.sync {
            vider()
            fermer()
        }
    }
}

// MARK: Sources

nonisolated final class SourceExec: @unchecked Sendable {
    let racine: NoeudExec
    let peripherique: AudioDeviceID?      // nil : générateur de tonalité
    let generateur: (any ProducteurSon)?
    private var entree: UniteEntree?
    private var minuteur: DispatchSourceTimer?
    private let file = DispatchQueue(label: "enki.generateur", qos: .userInteractive)
    private var debut: DispatchTime = .now()
    private var produites = 0

    /// Les canaux de la source, gardés à part pour le module Canaux 7.1.
    let canaux: CanauxSource

    init(racine: NoeudExec, peripherique: AudioDeviceID?, generateur: (any ProducteurSon)?, canaux: CanauxSource = CanauxSource()) {
        self.racine = racine; self.peripherique = peripherique; self.generateur = generateur; self.canaux = canaux
    }

    /// Vrai pour l'agrégat d'une prise (Application, Tout le Mac) : lu par IOProc.
    var parIOProc = false
    /// Carte d'entrée à un seul canal (le micro du MacBook, la plupart des
    /// micros USB) : son canal est copié à droite. Journal du 13/11, 18 h 36 :
    /// « reçu G -34,9 dB D silence », la voix ne sortait que du haut-parleur gauche.
    private(set) var monoCarte = false
    /// Tampon de carte demandé quand une sortie est en écoute directe.
    var tamponCarte: Int?
    /// Annulation d'écho : le micro arrive par ce moteur de voix.
    var voix: MoteurVoix?
    /// Crêtes brutes des canaux 1 et 2 sur les 2 premières secondes.
    let creteDebut = [FlottantAtomique(0), FlottantAtomique(0)]
    private var imagesDebut = 0
    /// Vrai quand les 2 premières secondes sont passées.
    var debutMesure: Bool { imagesDebut >= Int(racine.fe * 2) }
    var debutJournalise = false
    private var lecteur: LecteurAppareil?

    func demarrer() throws {
        if let p = peripherique, parIOProc {
            let l = LecteurAppareil(appareil: p) { [unowned self] g, d, n in
                _ = self.tamponsRecus.add(1, ordering: .relaxed)
                _ = self.imagesRecues.add(n, ordering: .relaxed)
                // Crête aussi pour une prise (31/10 : le journal disait
                // « crête reçue silence » pendant que Brave arrivait à -28 dB).
                var c = self.creteRecue.valeur
                for i in 0..<n { c = max(c, abs(g[i]), abs(d[i])) }
                self.creteRecue.valeur = c
                self.canaux.annoncer(g: g, d: d, n)
                NoeudExec.propager(self.racine, g, d, n)
            }
            try l.demarrer()
            lecteur = l
        } else if let v = voix {
            monoCarte = v.canauxMicro == 1
            v.surMicro = { [unowned self] liste, n in self.recevoir(liste, n) }
            try v.demarrer()
        } else if let p = peripherique {
            let e = UniteEntree { [unowned self] liste, n in self.recevoir(liste, n) }
            // Une carte à plus de 2 canaux (Eko en 7.1) est lue en
            // entier, jusqu'à 12 (7.1.4) : chaque canal est rangé selon
            // l'étiquette que la carte annonce.
            let canauxCarte = Peripheriques.canaux(p, sortie: false)
            monoCarte = canauxCarte == 1
            let nb = min(CanauxSource.maximum, max(2, canauxCarte))
            canaux.roles = Peripheriques.roles(p, sortie: false)
            try e.preparer(peripherique: p, format: FormatAudio.client(frequence: racine.fe, canaux: UInt32(nb)), tamponCarte: tamponCarte.map(UInt32.init))
            try e.demarrer()
            entree = e
        } else {
            // Le générateur n'a pas d'horloge matérielle : il produit, toutes les
            // 5 ms, le nombre d'images écoulées depuis le départ.
            debut = .now(); produites = 0
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: file)
            t.schedule(deadline: .now(), repeating: .milliseconds(5), leeway: .microseconds(500))
            t.setEventHandler { [weak self] in self?.produire() }
            t.resume()
            minuteur = t
        }
    }

    func arreter() {
        voix?.arreter()
        lecteur?.arreter(); lecteur = nil
        entree?.arreter(); entree = nil
        minuteur?.cancel(); minuteur = nil
    }

    var erreursEntree: Int { entree?.erreursRendu.exchange(0, ordering: .relaxed) ?? 0 }
    var dernierStatutEntree: Int32 { entree?.dernierStatut.load(ordering: .relaxed) ?? 0 }
    /// Tampons reçus depuis le départ, pour le diagnostic.
    let tamponsRecus = Atomic<Int>(0)
    /// Plus forte crête reçue de la carte depuis le dernier relevé.
    let creteRecue = FlottantAtomique(0)
    /// Images reçues depuis le dernier relevé de debug.
    let imagesRecues = Atomic<Int>(0)

    private func recevoir(_ liste: UnsafeMutableAudioBufferListPointer, _ n: Int) {
        guard n <= imagesMaxParTampon, liste.count >= 1,
              let sg = liste[0].mData?.assumingMemoryBound(to: Float.self) else { return }
        // Carte à un canal : son canal recopié dans le second tampon avant
        // tout le reste (crête, canaux annoncés, chaîne), pour que rien ne
        // lise un second canal que la carte ne remplit pas.
        // Crête brute de chaque canal pendant les 2 premières secondes,
        // avant la recopie : dit d'où venaient les +19,5 dB du 14/11.
        if imagesDebut < Int(racine.fe * 2) {
            imagesDebut += n
            for k in 0..<min(2, liste.count) {
                guard let p = liste[k].mData?.assumingMemoryBound(to: Float.self) else { continue }
                var c = creteDebut[k].valeur
                for i in 0..<n { c = max(c, abs(p[i])) }
                creteDebut[k].valeur = c
            }
        }
        if monoCarte, liste.count > 1, let p1 = liste[1].mData?.assumingMemoryBound(to: Float.self) {
            p1.update(from: sg, count: n)
        }
        let sd = liste.count > 1 ? (liste[1].mData?.assumingMemoryBound(to: Float.self) ?? sg) : sg
        _ = tamponsRecus.add(1, ordering: .relaxed)
        _ = imagesRecues.add(n, ordering: .relaxed)
        // Crête reçue de la carte : dit si le son arrive vraiment (27/10).
        var c = creteRecue.valeur
        for b in liste { if let p = b.mData?.assumingMemoryBound(to: Float.self) { for i in 0..<n { c = max(c, abs(p[i])) } } }
        creteRecue.valeur = c
        canaux.annoncer(liste, n)
        if liste.count > 2 {
            // Plus de 2 canaux : le Studio reçoit leur mélange stéréo complet.
            canaux.mixer(CanauxSource.tous, racine.g, racine.d, n)
        } else {
            racine.g.update(from: sg, count: n)
            racine.d.update(from: monoCarte ? sg : sd, count: n)
        }
        etoufferDebut(n)
        NoeudExec.propager(racine, racine.g, racine.d, n)
    }

    // Début de la carte étouffé (14/11, 10 h 56) : le micro du MacBook
    // envoie à son démarrage une salve impossible pour un vrai son, crête
    // brute de +18,8 dB sur son seul canal (8,7 fois le plein niveau), que
    // l'on entendait comme un bruit sourd d'une demi seconde à chaque
    // Démarrer, jusque dans les haut-parleurs. Le son est coupé au moins
    // 250 ms, puis tant que des échantillons dépassent le plein niveau et
    // 200 ms encore après le dernier, au plus 1,5 s, puis rendu en 30 ms.
    private var imagesDepart = 0
    private var derniereAberrante = -1
    private var etouffementFini = false
    /// Durée étouffée (ms) et plus forte crête impossible vue, pour le journal.
    let etouffeMs = Atomic<Int>(0)
    let creteAberrante = FlottantAtomique(0)

    private func etoufferDebut(_ n: Int) {
        guard !etouffementFini, peripherique != nil else { return }
        let fe = racine.fe
        let minimum = Int(fe * 0.25), apres = Int(fe * 0.2), plafond = Int(fe * 1.5), fondu = max(1, Int(fe * 0.03))
        var pire = creteAberrante.valeur
        for i in 0..<n {
            let v = max(abs(racine.g[i]), abs(racine.d[i]))
            if v > 1 { derniereAberrante = imagesDepart + i; pire = max(pire, v) }
        }
        creteAberrante.valeur = pire
        let fin = min(plafond, max(minimum, derniereAberrante < 0 ? 0 : derniereAberrante + apres))
        for i in 0..<n {
            let p = imagesDepart + i
            let k: Float = p < fin ? 0 : (p < fin + fondu ? Float(p - fin) / Float(fondu) : 1)
            racine.g[i] *= k; racine.d[i] *= k
        }
        imagesDepart += n
        if imagesDepart >= fin + fondu {
            etouffementFini = true
            etouffeMs.store(Int(Double(fin) / fe * 1000), ordering: .relaxed)
        }
    }

    private func produire() {
        guard let gen = generateur else { return }
        let ecoule = Double(DispatchTime.now().uptimeNanoseconds - debut.uptimeNanoseconds) / 1e9
        var aFaire = Int(ecoule * racine.fe) - produites
        while aFaire > 0 {
            let n = min(aFaire, imagesMaxParTampon)
            gen.remplir(racine.g, racine.d, n, fe: racine.fe)
            canaux.annoncer(g: racine.g, d: racine.d, n)
            NoeudExec.propager(racine, racine.g, racine.d, n)
            produites += n
            aFaire -= n
        }
    }
}

// MARK: Moteur

struct ErreurGraphe: Error, CustomStringConvertible {
    let description: String
}

/// Ce qu'une sortie a vécu depuis le relevé précédent.
nonisolated struct ReleveSortie: Sendable {
    /// Niveau efficace (dBFS) et parts au plafond et au-delà, en %.
    var stats: (efficaceDB: Double, plafond: Double, auDela: Double)?
    let carte: AudioDeviceID
    let fe: Double
    let cible: Int
    let demandees: Int
    let appels: Int
    let ecartMaxUs: Int
    let remplissageMin: Int
    let remplissageMax: Int
    let jetees: Int
    let surcharges: Int
    /// Crête envoyée à la carte et gain des touches de volume du Mac.
    var crete: Float = 0
    var gainTouches: Float = 1
    /// Durée couverte par ce relevé, en secondes (0 : inconnue).
    var duree: Double = 0
    /// Réserve moyenne au dessus de la visée, en images (-1 : pas encore).
    var excesMoyen = -1
    var recalages = 0
}

struct MesuresMoteur {
    var coupures = 0, rattrapages = 0, debordements = 0, erreurs = 0
    var imagesJouees = 0
    var tamponImages = 0
}

final class Moteur {
    private(set) var sources: [SourceExec] = []
    private(set) var sorties: [SortieExec] = []
    private(set) var enregistreurs: [EnregistreurExec] = []
    /// Carte réellement ouverte par chaque bloc Entrée ou Sortie : pour un
    /// bloc qui suit macOS, on compare quand macOS change de carte.
    private(set) var cartesUtilisees: [UUID: AudioDeviceID] = [:]
    /// Réserve des sorties et des jonctions, lue au démarrage.
    var latence: Latence = .equilibree
    /// Cartes de sortie en panne (elles ne démarrent pas) : leurs blocs
    /// Sortie sont laissés de côté, le reste de la session tourne.
    var cartesEcartees: Set<AudioDeviceID> = []
    /// Modules dont la carte est débranchée au lancement (29/10) : la
    /// session tourne sans eux, le bloc est entouré de rouge. On ne s'arrête
    /// que pour ce qui peut abîmer un haut-parleur (boucle, son au maximum).
    private(set) var sortiesAbsentes: Set<UUID> = []
    private(set) var sourcesAbsentes: Set<UUID> = []
    /// Canaux de la source en cours de construction, pour les modules
    /// Canaux 7.1 de son arbre ; et, par module, la source qu'il lit.
    private var canauxCourant: CanauxSource?
    private(set) var canauxDe: [UUID: CanauxSource] = [:]
    private var execs: [UUID: NoeudExec] = [:]
    private var jonctions: [UUID: JonctionExec] = [:]
    /// Prises sur des processus (sources Application et Tout le Mac), par module.
    private(set) var captures: [UUID: CaptureProcessus] = [:]
    private(set) var diffuseurs: [UUID: DiffuseurIcecast] = [:]
    /// Son destiné aux enregistreurs vidéo, par module.
    private(set) var latenceMs: Double = 0
    /// Latence estimée de l'écoute directe (ms), 0 sans elle.
    private(set) var latenceDirecteMs: Double = 0
    private(set) var frequence: Double = 0

    // MARK: Décalage des sorties (29/10)

    /// Décalage réglable d'une sortie : -1000 (plus tôt) à +1000 ms (plus tard).
    nonisolated static let decalageMax = 1000.0
    /// Retard réellement appliqué au plus : 2 s, quand une sortie est à
    /// -1000 ms et une autre à +1000 ms.
    nonisolated static let retardAppliqueMax = 2 * decalageMax

    nonisolated static func decalage(_ ms: Double) -> Double { max(-decalageMax, min(decalageMax, ms)) }

    /// Le décalage le plus bas parmi les sorties branchées, ou 0 s'il n'y a
    /// pas de valeur négative : les réglages d'avant le 29/10 (0 à 1000 ms)
    /// gardent exactement le même effet, et une sortie seule retardée pour
    /// suivre une vidéo le reste. Une sortie débranchée ne compte pas.
    static func baseRetards(_ noeuds: [Noeud]) -> Double {
        let valeurs = noeuds.filter { $0.type == .sortie && Peripheriques.resoudre($0.reglages.peripheriqueUID, sortie: true) != nil }
            .map { decalage($0.reglages.retardMs) }
        return min(0, valeurs.min() ?? 0)
    }

    /// Retard appliqué à chaque sortie, en ms, pour des décalages donnés.
    static func retardsAppliques(_ decalages: [Double]) -> [Double] {
        let base = min(0, decalages.map(decalage).min() ?? 0)
        return decalages.map { max(0, min(retardAppliqueMax, decalage($0) - base)) }
    }

    private(set) var baseRetard: Double = 0

    /// Après un changement de Décalage : toutes les sorties sont recalées,
    /// car avancer l'une retarde les autres.
    func reglerRetards(_ noeuds: [Noeud]) {
        baseRetard = Self.baseRetards(noeuds)
        for n in noeuds where n.type == .sortie { execs[n.id]?.sortie?.regler(n.reglages, base: baseRetard) }
    }

    /// Les sorties qui tournent, avec l'identifiant de leur bloc.
    var sortiesParBloc: [(UUID, SortieExec)] {
        execs.compactMap { id, e in e.sortie.map { (id, $0) } }
    }

    /// 48 kHz pour le générateur : la fréquence native de la plupart des cartes.
    static let feGenerateur = 48_000.0

    var enMarche: Bool { !sources.isEmpty }

    /// Construit et démarre. Renvoie une description pour le journal.
    /// Dossier des enregistrements de la session en cours.
    private var dossier = URL(fileURLWithPath: NSTemporaryDirectory())
    /// Début du nom des fichiers enregistrés : le nom du profil.
    var prefixeFichiers = "Eko"

    /// Tampon de carte de l'écoute directe : 128 images, 2,7 ms à 48 kHz.
    /// 64 a été essayé le 14/11 à 11 h 33 : coreaudiod a signalé aussitôt
    /// « HAL client proc exceeding io cycle budget » (cycle de 1,45 ms à
    /// 44,1 kHz) ; 128 double la marge du fil audio.
    static let tamponDirect = 128
    /// Posé au démarrage si une sortie est en écoute directe : les cartes
    /// d'entrée passent elles aussi en petits tampons.
    private(set) var tamponDirect: Int?
    /// Moteurs de voix (annulation d'écho), par bloc Entrée.
    private var voixParSource: [UUID: MoteurVoix] = [:]
    /// Préparés hors du fil principal avant le lancement.
    private var voixPretes: [UUID: MoteurVoix] = [:]
    /// Annulation d'écho en marche sur au moins une source.
    var annulationEcho: Bool { !voixParSource.isEmpty }
    func moteurVoix(_ id: UUID) -> MoteurVoix? { voixParSource[id] }

    func demarrer(_ graphe: Graphe, dossierEnregistrements: URL) throws -> String {
        tamponDirect = graphe.noeuds.contains { $0.type == .sortie && $0.reglages.ecouteDirecte } ? Self.tamponDirect : nil
        // En cas d'échec en route, rien ne doit rester ouvert (prises, agrégats).
        do {
            let (lignes, fini) = try lancer(graphe, dossierEnregistrements: dossierEnregistrements)
            if let fini { return fini }
            let t = Date()
            try Self.demarrerUnites(sorties, enregistreurs, sources)
            etapesDemarrage.append(String(format: "cartes démarrées %.0f ms", Date().timeIntervalSince(t) * 1000))
            return finirLancement(lignes)
        } catch { arreter(); throw error }
    }

    /// Le même démarrage, mais les cartes démarrent hors du fil principal :
    /// AudioOutputUnitStart attend coreaudiod (142 ms pour deux sorties le
    /// 30/10, interface figée). La session attend sans bloquer l'interface.
    func demarrerHorsFil(_ graphe: Graphe, dossierEnregistrements: URL) async throws -> String {
        // Les prises sur les apps (et sur tout le Mac) d'abord, à côté : 76 ms
        // pour Brave le 30/10. Un échec ici n'est pas dit : le démarrage
        // normal refait la prise et donne la vraie erreur.
        let aPrendre = graphe.noeuds.compactMap { r -> (UUID, String?, [String], Bool)? in
            if r.type == .application && !r.reglages.appBundle.isEmpty { return (r.id, r.reglages.appBundle, [], r.reglages.couperOriginal) }
            if r.type == .systeme { return (r.id, nil, r.reglages.appsExclues, r.reglages.couperOriginal) }
            return nil
        }
        msHorsFil = 0
        // Moteurs de voix (annulation d'écho) mis en route à côté : 3,2 s le
        // 14/11, interface figée tant qu'ils l'étaient sur le fil principal.
        let voixAPreparer = graphe.noeuds.compactMap { r -> (UUID, AudioDeviceID, AudioDeviceID?)? in
            guard r.type == .entree, r.reglages.annulationEcho, let p = Peripheriques.resoudre(r.reglages.peripheriqueUID, sortie: false) else { return nil }
            let hp = graphe.noeuds.filter { $0.type == .sortie && graphe.sourceDe($0.id)?.id == r.id }
                .compactMap { Peripheriques.resoudre($0.reglages.peripheriqueUID, sortie: true) }.first { Peripheriques.estIntegree($0) }
            return (r.id, p, hp)
        }
        if !voixAPreparer.isEmpty {
            let t = Date()
            voixPretes = await Task.detached(priority: .userInitiated) {
                var prets: [UUID: MoteurVoix] = [:]
                for (id, p, hp) in voixAPreparer { if let v = try? MoteurVoix(micro: p, hautParleurs: hp) { prets[id] = v } }
                return prets
            }.value
            msHorsFil += Date().timeIntervalSince(t) * 1000
            etapesDemarrage.append(String(format: "annulation d'écho préparée hors du fil principal %.0f ms", Date().timeIntervalSince(t) * 1000))
        }
        if !aPrendre.isEmpty {
            let t = Date()
            capturesPretes = await Task.detached(priority: .userInitiated) {
                var prets: [UUID: CaptureProcessus] = [:]
                for (id, bundle, exclues, couper) in aPrendre {
                    if let c = try? CaptureProcessus(bundle: bundle, exclues: exclues, couper: couper) { prets[id] = c }
                }
                return prets
            }.value
            msHorsFil += Date().timeIntervalSince(t) * 1000
        }
        defer {
            // Une prise préparée et pas reprise (démarrage en échec) est rendue.
            for c in capturesPretes.values { c.detruire() }
            capturesPretes = [:]
            voixPretes = [:]
        }
        let msPrises = msHorsFil
        do {
            let (lignes, fini) = try lancer(graphe, dossierEnregistrements: dossierEnregistrements)
            if msPrises > 0 { etapesDemarrage.insert(String(format: "prises préparées hors du fil principal %.0f ms", msPrises), at: 0) }
            if let fini { return fini }
            let so = sorties, en = enregistreurs, src = sources
            let t = Date()
            try await Task.detached(priority: .userInitiated) { try Self.demarrerUnites(so, en, src) }.value
            let ms = Date().timeIntervalSince(t) * 1000
            msHorsFil += ms
            etapesDemarrage.append(String(format: "cartes démarrées hors du fil principal %.0f ms", ms))
            return finirLancement(lignes)
        } catch { arreter(); throw error }
    }

    /// Sorties d'abord (déjà amorcées), puis enregistreurs, puis sources.
    nonisolated private static func demarrerUnites(_ sorties: [SortieExec], _ enregistreurs: [EnregistreurExec], _ sources: [SourceExec]) throws {
        for s in sorties { try s.demarrer() }
        for e in enregistreurs { try e.demarrer() }
        for s in sources { try s.demarrer() }
    }

    /// Durée de chaque étape du dernier démarrage (30/10 : 259 ms sur le fil
    /// principal, « LENTE : démarrage du moteur »), lue par Session.
    private(set) var etapesDemarrage: [String] = []
    /// Part du dernier démarrage passée hors du fil principal, en ms.
    private(set) var msHorsFil = 0.0
    /// Prises préparées hors du fil principal, reprises par `lancer`.
    private var capturesPretes: [UUID: CaptureProcessus] = [:]

    /// Tout jusqu'aux sorties amorcées. `fini` : rien à démarrer de plus (canevas tout en image).
    private func lancer(_ graphe: Graphe, dossierEnregistrements: URL) throws -> (lignes: [String], fini: String?) {
        etapesDemarrage = []
        var t = Date()
        func etape(_ nom: String) {
            etapesDemarrage.append(String(format: "%@ %.0f ms", nom, Date().timeIntervalSince(t) * 1000)); t = Date()
        }
        baseRetard = Self.baseRetards(graphe.noeuds)
        sortiesAbsentes = []; sourcesAbsentes = []
        arreter()
        dossier = dossierEnregistrements
        let racines = graphe.noeuds.filter { $0.type.categorie == .sources }
        guard !racines.isEmpty else { throw ErreurGraphe(description: L("Add a source to the canvas", "Ajoute une source au canevas")) }

        var lignes: [String] = []
        let voulue = graphe.frequence
        etape("arrêt et préparation")
        for r in racines {
            var fe: Double
            var peripherique: AudioDeviceID?
            if r.type == .entree {
                guard let p = Peripheriques.resoudre(r.reglages.peripheriqueUID, sortie: false) else {
                    sourcesAbsentes.insert(r.id)
                    continue
                }
                peripherique = p
                cartesUtilisees[r.id] = p
                if voulue > 0, let l = imposerFrequence(p, voulue) { lignes.append(l) }
                fe = Peripheriques.frequence(p)
                // Annulation d'écho (14/11) : le micro passe par le moteur de
                // voix, avec la première sortie vers des haut-parleurs intégrés
                // qu'il nourrit ; la chaîne tourne à la fréquence du micro traité.
                if r.reglages.annulationEcho {
                    let hp = graphe.noeuds.filter { $0.type == .sortie && graphe.sourceDe($0.id)?.id == r.id }
                        .compactMap { Peripheriques.resoudre($0.reglages.peripheriqueUID, sortie: true) }
                        .first { Peripheriques.estIntegree($0) }
                    do {
                        // Préparé hors du fil principal par demarrerHorsFil (3,2 s
                        // de mise en route du traitement de voix, mesuré le 14/11).
                        let v = try voixPretes.removeValue(forKey: r.id) ?? MoteurVoix(micro: p, hautParleurs: hp)
                        voixParSource[r.id] = v
                        fe = v.feMicro
                        lignes.append("annulation d'écho sur « \(Peripheriques.nom(p)) » (\(v.formatAnnonce))" + (hp.map { ", sortie « \(Peripheriques.nom($0)) » par le même moteur" } ?? ", sans sortie par le même moteur"))
                    } catch {
                        lignes.append("annulation d'écho impossible (\(error.localizedDescription)), micro brut")
                    }
                }
            } else if r.type == .application || r.type == .systeme {
                // Le test du Pupitre capte afplay, qui n'a pas d'identifiant d'app.
                if r.type == .application && r.reglages.appBundle.isEmpty && !Pupitre.modeTest {
                    throw ErreurGraphe(description: L("Choose an app in the “Application” module", "Choisis une app dans le module « Application »"))
                }
                etape("avant la prise")
                let c = try capturesPretes.removeValue(forKey: r.id)
                    ?? CaptureProcessus(bundle: r.type == .application ? r.reglages.appBundle : nil,
                                        exclues: r.type == .systeme ? r.reglages.appsExclues : [], couper: r.reglages.couperOriginal)
                etape("prise du son (\(r.type == .application ? r.reglages.appNom : "tout le Mac"))")
                captures[r.id] = c
                peripherique = c.appareil
                fe = Peripheriques.frequence(c.appareil)
            } else {
                fe = voulue > 0 ? voulue : Self.feGenerateur
            }
            let cs = CanauxSource()
            canauxCourant = cs
            canauxDe[r.id] = cs
            let racine = try construire(r, graphe: graphe, fe: fe)
            etape("chaîne de « \(r.nom) »")
            guard contientUneSortie(racine) else { continue }
            let gen: (any ProducteurSon)?
            switch r.type {
            case .tonalite: gen = Generateur()
            case .tableSons:
                let t = TableSons()
                t.regler(volumesDB: r.reglages.sonsVolumesDB, boucle: r.reglages.sonsBoucle)
                let chemins = r.reglages.sonsChemins, nom = r.nom, feSons = fe
                // Décodage à côté : les sons arrivent quelques ms après le départ.
                Task {
                    let bilan = await t.charger(chemins, fe: feSons)
                    await MainActor.run { Journal.shared.log("Table de sons « \(nom) » : " + (bilan.isEmpty ? "aucun son choisi" : bilan.joined(separator: ", "))) }
                }
                gen = t
            default: gen = nil
            }
            let source = SourceExec(racine: racine, peripherique: peripherique, generateur: gen, canaux: cs)
            source.voix = voixParSource[r.id]
            if let p = peripherique, tamponDirect != nil { source.tamponCarte = max(Self.tamponDirect, Peripheriques.tamponMinimum(p)) }
            source.parIOProc = captures[r.id] != nil
            sources.append(source)
            let nomSource = r.type == .application ? "app \(r.reglages.appNom) (\(captures[r.id]?.objets.count ?? 0) processus)"
                : r.type == .systeme ? (r.reglages.appsExclues.isEmpty ? "tout le Mac" : "tout le Mac sauf \(r.reglages.appsExclues.count) app(s) (\(captures[r.id]?.objets.count ?? 0) processus exclus)")
                : (peripherique.map(Peripheriques.nom) ?? "Tonalité")
            let mono = r.type == .entree && peripherique.map { Peripheriques.canaux($0, sortie: false) == 1 } == true
            lignes.append("source \"\(nomSource)\" \(Int(fe)) Hz" + (mono ? " (1 canal, copié à droite)" : ""))
            if frequence == 0 { frequence = fe }
        }
        // Toutes les sources débranchées : rien ne peut tourner.
        if sources.isEmpty, let id = sourcesAbsentes.first {
            execs = [:]; jonctions = [:]; sorties = []; enregistreurs = []
            let nom = graphe.noeud(id)?.nom ?? L("Input", "Entrée")
            if graphe.noeud(id)?.reglages.peripheriqueUID.isEmpty == true {
                throw ErreurGraphe(description: L("Choose a device for “\(nom)”.", "Choisis une carte pour « \(nom) »."))
            }
            throw ErreurGraphe(description: L("The source “\(nom)” has no available audio device", "La source « \(nom) » n'a pas de carte son disponible"))
        }
        guard !sources.isEmpty else {
            execs = [:]; jonctions = [:]; sorties = []; enregistreurs = []
            throw ErreurGraphe(description: L("Connect a source to an output or a recorder", "Relie une source à une sortie ou à un enregistreur"))
        }
        // Boucle certaine (28/10) : une sortie sur la même carte virtuelle
        // qu'une entrée de la session (Eko, BlackHole) renvoie son son
        // dans cette entrée. Elle part coupée ; « Jouer quand même » la rend.
        let entreesVirtuelles = Set(cartesUtilisees.compactMap { id, carte in
            graphe.noeud(id)?.type == .entree && Peripheriques.estVirtuelle(carte) ? carte : nil })
        for s in sorties where entreesVirtuelles.contains(s.peripherique) {
            s.protection.boucle.store(true, ordering: .relaxed)
            s.protection.coupee.store(true, ordering: .releasing)
            lignes.append("BOUCLE : la sortie « \(Peripheriques.nom(s.peripherique)) » renvoie dans une entrée de la session, coupée")
        }
        // Le premier rond branché à une source en marche cadence le module.
        for j in jonctions.values { j.principal = j.branches.firstIndex(of: true) ?? 0 }
        etape("sources et chaînes")
        for n in graphe.noeuds { appliquer(n) }
        etape("réglages")

        // Sorties d'abord : elles attendent d'être amorcées avant de jouer.
        for s in sorties { try s.preparer() }
        etape("sorties préparées (\(sorties.count))")
        return (lignes, nil)
    }

    /// Après le démarrage des cartes : diffusions, latence, résumé.
    private func finirLancement(_ lignes: [String]) -> String {
        var lignes = lignes
        for d in diffuseurs.values { d.demarrer() }

        // Latence estimée sur la première chaîne : entrée + tampon + sortie.
        if let s = sorties.first {
            let entreeMs = sources.first?.peripherique.map { Double(Peripheriques.latenceImages($0, sortie: false)) / frequence * 1000 } ?? 0
            let sortieFe = Peripheriques.frequence(s.peripherique)
            latenceMs = entreeMs + Double(s.cible) / s.fe * 1000
                + (sortieFe > 0 ? Double(Peripheriques.latenceImages(s.peripherique, sortie: true)) / sortieFe * 1000 : 0)
        }
        // Écoute directe : la latence de chaque sortie concernée, d'après ce
        // que les cartes disent une fois lancées (tampon réellement pris).
        for s in sorties where s.tamponCarte != nil {
            let fs = Peripheriques.frequence(s.peripherique)
            let src = sources.first { $0.peripherique != nil && $0.tamponCarte != nil }
            let ent = src?.peripherique.map { (Peripheriques.tailleTampon($0), Double(Peripheriques.latenceImages($0, sortie: false)) / max(1, Peripheriques.frequence($0)) * 1000) } ?? (0, 0)
            let sor = (Peripheriques.tailleTampon(s.peripherique), fs > 0 ? Double(Peripheriques.latenceImages(s.peripherique, sortie: true)) / fs * 1000 : 0)
            let ms = ent.1 + Double(s.cible) / s.fe * 1000 + sor.1
            latenceDirecteMs = ms
            lignes.append(String(format: "écoute directe vers « %@ » : tampons entrée %d, sortie %d images, réserve %d, latence estimée %.1f ms",
                                 Peripheriques.nom(s.peripherique), ent.0, sor.0, s.cible, ms))
        }
        lignes.append("\(execs.count) modules actifs, \(sorties.count) sortie(s), \(enregistreurs.count) enregistreur(s)")
        for e in enregistreurs { lignes.append("enregistrement : \(e.url.path)") }
        return lignes.joined(separator: " ; ")
    }

    func arreter() {
        // Fondu de sortie (29/10) : chaque sortie descend à 0 sur son tampon
        // suivant ; 30 ms couvrent deux tampons de 512 images à 44,1 kHz.
        if !sorties.isEmpty {
            for s in sorties { s.fermeture.store(true, ordering: .relaxed) }
            Thread.sleep(forTimeInterval: 0.03)
        }
        for s in sources { s.arreter() }
        for s in sorties { s.arreter() }
        for v in voixParSource.values { v.arreter() }
        voixParSource = [:]
        for e in enregistreurs { e.arreter() }
        for c in captures.values { c.detruire() }
        captures = [:]
        for d in diffuseurs.values { d.arreter() }
        diffuseurs = [:]
        if !Transcriptions.shared.actives.isEmpty { Transcriptions.shared.fermerTout() }
        sources = []; sorties = []; enregistreurs = []; execs = [:]; jonctions = [:]; canauxDe = [:]; canauxCourant = nil
        latenceMs = 0; latenceDirecteMs = 0; frequence = 0
        cartesUtilisees = [:]
        rendreFrequences()
    }

    // MARK: Fréquence de la session (28/10)

    /// Fréquence de chaque carte changée par la session, pour la lui rendre.
    private var frequencesAvant: [AudioDeviceID: Double] = [:]

    /// Passe la carte à la fréquence voulue si elle la connaît, attend que
    /// macOS l'ait appliquée (0,5 s au plus), et rend une ligne de journal.
    private func imposerFrequence(_ p: AudioDeviceID, _ voulue: Double) -> String? {
        let avant = Peripheriques.frequence(p)
        guard avant != voulue else { return nil }
        let possibles = Self.plagesFrequences(p)
        guard possibles.contains(where: { voulue >= $0.mMinimum && voulue <= $0.mMaximum }) else {
            return "« \(Peripheriques.nom(p)) » ne connaît pas \(Int(voulue)) Hz, reste à \(Int(avant)) Hz"
        }
        let code = ReveilCarte.regler(p, voulue)
        // 20 relevés de 25 ms : macOS applique le changement en différé.
        for _ in 0..<20 where Peripheriques.frequence(p) != voulue { usleep(25_000) }
        let apres = Peripheriques.frequence(p)
        if frequencesAvant[p] == nil { frequencesAvant[p] = avant }
        return "« \(Peripheriques.nom(p)) » \(Int(avant)) → \(Int(apres)) Hz" + (code == noErr ? "" : " (code \(code))")
    }

    private func rendreFrequences() {
        for (p, f) in frequencesAvant where Peripheriques.frequence(p) != f {
            _ = ReveilCarte.regler(p, f)
            Journal.shared.log("Fréquence de la session : « \(Peripheriques.nom(p)) » rendue à \(Int(f)) Hz")
        }
        frequencesAvant = [:]
    }

    static func plagesFrequences(_ p: AudioDeviceID) -> [AudioValueRange] {
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyAvailableNominalSampleRates, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var t: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(p, &a, 0, nil, &t) == noErr, t > 0 else { return [] }
        var plages = [AudioValueRange](repeating: AudioValueRange(), count: Int(t) / MemoryLayout<AudioValueRange>.size)
        AudioObjectGetPropertyData(p, &a, 0, nil, &t, &plages)
        return plages
    }

    private func construire(_ n: Noeud, graphe: Graphe, fe: Double) throws -> NoeudExec {
        var traitement = Self.traitement(pour: n.type)
        if n.type == .timeShift { traitement = TimeShift(fe: fe) }
        if n.type == .surround, let cs = canauxCourant {
            let x = ExtraitCanaux(source: cs)
            x.selection.store(n.reglages.canauxChoisis, ordering: .relaxed)
            traitement = x
            canauxDe[n.id] = cs
        }
        // 3D au casque : il lit les canaux de sa source (ou du module Vers
        // surround placé avant lui).
        if n.type == .spatialCasque, let cs = canauxCourant {
            let s = SpatialCasque(source: cs, fe: fe)
            traitement = s
            canauxDe[n.id] = cs
            Journal.shared.log(s.pret ? "3D au casque : moteur 3D de macOS prêt (HRTF haute qualité)" : "3D au casque : moteur 3D indisponible, le son passe sans lui")
        }
        // Bruit appris et gardé dans le module : rechargé s'il a été appris
        // à la même fréquence (les cases ne correspondent pas sinon).
        if let d = traitement as? Denoise, !n.reglages.denoiseProfil.isEmpty {
            if n.reglages.denoiseProfilFe == fe { d.charger(n.reglages.denoiseProfil) }
            else { Journal.shared.log("Réduction de bruit : profil appris à \(Int(n.reglages.denoiseProfilFe)) Hz, session à \(Int(fe)) Hz : suivi automatique") }
        }
        if n.type == .voixNette {
            // Sans le modèle de macOS, le son passe sans effet plutôt que
            // d'empêcher la session de démarrer.
            do { traitement = try VoixNette(fe: fe) }
            catch { Journal.shared.log("ERREUR : Voix nette indisponible, le son passe sans elle : \(error)") }
        }
        // Stéréo vers surround : ses canaux remplacent ceux de la source pour
        // les modules Surround qui le suivent.
        var fabrique: VersSurround?
        if n.type == .versSurround {
            let u = VersSurround(fe: fe)
            traitement = u
            fabrique = u
            canauxDe[n.id] = u.canaux
        }
        if n.type == .transcription {
            let c = CopieTranscription()
            traitement = c
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let base = n.reglages.dossierTranscription.isEmpty ? Preferences.dossierTexteParDefaut
                : URL(fileURLWithPath: n.reglages.dossierTranscription, isDirectory: true)
            // Nom choisi dans le module (28/10), sinon « profil date heure ».
            let nom = n.reglages.trModeleNom.isEmpty ? "\(prefixeFichiers) \(f.string(from: .now))"
                : ModeleNom.resoudre(n.reglages.trModeleNom, profil: prefixeFichiers, bloc: n.nom, source: graphe.sourceDe(n.id)?.nom ?? "")
            var url = base.appending(path: nom + ".txt")
            var k = 2
            while FileManager.default.fileExists(atPath: url.path) { url = base.appending(path: "\(nom) (\(k)).txt"); k += 1 }
            Transcriptions.shared.noterOrateur(n.id, n.reglages.orateur, profil: prefixeFichiers)
            Transcriptions.shared.ouvrir(n.id, copie: c, fe: fe, locale: n.reglages.langueID.isEmpty ? n.reglages.langueTranscription.locale : Locale(identifier: n.reglages.langueID), url: url,
                                         moteur: n.reglages.moteurTranscription, modele: n.reglages.modeleWhisper, modeleQwen: n.reglages.modeleQwen)
        }
        if n.type == .fir {
            if let h = FiltreFIR.lire(URL(fileURLWithPath: n.reglages.firChemin), fe: fe) {
                let f = FiltreFIR(reponse: h)
                Journal.shared.log("Filtre FIR : « \(n.resume) », \(f.longueur) images (\(String(format: "%.2f", Double(f.longueur) / fe)) s), \(h.count) canal(aux)")
                traitement = f
            } else if !n.reglages.firChemin.isEmpty {
                Journal.shared.log("ERREUR : réponse impulsionnelle illisible, le son passe sans filtre : \(n.reglages.firChemin)")
            }
        }
        if n.type == .vst3, !n.reglages.vst3Chemin.isEmpty {
            // Comme pour une Audio Unit : refusé, le son passe sans lui.
            do {
                let v = try TraitementVST3(chemin: n.reglages.vst3Chemin, index: n.reglages.vst3Index, fe: fe)
                v.regler(n.reglages.vst3Valeurs)
                traitement = v
                Journal.shared.log("VST3 « \(n.reglages.vst3Nom) » chargé : \(v.nombreParametres) paramètre(s), latence \(v.latence) images")
            } catch { Journal.shared.log("ERREUR : VST3 « \(n.nom) » non chargé, le son passe sans lui : \(error)") }
        }
        if n.type == .audioUnit {
            // Un plugin qui refuse de se charger laisse passer le son, sans
            // empêcher le reste de la session de démarrer.
            do { traitement = try HoteAU.shared.traitement(n, fe: fe) }
            catch { Journal.shared.log("ERREUR : Audio Unit « \(n.nom) » non chargé, le son passe sans lui : \(error)") }
        }
        var diffuseur: DiffuseurIcecast?
        if n.type == .diffusion {
            let c = CopieDiffusion()
            traitement = c
            let r = n.reglages
            guard !r.diffHote.isEmpty else { throw ErreurGraphe(description: L("Set the server of the Broadcast module", "Règle le serveur du module Diffusion")) }
            diffuseur = try DiffuseurIcecast(cible: .init(hote: r.diffHote, port: UInt16(clamping: r.diffPort), point: r.diffPoint,
                                                          utilisateur: r.diffUtilisateur, motDePasse: Trousseau.lire(n.id.uuidString), nom: r.diffNom),
                                             copie: c, fe: fe, debit: UInt32(r.diffDebit * 1000))
        }
        let exec = NoeudExec(id: n.id, type: n.type, traitement: traitement, fe: fe)
        if let d = diffuseur { exec.estFinal = true; diffuseurs[n.id] = d }
        // Transcription en bout de chaîne, sans sortie après (28/10, 9 h 56 :
        // Entrée → Transcription) : elle consomme le son, la branche tourne.
        if n.type == .transcription { exec.estFinal = true }
        switch n.type {
        case .sortie:
            guard let p = Peripheriques.resoudre(n.reglages.peripheriqueUID, sortie: true) else {
                sortiesAbsentes.insert(n.id)
                break
            }
            cartesUtilisees[n.id] = p
            // Fréquence de la session : la sortie y passe aussi, sinon
            // Core Audio convertit (l'unité de sortie accepte toute fréquence).
            if graphe.frequence > 0, let l = imposerFrequence(p, graphe.frequence) { Journal.shared.log("Fréquence de la session : " + l) }
            if !cartesEcartees.contains(p) {
                let s = SortieExec(peripherique: p, fe: fe, latence: latence, paire: n.reglages.paireSortie,
                                   tamponCarte: n.reglages.ecouteDirecte ? max(Self.tamponDirect, Peripheriques.tamponMinimum(p)) : nil)
                s.regler(n.reglages, base: Self.baseRetards(graphe.noeuds))
                // Micro physique en amont (pas une carte virtuelle, qui boucle
                // sans passer par l'air) : anti-larsen anticipé (14/11).
                if let src = graphe.sourceDe(n.id), src.type == .entree,
                   let m = Peripheriques.resoudre(src.reglages.peripheriqueUID, sortie: false), !Peripheriques.estVirtuelle(m) {
                    s.antiLarsen = AntiLarsen(fe: fe)
                    if let v = voixParSource[src.id], v.hautParleurs == p, !v.sortieReservee { v.sortieReservee = true; s.voix = v }
                }
                exec.sortie = s
                sorties.append(s)
            }
        case .enregistreur:
            // Dossier et nom du bloc (28/10) ; vides, ceux des Réglages et
            // « profil date heure ».
            let propre = n.reglages.enrDossier.isEmpty ? dossier : URL(fileURLWithPath: n.reglages.enrDossier, isDirectory: true)
            let e = EnregistreurExec(dossier: propre, fe: fe, format: n.reglages.formatEnregistrement, prefixe: prefixeFichiers,
                                     bits: n.reglages.bitsEnregistrement, tramage: n.reglages.tramage,
                                     regles: n.reglages.reglesEnregistrement, qualiteMP3: n.reglages.qualiteMP3,
                                     modeleNom: n.reglages.enrModeleNom.isEmpty ? nil : n.reglages.enrModeleNom,
                                     bloc: n.nom, source: graphe.sourceDe(n.id)?.nom ?? "", registre: true)
            exec.enregistreur = e
            enregistreurs.append(e)
        default: break
        }
        execs[n.id] = exec
        let avant = canauxCourant
        if let fabrique { canauxCourant = fabrique.canaux }
        defer { canauxCourant = avant }
        exec.enfants = try enfants(de: n, graphe: graphe, fe: fe)
        return exec
    }

    /// Les suites d'un module. Vers un module d'aiguillage, on pose un relais
    /// qui vise son rond ; le module lui-même et sa suite ne sont construits
    /// qu'une fois, quel que soit le nombre de câbles qui y arrivent.
    private func enfants(de n: Noeud, graphe: Graphe, fe: Double) throws -> [NoeudExec] {
        try graphe.liaisons.filter { $0.de == n.id }.compactMap { l in
            guard let cible = graphe.noeud(l.vers) else { return nil }
            guard cible.type.nombreEntrees > 1 && cible.type.categorie == .routage else { return try construire(cible, graphe: graphe, fe: fe) }
            let j = try jonction(cible, graphe: graphe, fe: fe)
            let relais = NoeudExec(id: l.id, type: cible.type, traitement: nil, fe: fe)
            relais.jonction = j
            relais.rond = l.entree
            if l.entree < j.nombre { j.branches[l.entree] = true }
            return relais
        }
    }

    private func jonction(_ n: Noeud, graphe: Graphe, fe: Double) throws -> JonctionExec {
        if let j = jonctions[n.id] { return j }
        let exec = NoeudExec(id: n.id, type: n.type, traitement: nil, fe: fe)
        let melangeur: Melangeur = switch n.type {
        case .mixeur: Mixeur()
        case .selecteur: Selecteur()
        default: Ducking()
        }
        let j = JonctionExec(noeud: exec, melangeur: melangeur, nombre: n.type.nombreEntrees, latence: latence)
        jonctions[n.id] = j
        execs[n.id] = exec
        exec.enfants = try enfants(de: n, graphe: graphe, fe: fe)
        return j
    }

    private func contientUneSortie(_ n: NoeudExec) -> Bool {
        if let j = n.jonction { return contientUneSortie(j.noeud) }
        return n.sortie != nil || n.enregistreur != nil || n.estFinal || n.enfants.contains(where: contientUneSortie)
    }

    static func traitement(pour type: TypeModule) -> Traitement? {
        switch type {
        case .volume: Volume()
        case .balance: Balance()
        case .canaux: Canaux()
        // Construit à part (construire) : il lui faut les canaux de sa source.
        case .surround, .versSurround, .spatialCasque, .voixNette: nil
        case .egaliseur: Egaliseur()
        case .filtre: Filtre()
        case .compresseur: Compresseur()
        case .limiteur: Limiteur()
        case .delai: Delai()
        case .gravesAigus: GravesAigus()
        case .panoramique: Panoramique()
        case .stereo: Stereo()
        case .boost: Boost()
        case .antiRonflement: AntiRonflement()
        case .egaliseurParam: EgaliseurParam()
        case .vu: VuMetre()
        case .declick: Declick()
        case .denoise: Denoise()
        case .porte: PorteBruit()
        case .deesseur: DeEsseur()
        case .loudness: MesureLoudness()
        default: nil
        }
    }

    /// Applique les réglages d'un module pendant que le son passe.
    func appliquer(_ n: Noeud) {
        guard let e = execs[n.id] else { return }
        let r = n.reglages, fe = e.fe
        e.sortie?.regler(r, base: baseRetard)
        e.enregistreur?.regler(r.reglesEnregistrement)
        if let j = jonctions[n.id] {
            switch j.melangeur {
            case let m as Mixeur: m.regler(gainsDB: r.gainsMixeur, muets: r.muetsMixeur, solos: r.solosMixeur, balances: r.balancesMixeur,
                                           fondusBas: r.fondusMixeur, dureeFondu: r.dureeFonduMixeur, fe: fe)
            case let m as Selecteur: m.regler(r.entreeChoisie, fe: fe)
            case let m as Ducking: m.regler(seuilDB: r.duckSeuilDB, profondeurDB: r.duckProfondeurDB,
                                            relacheMs: r.duckRelacheMs, melanger: r.duckMelanger, fe: fe)
            default: break
            }
            return
        }
        if let t = e.traitement { Self.regler(t, r, fe: fe) }
        if n.type == .tableSons, let t = sources.first(where: { $0.racine.id == n.id })?.generateur as? TableSons {
            t.regler(volumesDB: n.reglages.sonsVolumesDB, boucle: n.reglages.sonsBoucle)
        }
        if n.type == .tonalite, let s = sources.first(where: { $0.racine.id == n.id }), let gen = s.generateur as? Generateur {
            appliquerGenerateurReglages(gen, n)
        }
    }

    /// Règle un traitement d'après les réglages d'un bloc. Partagé avec
    /// l'éditeur, qui applique les mêmes effets hors temps réel (28/10).
    static func regler(_ traitement: Traitement, _ r: Reglages, fe: Double) {
        switch traitement {
        case let t as ExtraitCanaux: t.selection.store(r.canauxChoisis, ordering: .relaxed)
        case let t as VersSurround: t.regler(centre: r.upmixCentre, ambiance: r.upmixAmbiance)
        case let t as SpatialCasque: t.regler(piece: r.spatialPiece)
        case let t as VoixNette: t.regler(intensite: r.voixNetteIntensite)
        case let t as Volume: t.regler(gainDB: r.gainDB, muet: r.muet, overdrive: r.overdrive, fe: fe)
        case let t as TraitementVST3: t.regler(r.vst3Valeurs)
        case let t as Balance: t.position.valeur = Float(r.balance)
        case let t as Canaux: t.mode.store(r.modeCanaux.rawValue, ordering: .relaxed)
        case let t as Egaliseur: t.regler(bandesDB: r.bandesDB, fe: fe)
        case let t as Filtre: t.regler(type: r.typeFiltre, frequence: r.frequenceFiltre, fe: fe)
        case let t as Compresseur: t.regler(seuilDB: r.seuilDB, ratio: r.ratio, attaqueMs: r.attaqueMs,
                                            relacheMs: r.relacheMs, compensationDB: r.compensationDB, fe: fe)
        case let t as Limiteur: t.regler(plafondDB: r.plafondDB, fe: fe)
        case let t as Delai: t.regler(ms: r.delaiMs, fe: fe)
        case let t as GravesAigus: t.regler(gravesDB: r.gravesDB, aigusDB: r.aigusDB, fe: fe)
        case let t as Panoramique: t.position.valeur = Float(r.pan)
        case let t as Stereo: t.regler(largeur: r.largeur, enrichir: r.enrichirMono, fe: fe)
        case let t as Boost: t.regler(cibleDB: r.boostCibleDB, maxDB: r.boostMaxDB, fe: fe)
        case let t as AntiRonflement: t.regler(secteurHz: r.secteurHz, harmoniques: r.harmoniques, fe: fe)
        case let t as EgaliseurParam: t.regler(r.bandesParam, fe: fe)
        case let t as VuMetre: t.regler(fe: fe)
        case let t as Declick: t.seuil.valeur = Float(r.declickSeuil)
        case let t as Denoise:
            t.regler(reductionDB: r.denoiseDB)
            t.appris.store(!r.denoiseProfil.isEmpty, ordering: .relaxed)
        case let t as FiltreFIR: t.melange.valeur = Float(r.firMelange); t.gain.valeur = dbVersLineaire(r.firGainDB)
        case let t as PorteBruit: t.regler(seuilDB: r.porteSeuilDB, plageDB: r.portePlageDB, attaqueMs: r.porteAttaqueMs,
                                           maintienMs: r.porteMaintienMs, relacheMs: r.porteRelacheMs, fe: fe)
        case let t as DeEsseur: t.regler(frequence: r.deesFrequence, seuilDB: r.deesSeuilDB, reductionMaxDB: r.deesReductionDB, fe: fe)
        case let t as MesureLoudness: t.regler(fe: fe)
        default: break
        }
    }

    /// Un traitement neuf, réglé, pour l'éditeur (hors temps réel).
    static func traitementHorsLigne(_ type: TypeModule, _ r: Reglages, fe: Double) throws -> Traitement? {
        let t: Traitement? = type == .voixNette ? try VoixNette(fe: fe) : traitement(pour: type)
        if let t { regler(t, r, fe: fe) }
        if let d = t as? Denoise, r.denoiseProfilFe == fe { d.charger(r.denoiseProfil) }
        return t
    }

    private func appliquerGenerateurReglages(_ gen: Generateur, _ n: Noeud) {
        gen.frequence.valeur = Float(n.reglages.tonaliteHz)
        gen.amplitude.valeur = dbVersLineaire(n.reglages.tonaliteDB)
    }

    /// Modules réellement dans le circuit (reliés d'une source à une sortie).
    var idsActifs: Set<UUID> { Set(execs.keys) }

    /// Table de sons : un appui, tout arrêter, sons en cours, recharger.
    func tableSons(_ id: UUID) -> TableSons? { sources.first(where: { $0.racine.id == id })?.generateur as? TableSons }

    /// Loudness en direct (instantanée, court terme, intégrée), en LUFS.
    func loudness(_ id: UUID) -> (Float, Float, Float)? {
        guard let t = execs[id]?.traitement as? MesureLoudness else { return nil }
        return (t.instantanee.valeur, t.courtTerme.valeur, t.integree.valeur)
    }
    /// Remet à zéro la loudness intégrée d'un module.
    func remettreLoudness(_ id: UUID) { (execs[id]?.traitement as? MesureLoudness)?.remettre.store(true, ordering: .relaxed) }
    /// Porte de bruit ouverte en ce moment.
    func porteOuverte(_ id: UUID) -> Bool { (execs[id]?.traitement as? PorteBruit)?.estOuverte.load(ordering: .relaxed) ?? false }
    func porte(_ id: UUID) -> PorteBruit? { execs[id]?.traitement as? PorteBruit }
    func vst3(_ id: UUID) -> TraitementVST3? { execs[id]?.traitement as? TraitementVST3 }
    /// Fréquence de la chaîne d'un module (celle de sa carte source).
    func frequence(_ id: UUID) -> Double? { execs[id]?.fe }

    /// Réduction de gain en direct (compresseur, limiteur), en dB.
    func reduction(_ id: UUID) -> Float {
        if let d = jonctions[id]?.melangeur as? Ducking { return d.reductionDB.valeur }
        return switch execs[id]?.traitement {
        case let t as Compresseur: t.reductionDB.valeur
        case let t as Limiteur: t.reductionDB.valeur
        case let t as PorteBruit: t.reductionDB.valeur
        case let t as DeEsseur: t.reductionDB.valeur
        // Le boost ajoute du gain : affiché comme une réduction négative.
        case let t as Boost: -t.gainDB.valeur
        default: 0
        }
    }

    /// Crête de chaque rond d'entrée d'un module d'aiguillage.
    func niveauxEntrees(_ id: UUID) -> [Float] {
        jonctions[id]?.niveaux.map(\.valeur) ?? []
    }

    func timeShift(_ id: UUID) -> TimeShift? { execs[id]?.traitement as? TimeShift }

    func diffusion(_ id: UUID) -> (EtatDiffusion, Int)? {
        diffuseurs[id].map { ($0.etat, $0.octets.load(ordering: .relaxed)) }
    }

    /// Réduction de bruit d'un module, pour l'apprentissage du bruit.
    func denoise(_ id: UUID) -> Denoise? { execs[id]?.traitement as? Denoise }
    /// Fréquence de l'arbre qui porte ce module.
    func feDe(_ id: UUID) -> Double? { execs[id]?.fe }

    func clics(_ id: UUID) -> Int { (execs[id]?.traitement as? Declick)?.clics.load(ordering: .relaxed) ?? 0 }

    /// Lecture du VU-mètre, gauche et droite, en VU.
    func vu(_ id: UUID) -> (Float, Float) {
        guard let t = execs[id]?.traitement as? VuMetre else { return (-40, -40) }
        return (t.vuG.valeur, t.vuD.valeur)
    }

    /// Durée déjà écrite par un enregistreur, en secondes.
    func secondesEnregistrees(_ id: UUID) -> Double {
        guard let e = execs[id], let r = e.enregistreur else { return 0 }
        return Double(r.imagesEcrites.load(ordering: .relaxed)) / e.fe
    }

    /// Échantillons saturés après un module depuis le relevé précédent (remis à 0).
    func saturations(_ id: UUID) -> Int {
        execs[id]?.mesure.satures.exchange(0, ordering: .relaxed) ?? 0
    }

    /// Fichier en cours d'écriture par un enregistreur.
    func fichierEnregistre(_ id: UUID) -> URL? { execs[id]?.enregistreur?.url }

    /// L'enregistreur d'un module, en marche.
    func enregistreur(_ id: UUID) -> EnregistreurExec? { execs[id]?.enregistreur }

    /// Crêtes gauche et droite mesurées après un module.
    /// Ce qui sort de la session (sorties, enregistreurs, diffusion) : la plus
    /// forte crête de chaque côté, pour la liste des profils.
    func niveauSortant() -> (Float, Float) {
        var g: Float = 0, d: Float = 0
        for e in execs.values where e.type.categorie == .sorties {
            g = max(g, e.mesure.creteG.valeur); d = max(d, e.mesure.creteD.valeur)
        }
        return (g, d)
    }

    func niveau(_ id: UUID) -> (Float, Float) {
        guard let e = execs[id] else { return (0, 0) }
        return (e.mesure.creteG.valeur, e.mesure.creteD.valeur)
    }

    /// Par sortie : la carte et les images qu'elle a demandées depuis le
    /// dernier relevé.
    /// Par source branchée sur une carte : la carte, sa fréquence et les
    /// images reçues depuis le dernier relevé.
    /// Une ligne par source d'entrée, une seule fois, après ses 2 premières secondes.
    func lignesDebutSources() -> [String] {
        sources.compactMap { s in
            guard let p = s.peripherique, s.debutMesure, !s.debutJournalise else { return nil }
            s.debutJournalise = true
            func db(_ v: Float) -> String { v > 0.000001 ? String(format: "%.1f dB", 20 * log10(v)) : "silence" }
            let e = s.etouffeMs.load(ordering: .relaxed), a = s.creteAberrante.valeur
            return "DEBUG source « \(Peripheriques.nom(p)) » : 2 premières secondes, crête brute canal 1 \(db(s.creteDebut[0].valeur)), canal 2 \(db(s.creteDebut[1].valeur))" + (s.monoCarte ? " (carte à 1 canal, canal 2 recopié du 1)" : "")
                + " ; début étouffé \(e) ms" + (a > 1 ? ", salve au-delà du plein niveau jusqu'à \(db(a)), jamais jouée" : ", aucune salve")
        }
    }

    func releverSources() -> [(carte: AudioDeviceID, fe: Double, recues: Int, crete: Float)] {
        sources.compactMap { s in
            s.peripherique.map { p in
                let c = s.creteRecue.valeur; s.creteRecue.valeur = 0
                return (p, s.racine.fe, s.imagesRecues.exchange(0, ordering: .relaxed), c)
            }
        }
    }

    func releverSorties() -> [ReleveSortie] {
        let maintenant = mach_absolute_time()
        var base = mach_timebase_info_data_t(); mach_timebase_info(&base)
        return sorties.map { s in
            // Durée propre à cette sortie, prise au moment où ses compteurs
            // sont remis à zéro (0 au premier relevé : l'appelant mesure).
            let duree = s.dernierReleve == 0 ? 0 : Double(maintenant &- s.dernierReleve) * Double(base.numer) / Double(base.denom) / 1e9
            s.dernierReleve = maintenant
            return ReleveSortie(stats: s.protection.releverStats(), carte: s.peripherique, fe: s.fe, cible: s.cible,
                         demandees: s.imagesDemandees.exchange(0, ordering: .relaxed),
                         appels: s.appels.exchange(0, ordering: .relaxed),
                         ecartMaxUs: s.ecartMaxUs.exchange(0, ordering: .relaxed),
                         remplissageMin: s.remplissageMin.exchange(Int.max, ordering: .relaxed),
                         remplissageMax: s.remplissageMax.exchange(0, ordering: .relaxed),
                         jetees: s.imagesJetees.exchange(0, ordering: .relaxed),
                         surcharges: s.surcharges.exchange(0, ordering: .relaxed),
                         crete: { let c = s.creteJouee.valeur; s.creteJouee.valeur = 0; return c }(),
                         gainTouches: Float(bitPattern: s.gainTouches.load(ordering: .relaxed)),
                         duree: duree, excesMoyen: s.excesMoyen.load(ordering: .relaxed),
                         recalages: s.recalages.exchange(0, ordering: .relaxed))
        }
    }

    func releverEtRemettre() -> MesuresMoteur {
        var m = MesuresMoteur()
        for s in sorties {
            m.coupures += s.coupures.exchange(0, ordering: .relaxed)
            m.rattrapages += s.rattrapages.exchange(0, ordering: .relaxed)
            m.debordements += s.anneau.debordements.exchange(0, ordering: .relaxed)
            m.imagesJouees += s.imagesJouees.exchange(0, ordering: .relaxed)
        }
        for s in sources { m.erreurs += s.erreursEntree }
        m.tamponImages = sorties.first?.anneau.remplissage ?? 0
        return m
    }
}

nonisolated extension FormatFichier {
    /// Format du fichier sur disque. Les champs laissés à zéro (formats
    /// compressés) sont complétés par Core Audio.
    func descriptionFichier(fe: Double, bits: Int = 24) -> (AudioStreamBasicDescription, AudioFileTypeID) {
        // 32 bits : virgule flottante. 16 et 24 : entiers.
        let flottant = bits == 32
        let octets = UInt32(bits / 8) * 2
        let base: AudioFormatFlags = (flottant ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger) | kAudioFormatFlagIsPacked
        switch self {
        case .wav:
            return (AudioStreamBasicDescription(mSampleRate: fe, mFormatID: kAudioFormatLinearPCM,
                                                mFormatFlags: base,
                                                mBytesPerPacket: octets, mFramesPerPacket: 1, mBytesPerFrame: octets,
                                                mChannelsPerFrame: 2, mBitsPerChannel: UInt32(bits), mReserved: 0), kAudioFileWAVEType)
        case .aiff:
            // AIFF : gros-boutiste, l'ordre du format. La virgule flottante
            // n'existe qu'en AIFF-C, toujours lu par Logic, Audacity, Musique.
            return (AudioStreamBasicDescription(mSampleRate: fe, mFormatID: kAudioFormatLinearPCM,
                                                mFormatFlags: base | kAudioFormatFlagIsBigEndian,
                                                mBytesPerPacket: octets, mFramesPerPacket: 1, mBytesPerFrame: octets,
                                                mChannelsPerFrame: 2, mBitsPerChannel: UInt32(bits), mReserved: 0),
                    flottant ? kAudioFileAIFCType : kAudioFileAIFFType)
        case .alac:
            return (AudioStreamBasicDescription(mSampleRate: fe, mFormatID: kAudioFormatAppleLossless,
                                                mFormatFlags: kAppleLosslessFormatFlag_24BitSourceData,
                                                mBytesPerPacket: 0, mFramesPerPacket: 4096, mBytesPerFrame: 0,
                                                mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0), kAudioFileM4AType)
        case .flac:
            // Même drapeau que l'ALAC pour dire « source 24 bits ».
            return (AudioStreamBasicDescription(mSampleRate: fe, mFormatID: kAudioFormatFLAC,
                                                mFormatFlags: kAppleLosslessFormatFlag_24BitSourceData,
                                                mBytesPerPacket: 0, mFramesPerPacket: 0, mBytesPerFrame: 0,
                                                mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0), kAudioFileFLACType)
        case .mp3:
            // Jamais par Core Audio (pas d'encodeur MP3 dans macOS) : LAME
            // écrit le fichier, voir EncodeurMP3. Description pour la forme.
            return (AudioStreamBasicDescription(mSampleRate: fe, mFormatID: kAudioFormatMPEGLayer3,
                                                mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1152, mBytesPerFrame: 0,
                                                mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0), kAudioFileMP3Type)
        case .aac:
            return (AudioStreamBasicDescription(mSampleRate: fe, mFormatID: kAudioFormatMPEG4AAC,
                                                mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1024, mBytesPerFrame: 0,
                                                mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0), kAudioFileM4AType)
        }
    }

}
