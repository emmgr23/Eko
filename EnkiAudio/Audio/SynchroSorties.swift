//
//  SynchroSorties.swift
//  Eko
//
//  Mesure au micro du Mac le moment où le son de chaque sortie arrive
//  vraiment dans la pièce, puis règle les Retards pour que toutes jouent
//  ensemble (demande du 28/10, 8 h 29). Le retard d'un projecteur HDMI ou
//  d'une enceinte se produit après la carte : macOS ne le connaît pas
//  (14,8 et 19,2 ms annoncés le 28/10, pour un écart réel d'environ 132 ms).
//  Garde aussi, pour chaque combinaison de cartes, les retards réglés, et
//  les remet quand cette combinaison revient.
//

import Accelerate
import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation
import Observation
import Synchronization

// MARK: Signal de mesure

/// Un balayage logarithmique : par corrélation, on le retrouve au micro même
/// plus faible que le bruit de la pièce (gain de traitement ≈ 10·log10(T·B)).
nonisolated enum SignalSynchro {
    /// 0,5 s de 300 Hz à 10 kHz : T·B = 4 850, environ 37 dB de gain.
    /// 300 Hz : en dessous, les haut-parleurs d'un MacBook ou d'un projecteur
    /// rendent peu. 10 kHz : au-dessus, le micro intégré atténue déjà.
    static let duree = 0.5
    static let fDebut = 300.0
    static let fFin = 10_000.0
    /// Niveaux de jeu du balayage, essayés dans l'ordre : -6 dBFS (0,5),
    /// puis -2 dBFS (0,8) si une sortie est trop peu nette. Avant le 29/10 :
    /// -12 dBFS (0,25), jugé trop faible au MacBook. Un balayage dure 0,5 s,
    /// ce n'est pas un son continu : les petits haut-parleurs le supportent.
    static let niveaux: [Float] = [0.5, 0.8]
    /// Deux écoutes doivent donner le même écart entre sorties à 10 ms près :
    /// la moitié de l'écart (environ 20 ms) où deux sources se distinguent
    /// à l'oreille. Une mesure tombée sur un écho ou sur le bord de la
    /// recherche ne se répète pas à l'identique.
    static let accordMax = 0.010
    /// 10 ms de fondu à chaque bout : pas de clic.
    static let fondu = 0.01
    /// 1,6 s entre deux sorties : le balayage (0,5 s) plus 1,1 s de marge.
    /// Avant le 29/10 : 1 s. Le projecteur JMGO en HDMI (traitement d'image)
    /// n'était pas trouvé dans sa fenêtre et la mesure prenait le bord.
    static let espacement = 1.6
    /// Retard le plus long cherché après l'émission : 1 s (projecteur avec
    /// traitement d'image, enceinte Bluetooth), retards d'Eko mis à zéro.
    static let attenteMax = 1.0

    /// Balayage à pleine échelle (amplitude 1) par défaut : la sortie le
    /// joue au niveau choisi parmi `niveaux`.
    static func balayage(fe: Double, amplitude: Float = 1) -> [Float] {
        let n = Int(duree * fe)
        let l = log(fFin / fDebut)
        let k = 2 * Double.pi * fDebut * duree / l
        let nf = max(1, Int(fondu * fe))
        return (0..<n).map { i in
            let t = Double(i) / fe
            var v = sin(k * (exp(t / duree * l) - 1))
            let bord = min(i, n - 1 - i)
            if bord < nf { v *= 0.5 - 0.5 * cos(Double.pi * Double(bord) / Double(nf)) }
            return Float(v) * amplitude
        }
    }
}

// MARK: Analyse

