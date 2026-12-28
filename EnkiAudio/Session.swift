//
//  Session.swift
//  Eko
//
//  La session : le graphe de modules, son enregistrement sur disque, le
//  moteur qui le fait tourner, et les mesures pour l'interface.
//

import CoreAudio
import CoreGraphics
import AppKit
import Foundation
import Observation
import Synchronization
import AVFoundation

/// Ce que l'animation d'un module affiche, relevé 20 fois par seconde.
struct EtatVisuel: Equatable {
    static let longueurHistorique = 48
    var g: Float = 0
    var d: Float = 0
    var crete: Float = 0
    var tenue = 0
    var historique: [Float] = []
    var reductionDB: Float = 0
    var secondesEnregistrees: Double = 0
    /// Aiguilles du VU-mètre, en VU (-20 à +3).
    var vuG: Float = -40
    var vuD: Float = -40
    /// Crête de chaque rond d'entrée (mixeur, sélecteur, ducking).
    var entrees: [Float] = []
    /// Time Shift : retard sur le direct, en secondes, et pause.
    var retard: Float = 0
    var enPause = false
    /// Anti-clics : clics réparés depuis le démarrage.
    var clics = 0
    /// Transcription : le texte reconnu jusqu'ici.
    var texte = ""
    /// Diffusion : état et débit mesuré, en kbit/s.
    var diffusion: EtatDiffusion = .arret
    var kbps: Double = 0
    var octets = 0
    /// Témoin de saturation : allumé au premier échantillon à 0 dBFS, il
    /// reste allumé jusqu'à un clic dessus (comme dans Audio Hijack).
    var sature = false
    /// Enregistreur : taille du fichier et place libre sur le disque.
    var octetsFichier: Int64 = 0
    var placeLibre: Int64 = 0
    /// Enregistreur : arrêté par une limite ou un silence, et fichiers écrits.
    var termine = false
    var fichiers = 0
    /// Loudness (13/11) : instantanée, court terme, intégrée, en LUFS.
    var lufs: (Float, Float, Float)? { get { lufsM.map { ($0, lufsS, lufsI) } } set { lufsM = newValue?.0; lufsS = newValue?.1 ?? -120; lufsI = newValue?.2 ?? -120 } }
    var lufsM: Float?
    var lufsS: Float = -120
    var lufsI: Float = -120
    var porteOuverte = false
    /// Niveau qui arrive à la porte (dB), pour la jauge avec le seuil.
    var porteNiveauDB: Float = -120
    /// Table de sons : un bit par son en cours.
    var sonsEnLecture: UInt32 = 0
}

nonisolated struct Carte: Identifiable, Equatable, Sendable {
    let id: AudioDeviceID
    let uid: String
    let nom: String
}

extension Session {
    /// Les choix d'un menu de carte : d'abord « celle de macOS », qui suit
    /// le réglage du système, puis chaque carte.
    func choixCartes(sortie: Bool) -> [Carte] {
        let liste = sortie ? cartesSortie : cartesEntree
        let actuelle = Peripheriques.resoudre(Peripheriques.uidSysteme, sortie: sortie).map(Peripheriques.nom) ?? "?"
        // Les micros et haut-parleurs du Mac sont marqués « intégré » : un
        // micro intégré capte aussi le clavier et les ventilateurs.
        let marquees = liste.map { c in
            Self.integree(c.id) ? Carte(id: c.id, uid: c.uid, nom: c.nom + " · " + L("built-in", "intégré")) : c
        }
        return [Carte(id: 0, uid: Peripheriques.uidSysteme, nom: L("macOS device", "Carte de macOS") + " (\(actuelle))")] + marquees
    }
}

@Observable
final class Session {
    static let shared = Session()

    private let journal = Journal.shared
    private let moteur = Moteur()
    /// Graphe tel qu'il tourne : un changement qui ne touche pas le son
    /// (position d'un bloc) ne relance pas le moteur (30/10).
    @ObservationIgnored private var grapheDemarre: Graphe?
    private let defauts = UserDefaults.standard
    /// Un fichier JSON par profil, dans Application Support/Eko/Profils.
    private let dossierProfils: URL
    private var fichier: URL { dossierProfils.appending(path: profilActif + ".json") }

    // MARK: Graphe

    private(set) var graphe = Graphe()
    /// Modules sélectionnés : un par clic, plusieurs au lasso ou avec Maj.
    var selectionnes: Set<UUID> = []
    /// Bloc dont on veut modifier le titre (menu « Renommer… »).
    var demandeRenommage: UUID?
    /// Le module montré dans l'inspecteur : seulement quand il est seul.
    var selection: UUID? {
        get { selectionnes.count == 1 ? selectionnes.first : nil }
        set { selectionnes = newValue.map { [$0] } ?? [] }
    }

    // MARK: Cartes son disponibles

    private(set) var cartesEntree: [Carte] = []
    private(set) var cartesSortie: [Carte] = []
    private(set) var sortieMacNom = ""

    /// Pendant le routage, la sortie du Mac pointe vers la carte de la
    /// première source (BlackHole), puis revient à la carte d'avant.
    var basculerSortieMac: Bool { didSet { defauts.set(basculerSortieMac, forKey: "basculerSortieMac") } }

    // MARK: État

    private(set) var enMarche = false
    private(set) var debut: Date?
    private(set) var latenceMs: Double = 0
    /// Latence de l'écoute directe (ms), 0 sans elle.
    private(set) var latenceDirecteMs: Double = 0
    private(set) var frequence: Double = 0
    private(set) var tamponMs: Double = 0
    private(set) var coupures = 0
    private(set) var erreurs = 0
    private(set) var derniereErreur: String?
    /// Table de sons (13/11) : lance le son k (0 à 7), ou l'arrête s'il joue.
    /// Rend faux si la session est arrêtée ou le module absent du circuit.
    @discardableResult
    func jouerSon(_ id: UUID, _ k: Int) -> Bool {
        guard enMarche, let t = moteur.tableSons(id) else { return false }
        t.appuyer(k)
        return true
    }
    func arreterSons(_ id: UUID) { moteur.tableSons(id)?.toutArreter() }

    /// Remet la loudness intégrée d'un module à zéro (bouton de l'inspecteur).
    func remettreLoudness(_ id: UUID) { moteur.remettreLoudness(id) }

    /// Micro Bluetooth (14/11, point 2) : quand le micro des AirPods sert,
    /// macOS les passe du profil musique (stéréo, 48 kHz) au profil
    /// téléphone, un seul canal à 16 ou 24 kHz, pour l'écoute aussi. Un bloc
    /// Entrée sur une carte Bluetooth, ou une sortie Bluetooth déjà tombée à
    /// 24 kHz ou moins (une autre app, Discord souvent, a pris son micro),
    /// est signalé au journal et dans le bandeau, avec la solution.
    /// Annulation d'écho hybride : dernier état annoncé par bloc Entrée, et
    /// heure du dernier sifflement entendu.
    private var echoActif: [UUID: Bool] = [:]
    private var dernierSifflement: Date?
    private var tourEcho = 0

    /// Toutes les 200 ms : traitement actif si les haut-parleurs du Mac sont
    /// à 35 % ou plus (aucun larsen relevé sous 31 % le 14/11), ou si un
    /// sifflement est né il y a moins de 30 s ; en pause sous 30 % (5 points
    /// d'écart pour ne pas basculer sans cesse autour du seuil).
    private func ajusterEcho() {
        tourEcho += 1
        guard tourEcho % 4 == 0, moteur.annulationEcho else { return }
        for n in graphe.noeuds where n.type == .entree && n.reglages.annulationEcho {
            guard let v = moteur.moteurVoix(n.id) else { continue }
            let actif: Bool
            if !n.reglages.annulationAuto {
                actif = true
            } else if let hp = v.hautParleurs, let volume = VolumeCarte.lire(hp, sortie: true) {
                let recent = dernierSifflement.map { Date().timeIntervalSince($0) < 30 } ?? false
                let avant = echoActif[n.id] ?? false
                actif = recent || volume >= 0.35 || (avant && volume > 0.30)
            } else {
                // Pas de haut-parleurs du Mac par ce moteur (casque) : rien à effacer.
                actif = false
            }
            guard echoActif[n.id] != actif else { continue }
            echoActif[n.id] = actif
            v.enPause = !actif
            let volume = v.hautParleurs.flatMap { VolumeCarte.lire($0, sortie: true) }.map { String(format: "%.0f %%", $0 * 100) } ?? "?"
            journal.log("Annulation d'écho « \(n.nom) » : \(actif ? "active" : "en pause, voix brute") (volume des haut-parleurs \(volume)\(n.reglages.annulationAuto ? "" : ", réglée sur toujours"))")
        }
    }

    /// Gardes anti-larsen en marche, par bloc Sortie.
    private var gardes: [UUID: GardeLarsen] = [:]
    func gardeLarsen(_ id: UUID) -> GardeLarsen? { gardes[id] }
    func vst3(_ id: UUID) -> TraitementVST3? { moteur.vst3(id) }

    /// Une garde sur chaque sortie vers des haut-parleurs intégrés nourrie
    /// par un vrai micro (pas un casque : le casque ne repasse pas dans le
    /// micro).
    private func poserGardesLarsen() {
        // Pas de garde quand l'annulation d'écho tient déjà la boucle.
        for (id, s) in moteur.sortiesParBloc where s.antiLarsen != nil && s.voix == nil && Peripheriques.estIntegree(s.peripherique) {
            let nom = Peripheriques.nom(s.peripherique).lowercased()
            guard nom.contains("speaker") || nom.contains("haut-parleur") else { continue }
            gardes[id] = GardeLarsen(bloc: id, nom: graphe.noeud(id)?.nom ?? L("Output", "Sortie"), carte: s.peripherique, protection: s.protection)
        }
    }

    /// Micro et haut-parleurs du même Mac (14/11, larsens de 13 h 43 à
    /// 14 h 09) : dit au démarrage que le larsen guette, l'anti-larsen ne
    /// voit un sifflement qu'une fois né.
    private func avertirLarsenPossible() {
        for n in graphe.noeuds where n.type == .sortie {
            guard let s = Peripheriques.resoudre(n.reglages.peripheriqueUID, sortie: true), Peripheriques.estIntegree(s),
                  let src = graphe.sourceDe(n.id), src.type == .entree,
                  let m = Peripheriques.resoudre(src.reglages.peripheriqueUID, sortie: false), Peripheriques.estIntegree(m) else { continue }
            let nom = Peripheriques.nom(s).lowercased()
            guard nom.contains("speaker") || nom.contains("haut-parleur") else { continue }
            guard !src.reglages.annulationEcho else { continue }
            let texte = L("The Mac's microphone plays into its own speakers: feedback can start if you raise the volume. Turn on “Echo cancellation” in the Audio input block, or use headphones.",
                          "Le micro du Mac joue dans ses propres haut-parleurs : un larsen peut naître si tu montes le volume. Allume « Annulation d'écho » dans le bloc Entrée audio, ou mets un casque.")
            journal.log("AVERTISSEMENT : " + texte)
            annoncer(texte)
            return
        }
    }

    private func verifierBluetooth() {
        for n in graphe.noeuds where n.type == .entree {
            guard let p = Peripheriques.resoudre(n.reglages.peripheriqueUID, sortie: false), Peripheriques.estBluetooth(p) else { continue }
            let micro = Peripheriques.microIntegre().map { Peripheriques.nom($0) } ?? L("the Mac's microphone", "le micro du Mac")
            let texte = L("“\(Peripheriques.nom(p))” as a microphone switches it to phone quality (\(Int(Peripheriques.frequence(p))) Hz, mono) for listening too. Take “\(micro)” in the Audio input block and keep it as an output: it stays in stereo.",
                          "« \(Peripheriques.nom(p)) » en micro le passe en qualité téléphone (\(Int(Peripheriques.frequence(p))) Hz, mono), pour l'écoute aussi. Prends « \(micro) » dans le bloc Entrée audio et garde-le en sortie : il reste en stéréo.")
            journal.log("AVERTISSEMENT : " + texte)
            signaler(texte)
            return
        }
        for n in graphe.noeuds where n.type == .sortie {
            guard let p = Peripheriques.resoudre(n.reglages.peripheriqueUID, sortie: true), Peripheriques.estBluetooth(p) else { continue }
            let fe = Peripheriques.frequence(p)
            // 24 kHz : le plus haut des profils téléphone (mSBC 16 kHz,
            // AAC-ELD 24 kHz) ; le profil musique est à 44,1 ou 48 kHz.
            guard fe > 0, fe <= 24_000 else { continue }
            let texte = L("“\(Peripheriques.nom(p))” is in phone quality (\(Int(fe)) Hz): another app is using its microphone (Discord, FaceTime…). Choose the Mac's microphone in that app to get stereo back.",
                          "« \(Peripheriques.nom(p)) » est en qualité téléphone (\(Int(fe)) Hz) : une autre app utilise son micro (Discord, FaceTime…). Choisis le micro du Mac dans cette app pour retrouver la stéréo.")
            journal.log("AVERTISSEMENT : " + texte)
            signaler(texte)
            return
        }
    }

    /// Porte de bruit en apprentissage du silence (son id), pour l'inspecteur.
    private(set) var porteEnApprentissage: UUID?

    /// 3 s de silence écoutées, puis le seuil posé 6 dB au-dessus de la plus
    /// forte crête de 10 ms entendue : le fond de la pièce reste dehors, la
    /// voix (en général 20 à 30 dB plus haut) passe.
    func apprendreSilence(_ id: UUID) {
        guard enMarche, let p = moteur.porte(id), let fe = moteur.frequence(id), porteEnApprentissage == nil else { return }
        porteEnApprentissage = id
        p.apprendre(secondes: 3, fe: fe)
        Task {
            // 3 s d'écoute et 0,5 s de marge pour le dernier tampon.
            try? await Task.sleep(for: .seconds(3.5))
            porteEnApprentissage = nil
            guard let fort = p.silenceAppris.withLock({ $0 }) else {
                journal.log("Porte de bruit : silence non appris (aucun son reçu en 3 s)")
                return
            }
            // Bornes du curseur : -80 à 0 dB ; au-delà de -20, la voix
            // ne passerait plus, le silence était trop bruyant pour une porte.
            let seuil = min(-20, max(-80, (Double(fort) + 6).rounded()))
            modifier(id) { $0.porteSeuilDB = seuil }
            journal.log(String(format: "Porte de bruit : silence appris, crête la plus forte %.1f dB, seuil posé à %.0f dB", fort, seuil)
                        + (Double(fort) + 6 > -20 ? " (borné : le silence était trop fort, mets Voix nette avant la porte)" : ""))
        }
    }

    /// Message montré dans le bandeau par un outil hors session (capture
    /// rapide, 3/11), sans toucher au reste de l'état.
    func signaler(_ texte: String) { derniereErreur = texte }
    /// Message d'information de la barre d'état (profil changé par une
    /// carte branchée), effacé au bout de 8 s.
    private(set) var annonce: String?
    private(set) var niveaux: [UUID: Float] = [:]
    /// Données en direct de chaque module pour ses animations.
    private(set) var visuels: [UUID: EtatVisuel] = [:]
    /// Modules réellement dans le circuit pendant la marche.
    private(set) var actifs: Set<UUID> = []
    private(set) var picGauche: Float = 0
    private(set) var picDroit: Float = 0

    private var sortieMacAvant: AudioDeviceID?
    private var minuteurMesures: Timer?
    private var minuteurVumetres: Timer?
    private var secondes = 0
    private var cumul = MesuresMoteur()

    private init() {
        let support = NomApp.support
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        dossierProfils = support.appending(path: "Profils", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossierProfils, withIntermediateDirectories: true)
        // Eko devient une app audio seule (24/11) : les blocs vidéo des
        // profils ne se relisent plus et disparaîtraient au prochain
        // enregistrement. Une copie des profils d'avant est gardée une fois.
        let copieAvant = support.appending(path: "Profils avant audio seul", directoryHint: .isDirectory)
        if !FileManager.default.fileExists(atPath: copieAvant.path) {
            try? FileManager.default.copyItem(at: dossierProfils, to: copieAvant)
        }
        // Avant les profils, une seule session.json : elle devient le premier profil.
        let ancienne = support.appending(path: "session.json")
        if Self.lireProfils(dossierProfils).isEmpty, FileManager.default.fileExists(atPath: ancienne.path) {
            try? FileManager.default.moveItem(at: ancienne, to: dossierProfils.appending(path: L("Main", "Principal") + ".json"))
        }
        let existants = Self.lireProfils(dossierProfils)
        let memorise = defauts.string(forKey: "profilActif")
        let actif = memorise.flatMap { existants.contains($0) ? $0 : nil } ?? existants.first ?? L("Main", "Principal")
        profilActif = actif
        profils = existants.isEmpty ? [actif] : existants
        basculerSortieMac = defauts.object(forKey: "basculerSortieMac") as? Bool ?? true

        rafraichirCartes()
        retablirSortieOubliee()
        if let data = try? Data(contentsOf: fichier), let g = try? JSONDecoder().decode(Graphe.self, from: data) {
            graphe = g
            journal.log("Profil « \(profilActif) » chargé : \(g.noeuds.count) modules, \(g.liaisons.count) liaisons")
        } else {
            graphe = grapheDeDepart()
            enregistrer()
            journal.log("Nouvelle session : carte son → volume → carte son")
        }
        // Une fois : la session créée avant le canevas défilable avait sa
        // sortie hors de la zone visible (x = 640 pour 514 points de large).
        if !defauts.bool(forKey: "rangementInitialFait") {
            graphe.ranger()
            enregistrer()
            defauts.set(true, forKey: "rangementInitialFait")
            journal.log("Session rangée automatiquement (une seule fois)")
        }
        selection = graphe.noeuds.first?.id
        ecouterSysteme()
        VolumeTouches.shared.appliquer = { [weak self] g in self?.appliquerVolumeTouches(g) }
        VolumeTouches.shared.rafraichir()
        // Réveils des 8 prochains jours, relus par le service s'il est
        // installé. Après l'initialisation : la liste lit Session.shared.
        Task { @MainActor in ReveilMac.ecrireListe() }
        journal.log("Eko démarré. Sortie du Mac \"\(sortieMacNom)\"")
        journal.log("Écrans : \(Self.etatEcrans())")
    }

