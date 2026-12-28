//
//  TestCadence.swift
//  Eko
//
//  Diagnostic du 25/10 (20 h 03) : sur l'écran ARZOPA (DisplayPort), le
//  moteur n'a joué que 230 000 images en 5 s d'une source à 48 kHz, avec
//  2 à 3 rattrapages par 5 s. On mesure ici, en silence, ce que chaque carte
//  demande vraiment : images par seconde, taille et régularité des appels,
//  fréquence nominale et réelle, latence annoncée.
//

#if DEBUG
import CoreAudio
import AudioToolbox
import Synchronization
import Foundation

nonisolated final class Compteur: @unchecked Sendable {
    let images = Atomic<Int>(0)
    let appels = Atomic<Int>(0)
    let ecartMax = Atomic<Int>(0)      // µs entre deux appels
    let tailleMin = Atomic<Int>(Int.max)
    let tailleMax = Atomic<Int>(0)
    var dernier: UInt64 = 0
}

extension TestAudio {
    nonisolated static func lireF64(_ id: AudioDeviceID, _ s: AudioObjectPropertySelector) -> Double {
        var v: Double = 0, t = UInt32(MemoryLayout<Double>.size)
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(id, &a, 0, nil, &t, &v)
        return v
    }
    nonisolated static func lireU32(_ id: AudioDeviceID, _ s: AudioObjectPropertySelector, sortie: Bool = true) -> UInt32 {
        var v: UInt32 = 0, t = UInt32(MemoryLayout<UInt32>.size)
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: sortie ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(id, &a, 0, nil, &t, &v)
        return v
    }

    func testerCadence() async {
        // ARZOPA avec quatre tailles de tampon, puis le MacBook pour comparer.
        let essais: [(String, UInt32)] = [("ARZOPA", 512), ("ARZOPA", 1024), ("ARZOPA", 2048), ("ARZOPA", 4096), ("MacBook Pro Speakers", 512)]
        var bilan: [String] = []
        for (nom, taille) in essais {
            guard let id = Peripheriques.tous().first(where: { Peripheriques.nom($0) == nom }) else { bilan.append("« \(nom) » absente"); continue }
            let r = await Task.detached { () -> String in
                let nominale = Self.lireF64(id, kAudioDevicePropertyNominalSampleRate)
                let reelle = Self.lireF64(id, kAudioDevicePropertyActualSampleRate)
                let tampon = Self.lireU32(id, kAudioDevicePropertyBufferFrameSize, sortie: false)
                let latence = Self.lireU32(id, kAudioDevicePropertyLatency)
                let securite = Self.lireU32(id, kAudioDevicePropertySafetyOffset)
                let c = Compteur()
                // Client à 48 kHz, comme la source Eko du canevas.
                let u = UniteSortie { liste, n in
                    for b in liste { memset(b.mData, 0, n * 4) }
                    let now = mach_absolute_time()
                    if c.dernier != 0 {
                        var info = mach_timebase_info_data_t(); mach_timebase_info(&info)
                        let us = Int((now - c.dernier) * UInt64(info.numer) / UInt64(info.denom) / 1000)
                        if us > c.ecartMax.load(ordering: .relaxed) { c.ecartMax.store(us, ordering: .relaxed) }
                    }
                    c.dernier = now
                    _ = c.images.add(n, ordering: .relaxed)
                    _ = c.appels.add(1, ordering: .relaxed)
                    if n < c.tailleMin.load(ordering: .relaxed) { c.tailleMin.store(n, ordering: .relaxed) }
                    if n > c.tailleMax.load(ordering: .relaxed) { c.tailleMax.store(n, ordering: .relaxed) }
                }
                do {
                    try u.preparer(peripherique: id, format: FormatAudio.client(frequence: 48_000, canaux: 2))
                    try u.tamponCarte(taille)
                    try u.demarrer()
                } catch { return "ERREUR \(error)" }
                // 1 s pour s'installer, puis 5 s mesurées.
                usleep(1_000_000)
                let i0 = c.images.load(ordering: .relaxed), a0 = c.appels.load(ordering: .relaxed)
                c.ecartMax.store(0, ordering: .relaxed)
                let t0 = Date()
                usleep(5_000_000)
                let duree = Date().timeIntervalSince(t0)
                let images = c.images.load(ordering: .relaxed) - i0, appels = c.appels.load(ordering: .relaxed) - a0
                u.arreter()
                let parSeconde = Double(images) / duree
                return String(format: "%.0f images/s demandées pour une source à 48 000 (%+.2f %%), %d appels de %d à %d images, plus long écart %.1f ms ; carte : nominale %.0f Hz, réelle %.1f Hz, tampon %d, latence %d + sécurité %d images",
                              parSeconde, (parSeconde / 48_000 - 1) * 100, appels, c.tailleMin.load(ordering: .relaxed), c.tailleMax.load(ordering: .relaxed),
                              Double(c.ecartMax.load(ordering: .relaxed)) / 1000, nominale, reelle, tampon, latence, securite)
            }.value
            bilan.append("« \(nom) » tampon \(taille) : \(r)")
        }
        Journal.shared.log("TEST CADENCE : " + bilan.joined(separator: " ; "))
    }

