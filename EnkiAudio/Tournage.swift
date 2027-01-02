//
//  Tournage.swift
//  Eko
//
//  La vidéo de présentation avec l'app qui bouge (01/01/2027, emm : « des
//  animations où tu présentes, tu essayes des fonctionnalités dans l'app
//  elle-même plutôt que de faire des captures d'écran »). Les vraies vues
//  d'Eko sont dessinées hors écran, 30 images par seconde de film, pendant
//  qu'un scénario fait évoluer leurs données (niveaux, égaliseur, profils,
//  texte). Rien ne passe sur l'écran. Images JPEG dans _publication/tournage,
//  assemblées ensuite par ffmpeg.
//

#if DEBUG
import AppKit
import SwiftUI

@MainActor enum Tournage {
    /// 30 images par seconde de film.
    static let ips = 30.0

    static func lancer() {
        let cle = "tournage8"
        guard !UserDefaults.standard.bool(forKey: cle) else { return }
        UserDefaults.standard.set(true, forKey: cle)
        VeilleFilPrincipal.occuper("tournage de la vidéo")
        defer { VeilleFilPrincipal.liberer() }
        let racine = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "_publication/tournage", directoryHint: .isDirectory)
        let choisie = Langues.shared.langue
        Langues.shared.langue = .anglais
        defer { Langues.shared.langue = choisie }
        // Fond plein des blocs : le verre ne se dessine pas hors écran.
        let verre = Apparence.shared.verre
        Apparence.shared.verre = false
        defer { Apparence.shared.verre = verre }
        // Des cartes de démonstration : sans elles, chaque sortie afficherait
        // le vrai haut-parleur de ce Mac (« Headphones » sur « MacBook Pro Speakers »).
        Peripheriques.nomsDemo = ["demo-casque": "AirPods Pro", "demo-salon": "HomePod", "demo-eko": "Eko", "demo-projo": "Projector"]
        defer { Peripheriques.nomsDemo = [:] }

        // 1. Le canevas d'un podcast en marche : la voix passe au micro, le
        //    compresseur réagit, la musique s'y mêle, l'enregistreur compte.
        var demo = CanevasDemo.exemple()
        for i in demo.graphe.noeuds.indices where demo.graphe.noeuds[i].reglages.titre == "Headphones" {
            demo.graphe.noeuds[i].reglages.peripheriqueUID = "demo-casque"
        }
        filmer("1-canevas", racine, taille: CGSize(width: 1240, height: 420), echelle: 2, duree: 6) { t in
            var etats: [UUID: EtatVisuel] = [:]
            for n in demo.graphe.noeuds {
                switch n.type {
                case .entree: etats[n.id] = etat(voix, t)
                case .voixNette: etats[n.id] = etat({ voix($0) * 0.9 }, t)
                case .compresseur:
                    var e = etat({ voix($0) * 0.8 }, t)
                    // Réduction : 10 dB par unité au-dessus de 0,12 (seuil vers -18 dBFS),
                    // de 0 à 5 dB sur les syllabes.
                    e.reductionDB = max(0, voix(t) - 0.12) * 10
                    etats[n.id] = e
                case .application: etats[n.id] = etat(musique, t)
                case .mixeur:
                    var e = etat(mix, t); e.entrees = [voix(t) * 0.8, musique(t) * 0.6, 0, 0, 0]; etats[n.id] = e
                case .enregistreur:
                    var e = etat(mix, t); e.secondesEnregistrees = 754 + t; e.octetsFichier = octetsWAV(754 + t); etats[n.id] = e
                default: etats[n.id] = etat(mix, t)
                }
            }
            return CanevasDemo(graphe: demo.graphe, etats: etats, selection: nil, zoom: 1)
        }