    // MARK: Profils

    /// Noms des profils, dans l'ordre alphabétique.
    private(set) var profils: [String] = []
    private(set) var profilActif: String { didSet { defauts.set(profilActif, forKey: "profilActif") } }
    /// Compte les chargements de profil : le canevas recadre la vue à chaque fois.
    private(set) var chargements = 0

    private static func lireProfils(_ dossier: URL) -> [String] {
        let fichiers = (try? FileManager.default.contentsOfDirectory(at: dossier, includingPropertiesForKeys: nil)) ?? []
        return fichiers.filter { $0.pathExtension == "json" }.map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Nom utilisable comme nom de fichier, et pas encore pris.
    func nomLibre(_ souhaite: String) -> String {
        var base = souhaite.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = L("Profile", "Profil") }
        var nom = base, k = 2
        while profils.contains(where: { $0.caseInsensitiveCompare(nom) == .orderedSame }) { nom = "\(base) \(k)"; k += 1 }
        return nom
    }

    // MARK: Profil choisi par la carte branchée (demande d'Emm, 29/10)

    /// Cartes de sortie réelles vues au dernier relevé ; nil avant le premier
    /// (les cartes déjà là au lancement ne déclenchent rien).
    private var sortiesVues: Set<String>?
    /// Profil d'avant le branchement, rendu quand la carte repart.
    private var profilAvantCarte: String?
    /// Profils du plus récent au plus ancien, pour choisir entre plusieurs.
    private(set) var profilsRecents: [String] {
        get { defauts.stringArray(forKey: "profilsRecents") ?? [] }
        set { defauts.set(Array(newValue.prefix(50)), forKey: "profilsRecents") }
    }

    // MARK: Profils épinglés dans le panneau de la barre des menus (29/10)

    /// Épinglés par l'utilisateur, dans l'ordre d'épinglage ; seuls ceux
    /// qui existent encore (un profil renommé ou supprimé en sort).
    private(set) var profilsEpingles: [String] = UserDefaults.standard.stringArray(forKey: "profilsEpingles") ?? [] {
        didSet { defauts.set(profilsEpingles, forKey: "profilsEpingles") }
    }

    func epingler(_ nom: String, _ oui: Bool) {
        if oui { if !profilsEpingles.contains(nom) { profilsEpingles.append(nom) } }
        else { profilsEpingles.removeAll { $0 == nom } }
    }

    /// Ce que montre le panneau : le profil de la fenêtre, ceux qui tournent
    /// en arrière-plan, puis les épinglés. Sans épinglé, les derniers ouverts,
    /// 4 lignes en tout : le panneau reste court même avec 10 profils.
    var profilsDuPanneau: [String] {
        Self.profilsDuPanneau(actif: profilActif, arrierePlan: enArrierePlan.keys.sorted(), epingles: profilsEpingles,
                              recents: profilsRecents, profils: profils)
    }

    /// Pure, pour le banc.
    nonisolated static func profilsDuPanneau(actif: String, arrierePlan: [String], epingles tous: [String],
                                             recents: [String], profils: [String]) -> [String] {
        var l = [actif] + arrierePlan
        let epingles = tous.filter { profils.contains($0) }
        let suite = epingles.isEmpty ? recents.filter { profils.contains($0) } : epingles
        for n in suite where !l.contains(n) { l.append(n) }
        return epingles.isEmpty ? Array(l.prefix(max(4, 1 + arrierePlan.count))) : l
    }

    /// Cartes de sortie qu'utilise un profil, réglées explicitement : ni
    /// « suit macOS », ni carte virtuelle (Eko, BlackHole).
    private func cartesDuProfil(_ nom: String) -> Set<String> {
        let g: Graphe?
        if nom == profilActif { g = graphe }
        else { g = (try? Data(contentsOf: dossierProfils.appending(path: nom + ".json"))).flatMap { try? JSONDecoder().decode(Graphe.self, from: $0) } }
        return Set((g?.noeuds ?? []).filter { $0.type == .sortie }.map(\.reglages.peripheriqueUID)
            .filter { !$0.isEmpty && $0 != Peripheriques.uidSysteme && $0 != Pilote.uid })
    }

    /// Après chaque changement de cartes. Vrai si le profil a changé (la
    /// session a alors déjà été relancée par choisirProfil).
    private func suivreCartes() -> Bool {
        let presentes = Set(cartesSortie.filter { !Peripheriques.estVirtuelle($0.id) }.map(\.uid))
        defer { sortiesVues = presentes }
        guard let avant = sortiesVues, Preferences.shared.profilParCarte else { return false }
        #if DEBUG
        // Les tests du lancement ouvrent et ferment des cartes : pas de bascule.
        if TestAudio.materielEnCours { return false }
        #endif
        let arrivees = presentes.subtracting(avant), parties = avant.subtracting(presentes)
        // Branchée : le profil qui l'utilise, le plus récent s'il y en a plusieurs.
        for uid in arrivees.sorted() {
            let parProfil = Dictionary(uniqueKeysWithValues: profils.map { ($0, cartesDuProfil($0)) })
            let candidats = profils.filter { parProfil[$0]?.contains(uid) == true }
            guard let choisi = Self.profilPourCarte(uid, cartesParProfil: parProfil, recents: profilsRecents) else { continue }
            let carte = Peripheriques.nomVu(uid) ?? uid
            if choisi != profilActif {
                if profilAvantCarte == nil { profilAvantCarte = profilActif }
                journal.log("Carte branchée « \(carte) » : profil « \(choisi) »" + (candidats.count > 1 ? " (le plus récent de \(candidats.count))" : ""))
                annoncer(L("“\(carte)” plugged in: profile “\(choisi)”", "« \(carte) » branchée : profil « \(choisi) »"))
                choisirProfil(choisi)
                if Preferences.shared.demarrerAuBranchement && !enMarche && !demarrageEnCours { demarrer() }
                return true
            }
            if Preferences.shared.demarrerAuBranchement && !enMarche && !demarrageEnCours {
                journal.log("Carte branchée « \(carte) » : profil « \(choisi) » démarré (Auto)")
                annoncer(L("“\(carte)” plugged in: started", "« \(carte) » branchée : démarré"))
                demarrer()
                return true
            }
        }
        // Débranchée : retour au profil d'avant, si la carte était celle
        // du profil ouvert par le branchement.
        if let retour = profilAvantCarte, !parties.isEmpty, !cartesDuProfil(profilActif).isDisjoint(with: parties),
           profils.contains(retour), retour != profilActif {
            let carte = parties.compactMap { Peripheriques.nomVu($0) }.first ?? L("A device", "Une carte")
            profilAvantCarte = nil
            journal.log("Carte débranchée « \(carte) » : retour au profil « \(retour) »")
            annoncer(L("“\(carte)” unplugged: back to “\(retour)”", "« \(carte) » débranchée : retour à « \(retour) »"))
            choisirProfil(retour)
            return true
        }
        return false
    }

    /// Le profil à ouvrir pour une carte branchée : parmi ceux qui
    /// l'utilisent, le plus récemment choisi, sinon le premier par ordre
    /// alphabétique. Pure, pour le banc.
    nonisolated static func profilPourCarte(_ uid: String, cartesParProfil: [String: Set<String>], recents: [String]) -> String? {
        let candidats = cartesParProfil.filter { $0.value.contains(uid) }.map(\.key)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return candidats.min { (recents.firstIndex(of: $0) ?? .max) < (recents.firstIndex(of: $1) ?? .max) }
    }

