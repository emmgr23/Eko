//
//  Pupitre.swift
//  Eko
//
//  Le Pupitre, dans le panneau de la barre des menus : les cartes du Mac
//  (sortie, entrée, effets sonores) et, pour chaque app qui joue du son, un
//  volume (jusqu'à 200 %), une coupure et une sortie à elle.
//
//  Une app réglée est captée (process tap), son son d'origine coupé, puis
//  rejouée avec son volume sur la sortie choisie, par un moteur à part :
//  il tourne que la session du Studio soit en marche ou non.
//

import SwiftUI
import AppKit
import CoreAudio
import AudioToolbox
import Combine
import Observation

/// Réglage d'une app dans le Pupitre.
struct ReglageApp: Codable, Equatable {
    /// 1 = 100 %. Jusqu'à 2 (200 %, +6 dB).
    var volume: Double = 1
    var muet = false
    /// Vide : la sortie de macOS.
    var sortieUID = ""
    /// Effets par app (29/10) : égaliseur 10 bandes (nil : éteint) et Boost.
    var egaliseur: [Double]? = nil
    var boost = false
    /// Épinglée : toujours dans le panneau, même muette ou fermée.
    var epingle = false
    /// Rien à faire : l'app joue telle quelle, sans capture.
    var neutre: Bool { abs(volume - 1) < 0.005 && !muet && sortieUID.isEmpty && egaliseur == nil && !boost }
    var effets: Bool { egaliseur != nil || boost }

