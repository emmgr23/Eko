//
//  TestSurround.swift
//  Eko
//
//  Le 7.1 de bout en bout, sans rien entendre : 8 sinus de niveaux
//  différents (canal k à 0,02 × (k+1)) écrits dans les 8 canaux de la carte
//  Eko, relus par le vrai moteur à travers le module Canaux 7.1, puis
//  enregistrés. Valeurs efficaces attendues : amplitude / √2, et × 0,7071
//  pour le centre et les basses envoyés des deux côtés.
//

#if DEBUG
import Foundation
import CoreAudio
import Synchronization

extension TestAudio {
    func testerSurround() async {
        guard let carte = Peripheriques.trouver(uid: Pilote.uid) else { Journal.shared.log("TEST 7.1 : carte Eko absente"); return }
        // Disposition choisie par Emm (2.0, 5.1…) : le test passe la carte en
        // 7.1 le temps de mesurer, puis la remet.
        let avant = Peripheriques.disposition(carte)
        if let avant, avant != .d71 {
            Peripheriques.choisirDisposition(carte, .d71)
            try? await Task.sleep(for: .milliseconds(1200))
        }
        defer {
            if let avant, avant != .d71 { Peripheriques.choisirDisposition(carte, avant) }
        }
        let nb = Peripheriques.canaux(carte, sortie: true)
        guard nb == 8 else {
            Journal.shared.log("TEST 7.1 : la carte Eko a \(nb) canaux ; installe le pilote 7.1 (Réglages › Pilote › Mettre à jour)")
            return
        }
        // Émetteur : 8 sinus de 440 Hz, canal k à 0,02 × (k+1).
        let fe = Peripheriques.frequence(carte)
        var phase = 0.0
        let pas = 2 * Double.pi * 440 / fe
        let emetteur = UniteSortie { liste, n in
            for i in 0..<n {
                let v = Float(sin(phase + Double(i) * pas))
                for (k, b) in liste.enumerated() { b.mData?.assumingMemoryBound(to: Float.self)[i] = v * 0.02 * Float(k + 1) }
            }
            phase += Double(n) * pas
        }
        do {
            try emetteur.preparer(peripherique: carte, format: FormatAudio.client(frequence: fe, canaux: 8))
            try emetteur.demarrer()
        } catch { Journal.shared.log("TEST 7.1 : ERREUR émetteur \(error)"); return }
        defer { emetteur.arreter() }

        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-71", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let a = (0..<8).map { 0.02 * Double($0 + 1) / 2.0.squareRoot() }
        let c = 0.7071
        let cas: [(String, UInt16, Double, Double)] = [
            ("avant", 0b11, a[0], a[1]), ("centre", 0b100, a[2] * c, a[2] * c), ("basses", 0b1000, a[3] * c, a[3] * c),
            ("arrière", 0b11_0000, a[4], a[5]), ("côtés", 0b1100_0000, a[6], a[7]), ("côté droit seul", 0b1000_0000, 0, a[7])]
        var bilan: [String] = []
        var ok = true
        for (nom, masque, ag, ad) in cas {
            var g = Graphe()
            var e = Noeud(type: .entree, x: 0, y: 0); e.reglages.peripheriqueUID = Pilote.uid
            var s = Noeud(type: .surround, x: 0, y: 0); s.reglages.canauxChoisis = masque
            let r = Noeud(type: .enregistreur, x: 0, y: 0)
            g.noeuds = [e, s, r]
            _ = g.relier(e.id, s.id); _ = g.relier(s.id, r.id)
            let m = Moteur()
            do { _ = try m.demarrer(g, dossierEnregistrements: dossier) } catch { Journal.shared.log("TEST 7.1 : ERREUR \(error)"); m.arreter(); return }
            let url = m.enregistreurs.first?.url
            try? await Task.sleep(for: .milliseconds(1500))
            let recus = m.sources.first?.canaux.nombreVu.load(ordering: .relaxed) ?? 0
            m.arreter()
            guard let url, let p = try? FichierMontage.lire(url) else { bilan.append("\(nom) illisible"); ok = false; continue }
            try? FileManager.default.removeItem(at: url)
            let debut = max(0, p.images - Int(p.fe / 2))
            func efficace(_ x: [Float]) -> Double {
                let n = p.images - debut
                return n > 0 ? (x[debut...].reduce(0.0) { $0 + Double($1 * $1) } / Double(n)).squareRoot() : 0
            }
            let mg = efficace(p.g), md = efficace(p.d)
            // ± 3 % du canal le plus fort (0,113) : la carte est exacte.
            let bon = recus == 8 && abs(mg - ag) < 0.0034 && abs(md - ad) < 0.0034
            ok = ok && bon
            bilan.append(String(format: "%@ : G %.4f D %.4f (attendu %.4f et %.4f), %d canaux reçus %@", nom, mg, md, ag, ad, recus, bon ? "juste" : "FAUX"))
        }
        Journal.shared.log("TEST 7.1 \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }

    /// Stéréo vers surround dans le vrai moteur, sans carte son : tonalité
    /// (la même des deux côtés, -20 dB, 0,1 crête, 0,0707 efficace) →
    /// Stéréo vers surround → Surround → enregistreur. Centre seul : on doit
    /// retrouver 0,0707 de chaque côté. Arrière seul : presque rien.
    func testerVersSurround() async {
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-upmix", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let attendu = 0.1 / 2.0.squareRoot()
        var bilan: [String] = []
        var ok = true
        for (nom, masque, cible) in [("centre", CanalFilm.centre.masque, attendu),
                                     ("arrière", CanalFilm.surroundGauche.masque | CanalFilm.surroundDroit.masque, 0.0)] {
            var g = Graphe()
            let t = Noeud(type: .tonalite, x: 0, y: 0)
            let u = Noeud(type: .versSurround, x: 0, y: 0)
            var s = Noeud(type: .surround, x: 0, y: 0); s.reglages.canauxChoisis = masque
            let r = Noeud(type: .enregistreur, x: 0, y: 0)
            g.noeuds = [t, u, s, r]
            _ = g.relier(t.id, u.id); _ = g.relier(u.id, s.id); _ = g.relier(s.id, r.id)
            let m = Moteur()
            do { _ = try m.demarrer(g, dossierEnregistrements: dossier) } catch { Journal.shared.log("TEST STÉRÉO VERS SURROUND : ERREUR \(error)"); m.arreter(); return }
            let url = m.enregistreurs.first?.url
            try? await Task.sleep(for: .milliseconds(1200))
            m.arreter()
            guard let url, let p = try? FichierMontage.lire(url) else { bilan.append("\(nom) illisible"); ok = false; continue }
            try? FileManager.default.removeItem(at: url)
            let debut = max(0, p.images - Int(p.fe / 2))
            func efficace(_ x: [Float]) -> Double {
                let n = p.images - debut
                return n > 0 ? (x[debut...].reduce(0.0) { $0 + Double($1 * $1) } / Double(n)).squareRoot() : 0
            }
            let mg = efficace(p.g), md = efficace(p.d)
            // ± 3 % de la tonalité : le calcul est exact une fois la
            // cohérence établie (50 ms).
            let bon = abs(mg - cible) < 0.03 * attendu && abs(md - cible) < 0.03 * attendu
            ok = ok && bon
            bilan.append(String(format: "%@ : G %.4f D %.4f (attendu %.4f) %@", nom, mg, md, cible, bon ? "juste" : "FAUX"))
        }
        Journal.shared.log("TEST STÉRÉO VERS SURROUND \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }

    /// 3D au casque, hors ligne (48 kHz, tampons de 512, 2 s) : niveau d'un
    /// son au milieu, écart gauche droite d'un son à gauche, d'un son devant
    /// passé par Vers surround, et temps de calcul par tampon.
    func testerSpatial() async {
        let fe = 48000.0, n = 512, blocs = 2 * Int(fe) / n
        let w = 2 * Float.pi * 1000 / Float(fe)
        func passer(gauche: Float, droite: Float, upmix: Bool, piece: Double = 0) -> (g: Double, d: Double, entree: Double, usParTampon: Double, pret: Bool) {
            let cs = CanauxSource()
            let u = upmix ? VersSurround(fe: fe) : nil
            let s = SpatialCasque(source: u?.canaux ?? cs, fe: fe)
            s.regler(piece: piece)
            let g = UnsafeMutablePointer<Float>.allocate(capacity: n), d = UnsafeMutablePointer<Float>.allocate(capacity: n)
            defer { g.deallocate(); d.deallocate() }
            var sg = 0.0, sd = 0.0, se = 0.0, compte = 0
            var duree: Duration = .zero
            let horloge = ContinuousClock()
            for b in 0..<blocs {
                for i in 0..<n { let v = 0.1 * sin(w * Float(b * n + i)); g[i] = v * gauche; d[i] = v * droite }
                var e = 0.0
                for i in 0..<n { e += Double(g[i] * g[i] + d[i] * d[i]) / 2 }
                let t0 = horloge.now
                if let u { u.traiter(g, d, n) } else { cs.annoncer(g: g, d: d, n) }
                s.traiter(g, d, n)
                duree += horloge.now - t0
                guard b >= blocs / 2 else { continue }
                for i in 0..<n { sg += Double(g[i] * g[i]); sd += Double(d[i] * d[i]) }
                se += e; compte += n
            }
            let us = Double(duree.components.attoseconds) / 1e12 / Double(blocs) + Double(duree.components.seconds) * 1e6 / Double(blocs)
            return ((sg / Double(compte)).squareRoot(), (sd / Double(compte)).squareRoot(), (se / Double(compte)).squareRoot(), us, s.pret)
        }
        let milieu = passer(gauche: 1, droite: 1, upmix: false)
        let aGauche = passer(gauche: 1, droite: 0, upmix: false)
        let centre = passer(gauche: 1, droite: 1, upmix: true)
        let avecPiece = passer(gauche: 1, droite: 1, upmix: false, piece: 0.2)
        func db(_ a: Double, _ b: Double) -> Double { b > 0 && a > 0 ? 20 * log10(a / b) : 0 }
        // Attendu : moteur prêt ; un son au milieu à son niveau (± 1,5 dB,
        // le rendu HRTF dépend de la fréquence) ; un son à gauche plus fort à
        // gauche d'au moins 3 dB ; le centre de Vers surround au milieu
        // (± 1 dB entre les oreilles) ; moins de 15 % du temps réel.
        let ok = milieu.pret && abs(db(milieu.g, milieu.entree)) < 1.5 && db(aGauche.g, aGauche.d) > 3
            && abs(db(centre.g, centre.d)) < 1 && centre.usParTampon / (Double(n) / fe * 1e6) < 0.15
        Journal.shared.log(String(format: "TEST 3D AU CASQUE %@ : moteur %@ ; au milieu G %.4f D %.4f pour %.4f (%.1f dB) ; à gauche G %.4f D %.4f, écart %.1f dB ; centre par Vers surround G %.4f D %.4f ; au milieu avec la pièce à 20 %% G %.4f D %.4f ; calcul %.0f µs par tampon de 512 (%.1f %% du temps réel)",
                                  ok ? "OK" : "ÉCHEC", milieu.pret ? "prêt" : "INDISPONIBLE", milieu.g, milieu.d, milieu.entree, db(milieu.g, milieu.entree),
                                  aGauche.g, aGauche.d, db(aGauche.g, aGauche.d), centre.g, centre.d, avecPiece.g, avecPiece.d,
                                  centre.usParTampon, centre.usParTampon / (Double(n) / fe * 1e6) * 100))
    }

    /// Deux profils en même temps : deux moteurs, chacun tonalité →
    /// enregistreur (440 Hz à -20 dB et 1 kHz à -26 dB), qui tournent 1,5 s
    /// ensemble. Chaque fichier doit garder son niveau : 0,0707 et 0,0354.
    func testerDeuxMoteurs() async {
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-deux", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        func graphe(_ hz: Double, _ db: Double) -> Graphe {
            var g = Graphe()
            var t = Noeud(type: .tonalite, x: 0, y: 0); t.reglages.tonaliteHz = hz; t.reglages.tonaliteDB = db
            let r = Noeud(type: .enregistreur, x: 0, y: 0)
            g.noeuds = [t, r]; _ = g.relier(t.id, r.id)
            return g
        }
        let a = Moteur(), b = Moteur()
        a.prefixeFichiers = "test A"; b.prefixeFichiers = "test B"
        do {
            _ = try a.demarrer(graphe(440, -20), dossierEnregistrements: dossier)
            _ = try b.demarrer(graphe(1000, -26), dossierEnregistrements: dossier)
        } catch { Journal.shared.log("TEST DEUX PROFILS : ERREUR \(error)"); a.arreter(); b.arreter(); return }
        try? await Task.sleep(for: .milliseconds(1500))
        let fa = a.enregistreurs.first?.url, fb = b.enregistreurs.first?.url
        a.arreter(); b.arreter()
        func efficace(_ u: URL?) -> Double {
            guard let u, let p = try? FichierMontage.lire(u) else { return -1 }
            try? FileManager.default.removeItem(at: u)
            let debut = max(0, p.images - Int(p.fe / 2)), n = p.images - debut
            return n > 0 ? (p.g[debut...].reduce(0.0) { $0 + Double($1 * $1) } / Double(n)).squareRoot() : 0
        }
        let ea = efficace(fa), eb = efficace(fb)
        let ok = abs(ea - 0.0707) < 0.002 && abs(eb - 0.0354) < 0.001
        Journal.shared.log(String(format: "TEST DEUX PROFILS %@ : A %.4f (attendu 0.0707), B %.4f (attendu 0.0354)", ok ? "OK" : "ÉCHEC", ea, eb))
    }

    /// Chaque disposition demandée au pilote : nombre de canaux et étiquettes
    /// relues comme macOS les voit. Puis retour à la disposition voulue.
    func testerDispositions() async {
        guard let carte = Peripheriques.trouver(uid: Pilote.uid), Peripheriques.disposition(carte) != nil else {
            Journal.shared.log("TEST DISPOSITIONS : pilote sans dispositions ; installe la mise à jour (Réglages › Pilote)")
            return
        }
        var bilan: [String] = []
        var ok = true
        for d in DispositionFilm.allCases {
            Peripheriques.choisirDisposition(carte, d)
            try? await Task.sleep(for: .milliseconds(800))
            let lue = Peripheriques.disposition(carte)
            let nb = Peripheriques.canaux(carte, sortie: true)
            let roles = Peripheriques.roles(carte, sortie: false).compactMap { $0 }
            let bon = lue == d && nb == d.canaux.count && roles == d.canaux
            ok = ok && bon
            bilan.append("\(d.rawValue) : \(nb) canaux\(bon ? "" : " FAUX (lue \(lue?.rawValue ?? "?"), étiquettes \(roles.map(\.rawValue)))")")
        }
        let voulue = await MainActor.run { Session.shared.dispositionVoulue }
        Peripheriques.choisirDisposition(carte, voulue)
        try? await Task.sleep(for: .milliseconds(800))
        Journal.shared.log("TEST DISPOSITIONS \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: ", ") + " ; retour en \(voulue.rawValue)")
    }
}
#endif

#if DEBUG
extension TestAudio {
    /// Retard d'une sortie, mesuré par la carte Eko (rien ne
    /// s'entend) : on enregistre l'entrée, puis on lance une tonalité vers la
    /// sortie avec 0 puis 300 ms de retard ; l'écart entre les deux débuts
    /// de son doit valoir 300 ms.
    func testerRetard() async {
        guard Peripheriques.trouver(uid: Pilote.uid) != nil else { Journal.shared.log("TEST RETARD : carte Eko absente"); return }
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-retard", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        func debut(retardMs: Double) async -> Double? {
            var h = Graphe()
            var e = Noeud(type: .entree, x: 0, y: 0); e.reglages.peripheriqueUID = Pilote.uid
            let r = Noeud(type: .enregistreur, x: 0, y: 0)
            h.noeuds = [e, r]; _ = h.relier(e.id, r.id)
            var g = Graphe()
            var t = Noeud(type: .tonalite, x: 0, y: 0); t.reglages.tonaliteDB = -20
            var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Pilote.uid; s.reglages.retardMs = retardMs
            g.noeuds = [t, s]; _ = g.relier(t.id, s.id)
            let ecoute = Moteur(), emetteur = Moteur()
            do { _ = try ecoute.demarrer(h, dossierEnregistrements: dossier) } catch { return nil }
            let url = ecoute.enregistreurs.first?.url
            // 300 ms de silence enregistré avant la tonalité.
            try? await Task.sleep(for: .milliseconds(300))
            let t0 = Date()
            do { _ = try emetteur.demarrer(g, dossierEnregistrements: dossier) } catch { ecoute.arreter(); return nil }
            let lance = Date().timeIntervalSince(t0)
            try? await Task.sleep(for: .milliseconds(1200))
            emetteur.arreter(); ecoute.arreter()
            guard let url, let p = try? FichierMontage.lire(url) else { return nil }
            try? FileManager.default.removeItem(at: url)
            // Premier échantillon au-dessus de 0,01 (tonalité à 0,1 de crête).
            guard let i = p.g.firstIndex(where: { abs($0) > 0.01 }) else { return nil }
            return Double(i) / p.fe * 1000 - lance * 1000
        }
        var mesures: [Double] = []
        for _ in 0..<2 {
            guard let a = await debut(retardMs: 0), let b = await debut(retardMs: 300) else {
                Journal.shared.log("TEST RETARD : mesure impossible"); return
            }
            mesures.append(b - a)
        }
        let moyenne = mesures.reduce(0, +) / Double(mesures.count)
        // ± 25 ms : le départ des deux moteurs n'est pas réglé à l'image près.
        let ok = abs(moyenne - 300) < 25
        Journal.shared.log(String(format: "TEST RETARD %@ : retard de 300 ms mesuré à %.0f ms (essais : %@)", ok ? "OK" : "ÉCHEC", moyenne,
                                  mesures.map { String(format: "%.0f", $0) }.joined(separator: ", ")))
    }
}
#endif

#if DEBUG
extension TestAudio {
    /// Paire de canaux d'une Sortie (29/10) : carte Eko passée en 7.1
    /// le temps du test (rien ne s'entend), tonalité à 0,1 de crête (0,0707
    /// efficace) envoyée sur « canaux 3 et 4 », puis sur la paire de macOS.
    /// Chaque canal est relu à l'entrée de la carte.
    func testerPaireSortie() async {
        guard let carte = Peripheriques.trouver(uid: Pilote.uid) else { Journal.shared.log("TEST CANAUX DE LA SORTIE : carte Eko absente"); return }
        let avant = Peripheriques.disposition(carte)
        if let avant, avant != .d71 {
            Peripheriques.choisirDisposition(carte, .d71)
            try? await Task.sleep(for: .milliseconds(1200))
        }
        defer { if let avant, avant != .d71 { Peripheriques.choisirDisposition(carte, avant) } }
        let nb = Peripheriques.canaux(carte, sortie: true)
        guard nb >= 4 else { Journal.shared.log("TEST CANAUX DE LA SORTIE : la carte Eko a \(nb) canaux"); return }
        let fe = Peripheriques.frequence(carte)
        /// Efficace de chaque canal relu, sur 0,5 s après 1 s de mise en route.
        func mesurer(_ paire: Int) async -> [Double] {
            var g = Graphe()
            var t = Noeud(type: .tonalite, x: 0, y: 0); t.reglages.tonaliteDB = -20
            var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Pilote.uid; s.reglages.paireSortie = paire
            g.noeuds = [t, s]; _ = g.relier(t.id, s.id)
            let m = Moteur()
            guard (try? m.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory()))) != nil else { return [] }
            defer { m.arreter() }
            try? await Task.sleep(for: .seconds(1))
            let sommes = Mutex<([Double], Int)>(([Double](repeating: 0, count: nb), 0))
            let lecteur = UniteEntree { liste, n in
                sommes.withLock { e in
                    for (k, b) in liste.enumerated() where k < nb {
                        guard let p = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
                        for i in 0..<n { e.0[k] += Double(p[i] * p[i]) }
                    }
                    e.1 += n
                }
            }
            do { try lecteur.preparer(peripherique: carte, format: FormatAudio.client(frequence: fe, canaux: UInt32(nb))); try lecteur.demarrer() } catch { return [] }
            try? await Task.sleep(for: .milliseconds(500))
            lecteur.arreter()
            return sommes.withLock { e in e.0.map { e.1 > 0 ? ($0 / Double(e.1)).squareRoot() : 0 } }
        }
        let p3 = await mesurer(3), p0 = await mesurer(0)
        func juste(_ v: [Double], _ allumes: Set<Int>) -> Bool {
            v.count == nb && v.indices.allSatisfy { i in allumes.contains(i) ? abs(v[i] - 0.0707) < 0.005 : v[i] < 0.001 }
        }
        let ok = juste(p3, [2, 3]) && juste(p0, [0, 1])
        let f = { (v: [Double]) in v.map { String(format: "%.4f", $0) }.joined(separator: " ") }
        Journal.shared.log("TEST CANAUX DE LA SORTIE \(ok ? "OK" : "ÉCHEC") : \(nb) canaux ; « canaux 3 et 4 » : \(f(p3)) ; paire de macOS : \(f(p0)) (attendu 0,0707 sur les canaux choisis, 0 ailleurs)")
    }

    /// Retard changé pendant que le son passe (29/10) : la réserve de la
    /// sortie doit rejoindre la nouvelle visée à l'image près, en hausse
    /// (0 → 133 ms, la valeur de la synchro du JMGO) puis en baisse (→ 50 ms).
    /// Avant la correction : 46 ms manquaient en hausse, 83 ms restaient en
    /// trop en baisse. On mesure l'écart moyen sur 40 relevés : la réserve
    /// oscille d'un tampon de la source et d'un tampon de la carte (512
    /// chacun, relevés isolés jusqu'à -662 images le 29/10 à 14 h 12), mais
    /// sa moyenne doit tomber sur la visée. Tolérance 300 images (6,8 ms).
    func testerRetardEnDirect() async {
        guard Peripheriques.trouver(uid: Pilote.uid) != nil else { Journal.shared.log("TEST RETARD EN DIRECT : carte Eko absente"); return }
        var g = Graphe()
        var t = Noeud(type: .tonalite, x: 0, y: 0); t.reglages.tonaliteDB = -40
        var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Pilote.uid
        g.noeuds = [t, s]; _ = g.relier(t.id, s.id)
        let m = Moteur()
        do { _ = try m.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory())) } catch {
            Journal.shared.log("TEST RETARD EN DIRECT ÉCHEC : moteur \(error)"); return
        }
        guard let sortie = m.sortiesParBloc.first?.1 else { m.arreter(); return }
        try? await Task.sleep(for: .milliseconds(500))
        /// Écart moyen, en images, entre la réserve et la visée sur 40 relevés
        /// espacés de 25 ms (après 1 s pour rejoindre la visée).
        func ecart(_ ms: Double) async -> Int {
            g.noeuds[1].reglages.retardMs = ms
            m.reglerRetards(g.noeuds)
            try? await Task.sleep(for: .seconds(1))
            let viser = sortie.cible + Int(ms / 1000 * sortie.fe)
            var somme = 0
            for _ in 0..<40 {
                somme += sortie.anneau.remplissage - viser
                try? await Task.sleep(for: .milliseconds(25))
            }
            return somme / 40
        }
        let hausse = await ecart(133), baisse = await ecart(50)
        m.arreter()
        let ok = abs(hausse) <= 300 && abs(baisse) <= 300
        Journal.shared.log(String(format: "TEST RETARD EN DIRECT %@ : 0 → 133 ms, écart moyen %d images (%.1f ms) ; 133 → 50 ms, écart moyen %d images (%.1f ms) ; au plus 300",
                                  ok ? "OK" : "ÉCHEC", hausse, Double(hausse) / sortie.fe * 1000, baisse, Double(baisse) / sortie.fe * 1000))
    }

    /// Boucle de la carte Eko dans sa disposition actuelle (2.0 le
    /// 27/10 au soir) : sinus écrit dans sa sortie (gauche 0,1, droite 0,05
    /// crête), relu par le moteur depuis son entrée et enregistré.
    /// Attendu : 0,0707 et 0,0354 efficaces. Silence : le pilote perd le son.
    func testerBoucleEnki(uid: String = Pilote.uid, titre: String = "TEST BOUCLE ENKI") async {
        guard let carte = Peripheriques.trouver(uid: uid) else { Journal.shared.log("\(titre) : carte absente"); return }
        let nb = Peripheriques.canaux(carte, sortie: true)
        let fe = Peripheriques.frequence(carte)
        var phase = 0.0
        let pas = 2 * Double.pi * 440 / fe
        let emetteur = UniteSortie { liste, n in
            for i in 0..<n {
                let v = Float(sin(phase + Double(i) * pas))
                for (k, b) in liste.enumerated() { b.mData?.assumingMemoryBound(to: Float.self)[i] = k == 0 ? v * 0.1 : (k == 1 ? v * 0.05 : 0) }
            }
            phase += Double(n) * pas
        }
        do {
            try emetteur.preparer(peripherique: carte, format: FormatAudio.client(frequence: fe, canaux: UInt32(nb)))
            try emetteur.demarrer()
        } catch { Journal.shared.log("\(titre) : ERREUR émetteur \(error)"); return }
        defer { emetteur.arreter() }
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-boucle", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        var g = Graphe()
        var e = Noeud(type: .entree, x: 0, y: 0); e.reglages.peripheriqueUID = uid
        let r = Noeud(type: .enregistreur, x: 0, y: 0)
        g.noeuds = [e, r]; _ = g.relier(e.id, r.id)
        let m = Moteur()
        do { _ = try m.demarrer(g, dossierEnregistrements: dossier) } catch { Journal.shared.log("\(titre) : ERREUR \(error)"); m.arreter(); return }
        let url = m.enregistreurs.first?.url
        try? await Task.sleep(for: .milliseconds(1500))
        m.arreter()
        guard let url, let p = try? FichierMontage.lire(url) else { Journal.shared.log("\(titre) : fichier illisible"); return }
        try? FileManager.default.removeItem(at: url)
        let debut = max(0, p.images - Int(p.fe / 2)), n = p.images - debut
        func eff(_ x: [Float]) -> Double { n > 0 ? (x[debut...].reduce(0.0) { $0 + Double($1 * $1) } / Double(n)).squareRoot() : 0 }
        let a = eff(p.g), b = eff(p.d)
        let ok = abs(a - 0.0707) < 0.003 && abs(b - 0.0354) < 0.002
        Journal.shared.log(String(format: "%@ %@ : disposition %@, %d canaux, %.0f Hz ; relu G %.4f D %.4f (attendu 0.0707 et 0.0354)",
                                  titre, ok ? "OK" : "ÉCHEC", Peripheriques.disposition(carte)?.rawValue ?? "?", nb, fe, a, b))
    }

    /// Cartes ajoutées (14/11) : une stéréo et une à 8 canaux posées dans
    /// des emplacements libres, boucle sinus sur chacune, renommage relu dans
    /// macOS (même identifiant, nouveau nom), puis la liste d'avant remise.
    /// Sans pilote récent : rien, une ligne au journal.
    func testerCartesAjoutees() async {
        let titre = "TEST CARTES AJOUTÉES"
        guard let principale = Peripheriques.trouver(uid: Pilote.uid) else { Journal.shared.log("\(titre) : carte Eko absente"); return }
        guard let avant = Peripheriques.cartesVirtuelles(principale) else {
            Journal.shared.log("\(titre) : pilote installé sans cartes ajoutées (à mettre à jour)"); return
        }
        let pris = Set(avant.map(\.emplacement))
        let libres = (1...CarteVirtuelle.emplacementsMax).filter { !pris.contains($0) }
        guard libres.count >= 2 else { Journal.shared.log("\(titre) : moins de 2 emplacements libres, test sauté"); return }
        let a = CarteVirtuelle(emplacement: libres[0], canaux: 2, nom: "Essai Eko stéréo")
        let b = CarteVirtuelle(emplacement: libres[1], canaux: 8, nom: "Essai Eko 8 canaux")
        defer { Peripheriques.reglerCartesVirtuelles(principale, avant) }
        let debut = Date()
        Peripheriques.reglerCartesVirtuelles(principale, avant + [a, b])
        // macOS ajoute les cartes de lui même : on attend qu'elles paraissent, 2 s au plus.
        while Peripheriques.trouver(uid: b.uid) == nil, Date().timeIntervalSince(debut) < 2 { try? await Task.sleep(for: .milliseconds(20)) }
        let delai = Date().timeIntervalSince(debut) * 1000
        var bilan: [String] = []
        for c in [a, b] {
            guard let id = Peripheriques.trouver(uid: c.uid) else { bilan.append("« \(c.nom) » absente après 2 s"); continue }
            let n = Peripheriques.canaux(id, sortie: true), e = Peripheriques.canaux(id, sortie: false), nom = Peripheriques.nom(id)
            bilan.append("« \(nom) » \(n) canaux en sortie, \(e) en entrée (attendu \(c.canaux)) \(n == c.canaux && e == c.canaux && nom == c.nom ? "juste" : "FAUX")")
            await testerBoucleEnki(uid: c.uid, titre: "TEST BOUCLE « \(c.nom) »")
        }
        // Renommage : même identifiant, nouveau nom lu dans macOS, 1 s au plus.
        var r = a; r.nom = "Essai Eko renommée"
        Peripheriques.reglerCartesVirtuelles(principale, avant + [r, b])
        let t0 = Date()
        var nomLu = ""
        while Date().timeIntervalSince(t0) < 1 {
            if let id = Peripheriques.trouver(uid: a.uid) { nomLu = Peripheriques.nom(id); if nomLu == r.nom { break } }
            try? await Task.sleep(for: .milliseconds(20))
        }
        let renomme = nomLu == r.nom
        let dureeRenommage = Date().timeIntervalSince(t0) * 1000
        // Retrait : les deux cartes disparaissent, 2 s au plus.
        Peripheriques.reglerCartesVirtuelles(principale, avant)
        let t1 = Date()
        while Peripheriques.trouver(uid: a.uid) != nil || Peripheriques.trouver(uid: b.uid) != nil, Date().timeIntervalSince(t1) < 2 {
            try? await Task.sleep(for: .milliseconds(20))
        }
        let retirees = Peripheriques.trouver(uid: a.uid) == nil && Peripheriques.trouver(uid: b.uid) == nil
        let relue = Peripheriques.cartesVirtuelles(principale) ?? []
        let ok = !bilan.contains { $0.contains("FAUX") || $0.contains("absente") } && renomme && retirees && relue == avant
        Journal.shared.log(String(format: "%@ %@ : parues en %.0f ms ; %@ ; renommée « %@ » en %.0f ms %@ ; retirées %@ ; liste d'avant remise %@",
                                  titre, ok ? "OK" : "ÉCHEC", delai, bilan.joined(separator: " ; "), nomLu,
                                  dureeRenommage, renomme ? "juste" : "FAUX",
                                  retirees ? "oui" : "NON", relue == avant ? "oui" : "NON"))
    }
}
#endif