    private func annoncer(_ texte: String) {
        annonce = texte
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.annonce == texte { self?.annonce = nil }
        }
    }

    /// Passe à un autre profil. Le son continue s'il tournait : on arrête,
    /// on charge, on relance avec le nouveau graphe.
    func choisirProfil(_ nom: String) {
        guard nom != profilActif, profils.contains(nom) else { return }
        profilsRecents = [nom] + profilsRecents.filter { $0 != nom }
        enregistrerMaintenant()
        // Un profil qui tournait en arrière-plan passe au premier plan, en
        // marche : on l'arrête là-bas, il repart ici avec la fenêtre.
        let reprendre = enArrierePlan[nom] != nil
        if reprendre { arreterArrierePlan(nom) }
        let tournait = enMarche || reprendre
        if tournait { arreter() }
        profilActif = nom
        charger()
        journal.log("Profil « \(nom) » chargé : \(graphe.noeuds.count) modules, \(graphe.liaisons.count) liaisons")
        if tournait { demarrer() }
    }

    /// Nouveau profil : la session de départ (entrée, volume, sortie).
    func nouveauProfil(_ souhaite: String, modele: ModeleSession? = nil) {
        let nom = nomLibre(souhaite)
        enregistrerMaintenant()
        let tournait = enMarche
        if tournait { arreter() }
        profils = (profils + [nom]).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        profilActif = nom
        graphe = modele.map { Graphe.modele($0) } ?? grapheDeDepart()
        graphe.ranger()
        selectionnes = []
        enregistrerMaintenant()
        chargements += 1
        journal.log("Profil « \(nom) » créé" + (modele.map { " depuis le modèle « \($0.rawValue) »" } ?? ""))
        if tournait { demarrer() }
    }

    /// Copie du profil en cours sous un nouveau nom, qui devient le profil actif.
    func dupliquerProfil() {
        let nom = nomLibre(profilActif + " " + L("copy", "copie"))
        enregistrerMaintenant()
        profils = (profils + [nom]).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        profilActif = nom
        enregistrerMaintenant()
        journal.log("Profil « \(nom) » créé par copie")
    }

    func renommerProfil(_ souhaite: String) {
        let ancien = profilActif
        arreterArrierePlan(ancien)
        guard souhaite.trimmingCharacters(in: .whitespaces) != ancien else { return }
        let nom = nomLibre(souhaite)
        enregistrerMaintenant()
        let de = fichier
        let vers = dossierProfils.appending(path: nom + ".json")
        do {
            try FileManager.default.moveItem(at: de, to: vers)
            profils = profils.map { $0 == ancien ? nom : $0 }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            profilActif = nom
            journal.log("Profil « \(ancien) » renommé en « \(nom) »")
        } catch {
            journal.log("ERREUR : profil non renommé, \(error.localizedDescription)")
        }
    }

    // MARK: Profils en arrière-plan

    /// Profils qui tournent en même temps que celui de la fenêtre, chacun
    /// avec son propre moteur (son seulement, sans la vidéo).
    private(set) var enArrierePlan: [String: Moteur] = [:]

    func demarrerArrierePlan(_ nom: String) {
        guard nom != profilActif, enArrierePlan[nom] == nil, profils.contains(nom) else { return }
        let url = dossierProfils.appending(path: nom + ".json")
        guard let d = try? Data(contentsOf: url), let g = try? JSONDecoder().decode(Graphe.self, from: d) else {
            journal.log("ERREUR : profil « \(nom) » illisible, pas de démarrage en arrière-plan"); return
        }
        // Une copie de profil garde les identifiants de ses modules : deux
        // moteurs se disputeraient le même plugin, la même clé au trousseau.
        let ids = Set(g.noeuds.map(\.id))
        let autres = [(profilActif, Set(graphe.noeuds.map(\.id)))] + enArrierePlan.compactMap { n, _ in
            (try? Data(contentsOf: dossierProfils.appending(path: n + ".json"))).flatMap { try? JSONDecoder().decode(Graphe.self, from: $0) }.map { (n, Set($0.noeuds.map(\.id))) }
        }
        if let (autre, _) = autres.first(where: { !$0.1.isDisjoint(with: ids) }) {
            messageArrierePlan = L("“\(nom)” is a copy of “\(autre)”: they share modules and can't run at the same time.",
                                   "« \(nom) » est une copie de « \(autre) » : ils partagent des modules et ne peuvent pas tourner en même temps.")
            journal.log("Profil « \(nom) » non démarré en arrière-plan : modules communs avec « \(autre) »")
            return
        }
        let m = Moteur()
        m.prefixeFichiers = nom
        m.latence = Preferences.shared.latence
        do {
            let texte = try m.demarrer(g, dossierEnregistrements: Preferences.shared.dossierAudio)
            enArrierePlan[nom] = m
            messageArrierePlan = nil
            journal.log("Profil « \(nom) » démarré en arrière-plan : \(texte)")
        } catch {
            m.arreter()
            messageArrierePlan = L("“\(nom)” didn't start: \(error.localizedDescription)", "« \(nom) » n'a pas démarré : \(error.localizedDescription)")
            journal.log("ERREUR : profil « \(nom) » non démarré en arrière-plan : \(error.localizedDescription)")
        }
    }

    func arreterArrierePlan(_ nom: String) {
        guard let m = enArrierePlan.removeValue(forKey: nom) else { return }
        let enregistreurs = m.enregistreurs
        m.arreter()
        for f in enregistreurs.flatMap(\.fichiers) where FileManager.default.fileExists(atPath: f.path) {
            Scripts.declencher(.enregistrement, fichier: f)
        }
        journal.log("Profil « \(nom) » arrêté (arrière-plan)")
    }

    func arreterTousArrierePlan() { for n in Array(enArrierePlan.keys) { arreterArrierePlan(n) } }

    // MARK: Liste des profils (28/10)

    enum EtatProfil { case arrete, fenetre, arrierePlan }

    func etat(_ nom: String) -> EtatProfil {
        if nom == profilActif { return enMarche ? .fenetre : .arrete }
        return enArrierePlan[nom] != nil ? .arrierePlan : .arrete
    }

    /// Crêtes gauche et droite de ce qui sort du profil, 0 à l'arrêt.
    func niveauProfil(_ nom: String) -> (Float, Float) {
        if nom == profilActif { return enMarche ? moteur.niveauSortant() : (0, 0) }
        return enArrierePlan[nom]?.niveauSortant() ?? (0, 0)
    }

    /// Crêtes gauche et droite à la sortie d'un bloc du profil de la fenêtre.
    func niveauBloc(_ id: UUID) -> (Float, Float) { enMarche ? moteur.niveau(id) : (0, 0) }

    /// Lecture ou arrêt depuis la liste : le profil de la fenêtre démarre
    /// comme avec le bouton Démarrer, les autres tournent en arrière-plan.
    func basculer(_ nom: String) {
        if nom == profilActif { basculer(); return }
        if enArrierePlan[nom] != nil { arreterArrierePlan(nom) } else { demarrerArrierePlan(nom) }
    }

    /// Nombre de modules d'un profil, lu sur le disque pour les autres.
    func nombreModules(_ nom: String) -> Int {
        if nom == profilActif { return graphe.noeuds.count }
        let url = dossierProfils.appending(path: nom + ".json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Graphe.self, from: $0) }?.noeuds.count ?? 0
    }

    func effacerMessageArrierePlan() { messageArrierePlan = nil }

    /// Dernier refus de démarrage en arrière-plan, affiché dans le menu.
    private(set) var messageArrierePlan: String?

    /// Extension d'un profil exporté : du JSON, lisible et partageable.
    static let extensionProfil = "enkiprofil"

    /// Écrit le profil en cours dans un fichier, pour le partager. Les clés
    /// de stream restent au trousseau : elles ne partent jamais avec.
    @discardableResult
    func exporterProfil(vers url: URL) -> Bool {
        enregistrerMaintenant()
        do {
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try e.encode(graphe).write(to: url, options: .atomic)
            journal.log("Profil « \(profilActif) » exporté : \(url.lastPathComponent)")
            return true
        } catch {
            journal.log("ERREUR : profil non exporté, \(error.localizedDescription)")
            return false
        }
    }

    /// Lit un profil exporté : il devient un nouveau profil, nommé d'après le
    /// fichier, et le profil actif.
    @discardableResult
    func importerProfil(depuis url: URL) -> Bool {
        guard let d = try? Data(contentsOf: url), let g = try? JSONDecoder().decode(Graphe.self, from: d) else {
            journal.log("ERREUR : « \(url.lastPathComponent) » n'est pas un profil Eko lisible")
            return false
        }
        let nom = nomLibre(url.deletingPathExtension().lastPathComponent)
        do {
            try d.write(to: dossierProfils.appending(path: nom + ".json"), options: .atomic)
        } catch {
            journal.log("ERREUR : profil non importé, \(error.localizedDescription)")
            return false
        }
        profils = (profils + [nom]).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        journal.log("Profil « \(nom) » importé : \(g.noeuds.count) modules, \(g.liaisons.count) liaisons")
        choisirProfil(nom)
        return true
    }

    /// Supprime le profil en cours (jamais le dernier) et passe au suivant.
    func supprimerProfil() {
        guard profils.count > 1 else { return }
        let nom = profilActif
        let suivant = profils.first { $0 != nom }!
        let tournait = enMarche
        if tournait { arreter() }
        sauvegarde?.cancel()
        try? FileManager.default.removeItem(at: fichier)
        profils.removeAll { $0 == nom }
        profilActif = suivant
        charger()
        journal.log("Profil « \(nom) » supprimé, profil « \(suivant) » chargé")
        if tournait { demarrer() }
    }

    /// Latence avec laquelle la session en cours a démarré.
    private(set) var latenceReglee: Latence = .equilibree
    /// Un fichier audio ou vidéo est en cours d'écriture.
    var enregistreEnCours: Bool { enMarche && !moteur.enregistreurs.isEmpty }

    enum CommandeTimeShift { case pause, reculer, avancer, direct }

    /// Commandes du Time Shift, prises en compte au tampon suivant.
    func timeShift(_ id: UUID, _ c: CommandeTimeShift) {
        guard let t = moteur.timeShift(id) else { return }
        // 10 s par appui, comme les touches de retour des lecteurs vidéo.
        let dix = Int(10 * t.fe)
        switch c {
        case .pause: _ = t.pause.exchange(!t.pause.load(ordering: .relaxed), ordering: .relaxed)
        case .reculer: _ = t.saut.add(dix, ordering: .relaxed)
        case .avancer: _ = t.saut.add(-dix, ordering: .relaxed)
        case .direct: t.auDirect.store(true, ordering: .relaxed); t.pause.store(false, ordering: .relaxed)
        }
    }

    /// Automatismes d'un profil : celui en cours depuis la mémoire, les
    /// autres depuis leur fichier.
    func automatismes(de profil: String) -> Automatismes {
        if profil == profilActif { return graphe.automatismes }
        let url = dossierProfils.appending(path: profil + ".json")
        guard let d = try? Data(contentsOf: url), let g = try? JSONDecoder().decode(Graphe.self, from: d) else { return Automatismes() }
        return g.automatismes
    }

    /// Fréquence de la session : la session repart si elle tournait.
    func changerFrequence(_ f: Double) {
        guard graphe.frequence != f else { return }
        graphe.frequence = f
        enregistrer()
        journal.log("Fréquence de la session : " + (f > 0 ? "\(Int(f)) Hz" : "celle des cartes"))
        if enMarche { arreter(); demarrer() }
    }

    func modifierAutomatismes(_ changement: (inout Automatismes) -> Void) {
        changement(&graphe.automatismes)
        enregistrer()
        AgentLancement.mettreAJour()
    }

    /// Garde l'état d'un plugin (fenêtre de son interface fermée), sans
    /// redémarrer le moteur : le plugin en marche a déjà ces réglages.
    func retenirEtatAU(_ id: UUID) {
        guard let i = graphe.noeuds.firstIndex(where: { $0.id == id }), let e = HoteAU.shared.etat(id) else { return }
        graphe.noeuds[i].reglages.auEtat = e
        enregistrer()
    }

    private func charger() {
        // Les plugins du profil quitté sont libérés ; ceux du nouveau seront
        // chargés avec leur état enregistré.
        for id in HoteAU.shared.ids { HoteAU.shared.liberer(id) }
        if let data = try? Data(contentsOf: fichier), let g = try? JSONDecoder().decode(Graphe.self, from: data) {
            graphe = g
        } else {
            graphe = grapheDeDepart()
            journal.log("ERREUR : profil « \(profilActif) » illisible, session de départ à la place")
        }
        selectionnes = []
        chargements += 1
    }

    private func grapheDeDepart() -> Graphe {
        let bh = carteVirtuelle ?? cartesEntree.first?.uid ?? ""
        let mac = Peripheriques.uid(Peripheriques.sortieParDefaut())
        let sortie = cartesSortie.first { $0.uid == mac && $0.uid != bh }?.uid
            ?? cartesSortie.first { $0.uid != bh }?.uid ?? ""
        return .parDefaut(source: bh, sortie: sortie)
    }

    private var sauvegarde: Task<Void, Never>?

    /// Sauvegarde différée de 300 ms : un curseur qu'on fait glisser modifie
    /// les réglages jusqu'à 60 fois par seconde, on n'écrit qu'une fois à la fin.
    private func enregistrer() {
        sauvegarde?.cancel()
        sauvegarde = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.enregistrerMaintenant()
        }
    }

    func enregistrerMaintenant() {
        sauvegarde?.cancel()
        // L'état des plugins vit dans leurs instances : on le relève avant d'écrire.
        for id in HoteAU.shared.ids {
            if let i = graphe.noeuds.firstIndex(where: { $0.id == id }), let e = HoteAU.shared.etat(id) {
                graphe.noeuds[i].reglages.auEtat = e
            }
        }
        let encodeur = JSONEncoder()
        encodeur.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try encodeur.encode(graphe).write(to: fichier) }
        catch { journal.log("ERREUR : session non enregistrée, \(error.localizedDescription)") }
    }

    // MARK: Édition du graphe

    /// Module neuf avec ses réglages de départ, sans l'ajouter : sert aussi
    /// à dessiner l'aperçu qu'on glisse, identique au bloc qui sera posé.
    func nouveauNoeud(_ type: TypeModule, x: Double, y: Double, au: IdentiteAU? = nil) -> Noeud {
        var n = Noeud(type: type, x: x, y: y)
        n.reglages.au = au
        // Une entrée neuve n'a pas de carte : on la choisit (29/10). Avant,
        // elle prenait la carte virtuelle d'office, et lisait Eko
        // sans qu'on l'ait demandé. Profils neufs et modèles gardent la leur.
        if type == .entree { n.reglages.peripheriqueUID = "" }
        // Une sortie neuve suit la carte de macOS, comme dans Audio Hijack 4.
        if type == .sortie { n.reglages.peripheriqueUID = Peripheriques.uidSysteme }
        return n
    }

    @discardableResult
    func ajouter(_ type: TypeModule, x: Double, y: Double, au: IdentiteAU? = nil) -> UUID {
        let n = nouveauNoeud(type, x: x, y: y, au: au)
        graphe.noeuds.append(n)
        selection = n.id
        enregistrer()
        ModulesRecents.noter(type)
        journal.log("Module ajouté : \(type.nom) (\(type.categorie.rawValue))")
        return n.id
    }

    /// Module posé depuis la recherche du canevas (29/10), branché d'un
    /// coup : un seul enregistrement, un seul redémarrage du moteur.
    @discardableResult
    func inserer(_ type: TypeModule, au: IdentiteAU?, demande d: DemandeInsertion) -> UUID {
        let c = d.centre(pour: type)
        let id = ajouter(type, x: c.x, y: c.y, au: au)
        let (amont, aval) = graphe.brancher(id, demande: d)
        if amont, let de = d.depuis, let a = graphe.noeud(de) { SuitesModules.noter(a.type, type) }
        if aval, let v = d.vers, let b = graphe.noeud(v) { SuitesModules.noter(type, b.type) }
        if amont || aval {
            enregistrer()
            topologieModifiee()
        }
        journal.log("Posé depuis la recherche du canevas : \(type == .audioUnit ? au?.nom ?? type.nom : type.nom)\(amont ? ", branché après" : "")\(aval ? ", branché avant" : "")")
        return id
    }

    func deplacer(_ id: UUID, x: Double, y: Double) {
        guard let i = graphe.noeuds.firstIndex(where: { $0.id == id }) else { return }
        graphe.noeuds[i].x = x
        graphe.noeuds[i].y = y
    }

    func finDeplacement() { enregistrer() }

    /// Copie des modules à la même place, avec leurs réglages et les câbles
    /// qui les relient entre eux (pas ceux qui vont vers les autres). Les
    /// copies deviennent la sélection. Rend l'ancien identifiant → le nouveau.
    /// Sert au glisser avec ⌥ (demande du 26/10, 7 h 44).
    @discardableResult
    func dupliquer(_ ids: Set<UUID>) -> [UUID: UUID] {
        let nouveaux = graphe.dupliquer(ids)
        selectionnes = Set(nouveaux.values)
        enregistrer()
        journal.log("Modules dupliqués : \(nouveaux.count), câbles internes copiés : \(graphe.liaisons.filter { nouveaux.values.contains($0.de) }.count)")
        topologieModifiee()
        return nouveaux
    }

    /// Agrandit un bloc sur le canevas sans toucher au moteur : seule
    /// l'image du bloc change. Enregistré au lâcher.
    func redimensionner(_ id: UUID, echelle: Double, x: Double, y: Double, fin: Bool) {
        guard let i = graphe.noeuds.firstIndex(where: { $0.id == id }) else { return }
        graphe.noeuds[i].reglages.echelleBloc = echelle
        graphe.noeuds[i].x = x
        graphe.noeuds[i].y = y
        if fin { enregistrer() }
    }

    /// Taille libre d'un bloc (Transcription), même principe que redimensionner.
    func redimensionnerLibre(_ id: UUID, largeur: Double, hauteur: Double, x: Double, y: Double, fin: Bool) {
        guard let i = graphe.noeuds.firstIndex(where: { $0.id == id }) else { return }
        graphe.noeuds[i].reglages.largeurBloc = largeur
        graphe.noeuds[i].reglages.hauteurBloc = hauteur
        if largeur == 0 && hauteur == 0 { graphe.noeuds[i].reglages.echelleBloc = 1 }
        graphe.noeuds[i].x = x
        graphe.noeuds[i].y = y
        if fin { enregistrer() }
    }

    /// Supprime d'un coup tous les modules sélectionnés.
    func supprimerSelection() {
        for id in selectionnes { supprimer(id) }
        selectionnes = []
    }

    func ranger() {
        graphe.ranger()
        enregistrer()
        journal.log("Modules rangés")
    }

    func relier(_ de: UUID, _ vers: UUID, entree: Int = 0) {
        guard graphe.relier(de, vers, entree: entree) else {
            journal.log("Liaison refusée : \(graphe.noeud(de)?.nom ?? "?") → \(graphe.noeud(vers)?.nom ?? "?")")
            return
        }
        enregistrer()
        journal.log("Liaison : \(graphe.noeud(de)?.nom ?? "?") → \(graphe.noeud(vers)?.nom ?? "?")")
        topologieModifiee()
    }

    /// Supprime des liaisons (coupe au trait sur le canevas).
    func supprimerLiaisons(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        graphe.liaisons.removeAll { ids.contains($0.id) }
        enregistrer()
        journal.log("\(ids.count) liaison\(ids.count > 1 ? "s" : "") coupée\(ids.count > 1 ? "s" : "")")
        topologieModifiee()
    }

    /// Retire le câble d'un rond d'entrée, ou de tous si `rond` est nil.
    func retirerEntree(_ id: UUID, rond: Int? = nil) {
        graphe.liaisons.removeAll { $0.vers == id && (rond == nil || $0.entree == rond) }
        enregistrer()
        topologieModifiee()
    }

    func supprimer(_ id: UUID) {
        let nom = graphe.noeud(id)?.nom ?? "?"
        HoteAU.shared.liberer(id)
        graphe.supprimer(id)
        selectionnes.remove(id)
        enregistrer()
        journal.log("Module supprimé : \(nom)")
        topologieModifiee()
    }

    /// Modifie les réglages d'un module ; appliqué tout de suite si le son passe.
    func modifier(_ id: UUID, _ changement: (inout Reglages) -> Void) {
        guard let i = graphe.noeuds.firstIndex(where: { $0.id == id }) else { return }
        saturees.remove(id)
        let avant = graphe.noeuds[i].reglages
        changement(&graphe.noeuds[i].reglages)
        enregistrer()
        // Retard changé (à la main ou par la mesure) : gardé pour cette
        // combinaison de cartes, remis quand elle revient.
        if avant.retardMs != graphe.noeuds[i].reglages.retardMs {
            SynchroSorties.shared.memoriser(graphe.noeuds)
        }
        if avant.peripheriqueUID != graphe.noeuds[i].reglages.peripheriqueUID
            || avant.paireSortie != graphe.noeuds[i].reglages.paireSortie {
            topologieModifiee()   // nouvelle carte ou autres canaux : il faut reconstruire
        } else {
            moteur.appliquer(graphe.noeuds[i])
            // Avancer une sortie retarde les autres (29/10) : toutes recalées.
            if avant.retardMs != graphe.noeuds[i].reglages.retardMs { moteur.reglerRetards(graphe.noeuds) }
        }
    }

    /// Pendant le routage, une modification des liaisons relance le moteur.
    /// `forcerSon` : le canevas n'a pas changé mais le Mac oui (processus
    /// d'une app, carte suivie, sortie revenue) : le son doit repartir.
    /// Journal du 31/10 : sans lui, « processus audio passés de 3 à 3, prise
    /// reposée » était suivi de « la vidéo repart, le son continue », et la
    /// prise n'était jamais reposée (20 fois en 25 minutes).
    private func topologieModifiee(forcerSon: Bool = false) {
        guard enMarche else { return }
        // Rien n'a changé pour le son (un bloc déplacé) : le moteur continue.
        if !forcerSon, let avant = grapheDemarre, Self.partieSon(avant) == Self.partieSon(graphe) {
            grapheDemarre = graphe
            return
        }
        journal.log("Graphe modifié pendant le routage : redémarrage du moteur")
        arreter()
        demarrer()
    }

    /// Ce qui compte pour le son : les modules, avec leurs réglages, et les
    /// câbles qui partent d'eux.
    struct PartieSon: Equatable {
        let modules: [UUID: Reglages]
        let types: [UUID: TypeModule]
        let cables: Set<String>
    }

    static func partieSon(_ g: Graphe) -> PartieSon {
        let sons = g.noeuds
        let ids = Set(sons.map(\.id))
        return PartieSon(modules: Dictionary(uniqueKeysWithValues: sons.map { ($0.id, $0.reglages) }),
                         types: Dictionary(uniqueKeysWithValues: sons.map { ($0.id, $0.type) }),
                         cables: Set(g.liaisons.filter { ids.contains($0.de) }.map { "\($0.de)>\($0.vers)#\($0.entree)" }))
    }

    // MARK: Raccourcis pour le panneau de la barre des menus

    var premiereSource: Noeud? { graphe.noeuds.first { $0.type.categorie == .sources } }
    var premiereSortie: Noeud? { graphe.noeuds.first { $0.type == .sortie } }
    var nombreEffets: Int { graphe.noeuds.filter { $0.type.categorie == .effets || $0.type.categorie == .mesure }.count }

    // MARK: Aperçu de la session

    struct Probleme: Identifiable {
        let id = UUID()
        let texte: String
        let noeud: UUID?
    }

    /// Ce qui empêche la session de marcher comme prévu, recalculé à chaque
    /// affichage à partir du graphe et des cartes présentes.
    var problemes: [Probleme] {
        var p: [Probleme] = []
        if !piloteInstalle {
            p.append(Probleme(texte: L("The Eko driver is not installed", "Le pilote Eko n'est pas installé"), noeud: nil))
        }
        let sources = graphe.noeuds.filter { $0.type.categorie == .sources }
        if sources.isEmpty {
            p.append(Probleme(texte: L("No source on the canvas", "Aucune source sur le canevas"), noeud: nil))
        }
        for n in graphe.noeuds {
            if (n.type == .entree || n.type == .sortie), Peripheriques.resoudre(n.reglages.peripheriqueUID, sortie: n.type == .sortie) == nil {
                p.append(Probleme(texte: L("“\(n.nom)”: device missing", "« \(n.nom) » : carte absente"), noeud: n.id))
            }
            if n.type == .diffusion, n.reglages.diffHote.isEmpty {
                p.append(Probleme(texte: L("“Broadcast”: set the server", "« Diffusion » : règle le serveur"), noeud: n.id))
            } else if n.type == .application, n.reglages.appBundle.isEmpty {
                p.append(Probleme(texte: L("“Application”: choose an app", "« Application » : choisis une app"), noeud: n.id))
            } else if n.type.aUneEntree, graphe.entreeDe(n.id) == nil {
                p.append(Probleme(texte: L("“\(n.nom)” has no input", "« \(n.nom) » n'a pas d'entrée"), noeud: n.id))
            } else if n.type.categorie == .sources, graphe.enfants(n.id).isEmpty {
                p.append(Probleme(texte: L("“\(n.nom)” is not connected", "« \(n.nom) » n'est relié à rien"), noeud: n.id))
            }
        }
        let b = boucles
        for n in graphe.noeuds {
            guard let a = anomalie(n.id, boucles: b) else { continue }
            p.insert(Probleme(texte: a.boucle
                              ? L("“\(n.nom)” plays back into “\(b[n.id] ?? "")” (loop)", "« \(n.nom) » renvoie dans « \(b[n.id] ?? "") » (boucle)")
                              : L("“\(n.nom)” stayed at maximum: profile stopped", "« \(n.nom) » est restée au maximum : profil arrêté"), noeud: n.id), at: 0)
        }
        if !sources.isEmpty, !sources.contains(where: { atteintUneSortie($0.id) }) {
            p.append(Probleme(texte: L("No source reaches an output or a recorder", "Aucune source n'arrive à une sortie ou à un enregistreur"), noeud: nil))
        }
        return p
    }

    private func atteintUneSortie(_ id: UUID) -> Bool {
        guard let n = graphe.noeud(id) else { return false }
        if n.type.categorie == .sorties { return true }
        return graphe.enfants(id).contains { atteintUneSortie($0.id) }
    }

    /// Chemins du signal, source par source : (profondeur, module).
    var chemins: [[(profondeur: Int, noeud: Noeud)]] {
        graphe.noeuds.filter { $0.type.categorie == .sources }.map { source in
            var lignes: [(Int, Noeud)] = []
            func parcourir(_ n: Noeud, _ p: Int) {
                lignes.append((p, n))
                for e in graphe.enfants(n.id) { parcourir(e, p + 1) }
            }
            parcourir(source, 0)
            return lignes
        }
    }

    // MARK: Cartes

    /// Carte virtuelle préférée : celle d'Eko si son pilote est
    /// installé, sinon BlackHole.
    var carteVirtuelle: String? {
        cartesEntree.first { $0.uid == Pilote.uid }?.uid ?? cartesEntree.first { $0.nom.contains("BlackHole") }?.uid
    }

    private(set) var piloteInstalle = false
    /// Faux quand une version plus récente du pilote attend d'être installée.
    private(set) var piloteAJour = true
    private(set) var messagePilote: String?
    /// Disposition actuelle de la carte Eko ; nil avec un pilote qui
    /// ne sait pas en changer.
    private(set) var dispositionEnki: DispositionFilm?
    /// Cartes ajoutées dans le pilote (Eko Stream, Discord…) ; nil avec un
    /// pilote qui ne les connaît pas (installé avant le 14/11).
    private(set) var cartesVirtuelles: [CarteVirtuelle]?

    /// Ajoute une carte au premier emplacement libre. Nil si les 16 sont pris.
    @discardableResult
    func ajouterCarte(_ p: PropositionCarte) -> CarteVirtuelle? {
        guard var cartes = cartesVirtuelles else { return nil }
        let pris = Set(cartes.map(\.emplacement))
        guard let libre = (1...CarteVirtuelle.emplacementsMax).first(where: { !pris.contains($0) }) else { return nil }
        // Deux cartes du même nom se confondent dans les menus : « Eko Carte 2 ».
        let noms = Set(cartes.map(\.nom))
        var nom = p.nom, n = 2
        while noms.contains(nom) { nom = "\(p.nom) \(n)"; n += 1 }
        let c = CarteVirtuelle(emplacement: libre, canaux: p.canaux, nom: nom)
        cartes.append(c)
        envoyerCartes(cartes, "« \(nom) » ajoutée (\(c.canaux) canaux, emplacement \(libre))", attendue: c)
        return c
    }

    func retirerCarte(_ c: CarteVirtuelle) {
        guard var cartes = cartesVirtuelles else { return }
        cartes.removeAll { $0.emplacement == c.emplacement }
        envoyerCartes(cartes, "« \(c.nom) » retirée", attendue: nil)
    }

    func renommerCarte(_ c: CarteVirtuelle, _ nom: String) {
        let propre = CarteVirtuelle.nettoyer(nom)
        guard !propre.isEmpty, propre != c.nom, var cartes = cartesVirtuelles,
              let i = cartes.firstIndex(where: { $0.emplacement == c.emplacement }) else { return }
        cartes[i].nom = propre
        envoyerCartes(cartes, "« \(c.nom) » renommée « \(propre) »", attendue: cartes[i])
    }

    /// Envoie la liste au pilote, puis vérifie dans macOS, 0,8 s après, que
    /// la carte attendue est là sous son nom (ou absente après un retrait).
    private func envoyerCartes(_ cartes: [CarteVirtuelle], _ quoi: String, attendue: CarteVirtuelle?) {
        guard let carte = Peripheriques.trouver(uid: Pilote.uid) else { return }
        let s = Peripheriques.reglerCartesVirtuelles(carte, cartes)
        cartesVirtuelles = Peripheriques.cartesVirtuelles(carte)
        journal.log("Carte \(quoi) → \(s == noErr ? "OK" : "erreur \(s)")")
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            if let a = attendue {
                if let id = Peripheriques.trouver(uid: a.uid) {
                    journal.log("Carte « \(a.nom) » vue par macOS sous le nom « \(Peripheriques.nom(id)) », \(Peripheriques.canaux(id, sortie: true)) canaux")
                } else {
                    journal.log("Carte « \(a.nom) » absente de macOS 0,8 s après")
                }
            }
            rafraichirCartes()
        }
    }

    /// Disposition voulue, gardée d'un lancement à l'autre : le pilote
    /// revient au 7.1 quand le son de macOS redémarre.
    var dispositionVoulue: DispositionFilm {
        DispositionFilm(rawValue: defauts.string(forKey: "dispositionEnki") ?? "") ?? .d71
    }

    /// Change la disposition de la carte Eko. En marche, on arrête le
    /// temps que macOS recrée les canaux (environ 1 s), puis on repart.
    func choisirDisposition(_ d: DispositionFilm) {
        defauts.set(d.rawValue, forKey: "dispositionEnki")
        guard let carte = Peripheriques.trouver(uid: Pilote.uid) else { return }
        let relancer = enMarche
        if relancer { arreter() }
        let s = Peripheriques.choisirDisposition(carte, d)
        journal.log("Carte Eko : disposition \(d.rawValue) demandée → \(s == noErr ? "OK" : "erreur \(s)")")
        Task {
            try? await Task.sleep(for: .milliseconds(1200))
            dispositionEnki = Peripheriques.disposition(carte)
            journal.log("Carte Eko : disposition \(dispositionEnki?.rawValue ?? "?"), \(Peripheriques.canaux(carte, sortie: true)) canaux")
            if relancer { demarrer() }
        }
    }

    func installerPilote() {
        messagePilote = L("Installing…", "Installation…")
        let r = Pilote.installer()
        journal.log("Pilote : installation → \(r)")
        messagePilote = r == "OK" ? L("Driver installed", "Pilote installé") : r
        // coreaudiod redémarre : la carte apparaît au bout d'un instant.
        Task { try? await Task.sleep(for: .seconds(3)); rafraichirCartes()
               journal.log("Pilote : carte Eko \(Pilote.installe ? "présente" : "absente") après installation") }
    }

    func relancerServiceAudio() {
        if enMarche { arreter() }
        let r = Pilote.relancerServiceAudio()
        journal.log("Service audio de macOS relancé → \(r)")
        messagePilote = r == "OK" ? L("macOS audio restarted", "Son de macOS relancé") : r
        Task {
            try? await Task.sleep(for: .seconds(3))
            cartesEprouvees = []; cartesEnPanne = [:]
            rafraichirCartes()
        }
    }

    func desinstallerPilote() {
        if enMarche { arreter() }
        let r = Pilote.desinstaller()
        journal.log("Pilote : désinstallation → \(r)")
        messagePilote = r == "OK" ? L("Driver removed", "Pilote retiré") : r
        Task { try? await Task.sleep(for: .seconds(3)); rafraichirCartes() }
    }

    /// Les cartes de macOS, leurs noms et leurs sens, lus à côté du fil
    /// principal (audit du 17/11 : 200 à 507 ms de fenêtre figée à chaque
    /// changement de cartes, « LENTE : liste des cartes »).
    nonisolated struct ReleveCartes: Sendable {
        let entree: [Carte]
        let sortie: [Carte]
        /// La carte Eko, nil sans pilote.
        let enki: AudioDeviceID?
    }

    nonisolated static func releverCartes() -> ReleveCartes {
        let toutes = Peripheriques.tous().map { Carte(id: $0, uid: Peripheriques.uid($0), nom: Peripheriques.nom($0)) }
        return ReleveCartes(entree: toutes.filter { Peripheriques.canaux($0.id, sortie: false) > 0 },
                            sortie: toutes.filter { Peripheriques.canaux($0.id, sortie: true) > 0 },
                            enki: toutes.first { $0.uid == Pilote.uid }?.id)
    }

    func rafraichirCartes(releve: ReleveCartes? = nil) {
        if let releve {
            cartesEntree = releve.entree
            cartesSortie = releve.sortie
        } else {
            var r: ReleveCartes?
            chrono("cartes : noms et canaux") { r = Self.releverCartes() }
            cartesEntree = r?.entree ?? []
            cartesSortie = r?.sortie ?? []
        }
        sortieMacNom = Peripheriques.nom(Peripheriques.sortieParDefaut())
        var aJour = true
        chrono("pilote : version") {
            piloteInstalle = Pilote.installe
            aJour = Pilote.aJour ?? true
        }
        if aJour != piloteAJour {
            journal.log(aJour ? "Pilote : à jour" : "Pilote : une nouvelle version attend d'être installée (Réglages › Pilote › Mettre à jour)")
        }
        piloteAJour = aJour
        if let carte = Peripheriques.trouver(uid: Pilote.uid) {
            dispositionEnki = Peripheriques.disposition(carte)
            cartesVirtuelles = Peripheriques.cartesVirtuelles(carte)
            if let actuelle = dispositionEnki, actuelle != dispositionVoulue, !enMarche {
                Peripheriques.choisirDisposition(carte, dispositionVoulue)
                journal.log("Carte Eko : \(actuelle.rawValue) → \(dispositionVoulue.rawValue) (disposition gardée)")
                dispositionEnki = dispositionVoulue
            }
        } else { dispositionEnki = nil; cartesVirtuelles = nil }
        SynchroSorties.shared.restaurer(self)
    }

    /// Les sorties qui tournent, avec l'identifiant de leur bloc.
    var sortiesEnMarche: [(UUID, SortieExec)] { moteur.sortiesParBloc }

    private func ecouterSysteme() {
        for selecteur in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice] {
            var adresse = Peripheriques.adresseSysteme(selecteur)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &adresse, DispatchQueue.main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.changementSysteme() }
            }
        }
        var processus = Peripheriques.adresseSysteme(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &processus, DispatchQueue.main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.changementProcessus() }
        }
    }

    /// Une app captée ouvre un nouveau processus audio (Chrome en ouvre un
    /// par onglet qui joue) : la prise, posée au démarrage, ne le voit pas.
    /// On la repose sur la nouvelle liste.
    private func changementProcessus() {
        Pupitre.shared.processusChanges()
        ListeApps.shared.rafraichir()
        guard enMarche else { return }
        // Brave signale ses processus 2 ou 3 fois en 80 ms (journal du
        // 31/10) : on attend 300 ms que la liste soit stable, une seule
        // vérification pour toute la rafale.
        attenteProcessus?.cancel()
        attenteProcessus = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.verifierProcessus()
        }
    }

    @ObservationIgnored private var attenteProcessus: Task<Void, Never>?

    /// Les processus de chaque prise relus hors du fil principal (environ
    /// 50 ms par lecture, journal du 30/10), puis comparés à ceux captés.
    private func verifierProcessus() async {
        guard enMarche else { return }
        let apps = graphe.noeuds.filter { $0.type == .application && !$0.reglages.appBundle.isEmpty }
            .map { (id: $0.id, nom: $0.reglages.appNom, bundles: [$0.reglages.appBundle]) }
        let exclus = graphe.noeuds.filter { $0.type == .systeme && !$0.reglages.appsExclues.isEmpty }
            .map { (id: $0.id, nom: "Tout le Mac", bundles: $0.reglages.appsExclues) }
        let prises = apps + exclus
        guard !prises.isEmpty else { return }
        let lus = await Task.detached(priority: .utility) {
            prises.map { p in (p.id, Set(p.bundles.flatMap { Processus.pour(bundle: $0).map(\.objet) })) }
        }.value
        guard enMarche else { return }
        for (id, maintenant) in lus {
            guard let c = moteur.captures[id], c.objets != maintenant else { continue }
            let nom = prises.first { $0.id == id }?.nom ?? "?"
            journal.log("« \(nom) » : processus audio passés de \(c.objets.count) à \(maintenant.count), prise reposée")
            topologieModifiee(forcerSon: true)
            return
        }
    }

    /// Chronomètre une étape du fil principal (29/10 : 4 717 lenteurs de 0,5
    /// à 3,3 s la nuit du 28, profil arrêté, JMGO éteint) ; au-delà de 200 ms,
    /// le journal dit laquelle.
    private func chrono(_ nom: String, _ etape: () -> Void) {
        let t0 = Date()
        etape()
        let ms = Date().timeIntervalSince(t0) * 1000
        if ms > 200 { journal.log(String(format: "LENTE : %@ %.0f ms", nom, ms)) }
    }

    private var changementsRecents: [Date] = []

    /// Un relevé des cartes est déjà demandé : les changements suivants de la
    /// même rafale le rejoignent.
    private var releveEnAttente = false

    private func changementSysteme() {
        // Combien de fois par minute macOS signale un changement de cartes.
        let maintenant = Date()
        changementsRecents = changementsRecents.filter { maintenant.timeIntervalSince($0) < 60 } + [maintenant]
        if changementsRecents.count == 30 { journal.log("Cartes : 30 changements signalés par macOS en une minute") }
        guard !releveEnAttente else { return }
        releveEnAttente = true
        Task {
            // 80 ms : macOS signale souvent plusieurs changements d'un coup
            // (cartes agrégées du moteur de voix, carte ajoutée) ; un seul relevé.
            try? await Task.sleep(for: .milliseconds(80))
            let releve = await Task.detached(priority: .userInitiated) { Session.releverCartes() }.value
            releveEnAttente = false
            traiterChangementSysteme(releve)
        }
    }

    private func traiterChangementSysteme(_ releve: ReleveCartes) {
        chrono("touches de volume") { VolumeTouches.shared.rafraichir(enki: .some(releve.enki)) }
        // Une carte rebranchée ou réveillée doit être éprouvée de nouveau.
        if !enMarche { pannes = [:] }
        cartesEprouvees = []
        cartesSignalees = []
        cartesEnPanne = [:]
        chrono("liste des cartes") { rafraichirCartes(releve: releve) }
        // Carte branchée ou débranchée : profil qui l'utilise (29/10).
        if suivreCartes() { return }
        guard enMarche else { return }
        let blocs = graphe.noeuds.filter { $0.type == .entree || $0.type == .sortie }
        // Carte débranchée ou rebranchée pendant le routage (29/10) : la
        // session repart sans elle, ou la reprend. On n'arrête que pour ce qui
        // peut abîmer un haut-parleur (boucle, son resté au maximum).
        let absents = moteur.sortiesAbsentes.union(moteur.sourcesAbsentes)
        let manquants = Set(blocs.filter { Peripheriques.resoudre($0.reglages.peripheriqueUID, sortie: $0.type == .sortie) == nil }.map(\.id))
        if manquants != absents {
            let partis = manquants.subtracting(absents).compactMap { graphe.noeud($0)?.nom }
            let revenus = absents.subtracting(manquants).compactMap { graphe.noeud($0)?.nom }
            journal.log("Cartes pendant le routage : " + (partis.isEmpty ? "" : "débranchée(s) " + partis.map { "« \($0) »" }.joined(separator: ", ") + " ")
                + (revenus.isEmpty ? "" : "rebranchée(s) " + revenus.map { "« \($0) »" }.joined(separator: ", ") + " ") + ": la session repart")
            arreter()
            demarrer()
            return
        }
        // Un bloc qui suit macOS : si la carte du système a changé, on rouvre
        // la nouvelle (la bascule d'Eko vers sa carte virtuelle ne compte
        // pas, resoudre la remplace par la sortie d'avant).
        for n in blocs where n.reglages.peripheriqueUID == Peripheriques.uidSysteme {
            let voulue = Peripheriques.resoudre(Peripheriques.uidSysteme, sortie: n.type == .sortie)
            if let ouverte = moteur.cartesUtilisees[n.id], let voulue, ouverte != voulue {
                journal.log("« \(n.nom) » suit macOS : carte passée de \"\(Peripheriques.nom(ouverte))\" à \"\(Peripheriques.nom(voulue))\"")
                topologieModifiee(forcerSon: true)
                return
            }
        }
    }

    // MARK: Marche / arrêt

    /// Donne le gain des touches de volume aux sorties vers de vrais
    /// haut-parleurs : pas à celles qui vont dans la carte Eko.
    func appliquerVolumeTouches(_ g: Float) {
        let pilote = Peripheriques.trouver(uid: Pilote.uid)
        for s in moteur.sorties where s.peripherique != pilote {
            s.gainTouches.store(g.bitPattern, ordering: .relaxed)
        }
        if enMarche { verifierVolumes() }
    }

    /// Le son passe mais rien ne s'entend : volume du Mac (touches) en
    /// sourdine ou presque à zéro, ou carte en sourdine dans macOS (soir du
    /// 27/10). Le bandeau le dit, le journal aussi.
    func verifierVolumes() {
        var causes: [String] = []
        let v = VolumeTouches.shared
        if v.actif && (v.muet || v.scalaire < 0.1) {
            causes.append(v.muet ? L("the Mac volume is muted (volume keys)", "le volume du Mac est en sourdine (touches de volume)")
                                 : L("the Mac volume is at \(Int(v.scalaire * 100)) % (volume keys)", "le volume du Mac est à \(Int(v.scalaire * 100)) % (touches de volume)"))
        }
        let pilote = Peripheriques.trouver(uid: Pilote.uid)
        for s in moteur.sorties where s.peripherique != pilote {
            let nom = Peripheriques.nom(s.peripherique)
            if VolumeCarte.muet(s.peripherique) == true {
                causes.append(L("“\(nom)” is muted in macOS", "« \(nom) » est en sourdine dans macOS"))
            } else if let x = VolumeCarte.lire(s.peripherique, sortie: true), x < 0.05 {
                causes.append(L("“\(nom)” is at \(Int(x * 100)) % in macOS", "« \(nom) » est à \(Int(x * 100)) % dans macOS"))
            }
        }
        // Deux relevés de suite (5/11) : au démarrage de 9 h 33, « MacBook Pro
        // Speakers » lu à 1 %, puis 25 % cinq secondes après (et 2 % un
        // instant à 9 h 34, entre deux relevés à 31 %) : une app de dictée
        // baisse le volume du Mac le temps d'écouter. Lu une seule fois au
        // démarrage, le bandeau restait faux toute la session. Il est
        // maintenant relu toutes les 5 s, et ne s'affiche qu'au deuxième
        // relevé bas de suite ; il part dès que le volume remonte.
        if causes.isEmpty { relevesVolumeBas = 0 } else { relevesVolumeBas += 1 }
        let confirme = !causes.isEmpty && relevesVolumeBas >= 2
        if !causes.isEmpty && !confirme {
            journal.log("Volume bas relevé une fois, à revoir dans 5 s : " + causes.joined(separator: " ; "))
        }
        let texte = !confirme ? nil : L("You may hear nothing: ", "Tu risques de ne rien entendre : ") + causes.joined(separator: " ; ")
            + L(". The device volume is in the Output inspector.", ". Le volume de chaque carte est dans l'inspecteur du bloc Sortie.")
        if texte != avertissementVolume {
            avertissementVolume = texte
            if let texte { journal.log("ATTENTION : " + texte) }
            if texte != nil || derniereErreur?.hasPrefix(L("You may hear nothing", "Tu risques de ne rien entendre")) == true { derniereErreur = texte }
        }
    }
    @ObservationIgnored private var avertissementVolume: String?
    @ObservationIgnored private var relevesVolumeBas = 0

    func basculer() {
        if demarrageEnCours { return }
        enMarche ? arreter() : demarrer()
    }

    /// Vrai pendant l'essai des cartes de sortie, avant le vrai démarrage.
    private(set) var demarrageEnCours = false
    /// Cartes de sortie qui ont déjà démarré depuis le dernier changement
    /// de cartes : inutile de les éprouver à chaque redémarrage du moteur.
    @ObservationIgnored private var cartesEprouvees: Set<AudioDeviceID> = []
    /// Cartes qui ont refusé de démarrer, avec l'heure : pendant 2 min on ne
    /// les réessaie pas (chaque essai bloque 10 s), sauf changement de cartes.
    @ObservationIgnored private var cartesEnPanne: [AudioDeviceID: Date] = [:]

    /// Éprouve d'abord, hors du fil principal, chaque carte de sortie pas
    /// encore éprouvée (30 ms environ par carte qui marche), puis démarre.
    /// Une carte qui refuse est nommée et laissée de côté, les autres
    /// démarrent ; elle est réessayée toutes les 15 s (reessayerSorties).
    func demarrer() {
        guard !enMarche, !demarrageEnCours else { return }
        #if DEBUG
        // Version de développement : les tests automatiques du lancement
        // utilisent les mêmes cartes (voir TestAudio.materiel).
        // L'utilisateur passe avant les tests : les suivants sont sautés.
        TestAudio.utilisateurPrioritaire = true
        if TestAudio.materielEnCours {
            // Le test en cours a peut-être changé la sortie du Mac : on le
            // laisse finir et remettre les cartes, puis la session démarre
            // toute seule (TestAudio.materiel).
            TestAudio.demarrageDemande = true
            derniereErreur = L("Finishing an automatic test (development build): the session starts right after.",
                               "Fin d'un test automatique (version de développement) : la session démarre juste après.")
            journal.log("Démarrage demandé pendant un test matériel : il démarrera à la fin du test, les tests suivants sont sautés")
            return
        }
        #endif
        saturees = []
        if let (id, entree) = boucles.first {
            let nom = graphe.noeud(id)?.nom ?? L("Output", "Sortie")
            derniereErreur = L("Not started: “\(nom)” plays back into “\(entree)” (loop).", "Pas démarré : « \(nom) » renvoie dans « \(entree) » (boucle).")
            selection = id
            journal.log("Démarrage refusé : boucle, « \(nom) » renvoie dans « \(entree) »")
            return
        }
        let sorties = Set(graphe.noeuds.filter { $0.type == .sortie }
            .compactMap { Peripheriques.resoudre($0.reglages.peripheriqueUID, sortie: true) })
        // 120 s : assez pour ne pas rebloquer 10 s à chaque clic sur Démarrer.
        cartesEnPanne = cartesEnPanne.filter { Date().timeIntervalSince($0.value) < 120 }
        let connuesEnPanne = sorties.filter { cartesEnPanne[$0] != nil }
        let aEprouver = Array(sorties.subtracting(connuesEnPanne)).filter { !cartesEprouvees.contains($0) }
        guard !aEprouver.isEmpty else { demarrerMaintenant(sans: connuesEnPanne); return }
        demarrageEnCours = true
        derniereErreur = nil
        Task {
            let t0 = Date()
            let echecs = await DiagnosticAudio.eprouver(aEprouver)
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            demarrageEnCours = false
            for id in aEprouver where !echecs.contains(where: { $0.0 == id }) { cartesEprouvees.insert(id) }
            for (id, _) in echecs { cartesEnPanne[id] = Date() }
            if !echecs.isEmpty {
                journal.log("Écrans au moment du refus : \(Self.etatEcrans())")
                Task { journal.log(await DiagnosticAudio.releve()) }
            }
            journal.log("Cartes de sortie éprouvées : \(aEprouver.map { "« \(Peripheriques.nom($0)) »" }.joined(separator: ", ")) en \(ms) ms"
                        + (echecs.isEmpty ? "" : " ; en panne : " + echecs.map { "« \(Peripheriques.nom($0.0)) » \($0.1)" }.joined(separator: ", ")))
            demarrerMaintenant(sans: connuesEnPanne.union(echecs.map(\.0)))
        }
    }

    /// Démarre, en laissant de côté les sorties dont la carte est en panne :
    /// avant le 26/10, une seule sortie en panne empêchait toute la session.
    private func demarrerMaintenant(sans enPanne: Set<AudioDeviceID> = []) {
        derniereErreur = nil
        moteur.cartesEcartees = enPanne
        noterPannes(enPanne)
        // Casque branché, son envoyé aux haut-parleurs (14/11, 10 h 39) : la
        // sortie du Mac était « External Headphones », le bloc Sortie visait
        // « MacBook Pro Speakers », deux cartes distinctes sur un Mac à puce
        // Apple ; la voix partait dans les haut-parleurs, rien au casque.
        // Seulement avec un micro en entrée (s'écouter au casque) : 10 h 47,
        // le profil Azorpa, « Tout le Mac » vers les haut-parleurs et
        // l'écran, le déclenchait alors que c'était voulu.
        let macAvant = Peripheriques.sortieParDefaut()
        if Peripheriques.estIntegree(macAvant), graphe.noeuds.contains(where: { $0.type == .entree }) {
            let visees = graphe.noeuds.filter { $0.type == .sortie }
                .compactMap { Peripheriques.resoudre($0.reglages.peripheriqueUID, sortie: true) }
            if let hp = visees.first(where: { $0 != macAvant && Peripheriques.estIntegree($0) && !visees.contains(macAvant) }) {
                let texte = L("The Mac plays on “\(Peripheriques.nom(macAvant))” but the Audio output block sends to “\(Peripheriques.nom(hp))”: choose “\(Peripheriques.nom(macAvant))” in the block to hear it there.",
                              "Le Mac joue sur « \(Peripheriques.nom(macAvant)) » mais le bloc Sortie audio envoie vers « \(Peripheriques.nom(hp)) » : choisis « \(Peripheriques.nom(macAvant)) » dans le bloc pour l'entendre là.")
                journal.log("AVERTISSEMENT : " + texte)
                signaler(texte)
            }
        }
        verifierBluetooth()
        avertirLarsenPossible()
        // Seulement vers une carte virtuelle qui a une sortie (Eko,
        // BlackHole) : 14/11, 10 h 39, la sortie du Mac a été basculée sur
        // « MacBook Pro Microphone », un micro sans aucune sortie, et tout le
        // son du Mac est parti dans le vide pendant la session.
        if basculerSortieMac, let src = premiereSource, src.type == .entree,
           let carte = Peripheriques.resoudre(src.reglages.peripheriqueUID, sortie: false),
           Peripheriques.estVirtuelle(carte), Peripheriques.canaux(carte, sortie: true) > 0 {
            let actuelle = Peripheriques.sortieParDefaut()
            if actuelle != carte {
                sortieMacAvant = actuelle
                // Gardé sur disque : si l'app est tuée en marche, la sortie
                // du Mac resterait sur la carte virtuelle, sans aucun son
                // (arrivé le 25/10 à 11:59, arrêt forcé depuis Xcode).
                defauts.set(Peripheriques.uid(actuelle), forKey: "sortieMacAvant")
                let statut = Peripheriques.definirSortieParDefaut(carte)
                journal.log("Sortie du Mac : \"\(Peripheriques.nom(actuelle))\" → \"\(Peripheriques.nom(carte))\" (statut \(statut))")
            }
        }
        // Les cartes démarrent hors du fil principal (30/10 : 254 ms
        // d'interface figée à chaque Démarrer). Pendant ce temps, « Démarrage… »
        // reste affiché ; un Arrêter demandé entre-temps est fait à la fin.
        demarrageEnCours = true
        let grapheLance = graphe
        Task { await lancerMoteur(sans: enPanne, graphe: grapheLance) }
    }

    @ObservationIgnored private var arretDemande = false
    @ObservationIgnored private var activite: NSObjectProtocol?

    private func lancerMoteur(sans enPanne: Set<AudioDeviceID>, graphe grapheLance: Graphe) async {
        defer {
            demarrageEnCours = false
            if arretDemande { arretDemande = false; arreter() }
            else if enMarche && graphe != grapheLance {
                // Le canevas a changé pendant le démarrage : on le rattrape.
                topologieModifiee()
            }
        }
        do {
            let dossier = Preferences.shared.dossierAudio
            moteur.prefixeFichiers = profilActif
            moteur.latence = Preferences.shared.latence
            latenceReglee = moteur.latence
            // Durée du démarrage du moteur, sur le fil principal (29/10 :
            // LENTEUR de 0,51 s juste après un démarrage, cause à mesurer).
            let t0 = Date()
            let texte = try await moteur.demarrerHorsFil(grapheLance, dossierEnregistrements: dossier)
            let ms = Date().timeIntervalSince(t0) * 1000
            // Seule la part passée sur le fil principal fige l'interface.
            let surLeFil = ms - moteur.msHorsFil
            journal.log(String(format: "%@démarrage du moteur %.0f ms, dont %.0f ms sur le fil principal (", surLeFil > 50 ? "LENTE : " : "", ms, surLeFil)
                        + moteur.etapesDemarrage.joined(separator: ", ") + ")")
            journal.log("Routage démarré : \(texte)" + (enPanne.isEmpty ? "" : " ; sans " + enPanne.map { "« \(Peripheriques.nom($0)) »" }.joined(separator: ", ")))
            // Après le basculement de la sortie du Mac sur Eko (les
            // touches agissent alors), une fois les relevés posés.
            Task { try? await Task.sleep(for: .milliseconds(500)); verifierVolumes() }
            if let p = enPanne.first {
                let nom = Peripheriques.nom(p)
                derniereErreur = L("“\(nom)” isn't responding (macOS: 'stop'): the session runs without it. Settings › Audio Driver › Restart macOS audio can bring it back.",
                                   "« \(nom) » ne répond pas (macOS : 'stop') : la session tourne sans elle. Réglages › Pilote › Relancer le son de macOS peut la débloquer.")
            }
            // Le nom de la carte si on l'a déjà vue (« JMGO »), sinon celui du bloc.
            let ids = moteur.sortiesAbsentes.union(moteur.sourcesAbsentes)
            // Entrée sans carte choisie : dit comme tel, pas « débranchée ».
            if derniereErreur == nil, let n = ids.compactMap({ grapheLance.noeud($0) }).first(where: { $0.reglages.peripheriqueUID.isEmpty }) {
                derniereErreur = L("“\(n.nom)” has no device: the session runs without it.", "« \(n.nom) » n'a pas de carte : la session tourne sans elle.")
            }
            let absents = ids.compactMap { id in
                grapheLance.noeud(id).flatMap { $0.reglages.peripheriqueUID.isEmpty ? nil : (Peripheriques.nomVu($0.reglages.peripheriqueUID) ?? $0.nom) }
            }
            if derniereErreur == nil, let nom = absents.first {
                derniereErreur = absents.count == 1
                    ? L("“\(nom)” is unplugged (outlined in red): the session runs without it.", "« \(nom) » est débranchée (entourée de rouge) : la session tourne sans elle.")
                    : L("\(absents.count) modules are unplugged (outlined in red): the session runs without them.", "\(absents.count) modules sont débranchés (entourés de rouge) : la session tourne sans eux.")
                journal.log("Routage sans module débranché : " + absents.map { "« \($0) »" }.joined(separator: ", "))
            }
            Scripts.declencher(.demarrage)
            grapheDemarre = grapheLance
            // La fluidité se compte à partir du démarrage, pas des tests d'avant.
            _ = VeilleFilPrincipal.releverArrets()
        } catch {
            moteur.arreter()
            restaurerSortieMac()
            derniereErreur = "\(error)"
            journal.log("ERREUR au démarrage : \(error)")
            return
        }
        latenceMs = moteur.latenceMs
        latenceDirecteMs = moteur.latenceDirecteMs
        poserGardesLarsen()
        frequence = moteur.frequence
        actifs = moteur.idsActifs
        enMarche = true
        // Pas de sieste de l'app (App Nap) pendant une session : macOS
        // ralentit sinon ses minuteurs quand la fenêtre est cachée, et la nuit
        // du 30 au 31/10 le journal comptait 6 retards de plus de 50 ms par
        // tranche de 5 s, même sans aucun son. Audio Hijack fait de même.
        activite = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical],
                                                         reason: "Session audio Eko en cours")
        debut = .now
        coupures = 0; erreurs = 0; secondes = 0
        cumul = MesuresMoteur()
        _ = moteur.releverEtRemettre()
        _ = moteur.releverSorties()
        _ = moteur.releverSources()
        dernierReleveSorties = Date()
        for s in moteur.sorties { journal.log("DEBUG carte de sortie : " + Peripheriques.diagnostic(s.peripherique, sortie: true) + ", réserve visée \(s.cible) images") }
        // La sortie du Mac vient peut-être de passer sur Eko : les
        // touches de volume s'appliquent dès maintenant.
        VolumeTouches.shared.rafraichir()
        for s in moteur.sources { if let p = s.peripherique { journal.log("DEBUG carte d'entrée : " + Peripheriques.diagnostic(p, sortie: false)) } }
        // Minuteurs en mode « common » : en mode par défaut, ils s'arrêtaient
        // tant qu'un bouton de la souris restait enfoncé (suivi d'événements),
        // et toutes les animations se figeaient (vidéo du 25/10, 11:49 : forme
        // d'onde immobile de 1,1 à 1,9 s, de 2,8 à 5,9 s, etc.).
        let mesures = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.relever() }
        }
        // Vumètres 20 fois par seconde (50 ms) : fluide pour l'œil.
        let vumetres = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.vumetres() }
        }
        RunLoop.main.add(mesures, forMode: .common)
        RunLoop.main.add(vumetres, forMode: .common)
        minuteurMesures = mesures
        minuteurVumetres = vumetres
    }

    func arreter() {
        if demarrageEnCours { arretDemande = true; return }
        guard enMarche else { return }
        minuteurMesures?.invalidate(); minuteurMesures = nil
        minuteurVumetres?.invalidate(); minuteurVumetres = nil
        // Session arrêtée : plus rien à entendre, l'avertissement de volume part.
        relevesVolumeBas = 0
        filtresAnnonces = [:]; larsens = [:]; echoActif = [:]; dernierSifflement = nil
        for g in gardes.values { g.arreter() }
        gardes = [:]
        if avertissementVolume != nil {
            if derniereErreur == avertissementVolume { derniereErreur = nil }
            avertissementVolume = nil
        }
        protegees = []
        bouclees = []
        relever()
        // Tous les fichiers, découpés compris : leur liste est complète une
        // fois le moteur arrêté.
        grapheDemarre = nil
        let enregistreurs = moteur.enregistreurs
        moteur.arreter()
        let fichiers = enregistreurs.flatMap(\.fichiers)
        Scripts.declencher(.arret)
        // Une fois par fichier enregistré, le fichier en entrée (une fois fermé).
        for f in fichiers where FileManager.default.fileExists(atPath: f.path) {
            Scripts.declencher(.enregistrement, fichier: f)
        }
        restaurerSortieMac()
        enMarche = false
        if let a = activite { ProcessInfo.processInfo.endActivity(a); activite = nil }
        niveaux = [:]; visuels = [:]; actifs = []; picGauche = 0; picDroit = 0
        let duree = debut.map { Int(Date.now.timeIntervalSince($0)) } ?? 0
        journal.log("Routage arrêté après \(duree) s : coupures=\(coupures) erreurs=\(erreurs)")
        debut = nil
    }

    private func restaurerSortieMac() {
        guard let avant = sortieMacAvant else { return }
        sortieMacAvant = nil
        defauts.removeObject(forKey: "sortieMacAvant")
        let source = premiereSource.flatMap { Peripheriques.resoudre($0.reglages.peripheriqueUID, sortie: false) }
        guard Peripheriques.sortieParDefaut() == source else { return }
        let statut = Peripheriques.definirSortieParDefaut(avant)
        journal.log("Sortie du Mac rétablie : \"\(Peripheriques.nom(avant))\" (statut \(statut))")
    }

    /// Au lancement : si la sortie du Mac est restée sur la carte Eko
    /// (app tuée pendant le routage), plus rien n'est audible. On remet la
    /// sortie notée au démarrage, sinon la première vraie sortie.
    private func retablirSortieOubliee() {
        let notee = defauts.string(forKey: "sortieMacAvant")
        defauts.removeObject(forKey: "sortieMacAvant")
        let actuelle = Peripheriques.sortieParDefaut()
        guard Peripheriques.uid(actuelle) == Pilote.uid else { return }
        // Sans note : les haut-parleurs intégrés au Mac d'abord, puis la
        // première vraie sortie (pas une carte virtuelle).
        let vraies = cartesSortie.filter { $0.uid != Pilote.uid && !$0.nom.contains("BlackHole") }
        let cible = notee.flatMap { Peripheriques.trouver(uid: $0) }
            ?? (vraies.first { Self.integree($0.id) } ?? vraies.first)?.id
        guard let cible else { return }
        let statut = Peripheriques.definirSortieParDefaut(cible)
        sortieMacNom = Peripheriques.nom(cible)
        journal.log("Sortie du Mac restée sur Eko après un arrêt forcé : rétablie sur \"\(Peripheriques.nom(cible))\" (statut \(statut))")
    }

    /// Vrai pour une carte intégrée au Mac (haut-parleurs, prise casque).
    static func integree(_ id: AudioDeviceID) -> Bool {
        var adresse = Peripheriques.adresseSysteme(kAudioDevicePropertyTransportType)
        var type: UInt32 = 0
        var taille = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, &type) == noErr && type == kAudioDeviceTransportTypeBuiltIn
    }

    // MARK: Mesures

    /// Écrans branchés et leur état, pour comprendre un refus d'une carte
    /// d'écran (DisplayPort, HDMI) : « ARZOPA allumé, Écran intégré en veille ».
    static func etatEcrans() -> String {
        var n: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &n) == .success, n > 0 else { return "aucun écran" }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(n))
        CGGetOnlineDisplayList(n, &ids, &n)
        return ids.map { id in
            let nom = NSScreen.screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
            }?.localizedName ?? "écran \(id)"
            let etat = CGDisplayIsAsleep(id) != 0 ? "en veille" : (CGDisplayIsActive(id) != 0 ? "allumé" : "inactif")
            return "\(nom) \(etat)"
        }.joined(separator: ", ")
    }

    @ObservationIgnored private var essaiEnCours = false
    /// Cartes déjà passées par la réanimation pendant cette panne.
    @ObservationIgnored private var reanimees: Set<AudioDeviceID> = []

    /// Enregistreur : pause sans fermer le fichier, ou reprise.
    func basculerPauseEnregistreur(_ id: UUID) {
        guard let r = moteur.enregistreur(id) else { return }
        let pause = !r.enPause.load(ordering: .relaxed)
        r.enPause.store(pause, ordering: .relaxed)
        journal.log("Enregistreur : \(pause ? "en pause" : "reprise")")
    }

    /// Tous les enregistreurs du profil en cours : pause (true), reprise
    /// (false) ou bascule (nil). Renvoie le nombre d'enregistreurs touchés.
    @discardableResult
    func pauseEnregistreurs(_ pause: Bool?) -> Int {
        let ids = graphe.noeuds.filter { $0.type == .enregistreur }.map(\.id).filter { moteur.enregistreur($0) != nil }
        for id in ids {
            guard let r = moteur.enregistreur(id) else { continue }
            r.enPause.store(pause ?? !r.enPause.load(ordering: .relaxed), ordering: .relaxed)
        }
        if !ids.isEmpty { journal.log("Enregistreurs : \(pause == nil ? "pause basculée" : (pause! ? "en pause" : "reprise")) (\(ids.count))") }
        return ids.count
    }

    /// Enregistreurs du profil de la fenêtre qui tournent, et combien sont
    /// en pause : pour la Stream Deck (29/10).
    func etatEnregistreurs() -> (actifs: Int, enPause: Int) {
        let r = graphe.noeuds.filter { $0.type == .enregistreur }.compactMap { moteur.enregistreur($0.id) }
        return (r.count, r.filter { $0.enPause.load(ordering: .relaxed) }.count)
    }

    /// Tous les enregistreurs du profil en cours commencent un nouveau fichier.
    @discardableResult
    func couperEnregistreurs() -> Int {
        let ids = graphe.noeuds.filter { $0.type == .enregistreur }.map(\.id).filter { moteur.enregistreur($0) != nil }
        for id in ids { couperEnregistreur(id) }
        return ids.count
    }

    /// Une phrase sur l'état d'Eko, pour l'app Raccourcis.
    var resumeEtat: String {
        let fond = enArrierePlan.keys.sorted()
        return (enMarche ? L("Running", "En marche") : L("Stopped", "À l'arrêt")) + " · " + L("profile", "profil") + " « \(profilActif) »"
            + (fond.isEmpty ? "" : " · " + L("in background: ", "en arrière-plan : ") + fond.joined(separator: ", "))
    }

    /// Enregistreur : ferme le fichier en cours et en commence un autre.
    func couperEnregistreur(_ id: UUID) {
        guard let r = moteur.enregistreur(id) else { return }
        r.couper()
        journal.log("Enregistreur : nouveau fichier demandé (\(r.fichiers.count) jusqu'ici)")
    }

    /// Canaux reçus par la source d'un module (entrée ou Canaux 7.1) et leur
    /// crête, pendant la marche ; nil à l'arrêt.
    func niveauxCanaux(_ id: UUID) -> (nombre: Int, presents: UInt16, niveaux: [Float])? {
        guard enMarche, let cs = moteur.canauxDe[id] else { return nil }
        return (cs.nombreVu.load(ordering: .relaxed), cs.presentsVus.load(ordering: .relaxed), cs.niveaux.map(\.valeur))
    }

    /// Modules en panne (une sortie dont la carte ne répond pas) et la raison,
    /// pour le cadre rouge sur le canevas.
    private(set) var pannes: [UUID: String] = [:]

    /// Sorties coupées par la protection des haut-parleurs (son resté au
    /// maximum), relevées toutes les 50 ms avec les vumètres.
    private(set) var protegees: Set<UUID> = []
    /// Celles coupées parce qu'elles renvoient dans une entrée de la session.
    private(set) var bouclees: Set<UUID> = []

    // MARK: Anomalies qui arrêtent le profil (28/10, demande d'Emm à 16 h 15)
    //
    // Un profil qui a un défaut ne tourne pas à moitié : il ne démarre pas
    // (boucle certaine) ou s'arrête (son resté au maximum), et le module en
    // cause reste en rouge avec la raison jusqu'à ce qu'on le corrige.

    struct Anomalie: Equatable {
        let boucle: Bool
        let detail: String
    }

    /// Sorties qui ont arrêté le profil parce que leur son est resté au
    /// maximum. Effacé au prochain démarrage ou quand on touche au module.
    private(set) var saturees: Set<UUID> = []

    /// Boucles certaines : sortie → nom de l'entrée qui lit la même carte
    /// virtuelle. Recalculé sur le graphe, donc corrigé dès qu'on change de carte.
    var boucles: [UUID: String] { Self.boucles(graphe) }

    static func boucles(_ graphe: Graphe) -> [UUID: String] {
        var entrees: [AudioDeviceID: String] = [:]
        for n in graphe.noeuds where n.type == .entree {
            if let c = Peripheriques.resoudre(n.reglages.peripheriqueUID, sortie: false), Peripheriques.estVirtuelle(c) { entrees[c] = n.nom }
        }
        guard !entrees.isEmpty else { return [:] }
        var r: [UUID: String] = [:]
        for n in graphe.noeuds where n.type == .sortie {
            if let c = Peripheriques.resoudre(n.reglages.peripheriqueUID, sortie: true), let e = entrees[c] { r[n.id] = e }
        }
        return r
    }

    func anomalie(_ id: UUID, boucles b: [UUID: String]? = nil) -> Anomalie? {
        if let e = (b ?? boucles)[id] {
            let carte = graphe.noeud(id).flatMap { Peripheriques.resoudre($0.reglages.peripheriqueUID, sortie: true) }.map(Peripheriques.nom) ?? "?"
            return Anomalie(boucle: true, detail: L("This output plays into “\(carte)”, the device “\(e)” reads: its sound would come back in and rise until it saturates. Choose another device for one of the two.",
                                                    "Cette sortie joue dans « \(carte) », la carte que lit « \(e) » : son son y reviendrait et monterait jusqu'à saturer. Choisis une autre carte pour l'une des deux."))
        }
        if saturees.contains(id) {
            return Anomalie(boucle: false, detail: L("The sound stayed at maximum for half a second, so the profile was stopped. It's almost always a loop through another app (an output that comes back into an input). Fix it, then start again.",
                                                     "Le son est resté au maximum pendant une demi-seconde, le profil a donc été arrêté. C'est presque toujours une boucle par une autre app (une sortie qui revient dans une entrée). Corrige-la, puis redémarre."))
        }
        return nil
    }

    // MARK: Apprendre le bruit (28/10)

    /// 3 s de bruit seul : assez de trames (562 à 48 kHz) pour une moyenne
    /// stable, assez court pour se taire sans gêne.
    static let dureeApprentissage = 3.0
    /// Modules en train d'apprendre, avec l'heure de début (barre de progression).
    private(set) var apprentissages: [UUID: Date] = [:]

    func apprendreBruit(_ id: UUID) {
        guard enMarche, let d = moteur.denoise(id) else { return }
        d.apprendre(secondes: Self.dureeApprentissage, fe: moteur.feDe(id) ?? 48_000)
        apprentissages[id] = .now
        journal.log("Réduction de bruit : apprentissage de \(Int(Self.dureeApprentissage)) s commencé")
    }

    func oublierBruit(_ id: UUID) {
        modifier(id) { $0.denoiseProfil = []; $0.denoiseProfilFe = 0 }
        journal.log("Réduction de bruit : profil oublié, suivi automatique")
    }

    private func releverApprentissages() {
        for (id, _) in apprentissages {
            guard let d = moteur.denoise(id) else { apprentissages[id] = nil; continue }
            guard d.termine.load(ordering: .acquiring) else { continue }
            d.termine.store(false, ordering: .relaxed)
            let p = d.profil()
            let fe = moteur.feDe(id) ?? 48_000
            modifier(id) { $0.denoiseProfil = p; $0.denoiseProfilFe = fe }
            apprentissages[id] = nil
            // Niveau moyen du bruit appris, pour le journal.
            let moyenne = p.reduce(0, +) / Float(max(1, p.count))
            journal.log("Réduction de bruit : bruit appris (\(p.count) cases, niveau moyen \(String(format: "%.1f", 10 * log10(max(moyenne, 1e-20)))) dB)")
        }
    }

    /// Filtres anti-larsen déjà annoncés, par bloc Sortie.
    private var filtresAnnonces: [UUID: Int] = [:]

    private func releverProtection() {
        ajusterEcho()
        for (id, s) in moteur.sortiesParBloc {
            guard let a = s.antiLarsen else { continue }
            let n = a.poses.load(ordering: .relaxed)
            guard n > (filtresAnnonces[id] ?? 0) else { continue }
            filtresAnnonces[id] = n
            let f = Int(a.derniereFrequence.valeur.rounded())
            let nom = graphe.noeud(id)?.nom ?? L("Output", "Sortie")
            journal.log("Anti-larsen : « \(nom) », larsen naissant à \(f) Hz, filtre étroit posé (\(n) en tout), sortie baissée de 6 dB")
            // Le filtre seul n'a pas suffi le 14/11 (14 h 16, un second
            // larsen à 69 %) : la sortie baisse aussi de 6 dB tout de suite,
            // et la garde apprend le volume où le larsen est né.
            if s.protection.attenuation.valeur > 0.13 { s.protection.attenuation.valeur *= 0.5 }
            dernierSifflement = Date()
            gardes[id]?.apprendre()
            let texte = L("Feedback starting at \(f) Hz on “\(nom)”: removed by a narrow filter, your voice is untouched. Headphones avoid it entirely.",
                          "Larsen naissant à \(f) Hz sur « \(nom) » : retiré par un filtre étroit, ta voix n'est pas touchée. Un casque l'évite complètement.")
            derniereErreur = texte
            if n == 1 { Notifications.envoyer(titre: L("Feedback prevented", "Larsen évité"), texte: texte) }
        }
        let voulue = Preferences.shared.protectionHP
        var p = Set<UUID>(), b = Set<UUID>()
        for (id, s) in moteur.sortiesParBloc {
            if s.protection.active.load(ordering: .relaxed) != voulue { s.protection.active.store(voulue, ordering: .relaxed) }
            if s.protection.coupee.load(ordering: .acquiring) {
                p.insert(id)
                if s.protection.boucle.load(ordering: .relaxed) { b.insert(id) }
            }
        }
        if b != bouclees { bouclees = b }
        guard p != protegees else { return }
        let nouvelles = p.subtracting(protegees).subtracting(b)
        protegees = p
        guard let id = nouvelles.first else { return }
        let nom = graphe.noeud(id)?.nom ?? L("Output", "Sortie")
        if eviterLarsen(id, nom: nom) { return }
        // Le profil s'arrête : il ne tourne pas avec une sortie en défaut.
        journal.log("Protection des haut-parleurs : « \(nom) » restée au maximum pendant 0,5 s (boucle probable), profil arrêté")
        saturees.formUnion(nouvelles)
        selection = id
        arreter()
        derniereErreur = L("Stopped: “\(nom)” stayed at maximum (probable loop).", "Arrêté : « \(nom) » est restée au maximum (boucle probable).")
    }

    /// Larsen (14/11, 13 h 43 : micro du MacBook vers ses haut-parleurs,
    /// volume monté, profil arrêté) : quand la sortie est nourrie par un vrai
    /// micro, le son est baissé de 6 dB, coupé 1 s puis rendu, avec un
    /// avertissement, au lieu d'arrêter un stream. Au troisième larsen en
    /// 30 s, ou déjà à -18 dB, le profil s'arrête comme avant : une
    /// boucle qui revient malgré la baisse n'est pas un simple larsen.
    private var larsens: [UUID: [Date]] = [:]
    private func eviterLarsen(_ id: UUID, nom: String) -> Bool {
        guard let source = graphe.sourceDe(id), source.type == .entree,
              let micro = Peripheriques.resoudre(source.reglages.peripheriqueUID, sortie: false), !Peripheriques.estVirtuelle(micro),
              let sortie = moteur.sortiesParBloc.first(where: { $0.0 == id })?.1 else { return false }
        let maintenant = Date()
        let recents = (larsens[id] ?? []).filter { maintenant.timeIntervalSince($0) < 30 } + [maintenant]
        larsens[id] = recents
        let p = sortie.protection
        // 0,125 : -18 dB, trois baisses de 6 dB.
        guard recents.count < 3, p.attenuation.valeur > 0.13 else {
            journal.log("Larsen : « \(nom) » boucle encore après \(recents.count) baisse(s), profil arrêté")
            larsens[id] = nil
            return false
        }
        p.attenuation.valeur *= 0.5
        gardes[id]?.apprendre()
        let db = 20 * log10(Double(p.attenuation.valeur))
        journal.log(String(format: "Larsen : « %@ » (micro « %@ ») coupée 1 s puis rendue %.0f dB plus bas", nom, Peripheriques.nom(micro), db))
        let texte = L("Feedback: the microphone hears the speakers. “\(nom)” was lowered by \(Int(-db.rounded())) dB. Use headphones or lower the speakers.",
                      "Larsen : le micro entend les haut-parleurs. « \(nom) » a été baissée de \(Int(-db.rounded())) dB. Mets un casque ou baisse les haut-parleurs.")
        derniereErreur = texte
        Notifications.envoyer(titre: L("Feedback avoided", "Larsen évité"), texte: texte)
        // 1 s de silence : le larsen s'éteint dans la pièce, puis le son
        // revient en 200 ms au niveau baissé.
        Task {
            try? await Task.sleep(for: .seconds(1))
            p.retablir()
            protegees.remove(id)
        }
        return true
    }

    private func noterPannes(_ cartes: Set<AudioDeviceID>) {
        var p: [UUID: String] = [:]
        for n in graphe.noeuds where n.type == .sortie {
            if let c = Peripheriques.resoudre(n.reglages.peripheriqueUID, sortie: true), cartes.contains(c) {
                p[n.id] = L("“\(Peripheriques.nom(c))” isn't responding (macOS: 'stop'). Eko tries again every 15 s.",
                            "« \(Peripheriques.nom(c)) » ne répond pas (macOS : 'stop'). Eko réessaie toutes les 15 s.")
            }
        }
        pannes = p
    }

    /// Pendant la session, toutes les 15 s : une sortie laissée de côté
    /// répond-elle de nouveau ? Si oui, le moteur repart avec elle. 15 s : un
    /// essai raté bloque 10 s hors du fil principal, on ne les enchaîne pas.
    private func reessayerSorties() {
        guard enMarche, !essaiEnCours, !moteur.cartesEcartees.isEmpty, secondes % 15 == 0 else { return }
        essaiEnCours = true
        let cartes = Array(moteur.cartesEcartees)
        // Première fois pour cette panne : on tente de la débloquer comme le
        // ferait un choix dans Réglages Système ; ensuite, un simple essai.
        let aReanimer = cartes.filter { !reanimees.contains($0) }
        reanimees.formUnion(aReanimer)
        Task {
            let resultats = await Task.detached { () -> [(carte: AudioDeviceID, ok: Bool, compte: [String])] in
                cartes.map { c in
                    if aReanimer.contains(c) {
                        let r = ReveilCarte.reanimer(c)
                        return (c, r.ok, r.compte)
                    }
                    return (c, UniteSortie.essayer(c) == nil, [])
                }
            }.value
            for r in resultats where !r.compte.isEmpty {
                journal.log("Réanimation de « \(Peripheriques.nom(r.carte)) » : \(r.compte.joined(separator: ", ")) ; écrans : \(Self.etatEcrans())")
            }
            let repondent = resultats.filter(\.ok).map(\.carte)
            essaiEnCours = false
            guard enMarche, !repondent.isEmpty else { return }
            for c in repondent { cartesEnPanne[c] = nil; cartesEprouvees.insert(c); reanimees.remove(c) }
            journal.log("Sortie de nouveau disponible : \(repondent.map { "« \(Peripheriques.nom($0)) »" }.joined(separator: ", ")) ; le moteur repart avec elle")
            derniereErreur = nil
            topologieModifiee(forcerSon: true)
        }
    }

    private func relever() {
        // Durée de chaque partie (30/10, 14 h 29 : un arrêt de l'interface de
        // 65 à 85 ms toutes les 5 s, session audio seule, sans aperçu vidéo).
        var parts: [(String, Double)] = []
        var t = Date()
        func marque(_ nom: String) { parts.append((nom, Date().timeIntervalSince(t) * 1000)); t = Date() }
        defer {
            let total = parts.reduce(0) { $0 + $1.1 }
            if total > 25 {
                journal.log(String(format: "LENTE : relevé de la seconde %.0f ms (", total)
                            + parts.map { String(format: "%@ %.0f", $0.0, $0.1) }.joined(separator: ", ") + ")")
            }
        }
        reessayerSorties()
        marque("réessai")
        let m = moteur.releverEtRemettre()
        marque("moteur")
        coupures += m.coupures
        erreurs += m.erreurs + m.debordements
        tamponMs = frequence > 0 ? Double(m.tamponImages) / frequence * 1000 : 0
        cumul.coupures += m.coupures; cumul.rattrapages += m.rattrapages
        cumul.debordements += m.debordements; cumul.erreurs += m.erreurs
        cumul.imagesJouees += m.imagesJouees
        secondes += 1
        // Journal toutes les 5 s : 1440 lignes pour un film de deux heures.
        if secondes % 5 == 0 {
            journal.log("Routage 5 s : jouées=\(cumul.imagesJouees) tampon=\(m.tamponImages) coupures=\(cumul.coupures) "
                        + "rattrapages=\(cumul.rattrapages) débordements=\(cumul.debordements) erreurs=\(cumul.erreurs)")
            cumul = MesuresMoteur()
            marque("journal")
            surveillerSorties()
            marque("sorties")
            // Fluidité (30/10) : arrêts de l'interface.
            let (arrets, pire, petits) = VeilleFilPrincipal.releverArrets()
            if arrets > 0 || petits > 0 {
                journal.log(String(format: "FLUIDITÉ 5 s : %d arrêt(s) de l'interface de plus de 50 ms (pire %.0f ms), %d de plus de 25 ms",
                                   arrets, pire * 1000, petits))
            }
        }
    }

    /// Cartes déjà signalées pendant cette session, pour ne pas répéter
    /// l'avertissement toutes les 5 s.
    @ObservationIgnored private var cartesSignalees: Set<AudioDeviceID> = []
    /// Relevés de 5 s de suite où chaque sortie saute des cycles, ou n'en
    /// saute pas. Journal du 31/10 : un seul relevé à -11 % pour ARZOPA, juste
    /// après sa reconnexion (fil principal bloqué 0,81 s au même moment), puis
    /// plus rien pendant 40 minutes ; le bandeau, lui, est resté jusqu'au bout.
    @ObservationIgnored private var relevesMauvais: [AudioDeviceID: Int] = [:]
    @ObservationIgnored private var relevesBons: [AudioDeviceID: Int] = [:]
    @ObservationIgnored private var bandeauSaut: (carte: AudioDeviceID, texte: String)?
    /// Heure du dernier relevé des sorties : la fenêtre se mesure, le
    /// minuteur pouvant arriver en retard si le fil principal est occupé.
    @ObservationIgnored private var dernierReleveSorties = Date()

    /// Une sortie qui demande moins de 98 % du son produit saute des cycles :
    /// macOS ne l'alimente pas régulièrement, le son y est haché et Eko doit
    /// jeter le surplus. 2 % : bien au-delà de l'écart d'horloge entre deux
    /// cartes saines (MacBook : 0,02 à 0,08 % mesurés le 25/10).
    private func surveillerSorties() {
        let maintenant = Date()
        let duree = maintenant.timeIntervalSince(dernierReleveSorties)
        dernierReleveSorties = maintenant
        guard duree > 1 else { return }
        Task {
            let apps = await Task.detached(priority: .utility) { Processus.quiJoueOu() }.value
            journal.log("DEBUG apps qui jouent : " + apps)
        }
        // Chaque bloc Sortie : ce qu'il reçoit du bloc d'avant, et ses
        // réglages de haut-parleurs (soir du 27/10 : son reçu, rien d'envoyé).
        // Les compteurs sont relevés ici ; les noms des cartes et leur volume,
        // des appels à CoreAudio qui ont pris 313 ms le 2/11 à 15 h 42 (carte
        // HDMI qui vient de revenir), sont lus hors du fil principal.
        func db(_ v: Float) -> String { v > 0.000001 ? String(format: "%.1f dB", 20 * log10(v)) : "silence" }
        let blocs: [(debut: String, uid: String, fin: String)] = graphe.noeuds.filter { $0.type == .sortie && actifs.contains($0.id) }.map { n in
            let (g, d) = moteur.niveau(n.id)
            let r = n.reglages
            let cotes = (0..<2).map { k in (k == 0 ? "gauche " : "droite ") + (r.hpActifs[k] ? "allumé \(Int(r.hpGains[k] * 100)) %" : "ÉTEINT") }
            return ("DEBUG bloc Sortie « \(n.nom) » vers « ", r.peripheriqueUID,
                    " » : reçu G \(db(g)) D \(db(d)) ; source \(r.sourceHP.nom), " + cotes.joined(separator: ", ") + String(format: ", retard %.0f ms", r.retardMs))
        }
        for n in graphe.noeuds where n.type == .porte && actifs.contains(n.id) {
            if let r = moteur.porte(n.id)?.relever() {
                journal.log(String(format: "DEBUG porte « %@ » : seuil %.0f dB, crêtes de 10 ms de %.1f dB (fond) à %.1f dB, ouverte %.0f %% du temps",
                                   n.nom, n.reglages.porteSeuilDB, r.fondDB, r.hautDB, r.ouverte))
            }
        }
        for l in moteur.lignesDebutSources() { journal.log(l) }
        let sources = moteur.releverSources()
        let sorties = moteur.releverSorties()
        Task {
            let (lignes, noms) = await Task.detached(priority: .utility) { () -> ([String], [AudioDeviceID: String]) in
                var lignes: [String] = []
                for b in blocs {
                    lignes.append(b.debut + (Peripheriques.nomReglage(b.uid, sortie: true) ?? "?") + b.fin)
                }
                for s in sources where s.fe > 0 {
                    lignes.append(String(format: "DEBUG source « %@ » : %d images reçues en %.2f s (%+.2f %% de %.0f Hz), crête reçue %@",
                                         Peripheriques.nom(s.carte), s.recues, duree, (Double(s.recues) / (s.fe * duree) - 1) * 100, s.fe,
                                         s.crete > 0.000001 ? String(format: "%.1f dB", 20 * log10(s.crete)) : "silence"))
                }
                var noms: [AudioDeviceID: String] = [:]
                for s in sorties where s.fe > 0 {
                    lignes.append(Session.ligneDebug(s, duree: duree))
                    noms[s.carte] = Peripheriques.nom(s.carte)
                }
                return (lignes, noms)
            }.value
            for l in lignes { journal.log(l) }
            evaluerSauts(sorties, noms: noms, duree: duree)
            if enMarche { verifierVolumes() }
        }
    }

    /// Bandeau des sorties qui sautent des cycles, d'après les relevés.
    private func evaluerSauts(_ sorties: [ReleveSortie], noms: [AudioDeviceID: String], duree dureeSession: Double) {
        for s in sorties where s.fe > 0 {
            // Durée propre à la sortie (2/11) : celle de la session pouvait
            // être décalée de 313 ms des compteurs, d'où -6,8 % à tort.
            let duree = s.duree > 0 ? s.duree : dureeSession
            let attendu = s.fe * duree
            let ecart = (Double(s.demandees) / attendu - 1) * 100
            guard ecart < -2 else {
                relevesMauvais[s.carte] = 0
                relevesBons[s.carte, default: 0] += 1
                // Trois relevés sains de suite (15 s) : le bandeau s'en va.
                if let b = bandeauSaut, b.carte == s.carte, relevesBons[s.carte, default: 0] >= 3 {
                    if derniereErreur == b.texte { derniereErreur = nil }
                    bandeauSaut = nil
                    cartesSignalees.remove(s.carte)
                    journal.log("La sortie « \(noms[s.carte] ?? "?") » ne saute plus de cycles depuis 15 s : avertissement retiré")
                }
                continue
            }
            relevesBons[s.carte] = 0
            relevesMauvais[s.carte, default: 0] += 1
            let nom = noms[s.carte] ?? "?"
            journal.log(String(format: "ATTENTION : la sortie « %@ » a demandé %d images en %.2f s sur %.0f (%.1f %%) : elle saute des cycles, le son y est haché", nom, s.demandees, duree, attendu, ecart))
            // Deux relevés de suite (10 s) : un saut isolé, au branchement ou
            // au réveil d'une carte, ne mérite pas un bandeau.
            if relevesMauvais[s.carte, default: 0] >= 2 && !cartesSignalees.contains(s.carte) {
                cartesSignalees.insert(s.carte)
                let pc = String(format: "%.0f", -ecart)
                let texte = L("“\(nom)” skips audio cycles (\(pc) % missing): the sound there will crackle. The device or its cable is at fault, not Eko.",
                              "« \(nom) » saute des cycles audio (\(pc) % manquant) : le son y grésillera. La cause est la carte ou son câble, pas Eko.")
                derniereErreur = texte
                bandeauSaut = (s.carte, texte)
            }
        }
    }

    /// Ligne de debug d'une sortie, partagée avec le test.
    nonisolated static func ligneDebug(_ s: ReleveSortie, duree dureeAppelant: Double) -> String {
        // La durée propre à la sortie, si elle est connue (2/11).
        let duree = s.duree > 0 ? s.duree : dureeAppelant
        let ecart = (Double(s.demandees) / (s.fe * duree) - 1) * 100
        // Écart attendu entre deux appels : la taille moyenne d'un appel.
        let tailleMoy = s.appels > 0 ? Double(s.demandees) / Double(s.appels) : 0
        // Sous -120 dB (0,000001), c'est du silence : le journal écrivait
        // « -426,9 dB » pour un reste numérique.
        func db(_ v: Float) -> String { v > 0.000001 ? String(format: "%.1f dB", 20 * log10(v)) : "silence" }
        return String(format: "DEBUG sortie « %@ » : %d images demandées en %.2f s (%+.2f %%), %d appels de %.0f images (un toutes les %.1f ms attendu), plus long trou %.1f ms, réserve de %d à %d (visée %d%@), %d images jetées (%.0f ms), %d surcharge(s) signalée(s) par macOS ; crête envoyée %@, touches de volume %@, volume de la carte dans macOS %@",
                      Peripheriques.nom(s.carte), s.demandees, duree, ecart, s.appels, tailleMoy, s.fe > 0 ? tailleMoy / s.fe * 1000 : 0,
                      Double(s.ecartMaxUs) / 1000, s.remplissageMin == Int.max ? 0 : s.remplissageMin, s.remplissageMax, s.cible,
                      (s.excesMoyen >= 0 ? ", moyenne +\(s.excesMoyen)" : "") + (s.recalages > 0 ? ", \(s.recalages) recalage(s)" : ""),
                      s.jetees, s.fe > 0 ? Double(s.jetees) / s.fe * 1000 : 0, s.surcharges, db(s.crete), db(s.gainTouches), VolumeCarte.description(s.carte))
            + (s.stats.map { String(format: " ; efficace %.1f dBFS, %.2f %% au plafond (0,98), %.2f %% au-delà de 0 dBFS", $0.efficaceDB, $0.plafond, $0.auDela) } ?? "")
    }

    /// Retombée de 15 % toutes les 50 ms, comme une aiguille de vumètre.
    /// Blocs qui affichent le témoin : les mesures, le volume, les sorties
    /// et les enregistreurs, là où l'écrêtage s'entend ou s'écrit.
    static func montreSaturation(_ t: TypeModule) -> Bool {
        [.vumetre, .vu, .volume, .sortie, .enregistreur, .mixeur].contains(t)
    }

    func effacerSaturation(_ id: UUID) {
        visuels[id]?.sature = false
    }

    /// Relevés des vumètres (un toutes les 50 ms), pour espacer les plus lents.
    @ObservationIgnored private var tickReleve = 0

    private func vumetres() {
        tickReleve += 1
        releverProtection()
        if !apprentissages.isEmpty { releverApprentissages() }
        var n: [UUID: Float] = [:]
        var v: [UUID: EtatVisuel] = [:]
        for noeud in graphe.noeuds where actifs.contains(noeud.id) {
            let (g, d) = moteur.niveau(noeud.id)
            let avant = visuels[noeud.id] ?? EtatVisuel()
            var e = EtatVisuel()
            e.g = max(g, avant.g * 0.85)
            e.d = max(d, avant.d * 0.85)
            // Tenue de crête : 1,5 s (30 relevés de 50 ms), puis retombée.
            let pic = max(g, d)
            if pic >= avant.crete || avant.tenue <= 0 { e.crete = pic; e.tenue = 30 }
            else { e.crete = avant.crete; e.tenue = avant.tenue - 1 }
            // Historique de 48 relevés : 2,4 s de forme d'onde.
            e.historique = Array((avant.historique + [pic]).suffix(EtatVisuel.longueurHistorique))
            e.reductionDB = moteur.reduction(noeud.id)
            e.secondesEnregistrees = moteur.secondesEnregistrees(noeud.id)
            if noeud.type == .vu { (e.vuG, e.vuD) = moteur.vu(noeud.id) }
            if noeud.type == .loudness { e.lufs = moteur.loudness(noeud.id) }
            if noeud.type == .porte, let p = moteur.porte(noeud.id) {
                e.porteOuverte = p.estOuverte.load(ordering: .relaxed)
                // Plus forte crête depuis la dernière image, remise à zéro :
                // un coup de clavier de 20 ms ne passe pas entre deux images.
                let v = p.niveauTranche.valeur; p.niveauTranche.valeur = 0
                e.porteNiveauDB = v > 1e-6 ? 20 * log10(v) : -120
            }
            if noeud.type == .tableSons { e.sonsEnLecture = moteur.tableSons(noeud.id)?.enLecture.load(ordering: .relaxed) ?? 0 }
            let satures = moteur.saturations(noeud.id)
            e.sature = avant.sature || satures > 0
            if satures > 0 && !avant.sature && Self.montreSaturation(noeud.type) {
                journal.log("Saturation après « \(noeud.nom) » : \(satures) échantillon(s) à 0 dBFS ou plus")
            }
            // Enregistreur : taille et place libre une fois par seconde (20 relevés).
            e.octetsFichier = avant.octetsFichier; e.placeLibre = avant.placeLibre
            if noeud.type == .enregistreur && tickReleve % 20 == 1, let url = moteur.fichierEnregistre(noeud.id) {
                e.octetsFichier = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
                e.placeLibre = (try? url.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                    .volumeAvailableCapacityForImportantUsage ?? 0
            }
            if let r = moteur.enregistreur(noeud.id) {
                e.enPause = r.enPause.load(ordering: .relaxed)
                e.termine = r.termine.load(ordering: .relaxed)
                e.fichiers = r.fichiers.count
            }
            if let t = moteur.timeShift(noeud.id) { e.retard = t.retardSecondes.valeur; e.enPause = t.pause.load(ordering: .relaxed) }
            if noeud.type == .declick { e.clics = moteur.clics(noeud.id) }
            if noeud.type == .transcription { e.texte = Transcriptions.shared.texte(noeud.id) ?? "" }
            if let (etat, o) = moteur.diffusion(noeud.id) {
                e.diffusion = etat
                e.octets = o
                // Débit sur le dernier relevé de 50 ms, lissé sur environ 1 s.
                e.kbps = avant.kbps * 0.95 + Double(max(0, o - avant.octets)) * 8 / 0.05 / 1000 * 0.05
            }
            if noeud.type.nombreEntrees > 1 {
                let maintenant = moteur.niveauxEntrees(noeud.id)
                // Retombée de 15 % par relevé, comme les autres barres.
                e.entrees = maintenant.enumerated().map { k, v in max(v, (k < avant.entrees.count ? avant.entrees[k] : 0) * 0.85) }
            }
            v[noeud.id] = e
            n[noeud.id] = max(e.g, e.d)
        }
        visuels = v
        niveaux = n
        // Niveau général (panneau, barre des menus) : la première sortie, sinon
        // le premier enregistreur ou diffuseur, sinon la première source.
        let reference = premiereSortie
            ?? graphe.noeuds.first { [.enregistreur, .diffusion].contains($0.type) && actifs.contains($0.id) }
            ?? premiereSource
        if let s = reference {
            let (g, d) = moteur.niveau(s.id)
            picGauche = max(g, picGauche * 0.85)
            picDroit = max(d, picDroit * 0.85)
        }
    }
}