    /// Préréglages de l'égaliseur du panneau, de 31 Hz à 16 kHz (dB).
    static let preregles: [(nom: String, bandes: [Double])] = [
        (L("Flat", "Plat"), [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        (L("Voice", "Voix"), [-4, -3, -1, 0, 2, 3, 3, 2, 0, -2]),
        (L("More bass", "Plus de basses"), [6, 5, 3, 1, 0, 0, 0, 0, 0, 0]),
        (L("More treble", "Plus d'aigus"), [0, 0, 0, 0, 0, 1, 2, 3, 4, 4]),
        (L("Loudness", "Loudness"), [5, 3, 0, -1, -1, 0, 1, 2, 3, 3]),
    ]
}

@Observable
final class Pupitre {
    static let shared = Pupitre()
    private(set) var reglages: [String: ReglageApp] = [:]
    /// Nom des apps réglées, pour les afficher même quand elles ne jouent pas.
    private(set) var noms: [String: String] = [:]
    private(set) var erreur: String?
    @ObservationIgnored private var moteur = Moteur()
    /// Bloc Volume de chaque app dans le graphe en marche.
    @ObservationIgnored private var blocsVolume: [String: UUID] = [:]
    /// Bloc Égaliseur de chaque app, pour changer ses bandes en direct.
    @ObservationIgnored private var blocsEgaliseur: [String: UUID] = [:]
    /// Processus captés au départ, par app : une app relancée change d'objets.
    @ObservationIgnored private var objets: [String: Set<AudioObjectID>] = [:]
    @ObservationIgnored private var sauvegarde: Task<Void, Never>?

    private init() {
        if let data = UserDefaults.standard.data(forKey: "pupitre"),
           let lu = try? JSONDecoder().decode([String: [String: String]].self, from: data) {
            for (b, v) in lu {
                var r = ReglageApp()
                r.volume = Double(v["volume"] ?? "") ?? 1
                r.muet = v["muet"] == "1"
                r.sortieUID = v["sortie"] ?? ""
                if let eq = v["eq"] {
                    let bandes = eq.split(separator: ",").compactMap { Double($0) }
                    if bandes.count == 10 { r.egaliseur = bandes }
                }
                r.boost = v["boost"] == "1"
                r.epingle = v["epingle"] == "1"
                reglages[b] = r
                noms[b] = v["nom"] ?? b
            }
        }
    }

    func reglage(_ bundle: String) -> ReglageApp { reglages[bundle] ?? ReglageApp() }

    /// Applique au son tout de suite : un volume change en direct, une
    /// coupure ou une sortie nouvelle reconstruit le moteur du Pupitre.
    func modifier(_ bundle: String, nom: String, _ changement: (inout ReglageApp) -> Void) {
        let avant = reglage(bundle)
        var r = avant
        changement(&r)
        r.volume = min(2, max(0, r.volume))
        reglages[bundle] = r
        noms[bundle] = nom
        sauver()
        // Épingler ne touche pas au son.
        if r.neutre && avant.neutre { return }
        if avant.neutre != r.neutre || avant.sortieUID != r.sortieUID || blocsVolume[bundle] == nil
            || (avant.egaliseur == nil) != (r.egaliseur == nil) || avant.boost != r.boost {
            reconstruire()
        } else if let id = blocsVolume[bundle] {
            moteur.appliquer(Self.noeudVolume(id: id, r))
            if let e = blocsEgaliseur[bundle], let bandes = r.egaliseur { moteur.appliquer(Self.noeudEgaliseur(id: e, bandes)) }
        }
    }

    /// Remet une app à 100 %, sans capture ni effet ; une app épinglée le reste.
    func remettre(_ bundle: String) {
        let epingle = reglage(bundle).epingle
        reglages[bundle] = epingle ? ReglageApp(epingle: true) : nil
        sauver()
        reconstruire()
    }

    private static func noeudEgaliseur(id: UUID, _ bandes: [Double]) -> Noeud {
        var n = Noeud(type: .egaliseur, x: 0, y: 0)
        n.id = id
        n.reglages.bandesDB = bandes
        return n
    }

    private static func noeudVolume(id: UUID, _ r: ReglageApp) -> Noeud {
        var n = Noeud(type: .volume, x: 0, y: 0)
        n.id = id
        n.reglages.gainDB = r.volume > 0.0001 ? 20 * log10(r.volume) : -80
        n.reglages.muet = r.muet || r.volume <= 0.0001
        return n
    }

    /// Le graphe du Pupitre : pour chaque app réglée, App → Volume → Sortie.
    /// Exposé pour le banc.
    /// App → [Égaliseur] → [Boost] → Volume → Sortie (effets depuis le 29/10).
    static func graphe(_ reglages: [String: ReglageApp], noms: [String: String]) -> (Graphe, [String: UUID], [String: UUID]) {
        var g = Graphe()
        var volumes: [String: UUID] = [:], egaliseurs: [String: UUID] = [:]
        for (b, r) in reglages.sorted(by: { $0.key < $1.key }) where !r.neutre {
            var a = Noeud(type: .application, x: 0, y: 0)
            a.reglages.appBundle = b; a.reglages.appNom = noms[b] ?? b
            a.reglages.couperOriginal = true
            var chaine = [a]
            if let bandes = r.egaliseur {
                let e = noeudEgaliseur(id: UUID(), bandes)
                chaine.append(e); egaliseurs[b] = e.id
            }
            if r.boost { chaine.append(Noeud(type: .boost, x: 0, y: 0)) }
            let v = noeudVolume(id: UUID(), r)
            var s = Noeud(type: .sortie, x: 0, y: 0)
            s.reglages.peripheriqueUID = r.sortieUID.isEmpty ? Peripheriques.uidSysteme : r.sortieUID
            chaine += [v, s]
            g.noeuds += chaine
            for (x, y) in zip(chaine, chaine.dropFirst()) { _ = g.relier(x.id, y.id) }
            volumes[b] = v.id
        }
        return (g, volumes, egaliseurs)
    }

    func reconstruire() {
        moteur.arreter()
        blocsVolume = [:]; blocsEgaliseur = [:]; objets = [:]
        erreur = nil
        // Seules les apps ouvertes sont captées : une prise sur une app
        // fermée ne capterait rien.
        let ouvertes = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let actives = reglages.filter { !$0.value.neutre && (ouvertes.contains($0.key) || Self.modeTest) }
        guard !actives.isEmpty else { return }
        let (g, volumes, egaliseurs) = Self.graphe(actives, noms: noms)
        do {
            let texte = try moteur.demarrer(g, dossierEnregistrements: FileManager.default.temporaryDirectory)
            blocsVolume = volumes; blocsEgaliseur = egaliseurs
            for b in actives.keys { objets[b] = Set(Processus.pour(bundle: b).map(\.objet)) }
            Journal.shared.log("Pupitre : \(actives.count) app(s) réglée(s) ; \(texte)")
        } catch {
            erreur = "\(error)"
            Journal.shared.log("ERREUR Pupitre : \(error)")
        }
    }

    /// Les tests règlent un processus sans bundle (afplay).
    @ObservationIgnored static var modeTest = false

    /// Appelé quand les processus audio du Mac changent : une app réglée qui
    /// s'ouvre, se ferme ou ouvre un nouveau processus fait reposer les prises.
    func processusChanges() {
        let reglees = reglages.filter { !$0.value.neutre }.keys
        for b in reglees {
            let maintenant = Set(Processus.pour(bundle: b).map(\.objet))
            if maintenant != (objets[b] ?? []) {
                reconstruire()
                return
            }
        }
    }

    func demarrerSiBesoin() {
        if reglages.values.contains(where: { !$0.neutre }) { reconstruire() }
    }

    func arreter() { moteur.arreter() }

    /// Volume de l'app, mesuré à la sortie de son bloc Volume (0 à 1).
    func niveau(_ bundle: String) -> Float {
        guard let id = blocsVolume[bundle] else { return 0 }
        let (g, d) = moteur.niveau(id)
        return max(g, d)
    }

    private func sauver() {
        var a: [String: [String: String]] = [:]
        for (b, r) in reglages where !r.neutre || r.epingle {
            var v = ["volume": String(r.volume), "muet": r.muet ? "1" : "0", "sortie": r.sortieUID, "nom": noms[b] ?? b]
            if let e = r.egaliseur { v["eq"] = e.map { String($0) }.joined(separator: ",") }
            if r.boost { v["boost"] = "1" }
            if r.epingle { v["epingle"] = "1" }
            a[b] = v
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(a), forKey: "pupitre")
    }
}

// MARK: Volume des cartes du Mac

nonisolated enum VolumeCarte {
    private static func adresse(_ sortie: Bool) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: sortie ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// Volume de 0 à 1, nil si la carte n'en a pas (certaines cartes USB, HDMI).
    static func lire(_ id: AudioDeviceID, sortie: Bool) -> Float? {
        var a = adresse(sortie)
        guard AudioObjectHasProperty(id, &a) else { return nil }
        var v: Float32 = 0
        var t = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &t, &v) == noErr ? v : nil
    }

    @discardableResult
    static func ecrire(_ id: AudioDeviceID, sortie: Bool, _ v: Float) -> OSStatus {
        var a = adresse(sortie)
        var x = min(1, max(0, v))
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &x)
    }