nonisolated enum AnalyseSynchro {
    struct Arrivee: Sendable {
        /// Indice de l'enregistrement où commence le son direct.
        let index: Int
        /// Pic de corrélation au-dessus du niveau médian, en dB.
        let nettete: Double
    }

    /// 12 dB : sous ce rapport, un écho ou le bruit pourrait passer pour le
    /// son direct ; on refuse de régler.
    static let netteteMin = 12.0

    /// Cherche le son direct du balayage entre les indices `debut` et `fin`.
    /// On garde le premier pic à au moins la moitié du plus fort : les échos
    /// arrivent après le son direct, et sont parfois plus forts que lui.
    static func trouver(_ rec: [Float], modele: [Float], debut: Int, fin: Int, fe: Double) -> Arrivee? {
        let d = max(0, debut)
        let f = min(fin, rec.count - modele.count)
        guard f > d + 16, !modele.isEmpty else { return nil }
        let n = f - d
        var c = [Float](repeating: 0, count: n)
        rec.withUnsafeBufferPointer { r in
            modele.withUnsafeBufferPointer { m in
                c.withUnsafeMutableBufferPointer { s in
                    vDSP_conv(r.baseAddress! + d, 1, m.baseAddress!, 1, s.baseAddress!, 1,
                              vDSP_Length(n), vDSP_Length(m.count))
                }
            }
        }
        var a = [Float](repeating: 0, count: n)
        vDSP_vabs(c, 1, &a, 1, vDSP_Length(n))
        var maxi: Float = 0
        var iMax: vDSP_Length = 0
        vDSP_maxvi(a, 1, &maxi, &iMax, vDSP_Length(n))
        guard maxi > 0, let premier = a.firstIndex(where: { $0 >= maxi / 2 }) else { return nil }
        // Le sommet de ce pic : 2 ms de recherche, une demi-période à 250 Hz,
        // sous la plus basse fréquence du balayage.
        let bout = min(n, premier + Int(0.002 * fe) + 1)
        var sommet = premier
        for i in premier..<bout where a[i] > a[sommet] { sommet = i }
        let mediane = a.sorted()[n / 2]
        let nettete = 20 * log10(Double(a[sommet]) / Double(max(mediane, 1e-12)))
        return Arrivee(index: d + sommet, nettete: nettete)
    }
}

// MARK: Écoute du micro

/// Enregistre le micro pendant la mesure, dans une réserve allouée d'avance
/// (rien n'est alloué sur le fil de la carte).
nonisolated final class EcouteMicro: @unchecked Sendable {
    let fe: Double
    private let capacite: Int
    private let donnees: UnsafeMutablePointer<Float>
    private let compte = Atomic<Int>(0)
    private let premierAppel = Atomic<UInt64>(0)
    private let imagesPremierAppel = Atomic<Int>(0)
    private var unite: UniteEntree?

    init(fe: Double, capacite: Int) {
        self.fe = fe; self.capacite = capacite
        donnees = .allocate(capacity: capacite)
        donnees.initialize(repeating: 0, count: capacite)
    }
    deinit { donnees.deallocate() }

    func demarrer(_ micro: AudioDeviceID) throws {
        let u = UniteEntree { [unowned self] liste, n in self.recevoir(liste, n) }
        try u.preparer(peripherique: micro, format: FormatAudio.client(frequence: fe, canaux: 1))
        try u.demarrer()
        unite = u
    }
    func arreter() { unite?.arreter(); unite = nil }

    private func recevoir(_ liste: UnsafeMutableAudioBufferListPointer, _ n: Int) {
        if premierAppel.load(ordering: .relaxed) == 0 {
            imagesPremierAppel.store(n, ordering: .relaxed)
            premierAppel.store(mach_absolute_time(), ordering: .relaxed)
        }
        guard liste.count >= 1, let p = liste[0].mData?.assumingMemoryBound(to: Float.self) else { return }
        let c = compte.load(ordering: .relaxed)
        let m = min(n, capacite - c)
        guard m > 0 else { return }
        (donnees + c).update(from: p, count: m)
        compte.store(c + m, ordering: .releasing)
    }

    /// L'enregistrement, et l'heure (mach) de son premier échantillon. Cette
    /// heure a un décalage fixe (latence du micro), le même pour toutes les
    /// sorties : il s'annule quand on compare les sorties entre elles.
    func resultat() -> (rec: [Float], debut: UInt64) {
        let c = compte.load(ordering: .acquiring)
        let rec = Array(UnsafeBufferPointer(start: donnees, count: c))
        let avant = Double(imagesPremierAppel.load(ordering: .relaxed)) / fe * Horloge.machParSeconde
        return (rec, premierAppel.load(ordering: .relaxed) &- UInt64(avant))
    }
}