#if DEBUG
// MARK: Test des profils en arrière-plan (28/10)

extension Session {
    /// Un profil temporaire « Tonalité → Enregistreur » (aucune carte son,
    /// aucun son joué) tourne en arrière-plan pendant 1 s à côté du profil de
    /// la fenêtre : état, niveau, fichier écrit, arrêt. Tout est effacé après.
    func testerArrierePlan() async {
        let nom = "Test arrière-plan Eko"
        var g = Graphe()
        let a = Noeud(type: .tonalite, x: 0, y: 0)
        let r = Noeud(type: .enregistreur, x: 220, y: 0)
        g.noeuds = [a, r]
        _ = g.relier(a.id, r.id)
        let url = dossierProfils.appending(path: nom + ".json")
        guard let data = try? JSONEncoder().encode(g), (try? data.write(to: url)) != nil else {
            journal.log("TEST ARRIÈRE-PLAN ÉCHEC : profil temporaire non écrit"); return
        }
        profils.append(nom)
        let fenetreAvant = profilActif
        demarrerArrierePlan(nom)
        let enMarcheOK = etat(nom) == .arrierePlan
        // 1 s de son : le niveau est relu comme le ferait la liste.
        var crete: Float = 0
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(50))
            let (cg, cd) = niveauProfil(nom); crete = max(crete, cg, cd)
        }
        let fichiers = enArrierePlan[nom]?.enregistreurs.flatMap(\.fichiers) ?? []
        // Arrêt direct (sans les scripts d'enregistrement de l'utilisateur).
        enArrierePlan.removeValue(forKey: nom)?.arreter()
        let arretOK = etat(nom) == .arrete && niveauProfil(nom) == (0, 0)
        let octets = fichiers.compactMap { (try? FileManager.default.attributesOfItem(atPath: $0.path)[.size]) as? Int }.reduce(0, +)
        for f in fichiers { try? FileManager.default.removeItem(at: f) }
        try? FileManager.default.removeItem(at: url)
        profils.removeAll { $0 == nom }
        let ok = enMarcheOK && crete > 0.01 && octets > 0 && arretOK && profilActif == fenetreAvant
        journal.log("TEST ARRIÈRE-PLAN \(ok ? "OK" : "ÉCHEC") : état en marche \(enMarcheOK), crête \(String(format: "%.3f", crete)), "
                    + "fichier \(octets) octets, arrêt \(arretOK), fenêtre restée sur « \(profilActif) »")
    }

    /// Nom et dossier d'un enregistreur (28/10) : Tonalité → Enregistreur
    /// « Voix », modèle « {bloc} · {source} », dossier temporaire. Attendu :
    /// « Voix · Tonalité.wav » dans ce dossier, au registre, et listé dans
    /// l'onglet Enregistrements avec le profil « Test noms ».
    func testerNomsFichiers() async {
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-noms-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dossier) }
        var g = Graphe()
        let a = Noeud(type: .tonalite, x: 0, y: 0)
        var r = Noeud(type: .enregistreur, x: 220, y: 0)
        r.reglages.titre = "Voix"
        r.reglages.enrModeleNom = "{bloc} · {source}"
        r.reglages.enrDossier = dossier.path
        g.noeuds = [a, r]
        _ = g.relier(a.id, r.id)
        let m = Moteur()
        m.prefixeFichiers = "Test noms"
        do { _ = try m.demarrer(g, dossierEnregistrements: Preferences.shared.dossierAudio) } catch {
            journal.log("TEST NOMS ÉCHEC : moteur \(error)"); return
        }
        try? await Task.sleep(for: .milliseconds(500))
        let fichiers = m.enregistreurs.flatMap(\.fichiers)
        m.arreter()
        let attendu = dossier.appending(path: "Voix · \(TypeModule.tonalite.nom).wav").path
        let nomOK = fichiers.map(\.path) == [attendu] && FileManager.default.fileExists(atPath: attendu)
        let registreOK = RegistreEnregistrements.entrees().contains { $0.chemin == attendu && $0.profil == "Test noms" }
        let listeOK = await Enregistrements.listerEnFond().contains { $0.url.path == attendu && $0.profil == "Test noms" }
        let ok = nomOK && registreOK && listeOK
        journal.log("TEST NOMS \(ok ? "OK" : "ÉCHEC") : fichier « \(fichiers.first?.lastPathComponent ?? "aucun") » \(nomOK ? "au bon endroit" : "FAUX"), "
                    + "registre \(registreOK), onglet Enregistrements \(listeOK)")
    }
}
#endif