    private static let adresseMuet = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioObjectPropertyScopeOutput,
                                                                mElement: kAudioObjectPropertyElementMain)

    /// Sourdine d'une sortie dans macOS, nil si la carte n'en a pas.
    static func muet(_ id: AudioDeviceID) -> Bool? {
        var a = adresseMuet
        guard AudioObjectHasProperty(id, &a) else { return nil }
        var m: UInt32 = 0, t = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &t, &m) == noErr ? m != 0 : nil
    }

    @discardableResult
    static func definirMuet(_ id: AudioDeviceID, _ m: Bool) -> OSStatus {
        var a = adresseMuet
        var v: UInt32 = m ? 1 : 0
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
    }

    /// « 62 % », « 62 %, EN SOURDINE », « sans réglage » (HDMI le plus souvent).
    static func description(_ id: AudioDeviceID) -> String {
        let v = lire(id, sortie: true), m = muet(id)
        guard v != nil || m != nil else { return "sans réglage" }
        return (v.map { "\(Int(($0 * 100).rounded())) %" } ?? "?") + (m == true ? ", EN SOURDINE" : "")
    }

    static func entreeParDefaut() -> AudioDeviceID { Peripheriques.entreeParDefaut() }

    static func definirEntree(_ id: AudioDeviceID) {
        var a = Peripheriques.adresseSysteme(kAudioHardwarePropertyDefaultInputDevice)
        var v = id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &v)
    }

    static func effetsSonores() -> AudioDeviceID {
        var a = Peripheriques.adresseSysteme(kAudioHardwarePropertyDefaultSystemOutputDevice)
        var id: AudioDeviceID = 0
        var t = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &t, &id)
        return id
    }

    static func definirEffetsSonores(_ id: AudioDeviceID) {
        var a = Peripheriques.adresseSysteme(kAudioHardwarePropertyDefaultSystemOutputDevice)
        var v = id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &v)
    }
}

// MARK: Vue dans le panneau