nonisolated enum Horloge {
    static let machParSeconde: Double = {
        var i = mach_timebase_info_data_t(); mach_timebase_info(&i)
        return 1e9 * Double(i.denom) / Double(i.numer)
    }()
}

// MARK: Synchronisation

@Observable
final class SynchroSorties {
    static let shared = SynchroSorties()

    enum Etat: Equatable { case repos, enCours, fini(String), echec(String) }
    private(set) var etat = Etat.repos

    /// La dernière mesure de chaque bloc Sortie : sert à dire, sous le
    /// curseur, si la valeur vient de la mesure ou de la main.
    struct Mesure: Codable { var date: Date; var nettete: Double; var retardMs: Double }
    private(set) var mesures: [UUID: Mesure] = [:]

    /// Retards par combinaison de cartes : clé « uid|uid », valeur uid → ms.
    private var memoire: [String: [String: Double]] = [:]
    private var derniereCombinaison: String?

    private static let cleMesures = "enki.synchro.mesures"
    private static let cleMemoire = "enki.synchro.memoire"

    private init() {
        let ud = UserDefaults.standard
        if let d = ud.data(forKey: Self.cleMesures),
           let m = try? JSONDecoder().decode([String: Mesure].self, from: d) {
            mesures = Dictionary(uniqueKeysWithValues: m.compactMap { k, v in UUID(uuidString: k).map { ($0, v) } })
        }
        if let d = ud.data(forKey: Self.cleMemoire),
           let m = try? JSONDecoder().decode([String: [String: Double]].self, from: d) { memoire = m }
    }

    private func sauver() {
        let ud = UserDefaults.standard
        let m = Dictionary(uniqueKeysWithValues: mesures.map { ($0.key.uuidString, $0.value) })
        if let d = try? JSONEncoder().encode(m) { ud.set(d, forKey: Self.cleMesures) }
        if let d = try? JSONEncoder().encode(memoire) { ud.set(d, forKey: Self.cleMemoire) }
    }

    // MARK: Ce que montre l'inspecteur

    /// Blocs Sortie dont la carte est branchée, avec l'UID de la carte.
    func cartesPresentes(_ noeuds: [Noeud]) -> [(Noeud, String)] {
        noeuds.compactMap { n in
            guard n.type == .sortie, let p = Peripheriques.resoudre(n.reglages.peripheriqueUID, sortie: true) else { return nil }
            return (n, Peripheriques.uid(p))
        }
    }

    /// « Mesuré le 28/10 à 09:12 · netteté 34 dB », « Réglé à la main », ou rien.
    func origine(_ n: Noeud) -> String? {
        if let m = mesures[n.id], abs(m.retardMs - n.reglages.retardMs) < 0.5 {
            let f = DateFormatter(); f.dateFormat = "d/MM HH:mm"
            return L("Measured \(f.string(from: m.date)) · clarity \(Int(m.nettete.rounded())) dB",
                     "Mesuré le \(f.string(from: m.date)) · netteté \(Int(m.nettete.rounded())) dB")
        }
        return n.reglages.retardMs != 0 ? L("Set by hand", "Réglé à la main") : nil
    }

    // MARK: Mémoire par combinaison de cartes

    private func cle(_ c: [(Noeud, String)]) -> String { Set(c.map(\.1)).sorted().joined(separator: "|") }