#if DEBUG
// MARK: Test de l'interface de script (28/10)

extension Session {
    /// De vrais AppleScript envoyés à Eko lui-même : lecture des profils,
    /// de l'état, des blocs, des niveaux et des réglages, changement d'un
    /// titre de bloc puis retour, et un nom de réglage inconnu (erreur).
    func testerScripts() {
        guard let id = Bundle.main.bundleIdentifier, let premier = graphe.noeuds.first else {
            journal.log("TEST DICTIONNAIRE sauté : aucun bloc dans le profil"); return
        }
        func lancer(_ corps: String) -> (NSAppleEventDescriptor?, String?) {
            var erreur: NSDictionary?
            let r = NSAppleScript(source: "tell application id \"\(id)\"\n\(corps)\nend tell")?.executeAndReturnError(&erreur)
            return (r, erreur?[NSAppleScript.errorMessage] as? String)
        }
        // Réparation unique (28/10, 14 h 15) : le premier essai a écrit un
        // descripteur brut dans le titre du premier bloc.
        if premier.reglages.titre.hasPrefix("<NSAppleEventDescriptor") {
            modifier(premier.id) { $0.titre = "" }
            journal.log("TEST DICTIONNAIRE : titre du bloc « \(premier.type.nom) » remis à zéro")
        }
        guard let premier = graphe.noeud(premier.id) else { return }
        var bilan: [String] = [], ok = true
        func noter(_ nom: String, _ bon: Bool, _ detail: String) { ok = ok && bon; bilan.append("\(nom) \(bon ? "juste" : "FAUX") (\(detail))") }

        let (p, e1) = lancer("profiles")
        noter("profiles", p?.numberOfItems == profils.count, "\(p?.numberOfItems ?? -1) sur \(profils.count)\(e1.map { ", " + $0 } ?? "")")
        let (etat, _) = lancer("state")
        noter("state", etat?.stringValue == resumeEtat, etat?.stringValue ?? "rien")
        let (blocs, _) = lancer("blocks")
        noter("blocks", blocs?.numberOfItems == graphe.noeuds.count, "\(blocs?.numberOfItems ?? -1) blocs")
        let (niveau, e2) = lancer("level")
        noter("level", niveau?.numberOfItems == 2, "\(niveau?.numberOfItems ?? -1) valeurs\(e2.map { ", " + $0 } ?? "")")
        let nom = premier.nom.replacingOccurrences(of: "\"", with: "\\\"")
        let (json, _) = lancer("block settings \"\(nom)\"")
        noter("block settings", json?.stringValue?.contains("\"titre\"") == true, "\(json?.stringValue?.count ?? 0) caractères")
        let titreAvant = premier.reglages.titre
        let (_, e3) = lancer("change setting \"\(nom)\" named \"titre\" to \"Essai script\"")
        let change = graphe.noeud(premier.id)?.reglages.titre == "Essai script"
        let (_, e4) = lancer("change setting \"Essai script\" named \"titre\" to \"\(titreAvant)\"")
        let rendu = graphe.noeud(premier.id)?.reglages.titre == titreAvant
        // Quoi qu'il arrive, le titre d'origine revient.
        if !rendu { modifier(premier.id) { $0.titre = titreAvant } }
        // Nombre et booléen : gain du premier bloc qui en a un, puis retour.
        let (_, e6) = lancer("change setting \"\(nom)\" named \"gainDB\" to -6.5")
        let gainOK = graphe.noeud(premier.id)?.reglages.gainDB == -6.5
        modifier(premier.id) { $0.gainDB = premier.reglages.gainDB }
        let (_, e7) = lancer("change setting \"\(nom)\" named \"muet\" to true")
        let muetOK = graphe.noeud(premier.id)?.reglages.muet == true
        modifier(premier.id) { $0.muet = premier.reglages.muet }
        noter("nombre et booléen", gainOK && muetOK, "gain \(gainOK), muet \(muetOK)\((e6 ?? e7).map { ", " + $0 } ?? "")")
        noter("change setting", change && rendu && e3 == nil && e4 == nil, "changé \(change), rendu \(rendu)\((e3 ?? e4).map { ", " + $0 } ?? "")")
        let (_, e5) = lancer("change setting \"\(premier.nom)\" named \"inconnu\" to 1")
        noter("réglage inconnu refusé", e5?.contains("Unknown setting") == true, e5 ?? "aucune erreur")
        journal.log("TEST DICTIONNAIRE \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }
}
#endif

#if DEBUG
// MARK: Test de la fréquence de session (28/10)

extension Session {
    /// Micro intégré → Enregistreur, profil à une autre fréquence que celle
    /// du micro : le fichier doit sortir à la fréquence voulue, et le micro
    /// retrouver la sienne à l'arrêt. Aucun son joué.
    func testerFrequenceSession() async {
        guard let micro = Peripheriques.tous().first(where: { Self.integree($0) && Peripheriques.canaux($0, sortie: false) > 0 }) else {
            journal.log("TEST FRÉQUENCE sauté : pas de micro intégré"); return
        }
        let avant = Peripheriques.frequence(micro)
        let possibles = Moteur.plagesFrequences(micro).map(\.mMinimum)
        guard let voulue = [44_100.0, 48_000].first(where: { $0 != avant && possibles.contains($0) }) else {
            journal.log("TEST FRÉQUENCE sauté : le micro ne connaît qu'une fréquence"); return
        }
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-fe-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dossier) }
        var g = Graphe()
        g.frequence = voulue
        var e = Noeud(type: .entree, x: 0, y: 0); e.reglages.peripheriqueUID = Peripheriques.uid(micro)
        var r = Noeud(type: .enregistreur, x: 220, y: 0); r.reglages.enrDossier = dossier.path
        g.noeuds = [e, r]; _ = g.relier(e.id, r.id)
        let m = Moteur()
        m.prefixeFichiers = "Test fréquence"
        do { _ = try m.demarrer(g, dossierEnregistrements: dossier) } catch {
            journal.log("TEST FRÉQUENCE ÉCHEC : moteur \(error)"); return
        }
        let pendant = Peripheriques.frequence(micro)
        try? await Task.sleep(for: .milliseconds(500))
        let fichiers = m.enregistreurs.flatMap(\.fichiers)
        m.arreter()
        try? await Task.sleep(for: .milliseconds(300))
        let apres = Peripheriques.frequence(micro)
        var feFichier = 0.0
        if let u = fichiers.first, let f = try? AVAudioFile(forReading: u) { feFichier = f.fileFormat.sampleRate }
        let ok = pendant == voulue && feFichier == voulue && apres == avant
        journal.log("TEST FRÉQUENCE \(ok ? "OK" : "ÉCHEC") : micro \(Int(avant)) Hz, \(Int(pendant)) Hz pendant la session (voulu \(Int(voulue))), fichier à \(Int(feFichier)) Hz, \(Int(apres)) Hz après")
    }
}
#endif