        // 2. Le son de chaque app, séparé : Music vers le salon, Safari vers le
        //    casque, FaceTime nettoyé et enregistré. Trois chaînes, trois sorties.
        let apps = grapheApps()
        filmer("2-apps", racine, taille: CGSize(width: 900, height: 560), echelle: 2, duree: 6) { t in
            var etats: [UUID: EtatVisuel] = [:]
            var g = apps.graphe
            for (i, n) in g.noeuds.enumerated() {
                let voie = apps.voie[n.id] ?? 0
                let f: (Double) -> Float = voie == 0 ? musique : voie == 1 ? { video($0) } : voix
                etats[n.id] = etat(f, t)
                if n.type == .egaliseur {
                    // L'égaliseur du salon passe de plat à « Plus de basses » entre 0,5 et 2 s.
                    let u = lisse((t - 0.5) / 1.5)
                    g.noeuds[i].reglages.bandesDB = ReglageApp.preregles[2].bandes.map { $0 * u }
                }
                if n.type == .enregistreur { etats[n.id]?.secondesEnregistrees = 95 + t; etats[n.id]?.octetsFichier = octetsWAV(95 + t) }
            }
            return CanevasDemo(graphe: g, etats: etats, selection: nil, zoom: 1)
        }

        // 3 à 6. Quatre cas réels qui se construisent (emm, 01/01 : « mettre
        // des vrais exemples et expliquer ce que l'on pourrait faire »). Les
        // blocs apparaissent en trois temps (0,3 s, 2,6 s et 5 s), les câbles
        // se tracent, puis le son y passe. Les phrases sont posées au montage.
        let appel = casAppel()
        filmerCas("3-appel", racine, appel, taille: CGSize(width: 1020, height: 420))
        let jeu = casJeu()
        filmerCas("4-jeu", racine, jeu, taille: CGSize(width: 1020, height: 420))
        let film = casFilm()
        filmerCas("5-film", racine, film, taille: CGSize(width: 860, height: 420))
        let reunion = casReunion()
        filmerCas("6-reunion", racine, reunion, taille: CGSize(width: 900, height: 480))
        Transcriptions.shared.modifierDocument(reunion.transcription ?? UUID(), "")
        Journal.shared.log("Tournage : fini, images dans \(racine.path)")
    }

    // MARK: Les cas réels

    /// Un cas : son graphe, l'instant où chaque bloc apparaît, le son de
    /// chaque source, et le bloc de transcription s'il y en a un.
    struct Cas {
        var graphe = Graphe()
        var apparitions: [UUID: Double] = [:]
        var sources: [UUID: (Double) -> Float] = [:]
        var transcription: UUID?
    }

    /// Les trois temps d'un cas : sources, traitements, sorties.
    static let temps = [0.3, 2.6, 5.0]

    static func bloc(_ t: TypeModule, _ x: CGFloat, _ y: CGFloat, _ titre: String = "", carte: String = Peripheriques.uidSysteme) -> Noeud {
        var m = Noeud(type: t, x: x, y: y)
        if !titre.isEmpty { m.reglages.titre = titre }
        m.reglages.peripheriqueUID = carte
        return m
    }
    static func app(_ bundle: String, _ nom: String, _ x: CGFloat, _ y: CGFloat) -> Noeud {
        var a = bloc(.application, x, y, nom); a.reglages.appBundle = bundle; a.reglages.appNom = nom; return a
    }

    /// Enregistrer un appel avec un invité : ta voix et celle de FaceTime,
    /// nettoyées, mixées, enregistrées ; tu écoutes dans tes AirPods.
    static func casAppel() -> Cas {
        var c = Cas()
        let micro = bloc(.entree, 120, 110, "Your voice"), invite = app("com.apple.FaceTime", "FaceTime", 120, 300)
        let n1 = bloc(.voixNette, 360, 110), n2 = bloc(.voixNette, 360, 300)
        let mix = bloc(.mixeur, 610, 205)
        let casque = bloc(.sortie, 890, 110, "Headphones", carte: "demo-casque"), enr = bloc(.enregistreur, 890, 300, "Episode 12")
        c.graphe.noeuds = [micro, invite, n1, n2, mix, casque, enr]
        c.graphe.liaisons = [Liaison(de: micro.id, vers: n1.id), Liaison(de: invite.id, vers: n2.id),
                             Liaison(de: n1.id, vers: mix.id, entree: 0), Liaison(de: n2.id, vers: mix.id, entree: 1),
                             Liaison(de: mix.id, vers: casque.id), Liaison(de: mix.id, vers: enr.id)]
        for (n, k) in [(micro, 0), (invite, 0), (n1, 1), (n2, 1), (mix, 2), (casque, 2), (enr, 2)] { c.apparitions[n.id] = temps[k] }
        // Deux voix qui se répondent : l'une parle quand l'autre respire.
        c.sources = [micro.id: voix, invite.id: { voix($0 + 2.3) * 0.9 }]
        return c
    }

    /// Streamer un jeu avec sa voix : le jeu un peu plus bas, la voix
    /// égalisée, le tout vers OBS ou Discord par la carte Eko.
    static func casJeu() -> Cas {
        var c = Cas()
        let jeu = app("com.apple.Chess", "Chess", 120, 110), micro = bloc(.entree, 120, 300, "Microphone")
        var vol = bloc(.volume, 360, 110); vol.reglages.gainDB = -8
        let comp = bloc(.compresseur, 360, 300)
        let mix = bloc(.mixeur, 610, 205)
        let obs = bloc(.sortie, 890, 110, "To OBS", carte: "demo-eko"), casque = bloc(.sortie, 890, 300, "Headphones", carte: "demo-casque")
        c.graphe.noeuds = [jeu, micro, vol, comp, mix, obs, casque]
        c.graphe.liaisons = [Liaison(de: jeu.id, vers: vol.id), Liaison(de: micro.id, vers: comp.id),
                             Liaison(de: vol.id, vers: mix.id, entree: 0), Liaison(de: comp.id, vers: mix.id, entree: 1),
                             Liaison(de: mix.id, vers: obs.id), Liaison(de: mix.id, vers: casque.id)]
        for (n, k) in [(jeu, 0), (micro, 0), (vol, 1), (comp, 1), (mix, 2), (obs, 2), (casque, 2)] { c.apparitions[n.id] = temps[k] }
        c.sources = [jeu.id: { video($0) * 1.2 }, micro.id: voix]
        return c
    }

    /// Un film sur deux enceintes : le son de l'app TV, égalisé, joué sur le
    /// projecteur et le HomePod en même temps.
    static func casFilm() -> Cas {
        var c = Cas()
        let tv = app("com.apple.TV", "TV", 120, 205)
        var eq = bloc(.egaliseur, 380, 205); eq.reglages.bandesDB = ReglageApp.preregles[4].bandes
        let projo = bloc(.sortie, 680, 110, "Projector", carte: "demo-projo"), salon = bloc(.sortie, 680, 300, "Living room", carte: "demo-salon")
        c.graphe.noeuds = [tv, eq, projo, salon]
        c.graphe.liaisons = [Liaison(de: tv.id, vers: eq.id), Liaison(de: eq.id, vers: projo.id), Liaison(de: eq.id, vers: salon.id)]
        for (n, k) in [(tv, 0), (eq, 1), (projo, 2), (salon, 2)] { c.apparitions[n.id] = temps[k] }
        c.sources = [tv.id: { t in max(musique(t) * 0.9, video(t + 1)) }]
        return c
    }

    /// Des sous-titres pour chaque réunion : le son de FaceTime, nettoyé,
    /// transcrit en direct et enregistré.
    static func casReunion() -> Cas {
        var c = Cas()
        let ft = app("com.apple.FaceTime", "FaceTime", 120, 170)
        let net = bloc(.voixNette, 360, 170)
        var tr = bloc(.transcription, 700, 170); tr.reglages.largeurBloc = 320; tr.reglages.hauteurBloc = 200
        let enr = bloc(.enregistreur, 700, 390, "Meeting")
        c.graphe.noeuds = [ft, net, tr, enr]
        c.graphe.liaisons = [Liaison(de: ft.id, vers: net.id), Liaison(de: net.id, vers: tr.id), Liaison(de: net.id, vers: enr.id)]
        for (n, k) in [(ft, 0), (net, 1), (tr, 2), (enr, 2)] { c.apparitions[n.id] = temps[k] }
        c.sources = [ft.id: voix]
        c.transcription = tr.id
        return c
    }

    /// Filme un cas en 8,5 s. Chaque bloc reçoit le son de sa source une fois
    /// le câble qui l'y relie tracé (0,8 s après l'apparition du plus tardif
    /// des deux), en 0,3 s ; un mixeur prend la plus forte de ses entrées.
    static func filmerCas(_ nom: String, _ racine: URL, _ c: Cas, taille: CGSize) {
        // Le son de chaque bloc, et l'instant où il commence à l'entendre.
        var son: [UUID: (Double) -> Float] = c.sources
        var debut: [UUID: Double] = [:]
        for (id, _) in c.sources { debut[id] = c.apparitions[id] ?? 0 }
        var reste = c.graphe.noeuds.filter { son[$0.id] == nil }
        while !reste.isEmpty {
            var avance = false
            for n in reste {
                let parents = c.graphe.liaisons.filter { $0.vers == n.id }.map(\.de)
                guard !parents.isEmpty, parents.allSatisfy({ son[$0] != nil }) else { continue }
                let fs = parents.map { son[$0]! }, dp = parents.map { max(debut[$0]!, c.apparitions[$0] ?? 0) }
                let ap = c.apparitions[n.id] ?? 0
                son[n.id] = { t in fs.map { $0(t) }.max() ?? 0 }
                debut[n.id] = max(dp.min() ?? 0, ap) + 0.8
                avance = true
            }
            reste.removeAll { son[$0.id] != nil }
            if !avance { break }
        }
        let mots = "Thanks everyone for joining. First point: the launch moves to next Tuesday. Sarah will share the new plan with the team this afternoon.".split(separator: " ")
        filmer(nom, racine, taille: taille, echelle: 2, duree: 8.5) { t in
            var etats: [UUID: EtatVisuel] = [:]
            for n in c.graphe.noeuds {
                guard let f = son[n.id] else { continue }
                let d = debut[n.id] ?? 0
                let porte: (Double) -> Float = { x in Float(lisse((x - d) / 0.3)) }
                var e = etat({ x in f(x) * porte(x) }, t)
                if n.type == .compresseur { e.reductionDB = max(0, f(t) * porte(t) - 0.12) * 10 }
                if n.type == .mixeur {
                    let parents = c.graphe.liaisons.filter { $0.vers == n.id }
                    e.entrees = (0..<5).map { k in parents.first { $0.entree == k }.map { l in (son[l.de]?(t) ?? 0) * porte(t) } ?? 0 }
                }
                if n.type == .enregistreur { let s = max(0, t - d); e.secondesEnregistrees = s; e.octetsFichier = octetsWAV(s) }
                if n.id == c.transcription {
                    e.texte = mots.prefix(min(mots.count, Int(max(0, t - d) * 5))).joined(separator: " ")
                    Transcriptions.shared.modifierDocument(n.id, e.texte)
                }
                etats[n.id] = e
            }
            return CanevasDemo(graphe: c.graphe, etats: etats, selection: nil, zoom: 1, apparitions: c.apparitions, instant: t)
        }
    }

    // MARK: Les sons figurés

    /// Une voix : syllabes vers 3,3 par seconde, phrases avec des respirations.
    static func voix(_ t: Double) -> Float {
        let syllabes = abs(sin(2 * .pi * 3.3 * t)) * (0.6 + 0.4 * sin(2 * .pi * 0.45 * t + 1))
        let souffle = sin(2 * .pi * 0.31 * t + 0.4) > 0.82 ? 0.12 : 1.0
        return Float(0.05 + 0.62 * syllabes * souffle)
    }
    /// Une musique : un temps à 120 battements par minute, niveau presque constant.
    static func musique(_ t: Double) -> Float {
        Float(0.34 + 0.13 * pow(abs(sin(.pi * 2 * t)), 3) + 0.04 * sin(2 * .pi * 0.3 * t))
    }
    /// Le son d'une vidéo : entre les deux.
    static func video(_ t: Double) -> Float { Float(0.22 + 0.18 * abs(sin(2 * .pi * 1.3 * t)) * (0.7 + 0.3 * sin(2 * .pi * 0.2 * t))) }
    static func mix(_ t: Double) -> Float { max(voix(t) * 0.8, musique(t) * 0.6) }

    /// L'état d'un bloc à l'instant t : niveaux, crête de la dernière seconde,
    /// historique (48 relevés, un toutes les 50 ms), aiguilles du VU-mètre.
    static func etat(_ f: (Double) -> Float, _ t: Double) -> EtatVisuel {
        var e = EtatVisuel()
        e.g = f(t); e.d = f(t + 0.037) * 0.92
        e.crete = (0..<10).map { f(t - Double($0) * 0.1) }.max() ?? 0
        e.tenue = 10
        e.historique = (0..<EtatVisuel.longueurHistorique).map { f(t - Double(EtatVisuel.longueurHistorique - 1 - $0) * 0.05) }
        // VU : 0 VU pour un niveau de 0,5 (-6 dBFS), borné à -20 et +3.
        e.vuG = max(-20, min(3, 20 * log10(max(e.g, 1e-4) / 0.5)))
        e.vuD = max(-20, min(3, 20 * log10(max(e.d, 1e-4) / 0.5)))
        return e
    }

    /// Taille d'un WAV 16 bits stéréo à 44,1 kHz : 176 400 octets par seconde.
    static func octetsWAV(_ s: Double) -> Int64 { Int64(s * 176_400) }

    /// De 0 à 1 en douceur (lent au départ et à l'arrivée).
    static func lisse(_ u: Double) -> Double { let x = min(1, max(0, u)); return x * x * (3 - 2 * x) }

    /// Trois apps, trois chaînes, trois sorties. Voie 0 Music, 1 Safari, 2 FaceTime.
    static func grapheApps() -> (graphe: Graphe, voie: [UUID: Int]) {
        func n(_ t: TypeModule, _ x: CGFloat, _ y: CGFloat, _ titre: String = "") -> Noeud {
            var m = Noeud(type: t, x: x, y: y)
            if !titre.isEmpty { m.reglages.titre = titre }
            m.reglages.peripheriqueUID = Peripheriques.uidSysteme
            return m
        }
        func app(_ bundle: String, _ nom: String, _ y: CGFloat) -> Noeud {
            var a = n(.application, 120, y, nom); a.reglages.appBundle = bundle; a.reglages.appNom = nom; return a
        }
        let music = app("com.apple.Music", "Music", 100), safari = app("com.apple.Safari", "Safari", 280), facetime = app("com.apple.FaceTime", "FaceTime", 460)
        let eq = n(.egaliseur, 440, 100), vol = n(.volume, 440, 280), voix = n(.voixNette, 440, 460)
        var salon = n(.sortie, 760, 100, "Living room"), casque = n(.sortie, 760, 280, "Headphones")
        let enr = n(.enregistreur, 760, 460, "Call")
        salon.reglages.peripheriqueUID = "demo-salon"; casque.reglages.peripheriqueUID = "demo-casque"
        var g = Graphe()
        g.noeuds = [music, eq, salon, safari, vol, casque, facetime, voix, enr]
        g.liaisons = [Liaison(de: music.id, vers: eq.id), Liaison(de: eq.id, vers: salon.id),
                      Liaison(de: safari.id, vers: vol.id), Liaison(de: vol.id, vers: casque.id),
                      Liaison(de: facetime.id, vers: voix.id), Liaison(de: voix.id, vers: enr.id)]
        var v: [UUID: Int] = [:]
        for x in [music, eq, salon] { v[x.id] = 0 }
        for x in [safari, vol, casque] { v[x.id] = 1 }
        for x in [facetime, voix, enr] { v[x.id] = 2 }
        return (g, v)
    }

    // MARK: Filmer

    /// Dessine la vue à chaque image du film, hors écran, en sombre, et
    /// l'écrit en JPEG (qualité 0,92).
    static func filmer<V: View>(_ nom: String, _ racine: URL, taille: CGSize, echelle: CGFloat, duree: Double, haut: Bool = false, neuve: Bool = false, _ vue: (Double) -> V) {
        let dossier = racine.appending(path: nom, directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: dossier)
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let debut = Date()
        let hote = NSHostingView(rootView: AnyView(vue(0).background(Color(nsColor: .windowBackgroundColor))))
        hote.appearance = NSAppearance(named: .darkAqua)
        hote.frame = NSRect(origin: .zero, size: taille)
        let fenetre = FenetreTournage(contentRect: hote.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        fenetre.appearance = NSAppearance(named: .darkAqua)
        fenetre.backgroundColor = .windowBackgroundColor
        fenetre.isReleasedWhenClosed = false
        fenetre.contentView = hote
        defer { fenetre.contentView = nil; fenetre.close() }
        let total = Int((duree * ips).rounded())
        for k in 0..<total { autoreleasepool {
            // Neuve : une vue recréée à chaque image. Un interrupteur qui change
            // d'état glisse vers sa place par une animation que le dessin hors
            // écran ne joue pas : il restait figé sur son premier état.
            let hote = neuve ? NSHostingView(rootView: AnyView(EmptyView())) : hote
            if neuve { hote.appearance = NSAppearance(named: .darkAqua); hote.frame = NSRect(origin: .zero, size: taille); fenetre.contentView = hote }
            // Fenêtre tenue pour active : hors écran, interrupteurs et boutons
            // se dessinaient gris, allumés ou non. Haut : la vue ne saute pas
            // quand sa hauteur change (l'égaliseur qui apparaît).
            // Sans animation : hors écran, une valeur qui glisse vers la
            // suivante ne bouge jamais ; sorties et curseurs du mixeur restaient
            // à zéro quand le son arrivait en cours de scène (01/01).
            hote.rootView = AnyView(vue(Double(k) / ips)
                .transaction { $0.disablesAnimations = true; $0.animation = nil }
                .environment(\.controlActiveState, .key)
                .frame(width: taille.width, height: taille.height, alignment: haut ? .top : .center)
                .background(Color(nsColor: .windowBackgroundColor)))
            hote.layoutSubtreeIfNeeded()
            guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(taille.width * echelle), pixelsHigh: Int(taille.height * echelle),
                                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            r.size = taille
            hote.cacheDisplay(in: hote.bounds, to: r)
            if let d = r.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) {
                try? d.write(to: dossier.appending(path: String(format: "%04d.jpg", k)))
            }
        } }
        Journal.shared.log("Tournage : \(nom), \(total) images de \(Int(taille.width * echelle))×\(Int(taille.height * echelle)) en \(String(format: "%.1f", Date().timeIntervalSince(debut))) s")
    }
}
/// Une fenêtre hors écran qui se dit clé et principale : les interrupteurs
/// (NSSwitch) ne prennent leur couleur allumée que dans la fenêtre clé, sinon
/// allumés et éteints se dessinent pareil (tournage du 01/01).
final class FenetreTournage: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
#endif