    /// Après chaque changement de Retard : garde les retards de la
    /// combinaison de cartes branchées.
    func memoriser(_ noeuds: [Noeud]) {
        let c = cartesPresentes(noeuds)
        guard !c.isEmpty else { return }
        let k = cle(c)
        var m: [String: Double] = [:]
        for (n, u) in c { m[u] = n.reglages.retardMs }
        memoire[k] = m
        derniereCombinaison = k
        sauver()
    }

    /// Quand les cartes branchées changent : remet les retards gardés pour
    /// cette combinaison, s'il y en a.
    func restaurer(_ session: Session) {
        let c = cartesPresentes(session.graphe.noeuds)
        guard !c.isEmpty else { return }
        let k = cle(c)
        guard k != derniereCombinaison else { return }
        derniereCombinaison = k
        guard let m = memoire[k] else { return }
        var faits: [String] = []
        for (n, u) in c {
            if let v = m[u], abs(v - n.reglages.retardMs) >= 0.5 {
                let avant = n.reglages.retardMs
                session.modifier(n.id) { $0.retardMs = v }
                faits.append("« \(n.resume) » \(Int(avant)) → \(Int(v)) ms")
            }
        }
        if !faits.isEmpty {
            Journal.shared.log("Retards remis pour cette combinaison de cartes : " + faits.joined(separator: ", "))
        }
    }

    // MARK: Mesure

    /// Micro intégré du Mac : celui qui est à côté des haut-parleurs du MacBook.
    private static func microIntegre() -> AudioDeviceID? {
        Peripheriques.tous().first { Session.integree($0) && Peripheriques.canaux($0, sortie: false) > 0 }
    }