#if DEBUG
// MARK: Test des actions intégrées (28/10)

extension Session {
    /// Un WAV de 10 s (sinus 1 kHz à -20 dBFS de crête) passe par trois
    /// règles : copie MP3, version podcast, copie dans un dossier.
    func testerActionsIntegrees() async {
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-actions-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
        let copies = dossier.appending(path: "Copies", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dossier) }
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let fe = 48_000.0, n = 10 * 48_000
        let w = 2 * Float.pi * 1000 / Float(fe)
        var g = [Float](repeating: 0, count: n)
        for i in 0..<n { g[i] = 0.1 * sin(w * Float(i)) }
        let source = dossier.appending(path: "Essai actions.wav")
        do { try FichierMontage.ecrire(Piste(g: g, d: g, fe: fe), vers: source, format: .wav, bits: 24, tramage: false) } catch {
            journal.log("TEST ACTIONS ÉCHEC : WAV non écrit \(error)"); return
        }
        let regles = [
            RegleScript(evenement: .enregistrement, action: .integree, cible: ActionIntegree.mp3.rawValue),
            RegleScript(evenement: .enregistrement, action: .integree, cible: ActionIntegree.podcast.rawValue),
            RegleScript(evenement: .enregistrement, action: .integree, cible: ActionIntegree.copier.rawValue, parametre: copies.path)
        ]
        let lancees = Scripts.declencher(.enregistrement, fichier: source, regles: regles)
        // Les conversions tournent hors du fil principal : 10 s au plus.
        let mp3 = dossier.appending(path: "Essai actions.mp3"), podcast = dossier.appending(path: "Essai actions (podcast).mp3")
        let copie = copies.appending(path: "Essai actions.wav")
        for _ in 0..<100 {
            if [mp3, podcast, copie].allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(300))
        let lMP3 = (try? FichierMontage.lire(mp3))?.images ?? -1
        let pPodcast = try? FichierMontage.lire(podcast)
        let lufs = pPodcast.flatMap { AnalyseSon.loudness($0) } ?? -99
        let copieOK = FileManager.default.contentsEqual(atPath: source.path, andPath: copie.path)
        // MP3 : à une trame (1152) près ; podcast : -16 LUFS à 0,5 LU près.
        let ok = lancees == 3 && abs(lMP3 - n) <= 1152 && abs(lufs + 16) <= 0.5 && copieOK
        journal.log("TEST ACTIONS \(ok ? "OK" : "ÉCHEC") : \(lancees) règles, MP3 \(lMP3) images (attendu \(n)), podcast \(String(format: "%.2f", lufs)) LUFS (attendu -16), copie identique \(copieOK)")
    }
}
#endif