struct VuePupitre: View {
    private let session = Session.shared
    private let pupitre = Pupitre.shared
    /// Relu toutes les secondes : apps qui jouent, volumes des cartes.
    @State private var tic = 0
    private let minuteur = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let _ = tic
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Mac", "Mac")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            LigneCarte(titre: L("Output", "Sortie"), symbole: "speaker.wave.2.fill", sortie: true,
                       actuelle: Peripheriques.sortieParDefaut(), cartes: session.cartesSortie) { Peripheriques.definirSortieParDefaut($0) }
            LigneCarte(titre: L("Input", "Entrée"), symbole: "mic.fill", sortie: false,
                       actuelle: VolumeCarte.entreeParDefaut(), cartes: session.cartesEntree) { VolumeCarte.definirEntree($0) }
            LigneCarte(titre: L("Sound effects", "Effets sonores"), symbole: "bell.fill", sortie: true, sansVolume: true,
                       actuelle: VolumeCarte.effetsSonores(), cartes: session.cartesSortie) { VolumeCarte.definirEffetsSonores($0) }

            let apps = listeApps
            if !apps.isEmpty {
                Text(L("Apps", "Apps")).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
                ForEach(apps, id: \.bundle) { a in LigneApp(bundle: a.bundle, nom: a.nom, joue: a.joue) }
            }
            if let e = pupitre.erreur {
                Label(e, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onReceive(minuteur) { _ in tic += 1 }
    }

    /// Les apps épinglées (même fermées), puis celles qui jouent du son,
    /// puis celles déjà réglées.
    private var listeApps: [(bundle: String, nom: String, joue: Bool)] {
        let ouvertes = AppsOuvertes.liste()
        var vus = Set<String>()
        var l: [(String, String, Bool)] = []
        let epinglees = pupitre.reglages.filter(\.value.epingle).keys.sorted { (pupitre.noms[$0] ?? $0).localizedStandardCompare(pupitre.noms[$1] ?? $1) == .orderedAscending }
        for b in epinglees {
            let o = ouvertes.first { $0.app.bundle == b }
            l.append((b, o?.app.nom ?? pupitre.noms[b] ?? b, o?.joue ?? false)); vus.insert(b)
        }
        for o in ouvertes where !vus.contains(o.app.bundle) && (o.joue || !pupitre.reglage(o.app.bundle).neutre) {
            l.append((o.app.bundle, o.app.nom, o.joue)); vus.insert(o.app.bundle)
        }
        return l
    }
}

private struct LigneCarte: View {
    let titre: String
    let symbole: String
    let sortie: Bool
    var sansVolume = false
    let actuelle: AudioDeviceID
    let cartes: [Carte]
    let choisir: (AudioDeviceID) -> Void
    @State private var volume: Float = 0

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbole).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Menu {
                ForEach(cartes) { c in
                    Button { choisir(c.id) } label: {
                        if c.id == actuelle { Label(c.nom, systemImage: "checkmark") } else { Text(c.nom) }
                    }
                }
            } label: {
                Text(Peripheriques.nom(actuelle)).font(.caption).lineLimit(1).truncationMode(.middle)
            }
            .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
            .frame(width: 130, alignment: .leading)
            .help(titre)
            if !sansVolume, VolumeCarte.lire(actuelle, sortie: sortie) != nil {
                Slider(value: Binding(get: { Double(volume) },
                                      set: { volume = Float($0); VolumeCarte.ecrire(actuelle, sortie: sortie, volume) }), in: 0...1)
                    .controlSize(.mini)
                    .accessibilityLabel(L("Volume: \(titre)", "Volume : \(titre)"))
                    .accessibilityValue("\(Int((volume * 100).rounded())) %")
                Text("\(Int((volume * 100).rounded())) %").font(.caption2).monospacedDigit().foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
            } else {
                Spacer(minLength: 0)
            }
        }
        .onAppear { volume = VolumeCarte.lire(actuelle, sortie: sortie) ?? 0 }
        .onChange(of: actuelle) { _, id in volume = VolumeCarte.lire(id, sortie: sortie) ?? 0 }
    }
}

private struct LigneApp: View {
    let bundle: String
    let nom: String
    let joue: Bool
    private let pupitre = Pupitre.shared
    private let session = Session.shared
    @State private var effetsOuverts = false