    func lancer() async {
        guard etat != .enCours else { return }
        let session = Session.shared
        let journal = Journal.shared
        func echec(_ m: String) { etat = .echec(m); journal.log("SYNCHRO échec : \(m)") }

        guard session.enMarche else { return echec(L("Start the session first.", "Lance d'abord la session.")) }
        let sorties = session.sortiesEnMarche
        guard sorties.count >= 2 else {
            return echec(L("At least two outputs must be running.", "Il faut au moins deux sorties en marche."))
        }
        guard let micro = Self.microIntegre() else { return echec(L("The Mac's microphone was not found.", "Micro du Mac introuvable.")) }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                return echec(L("Microphone access was refused.", "L'accès au micro a été refusé."))
            }
        default:
            return echec(L("Allow the microphone for Eko in System Settings › Privacy.",
                           "Autorise le micro pour Eko dans Réglages Système › Confidentialité."))
        }

        etat = .enCours
        let feMic = Peripheriques.frequence(micro)
        // Mesure à retards nuls (29/10) : avant, chaque mesure partait des
        // retards déjà réglés et ajoutait un écart. Une mesure fausse
        // s'empilait : 4 essais à 143 ms ont donné 570 ms au JMGO le 28/10.
        // On mesure le chemin brut de chaque carte, puis on règle d'un coup.
        for (_, s) in sorties { s.retard.store(0, ordering: .relaxed) }
        func rendreRetards() {
            let base = Moteur.baseRetards(session.graphe.noeuds)
            for (id, s) in sorties { if let n = session.graphe.noeud(id) { s.regler(n.reglages, base: base) } }
        }
        let noms = sorties.map { Peripheriques.nom($0.1.peripherique) }
        // Le balayage part du fil de la carte, sans traverser la réserve de
        // la sortie ; le son de la session, lui, la traverse : 1 024 images
        // à la fréquence de la session (23,2 ms à 44,1 kHz, pour le MacBook
        // comme pour le JMGO le 29/10 ; elles diffèrent si les réserves
        // diffèrent, réglage Latence ou carte à grands tampons).
        // Ajoutée au résultat, pour que l'écart réglé soit celui de la musique.
        // Réserve réellement traversée (2/11) : la visée plus la moyenne
        // mesurée au dessus pendant que le son passait (ARZOPA : 1 312 à
        // 1 847 images pour 1 024 visées le 2/11, avant l'ancrage). Avant,
        // la visée seule : l'écart réglé changeait d'un démarrage à l'autre.
        let reserves = sorties.map { Double($0.1.reserveReelle) / $0.1.fe }
        for (_, s) in sorties {
            let e = s.excesMoyen.load(ordering: .relaxed)
            journal.log(String(format: "Synchro : réserve de « %@ » %.1f ms (visée %d images%@)", Peripheriques.nom(s.peripherique),
                               Double(s.reserveReelle) / s.fe * 1000, s.cible,
                               e >= 0 ? ", \(e) de plus en moyenne, mesuré" : ", rien n'est encore passé : visée seule"))
        }
        let modele = SignalSynchro.balayage(fe: feMic)
        // Silence avant le premier balayage, son de la session coupé dès le
        // début de l'écoute. Le 29/10 à 9 h 52, la recherche du JMGO a pris
        // un son très fort du début de l'enregistrement pour son balayage
        // (bord à -49,8 ms) ; son vrai balayage était à +212 ms (netteté
        // 53 dB), celui du MacBook à +82 ms. J'ai d'abord cru à la musique
        // de Brave ; le même son revient à 12 h 28 avec la session coupée.
        // 1,2 s depuis le 29/10 à 12 h 30 : à la première écoute de chaque
        // synchronisation, le micro du Mac sature (crête 1,00) entre 0,15 et
        // 0,70 s après son démarrage, son bruit large bande de 20 Hz à
        // 3 kHz, alors que le son de la session est déjà coupé. Vu dans les
        // 3 premières écoutes gardées (9 h 52, 10 h 01, 12 h 28), jamais dans
        // la deuxième (10 h 01 m 36). À 12 h 28, il débordait sur la fenêtre
        // du JMGO, qui commençait à 0,56 s. 1,2 s laisse 0,45 s de marge.
        let avant = 1.2, apres = SignalSynchro.attenteMax

        /// Une écoute : chaque sortie joue son balayage à son tour, au niveau
        /// donné. Rend, pour chaque sortie, l'arrivée (s, après l'émission)
        /// et la netteté (dB), ou le message d'échec.
        func ecouter(niveau: Float) async -> Result<[(arrivee: Double, nettete: Double)], ErreurSynchro> {
            let duree = avant + Double(sorties.count) * SignalSynchro.espacement + apres
            let ecoute = EcouteMicro(fe: feMic, capacite: Int((duree + 1) * feMic))
            do { try ecoute.demarrer(micro) } catch {
                return .failure(ErreurSynchro(L("The microphone did not start: \(error)", "Le micro n'a pas démarré : \(error)")))
            }
            // Armées tout de suite : silence jusqu'à leur balayage.
            for (i, (_, s)) in sorties.enumerated() {
                s.armerSynchro(debut: Int((avant + Double(i) * SignalSynchro.espacement) * s.fe), niveau: niveau)
            }
            try? await Task.sleep(for: .seconds(avant + Double(sorties.count) * SignalSynchro.espacement + apres))
            for (_, s) in sorties { s.desarmerSynchro() }
            ecoute.arreter()

            let (rec, t0) = ecoute.resultat()
            let heures = sorties.map { $0.1.synchroHeure.load(ordering: .relaxed) }
            guard heures.allSatisfy({ $0 != 0 }) else {
                return .failure(ErreurSynchro(L("An output received no sound during the measurement.", "Une sortie n'a rien reçu pendant la mesure.")))
            }
            // Moment d'émission de chaque balayage, en secondes depuis le
            // début de l'enregistrement.
            let emissions = heures.enumerated().map { i, h in
                (Double(Int64(bitPattern: h &- t0)) / Horloge.machParSeconde) + avant + Double(i) * SignalSynchro.espacement
            }
            let arrivees = await Task.detached(priority: .userInitiated) {
                emissions.map { e in
                    AnalyseSynchro.trouver(rec, modele: modele, debut: Int((e - 0.05) * feMic),
                                           fin: Int((e + apres) * feMic), fe: feMic)
                }
            }.value
            #if DEBUG
            // L'enregistrement du micro, pour l'analyser si la mesure surprend.
            SynchroSorties.garder(rec, fe: feMic, emissions: emissions, noms: noms)
            #endif
            var t: [(arrivee: Double, nettete: Double)] = []
            for (i, a) in arrivees.enumerated() {
                guard let a else { return .failure(ErreurSynchro(L("Nothing heard from “\(noms[i])”.", "Rien entendu de « \(noms[i]) ».")) ) }
                t.append((Double(a.index) / feMic - emissions[i], a.nettete))
            }
            return .success(t)
        }

        // Deux écoutes qui concordent (29/10). Une sortie trop peu nette :
        // l'écoute recommence au niveau suivant.
        journal.log("SYNCHRO : mesure de \(sorties.count) sorties au micro « \(Peripheriques.nom(micro)) » (\(Int(feMic)) Hz), retards à zéro")
        var niveau = 0
        var tours: [[(arrivee: Double, nettete: Double)]] = []
        while tours.count < 2 {
            let gain = SignalSynchro.niveaux[niveau]
            let db = 20 * log10(Double(gain))
            let t: [(arrivee: Double, nettete: Double)]
            switch await ecouter(niveau: gain) {
            case .failure(let e): rendreRetards(); return echec(e.message)
            case .success(let r): t = r
            }
            journal.log(String(format: "SYNCHRO écoute %d à %.0f dBFS : ", tours.count + 1, db)
                + zip(noms, t).map { String(format: "« %@ » arrivée %+.1f ms, netteté %.0f dB", $0, $1.arrivee * 1000, $1.nettete) }.joined(separator: " ; "))
            if let i = t.indices.first(where: { t[$0].nettete < AnalyseSynchro.netteteMin }) {
                if niveau + 1 < SignalSynchro.niveaux.count {
                    niveau += 1
                    tours = []
                    journal.log(String(format: "SYNCHRO : « %@ » peu nette (%.0f dB), balayages rejoués plus fort (%.0f dBFS)",
                                       noms[i], t[i].nettete, 20 * log10(Double(SignalSynchro.niveaux[niveau]))))
                    continue
                }
                rendreRetards()
                return echec(String(format: L("“%@” is too faint (clarity %.0f dB, at least %.0f needed). Turn it up a little and try again.",
                                              "« %@ » est trop faible (netteté %.0f dB, il en faut %.0f). Monte un peu son volume et recommence."),
                                    noms[i], t[i].nettete, AnalyseSynchro.netteteMin))
            }
            // Un son ne peut pas arriver avant d'être envoyé : une arrivée plus
            // de 20 ms avant l'émission, ou collée au bout de la fenêtre, est le
            // bord de la recherche, pas le balayage (28/10 : -49,8 ms au JMGO,
            // pour une fenêtre qui commençait à -50 ms).
            if let i = t.indices.first(where: { t[$0].arrivee < -0.02 || t[$0].arrivee > apres - 0.02 }) {
                rendreRetards()
                journal.log(String(format: "SYNCHRO refusée : « %@ » trouvée à %+.1f ms, hors de la plage admise (-20 à +%.0f ms)", noms[i], t[i].arrivee * 1000, (apres - 0.02) * 1000))
                return echec(L("“\(noms[i])” wasn't heard clearly in time (its sound may come more than a second late, or be too quiet). Nothing was changed.",
                               "« \(noms[i]) » n'a pas été entendue nettement à temps (son son arrive peut-être plus d'une seconde après, ou trop faible). Rien n'a été changé."))
            }
            tours.append(t)
        }

        // L'écart de chaque sortie avec la plus lente doit se répéter.
        let ecarts = tours.map { t in t.map { $0.arrivee - (t.map(\.arrivee).max() ?? 0) } }
        if let i = ecarts[0].indices.first(where: { abs(ecarts[0][$0] - ecarts[1][$0]) > SignalSynchro.accordMax }) {
            rendreRetards()
            journal.log(String(format: "SYNCHRO refusée : les deux écoutes ne concordent pas pour « %@ » (%+.1f puis %+.1f ms d'écart)",
                               noms[i], ecarts[0][i] * 1000, ecarts[1][i] * 1000))
            return echec(String(format: L("The two measurements disagree for “%@” (%.0f then %.0f ms). Nothing was changed: keep the room quiet and try again.",
                                          "Les deux mesures ne concordent pas pour « %@ » (%.0f puis %.0f ms). Rien n'a été changé : garde la pièce calme et recommence."),
                                noms[i], -ecarts[0][i] * 1000, -ecarts[1][i] * 1000))
        }

        // Chaque sortie attend la plus lente : décalage = arrivée la plus
        // tardive - la sienne, moyenne des deux écoutes. La plus lente reste à 0.
        let retards = sorties.indices.map { i in (tours[0][i].arrivee + tours[1][i].arrivee) / 2 + reserves[i] }
        let nettetes = sorties.indices.map { i in min(tours[0][i].nettete, tours[1][i].nettete) }
        let plusTard = retards.max() ?? 0
        let voulus = retards.map { min(Moteur.decalageMax, max(0, ((plusTard - $0) * 1000).rounded())) }
        let actuels = sorties.map { id, _ in session.graphe.noeud(id)?.reglages.retardMs ?? 0 }

        let date = Date.now
        var faits: [String] = []
        for (i, (id, _)) in sorties.enumerated() {
            session.modifier(id) { $0.retardMs = voulus[i] }
            mesures[id] = Mesure(date: date, nettete: nettetes[i], retardMs: voulus[i])
            faits.append("« \(noms[i]) » \(Int(actuels[i])) → \(Int(voulus[i])) ms")
        }
        rendreRetards()
        sauver()
        journal.log("SYNCHRO réglée (2 écoutes concordantes) : " + faits.joined(separator: ", ")
            + " ; réserves ajoutées " + zip(noms, reserves).map { String(format: "« %@ » %.1f ms", $0, $1 * 1000) }.joined(separator: ", "))
        // Sans retard mesuré, écart nul plutôt qu'un arrêt de l'app (audit du 17/11).
        let ecart = ((retards.max() ?? 0) - (retards.min() ?? 0)) * 1000
        etat = .fini(String(format: L("Gap measured: %.0f ms, the same twice. Offsets set.", "Écart mesuré : %.0f ms, le même deux fois. Décalages réglés."), ecart))
    }
}

/// Message d'échec d'une écoute.
struct ErreurSynchro: Error {
    let message: String
    init(_ m: String) { message = m }
}


#if DEBUG
extension SynchroSorties {
    /// Garde la dernière écoute du micro en WAV dans captures/, avec les
    /// moments d'émission dans le journal (29/10, mesure du JMGO à éclaircir).
    nonisolated static func garder(_ rec: [Float], fe: Double, emissions: [Double], noms: [String]) {
        let dossier = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "captures", directoryHint: .isDirectory)
        let f = DateFormatter(); f.dateFormat = "HH.mm.ss"
        let url = dossier.appending(path: "synchro-\(f.string(from: .now)).wav")
        try? FichierMontage.ecrire(Piste(g: rec, d: rec, fe: fe), vers: url, format: .wav, bits: 24, tramage: false)
        let texte = "SYNCHRO écoute gardée : \(url.lastPathComponent), \(rec.count) images à \(Int(fe)) Hz ; émissions "
            + zip(noms, emissions).map { String(format: "« %@ » à %.3f s", $0, $1) }.joined(separator: ", ")
        Task { @MainActor in Journal.shared.log(texte) }
    }
}
#endif