#if DEBUG
// MARK: Test des .aupreset (28/10)

extension Session {
    func testerAupreset() {
        guard let i = CatalogueAU.installes.first(where: { $0.nom.contains("AULowpass") }) else {
            journal.log("TEST AUPRESET sauté : AULowpass absent"); return
        }
        let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "enki-aupreset-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dossier) }
        var n = Noeud(type: .audioUnit, x: 0, y: 0)
        n.reglages.au = i
        defer { HoteAU.shared.liberer(n.id) }
        do {
            let u = try HoteAU.shared.instance(n)
            guard let coupure = u.parameterTree?.allParameters.first(where: { $0.address == 0 }) else {
                journal.log("TEST AUPRESET ÉCHEC : paramètre de coupure introuvable"); return
            }
            coupure.value = 1234
            let url = dossier.appending(path: "Essai.aupreset")
            try HoteAU.shared.enregistrerPreset(n, nom: "Essai Eko", vers: url)
            let lu = (try? PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)) as? [String: Any] ?? [:]
            let cles = lu["name"] as? String == "Essai Eko" && (lu["type"] as? Int).map { UInt32($0) } == i.type
                && (lu["subtype"] as? Int).map { UInt32($0) } == i.sousType && (lu["manufacturer"] as? Int).map { UInt32($0) } == i.fabricant
            coupure.value = 5000
            try HoteAU.shared.chargerPreset(n, url)
            let relu = coupure.value
            // Un préréglage d'un autre plugin : sous-type changé, doit être refusé.
            var autre = lu; autre["subtype"] = 0x6162_6364
            let urlAutre = dossier.appending(path: "Autre.aupreset")
            try PropertyListSerialization.data(fromPropertyList: autre, format: .xml, options: 0).write(to: urlAutre)
            var refuse = false
            do { try HoteAU.shared.chargerPreset(n, urlAutre) } catch { refuse = true }
            let ok = cles && abs(relu - 1234) < 1 && refuse && coupure.value == relu
            journal.log("TEST AUPRESET \(ok ? "OK" : "ÉCHEC") : clés standard \(cles), coupure relue \(relu) Hz (attendu 1234), autre plugin refusé \(refuse)")
        } catch {
            journal.log("TEST AUPRESET ÉCHEC : \(error)")
        }
    }
}
#endif