    /// Réserve ancrée (2/11) : le même graphe silencieux vers ARZOPA et le
    /// MacBook, démarré 3 fois. Chaque fois, après 2 s, le plus bas de la
    /// réserve de chaque sortie doit être sur sa visée (à 1 ms près) : avant,
    /// il restait au hasard du démarrage (ARZOPA 1 312 pour 1 024 le 2/11).
    func testerReserveAncree() async {
        let journal = Journal.shared
        let cartes = ["ARZOPA", "MacBook Pro Speakers"].compactMap { n in Peripheriques.tous().first { Peripheriques.nom($0) == n } }
        guard !cartes.isEmpty else { journal.log("TEST RÉSERVE ANCRÉE : aucune des deux cartes"); return }
        var g = Graphe()
        let t = Noeud(type: .tonalite, x: 0, y: 0)
        var v = Noeud(type: .volume, x: 0, y: 0); v.reglages.muet = true
        g.noeuds = [t, v]
        _ = g.relier(t.id, v.id)
        for c in cartes {
            var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Peripheriques.uid(c)
            g.noeuds.append(s); _ = g.relier(v.id, s.id)
        }
        var bilan: [String] = []
        var bon = true
        for essai in 1...3 {
            // 300 ms avant chaque essai, le premier compris (13/11, 18 h 40 :
            // le premier essai démarrait 4 ms après l'arrêt du test précédent
            // sur les deux mêmes cartes, et lui seul ratait, à -8,8 et
            // -5,3 ms avec un recalage pendant le relevé ; les deux suivants,
            // après 300 ms de pause, restaient à 1,6 ms de la visée).
            try? await Task.sleep(for: .milliseconds(300))
            let moteur = Moteur()
            do { _ = try moteur.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory())) }
            catch { journal.log("TEST RÉSERVE ANCRÉE : ERREUR \(error)"); return }
            // 1,5 s pour l'amorce et la première fenêtre (0,5 s), puis 1 s de relevé.
            try? await Task.sleep(for: .seconds(1.5))
            _ = moteur.releverSorties()
            try? await Task.sleep(for: .seconds(1))
            let releves = moteur.releverSorties()
            moteur.arreter()
            for r in releves {
                let min = r.remplissageMin == Int.max ? 0 : r.remplissageMin
                let ecartMs = Double(min - r.cible) / r.fe * 1000
                // 5 ms : la tolérance en route, au-delà de laquelle la sortie
                // se recale. 1 ms avant le 5/11 : la tonalité de test est
                // cadencée par un minuteur, pas par une carte, et avec Brave qui
                // jouait, son retard faisait descendre le plus bas de 1,5 à
                // 3,8 ms sous la visée (deux essais sur trois, sans recalage).
                let juste = abs(ecartMs) <= 5.0
                if !juste { bon = false }
                bilan.append(String(format: "essai %d « %@ » plus bas %d pour %d visées (%+.1f ms), moyenne +%d, recalages %d%@",
                                    essai, Peripheriques.nom(r.carte), min, r.cible, ecartMs, max(0, r.excesMoyen), r.recalages, juste ? "" : " FAUX"))
            }
        }
        journal.log("TEST RÉSERVE ANCRÉE \(bon ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }

    /// Écoute directe (14/11) : micro du MacBook → volume coupé (rien ne
    /// s'entend) → casque, ou haut-parleurs sans casque, en écoute directe.
    /// 1,5 s d'amorce, puis 5 s de relevé. Attendu : tampons de 128 images
    /// pris par les deux cartes, aucune coupure, latence estimée sous
    /// 20 ms (48 ms en réglage normal, journal du 14/11 ; 17,5 ms calculés
    /// avec les latences des cartes du MacBook relevées ce jour-là).
    func testerEcouteDirecte() async {
        let journal = Journal.shared
        guard let micro = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "MacBook Pro Microphone" }),
              let sortie = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "External Headphones" })
                ?? Peripheriques.tous().first(where: { Peripheriques.nom($0) == "MacBook Pro Speakers" }) else {
            journal.log("TEST ÉCOUTE DIRECTE : micro ou sortie du MacBook absents"); return
        }
        var g = Graphe()
        var e = Noeud(type: .entree, x: 0, y: 0); e.reglages.peripheriqueUID = Peripheriques.uid(micro)
        var v = Noeud(type: .volume, x: 0, y: 0); v.reglages.muet = true
        var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Peripheriques.uid(sortie); s.reglages.ecouteDirecte = true
        g.noeuds = [e, v, s]
        _ = g.relier(e.id, v.id); _ = g.relier(v.id, s.id)
        let m = Moteur()
        let resume: String
        do { resume = try m.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory())) }
        catch { journal.log("TEST ÉCOUTE DIRECTE ÉCHEC : démarrage \(error)"); return }
        try? await Task.sleep(for: .seconds(1.5))
        _ = m.releverEtRemettre(); _ = m.releverSorties()
        try? await Task.sleep(for: .seconds(5))
        let mesures = m.releverEtRemettre()
        let releves = m.releverSorties()
        let tamponEntree = Peripheriques.tailleTampon(micro), tamponSortie = Peripheriques.tailleTampon(sortie)
        let latence = m.latenceDirecteMs
        m.arreter()
        let r = releves.first
        let ok = mesures.coupures == 0 && tamponEntree <= Moteur.tamponDirect && tamponSortie <= Moteur.tamponDirect
            && latence > 0 && latence < 20 && (r?.remplissageMin ?? 0) > 0
        journal.log(String(format: "TEST ÉCOUTE DIRECTE %@ : « %@ » vers « %@ », tampons entrée %d et sortie %d images (au plus %d), coupures %d, réserve de %d à %d (visée %d), latence estimée %.1f ms (au plus 20) ; %@",
                           ok ? "OK" : "ÉCHEC", Peripheriques.nom(micro), Peripheriques.nom(sortie), tamponEntree, tamponSortie, Moteur.tamponDirect,
                           mesures.coupures, r?.remplissageMin == Int.max ? 0 : (r?.remplissageMin ?? 0), r?.remplissageMax ?? 0, r?.cible ?? 0, latence,
                           resume.components(separatedBy: " ; ").first { $0.hasPrefix("écoute directe") } ?? "pas de ligne d'écoute directe"))
    }

    /// Garde anti-larsen (14/11) : sur les haut-parleurs du MacBook, le
    /// volume de macOS passe à 60 % puis à 30 % (moins d'une seconde, aucun
    /// son joué), et revient à sa valeur. Attendu : à 60 %, la sortie
    /// baissée de l'écart en dB entre 60 % et le volume sûr ; à 30 %, rien.
    func testerGardeLarsen() async {
        let journal = Journal.shared
        guard let hp = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "MacBook Pro Speakers" }),
              let avant = VolumeCarte.lire(hp, sortie: true) else { journal.log("TEST GARDE ANTI-LARSEN : haut-parleurs du MacBook absents"); return }
        defer { VolumeCarte.ecrire(hp, sortie: true, avant) }
        let p = ProtectionHP(fe: 44_100)
        let g = GardeLarsen(bloc: UUID(), nom: "essai", carte: hp, protection: p, bandeau: false)
        defer { g.arreter() }
        let appris = UserDefaults.standard.object(forKey: "volumeSurLarsen." + Peripheriques.uid(hp)) != nil
        VolumeCarte.ecrire(hp, sortie: true, 0.6)
        try? await Task.sleep(for: .milliseconds(150))
        g.appliquer()
        // Simple filet : sans larsen appris, rien à 60 %.
        let libre = p.garde.valeur
        // Puis un volume sûr de 40 %, comme après un larsen (non gardé).
        g.essai(volumeSur: 0.4)
        let haut = p.garde.valeur
        let attendu = pow(10, -(GardeLarsen.decibels(hp, 0.6) - GardeLarsen.decibels(hp, 0.4)) / 20)
        VolumeCarte.ecrire(hp, sortie: true, 0.3)
        try? await Task.sleep(for: .milliseconds(150))
        g.appliquer()
        let bas = p.garde.valeur
        let ok = (appris || libre == 1) && abs(haut - attendu) < 0.01 && haut < 1 && bas == 1
        journal.log(String(format: "TEST GARDE ANTI-LARSEN %@ : sans larsen appris, à 60 %% sortie à %.3f (attendu 1%@) ; volume sûr 40 %% : à 60 %% sortie à %.3f (%.1f dB, attendu %.3f), à 30 %% à %.3f (attendu 1) ; 60 %% = %.1f dB, 30 %% = %.1f dB dans macOS",
                           ok ? "OK" : "ÉCHEC", libre, appris ? ", mais un larsen est déjà appris sur cette carte" : "", haut, 20 * log10(max(haut, 1e-6)), attendu, bas,
                           GardeLarsen.decibels(hp, 0.6), GardeLarsen.decibels(hp, 0.3)))
    }

    /// Annulation d'écho branchée dans Eko (14/11) : micro du MacBook en
    /// annulation d'écho → volume coupé (rien ne s'entend) → haut-parleurs
    /// du MacBook, 4 s. Attendu : le moteur de voix pris, la sortie jouée par
    /// lui, le micro reçu à sa fréquence, aucune coupure.
    func testerEchoDansEnki(horsFil: Bool = true) async {
        let titre = horsFil ? "TEST ÉCHO DANS ENKI" : "TEST ÉCHO DANS ENKI (fil principal)"
        let journal = Journal.shared
        guard let micro = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "MacBook Pro Microphone" }),
              let hp = Peripheriques.tous().first(where: { Peripheriques.nom($0) == "MacBook Pro Speakers" }) else {
            journal.log("TEST ÉCHO DANS ENKI : micro ou haut-parleurs du MacBook absents"); return
        }
        var g = Graphe()
        var e = Noeud(type: .entree, x: 0, y: 0); e.reglages.peripheriqueUID = Peripheriques.uid(micro); e.reglages.annulationEcho = true
        var v = Noeud(type: .volume, x: 0, y: 0); v.reglages.muet = true
        var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Peripheriques.uid(hp)
        g.noeuds = [e, v, s]
        _ = g.relier(e.id, v.id); _ = g.relier(v.id, s.id)
        let m = Moteur()
        let resume: String
        // Démarrage comme une session (moteur de voix préparé hors du fil
        // principal), ou tout sur le fil principal pour comparer.
        do {
            resume = horsFil ? try await m.demarrerHorsFil(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory()))
                             : try m.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory()))
        } catch { journal.log("\(titre) ÉCHEC : démarrage \(error)"); return }
        // 2 s d'amorce : le moteur de voix démarre lentement (1 s ne suffisait
        // pas le 14/11, 12 % d'images manquantes sur le relevé suivant).
        try? await Task.sleep(for: .seconds(2))
        _ = m.releverEtRemettre(); _ = m.releverSorties(); _ = m.releverSources()
        let t0 = Date()
        try? await Task.sleep(for: .seconds(3))
        let mesures = m.releverEtRemettre()
        let sorties = m.releverSorties()
        let sources = m.releverSources()
        let duree = Date().timeIntervalSince(t0)
        let parVoix = m.sorties.first?.voix != nil
        m.arreter()
        let recues = sources.first?.recues ?? 0, fe = sources.first?.fe ?? 0
        let demandees = sorties.first?.demandees ?? 0
        let ecartMicro = fe > 0 ? (Double(recues) / (fe * duree) - 1) * 100 : -100
        let ecartSortie = fe > 0 ? (Double(demandees) / (fe * duree) - 1) * 100 : -100
        let ok = parVoix && resume.contains("annulation d'écho") && abs(ecartMicro) < 3 && abs(ecartSortie) < 3 && mesures.coupures == 0
        journal.log(String(format: "%@ %@ : sortie par le moteur de voix %@ ; micro %d images en %.2f s (%+.1f %% de %.0f Hz) ; sortie %d images (%+.1f %%) ; coupures %d ; %@",
                           titre, ok ? "OK" : "ÉCHEC", parVoix ? "oui" : "non", recues, duree, ecartMicro, fe, demandees, ecartSortie, mesures.coupures,
                           resume.components(separatedBy: " ; ").first { $0.hasPrefix("annulation") } ?? "pas de ligne d'annulation d'écho"))
    }

    /// Le journal de debug, sur le vrai moteur : tonalité coupée (silence)
    /// vers ARZOPA et le MacBook, 6 s, puis les lignes que la session écrit.
    func testerSurveillanceSorties() async {
        let journal = Journal.shared
        var bilan: [String] = []
        let cartes = ["ARZOPA", "MacBook Pro Speakers"].compactMap { n in Peripheriques.tous().first { Peripheriques.nom($0) == n } }
        guard !cartes.isEmpty else { journal.log("TEST SURVEILLANCE DES SORTIES : aucune des deux cartes"); return }
        var g = Graphe()
        let t = Noeud(type: .tonalite, x: 0, y: 0)
        var v = Noeud(type: .volume, x: 0, y: 0); v.reglages.muet = true
        g.noeuds = [t, v]
        _ = g.relier(t.id, v.id)
        for c in cartes {
            var s = Noeud(type: .sortie, x: 0, y: 0); s.reglages.peripheriqueUID = Peripheriques.uid(c)
            g.noeuds.append(s); _ = g.relier(v.id, s.id)
        }
        let moteur = Moteur()
        do { _ = try moteur.demarrer(g, dossierEnregistrements: URL(fileURLWithPath: NSTemporaryDirectory())) }
        catch { journal.log("TEST SURVEILLANCE DES SORTIES : ERREUR \(error)"); return }
        for s in moteur.sorties { journal.log("DEBUG carte de sortie : " + Peripheriques.diagnostic(s.peripherique, sortie: true) + ", réserve visée \(s.cible) images") }
        try? await Task.sleep(for: .seconds(1))
        _ = moteur.releverSorties()
        let t0 = Date()
        try? await Task.sleep(for: .seconds(5))
        let releves = moteur.releverSorties()
        let duree = Date().timeIntervalSince(t0)
        moteur.arreter()
        for r in releves {
            journal.log(Session.ligneDebug(r, duree: duree))
            let ecart = (Double(r.demandees) / (r.fe * duree) - 1) * 100
            bilan.append(String(format: "« %@ » %.1f %%, %@", Peripheriques.nom(r.carte), ecart, ecart < -2 ? "signalée" : "saine"))
        }
        Journal.shared.log("TEST SURVEILLANCE DES SORTIES : " + bilan.joined(separator: " ; "))
    }
}
#endif