    var body: some View {
        let r = pupitre.reglage(bundle)
        HStack(spacing: 8) {
            // Clic sur l'icône : couper ou rétablir l'app.
            Button { pupitre.modifier(bundle, nom: nom) { $0.muet.toggle() } } label: {
                ZStack(alignment: .bottomTrailing) {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                            .opacity(r.muet ? 0.35 : 1)
                    }
                    if r.muet {
                        Image(systemName: "speaker.slash.fill").font(.system(size: 7, weight: .bold)).foregroundStyle(.red)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(r.muet ? L("Unmute \(nom)", "Rétablir le son de \(nom)") : L("Mute \(nom)", "Couper \(nom)"))
            .accessibilityLabel(r.muet ? L("Unmute \(nom)", "Rétablir le son de \(nom)") : L("Mute \(nom)", "Couper \(nom)"))
            Text(nom).font(.caption).lineLimit(1).frame(width: 70, alignment: .leading)
                .foregroundStyle(joue ? .primary : .secondary)
            Slider(value: Binding(get: { r.volume }, set: { v in pupitre.modifier(bundle, nom: nom) { $0.volume = (v * 20).rounded() / 20 } }),
                   in: 0...2)
                .controlSize(.mini)
                .help(L("Up to 200 %", "Jusqu'à 200 %"))
                .accessibilityLabel(L("Volume of \(nom)", "Volume de \(nom)"))
                .accessibilityValue("\(Int((r.volume * 100).rounded())) %")
            Text("\(Int((r.volume * 100).rounded())) %").font(.caption2).monospacedDigit()
                .foregroundStyle(r.volume > 1 ? Color.orange : .secondary).frame(width: 34, alignment: .trailing)
            // Effets de l'app (29/10) : égaliseur et Boost, en bulle.
            Button { effetsOuverts.toggle() } label: {
                Image(systemName: "slider.vertical.3")
                    .foregroundStyle(r.effets ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help(L("Effects for \(nom)", "Effets de \(nom)"))
            .accessibilityLabel(L("Effects for \(nom)", "Effets de \(nom)"))
            .popover(isPresented: $effetsOuverts, arrowEdge: .bottom) { EffetsApp(bundle: bundle, nom: nom) }
            Menu {
                Button { pupitre.modifier(bundle, nom: nom) { $0.sortieUID = "" } } label: {
                    if r.sortieUID.isEmpty { Label(L("Mac output", "Sortie du Mac"), systemImage: "checkmark") } else { Text(L("Mac output", "Sortie du Mac")) }
                }
                Divider()
                ForEach(session.cartesSortie.filter { $0.uid != Pilote.uid }) { c in
                    Button { pupitre.modifier(bundle, nom: nom) { $0.sortieUID = c.uid } } label: {
                        if c.uid == r.sortieUID { Label(c.nom, systemImage: "checkmark") } else { Text(c.nom) }
                    }
                }
                if !r.neutre {
                    Divider()
                    Button(L("Reset", "Remettre à 100 %")) { pupitre.remettre(bundle) }
                }
            } label: {
                Image(systemName: r.sortieUID.isEmpty ? "hifispeaker" : "hifispeaker.fill")
                    .foregroundStyle(r.sortieUID.isEmpty ? Color.secondary : Color.accentColor)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(r.sortieUID.isEmpty ? L("Plays on the Mac output", "Joue sur la sortie du Mac")
                  : L("Plays on ", "Joue sur ") + (Peripheriques.trouver(uid: r.sortieUID).map(Peripheriques.nom) ?? "?"))
        }
        .contextMenu {
            Button(r.epingle ? L("Unpin from the Panel", "Retirer du panneau") : L("Pin to the Panel", "Épingler dans le panneau")) {
                pupitre.modifier(bundle, nom: nom) { $0.epingle.toggle() }
            }
        }
    }
}

/// Bulle des effets d'une app : égaliseur 10 bandes avec préréglages, et
/// Boost (le module du Studio, mesuré au banc), appliqués à l'app seule.
struct EffetsApp: View {
    let bundle: String
    let nom: String
    /// Réglage imposé, pour les captures d'écran.
    var apercu: ReglageApp? = nil
    private let pupitre = Pupitre.shared

    var body: some View {
        let r = apercu ?? pupitre.reglage(bundle)
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Effects for \(nom)", "Effets de \(nom)")).font(.headline)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text(L("Equalizer", "Égaliseur"))
                    Spacer()
                    if r.egaliseur != nil {
                        Menu {
                            ForEach(ReglageApp.preregles, id: \.nom) { p in
                                Button(p.nom) { pupitre.modifier(bundle, nom: nom) { $0.egaliseur = p.bandes } }
                            }
                        } label: {
                            Text(L("Presets", "Préréglages")).font(.callout).foregroundStyle(.secondary)
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                    }
                    Toggle(L("Equalizer", "Égaliseur"), isOn: Binding(get: { r.egaliseur != nil },
                                                                      set: { on in pupitre.modifier(bundle, nom: nom) { $0.egaliseur = on ? ($0.egaliseur ?? ReglageApp.preregles[0].bandes) : nil } }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                if let bandes = r.egaliseur {
                    EgaliseurVue(bandes: Binding(get: { bandes },
                                                 set: { b in pupitre.modifier(bundle, nom: nom) { $0.egaliseur = b.map { ($0 * 2).rounded() / 2 } } }))
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L("Boost", "Boost"))
                    Spacer()
                    Toggle(L("Boost", "Boost"), isOn: Binding(get: { r.boost }, set: { on in pupitre.modifier(bundle, nom: nom) { $0.boost = on } }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                Text(L("Raises quiet passages toward a steady level, never above the ceiling.",
                       "Remonte les passages faibles vers un niveau régulier, sans jamais dépasser le plafond."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 340)
    }
}