#if DEBUG
// MARK: Test de la boucle certaine (28/10)

extension Session {
    /// Entrée Eko → Sortie Eko : la sortie doit partir coupée
    /// et n'envoyer que du silence ; une sortie sur une autre carte, non.
    func testerBoucle() async {
        guard let enki = Peripheriques.trouver(uid: Pilote.uid) else { journal.log("TEST BOUCLE sauté : pilote absent"); return }
        // Avant tout son : la boucle est vue sur le graphe (refus de démarrer),
        // et pas quand la sortie va vers les haut-parleurs du Mac.
        do {
            var g = Graphe()
            var e = Noeud(type: .entree, x: 0, y: 0); e.reglages.peripheriqueUID = Pilote.uid
            var s = Noeud(type: .sortie, x: 220, y: 0); s.reglages.peripheriqueUID = Pilote.uid
            g.noeuds = [e, s]
            let vue = Self.boucles(g)[s.id] == e.nom
            let hp = Peripheriques.tous().first { Self.integree($0) && Peripheriques.canaux($0, sortie: true) > 0 }
            if let hp { g.noeuds[1].reglages.peripheriqueUID = Peripheriques.uid(hp) }
            let corrigee = hp != nil && Self.boucles(g).isEmpty
            journal.log("TEST BOUCLE GRAPHE \(vue && corrigee ? "OK" : "ÉCHEC") : boucle vue \(vue), disparue une fois la sortie sur « \(hp.map(Peripheriques.nom) ?? "?") » \(corrigee)")
        }
        var g = Graphe()
        var e = Noeud(type: .entree, x: 0, y: 0); e.reglages.peripheriqueUID = Pilote.uid
        var s = Noeud(type: .sortie, x: 220, y: 0); s.reglages.peripheriqueUID = Pilote.uid
        g.noeuds = [e, s]; _ = g.relier(e.id, s.id)
        let m = Moteur()
        do { _ = try m.demarrer(g, dossierEnregistrements: Preferences.shared.dossierAudio) } catch {
            journal.log("TEST BOUCLE ÉCHEC : moteur \(error)"); return
        }
        try? await Task.sleep(for: .milliseconds(600))
        let sortie = m.sortiesParBloc.first?.1
        let boucle = sortie?.protection.boucle.load(ordering: .relaxed) == true
        let coupee = sortie?.protection.coupee.load(ordering: .relaxed) == true
        let crete = sortie?.creteJouee.valeur ?? -1
        m.arreter()
        let ok = boucle && coupee && crete == 0
        journal.log("TEST BOUCLE \(ok ? "OK" : "ÉCHEC") : « \(Peripheriques.nom(enki)) » virtuelle \(Peripheriques.estVirtuelle(enki)), boucle vue \(boucle), sortie coupée \(coupee), crête envoyée \(crete)")
    }

    /// Carte débranchée (29/10) : la session démarre sans elle au lieu de
    /// refuser. Tonalité vers deux sorties, l'une sur une carte qui n'existe
    /// pas, l'autre sur Eko (virtuelle, aucun haut-parleur).
    func testerDebranchee() async {
        guard Peripheriques.trouver(uid: Pilote.uid) != nil else { journal.log("TEST CARTE DÉBRANCHÉE sauté : pilote absent"); return }
        var g = Graphe()
        let t = Noeud(type: .tonalite, x: 0, y: 0)
        var absente = Noeud(type: .sortie, x: 220, y: 0); absente.reglages.peripheriqueUID = "carte-debranchee-test"
        var enki = Noeud(type: .sortie, x: 220, y: 120); enki.reglages.peripheriqueUID = Pilote.uid
        g.noeuds = [t, absente, enki]; _ = g.relier(t.id, absente.id); _ = g.relier(t.id, enki.id)
        let m = Moteur()
        let demarre: Bool
        do { _ = try m.demarrer(g, dossierEnregistrements: Preferences.shared.dossierAudio); demarre = true } catch {
            journal.log("TEST CARTE DÉBRANCHÉE ÉCHEC : refus « \(error) »"); return
        }
        try? await Task.sleep(for: .milliseconds(300))
        let absentes = m.sortiesAbsentes, enMarche = m.sortiesParBloc.map(\.0)
        let jouees = m.sortiesParBloc.first?.1.imagesJouees.load(ordering: .relaxed) ?? 0
        m.arreter()
        let ok = demarre && absentes == [absente.id] && enMarche == [enki.id] && jouees > 0
        journal.log("TEST CARTE DÉBRANCHÉE \(ok ? "OK" : "ÉCHEC") : démarré \(demarre), sorties absentes \(absentes.count) (attendu 1), en marche \(enMarche.count) (attendu 1), images jouées \(jouees)")
        await testerEntreeSansCarte()
    }

    /// Entrée neuve sans carte (29/10) : seule source, refus clair ; à côté
    /// d'une autre source, la session tourne sans elle.
    func testerEntreeSansCarte() async {
        let neuve = nouveauNoeud(.entree, x: 0, y: 0)
        var enki = Noeud(type: .sortie, x: 220, y: 0); enki.reglages.peripheriqueUID = Pilote.uid
        var seule = Graphe(); seule.noeuds = [neuve, enki]; _ = seule.relier(neuve.id, enki.id)
        var refus = ""
        do { _ = try Moteur().demarrer(seule, dossierEnregistrements: Preferences.shared.dossierAudio) } catch { refus = "\(error)" }
        let t = Noeud(type: .tonalite, x: 0, y: 120)
        var deux = seule; deux.noeuds.append(t); _ = deux.relier(t.id, enki.id)
        let m = Moteur()
        var demarre = false
        if (try? m.demarrer(deux, dossierEnregistrements: Preferences.shared.dossierAudio)) != nil { demarre = true }
        let absentes = m.sourcesAbsentes
        m.arreter()
        let ok = neuve.reglages.peripheriqueUID.isEmpty && refus.contains(L("Choose a device", "Choisis une carte")) && demarre && absentes == [neuve.id]
        journal.log("TEST ENTRÉE SANS CARTE \(ok ? "OK" : "ÉCHEC") : carte de départ « \(neuve.reglages.peripheriqueUID) » (attendu vide), seule : « \(refus) », avec une tonalité : démarré \(demarre), sources absentes \(absentes.count) (attendu 1)")
    }
}
#endif
