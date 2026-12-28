//
//  HoteAU.swift
//  Eko
//
//  Hôte d'Audio Units : liste les effets installés (ceux d'Apple et les
//  plugins tiers), les charge, les branche dans le moteur, garde leur état
//  et ouvre leur interface.
//

import AVFoundation
import AudioToolbox
import CoreAudioKit
import AppKit
import Synchronization

// MARK: Catalogue

enum CatalogueAU {
    /// Effets installés : type « aufx » (effet) et « aumf » (effet piloté
    /// en MIDI, utilisable comme effet). Apple d'abord, puis par marque et nom.
    static func effets() -> [IdentiteAU] {
        let types: Set<OSType> = [kAudioUnitType_Effect, kAudioUnitType_MusicEffect]
        let composants = AVAudioUnitComponentManager.shared().components { c, _ in
            types.contains(c.audioComponentDescription.componentType)
        }
        return composants.map { c in
            let d = c.audioComponentDescription
            return IdentiteAU(type: d.componentType, sousType: d.componentSubType, fabricant: d.componentManufacturer,
                              nom: c.name, marque: c.manufacturerName)
        }
        .sorted { a, b in
            let pa = a.fabricant == kAudioUnitManufacturer_Apple, pb = b.fabricant == kAudioUnitManufacturer_Apple
            if pa != pb { return pa }
            if a.marque != b.marque { return a.marque.localizedStandardCompare(b.marque) == .orderedAscending }
            return a.nom.localizedStandardCompare(b.nom) == .orderedAscending
        }
    }

    /// Plugins proposés : ceux de l'onglet Plugins des Réglages, sans les
    /// masqués ni les refusés par auval (29/10). Suit les installations.
    static var installes: [IdentiteAU] { Plugins.shared.visibles }

    static func description(_ i: IdentiteAU) -> AudioComponentDescription {
        AudioComponentDescription(componentType: i.type, componentSubType: i.sousType,
                                  componentManufacturer: i.fabricant, componentFlags: 0, componentFlagsMask: 0)
    }
}

// MARK: Instances

/// Une instance par module du canevas, gardée tant que le module existe :
/// l'interface du plugin et le moteur parlent à la même.
final class HoteAU {
    static let shared = HoteAU()
    private var instances: [UUID: AUAudioUnit] = [:]
    private var fenetres: [UUID: NSWindow] = [:]
    private let journal = Journal.shared

    /// L'instance du module, créée et restaurée au premier appel.
    func instance(_ n: Noeud) throws -> AUAudioUnit {
        if let u = instances[n.id] { return u }
        guard let i = n.reglages.au else { throw ErreurGraphe(description: L("No plug-in chosen", "Aucun plugin choisi")) }
        // Chargement dans le processus : synchrone, et le moteur peut
        // appeler le rendu sans aller-retour entre processus.
        let u = try AUAudioUnit(componentDescription: CatalogueAU.description(i), options: [])
        if let data = n.reglages.auEtat,
           let etat = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            u.fullState = etat
        }
        instances[n.id] = u
        journal.log("Audio Unit chargé : \(i.nom) (\(i.marque)), \(u.parameterTree?.allParameters.count ?? 0) paramètres")
        return u
    }

    /// État complet du plugin, pour l'enregistrer avec le profil.
    func etat(_ id: UUID) -> Data? {
        guard let u = instances[id], let e = u.fullState else { return nil }
        return try? PropertyListSerialization.data(fromPropertyList: e, format: .binary, options: 0)
    }

    var ids: [UUID] { Array(instances.keys) }

    func appliquerEtat(_ id: UUID, _ data: Data) {
        guard let u = instances[id],
              let etat = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return }
        u.fullState = etat
    }

    /// Préréglages d'usine du plugin (ceux que le fabricant fournit).
    func presetsUsine(_ n: Noeud) -> [AUAudioUnitPreset] {
        (try? instance(n))?.factoryPresets ?? []
    }

    func choisirPresetUsine(_ n: Noeud, _ p: AUAudioUnitPreset) {
        guard let u = try? instance(n) else { return }
        u.currentPreset = p
        Session.shared.retenirEtatAU(n.id)
    }

    // MARK: Fichiers .aupreset (28/10)

    /// Dossiers standard des préréglages d'un plugin, ceux que lisent Logic,
    /// GarageBand et MainStage : ~/Library/Audio/Presets/<marque>/<plugin>,
    /// puis le même sous /Library pour tous les comptes.
    static func dossiersPresets(_ i: IdentiteAU) -> [URL] {
        let gestion = FileManager.default
        return [gestion.urls(for: .libraryDirectory, in: .userDomainMask).first, URL(fileURLWithPath: "/Library", isDirectory: true)]
            .compactMap { $0?.appending(path: "Audio/Presets/\(Self.propre(i.marque))/\(Self.propre(i.nom))", directoryHint: .isDirectory) }
    }

    /// Une barre dans un nom de marque ou de plugin ferait un sous-dossier.
    private static func propre(_ s: String) -> String { s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") }

    /// Les .aupreset trouvés pour ce plugin, par nom.
    func presetsFichiers(_ n: Noeud) -> [URL] {
        guard let i = n.reglages.au else { return [] }
        return Self.dossiersPresets(i).flatMap { d in
            ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension.lowercased() == "aupreset" }
        }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    struct ErreurPreset: Error, CustomStringConvertible { let description: String }

    /// Charge un .aupreset : un dictionnaire d'état d'Audio Unit. Refusé s'il
    /// est fait pour un autre plugin (type, sous-type ou fabricant).
    func chargerPreset(_ n: Noeud, _ url: URL) throws {
        let u = try instance(n)
        guard let d = try? Data(contentsOf: url),
              let etat = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] else {
            throw ErreurPreset(description: L("Unreadable preset file.", "Fichier de préréglage illisible."))
        }
        if let i = n.reglages.au, let t = etat["type"] as? Int, let s = etat["subtype"] as? Int, let f = etat["manufacturer"] as? Int,
           (UInt32(truncatingIfNeeded: t), UInt32(truncatingIfNeeded: s), UInt32(truncatingIfNeeded: f)) != (i.type, i.sousType, i.fabricant) {
            throw ErreurPreset(description: L("This preset is for another plug-in.", "Ce préréglage est fait pour un autre plugin."))
        }
        u.fullState = etat
        Session.shared.retenirEtatAU(n.id)
        journal.log("Audio Unit : préréglage « \(url.deletingPathExtension().lastPathComponent) » chargé")
    }

    /// Écrit l'état du plugin en .aupreset dans le dossier standard, ou à
    /// l'adresse donnée. Rend le fichier écrit.
    @discardableResult
    func enregistrerPreset(_ n: Noeud, nom: String, vers url: URL? = nil) throws -> URL {
        let u = try instance(n)
        guard let i = n.reglages.au, var etat = u.fullState else {
            throw ErreurPreset(description: L("The plug-in gives no state.", "Le plugin ne donne pas son état."))
        }
        // Clés attendues par les autres apps, au cas où le plugin les omet.
        etat["name"] = nom
        if etat["type"] == nil { etat["type"] = Int(i.type) }
        if etat["subtype"] == nil { etat["subtype"] = Int(i.sousType) }
        if etat["manufacturer"] == nil { etat["manufacturer"] = Int(i.fabricant) }
        if etat["version"] == nil { etat["version"] = 0 }
        let cible: URL
        if let url { cible = url } else {
            guard let d = Self.dossiersPresets(i).first else { throw ErreurPreset(description: "Library") }
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            cible = d.appending(path: Self.propre(nom) + ".aupreset")
        }
        let donnees = try PropertyListSerialization.data(fromPropertyList: etat, format: .xml, options: 0)
        try donnees.write(to: cible, options: .atomic)
        journal.log("Audio Unit : préréglage « \(nom) » écrit (\(donnees.count) octets)")
        return cible
    }

    func liberer(_ id: UUID) {
        fenetres[id]?.close()
        fenetres[id] = nil
        instances[id]?.deallocateRenderResources()
        instances[id] = nil
    }

    func traitement(_ n: Noeud, fe: Double) throws -> TraitementAU {
        try TraitementAU(unite: instance(n), fe: fe)
    }

    /// Ouvre l'interface du plugin dans sa propre fenêtre. Sans interface
    /// propre, la vue générique d'Apple, qui liste tous les paramètres.
    func ouvrirInterface(_ n: Noeud) {
        if let f = fenetres[n.id] { f.makeKeyAndOrderFront(nil); NSApp.activate(); return }
        guard let u = try? instance(n) else { return }
        u.requestViewController { [weak self] vc in
            DispatchQueue.main.async {
                guard let self else { return }
                let controleur: NSViewController
                if let vc {
                    controleur = vc
                } else {
                    let g = AUGenericViewController()
                    g.auAudioUnit = u
                    controleur = g
                }
                // 480 × 320 si le plugin ne donne pas de taille : la vue
                // générique d'Apple tient sans défiler pour une dizaine de paramètres.
                let taille = controleur.preferredContentSize == .zero ? NSSize(width: 480, height: 320) : controleur.preferredContentSize
                let f = NSWindow(contentRect: NSRect(origin: .zero, size: taille),
                                 styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
                f.title = n.nom
                f.contentViewController = controleur
                f.isReleasedWhenClosed = false
                f.center()
                let id = n.id
                NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: f, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.fenetres[id] = nil
                        // Fenêtre fermée : on garde ce que l'on a réglé dedans.
                        Session.shared.retenirEtatAU(id)
                    }
                }
                self.fenetres[id] = f
                f.makeKeyAndOrderFront(nil)
                NSApp.activate()
            }
        }
    }
}

// MARK: Rendu dans le moteur

/// Branche un Audio Unit dans la chaîne : le tampon reçu est donné au plugin
/// comme entrée, sa sortie remplace le tampon. Aucune allocation pendant le
/// rendu : liste de tampons, sorties et bloc d'entrée sont préparés ici.
nonisolated final class TraitementAU: Traitement, @unchecked Sendable {
    let unite: AUAudioUnit
    private let rendu: AURenderBlock
    private let liste: UnsafeMutableAudioBufferListPointer
    private let sortieG = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
    private let sortieD = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
    private var entreeG: UnsafeMutablePointer<Float>?
    private var entreeD: UnsafeMutablePointer<Float>?
    private var horodatage = AudioTimeStamp()
    private var tirer: AURenderPullInputBlock?
    /// Position en images, lue par le contexte musical du plugin.
    private var position: UnsafeMutablePointer<Double>?
    /// Rendus refusés par le plugin : le son passe alors sans effet.
    let erreurs = Atomic<Int>(0)
    /// Dernier code d'erreur rendu par le plugin, pour le journal.
    let dernierStatut = Atomic<Int32>(0)

    init(unite: AUAudioUnit, fe: Double) throws {
        self.unite = unite
        guard let format = AVAudioFormat(standardFormatWithSampleRate: fe, channels: 2) else {
            throw ErreurGraphe(description: "format \(fe) Hz")
        }
        if unite.renderResourcesAllocated { unite.deallocateRenderResources() }
        if unite.inputBusses.count > 0 {
            try unite.inputBusses[0].setFormat(format)
            // Bus d'entrée activé : sans cela, les plugins Apple (version 2,
            // vus à travers AUAudioUnit) répondent -10876, « pas de connexion »,
            // et ne demandent jamais l'entrée (banc du 25/10).
            unite.inputBusses[0].isEnabled = true
        }
        try unite.outputBusses[0].setFormat(format)
        unite.outputBusses[0].isEnabled = true
        // 4096 images : le plus grand tampon que le moteur transmet.
        unite.maximumFramesToRender = AUAudioFrameCount(imagesMaxParTampon)
        // Tempo de l'hôte, pour les plugins qui le suivent (délais et
        // trémolos calés sur la mesure) : 120 battements par minute en 4/4,
        // le tempo par défaut des stations audio ; position tirée de l'horloge.
        let tempo = 120.0
        let horloge = UnsafeMutablePointer<Double>.allocate(capacity: 1)
        horloge.initialize(to: 0)
        position = horloge
        unite.musicalContextBlock = { bpm, numerateur, denominateur, battement, decalage, debutMesure in
            let temps = horloge.pointee / fe * tempo / 60
            bpm?.pointee = tempo
            numerateur?.pointee = 4
            denominateur?.pointee = 4
            battement?.pointee = temps
            decalage?.pointee = 0
            debutMesure?.pointee = (temps / 4).rounded(.down) * 4
            return true
        }
        try unite.allocateRenderResources()
        rendu = unite.renderBlock
        liste = AudioBufferList.allocate(maximumBuffers: 2)
        sortieG.initialize(repeating: 0, count: imagesMaxParTampon)
        sortieD.initialize(repeating: 0, count: imagesMaxParTampon)
        horodatage.mFlags = .sampleTimeValid
        tirer = { [unowned self] _, _, n, _, donnees in
            let l = UnsafeMutableAudioBufferListPointer(donnees)
            for k in 0..<min(2, l.count) {
                // Pas de tableau ici : on est sur le fil audio, aucune allocation.
                guard let src = k == 0 ? self.entreeG : self.entreeD else { continue }
                if let dst = l[k].mData {
                    dst.assumingMemoryBound(to: Float.self).update(from: src, count: Int(n))
                } else {
                    l[k].mData = UnsafeMutableRawPointer(src)
                }
                l[k].mDataByteSize = n * 4
            }
            return noErr
        }
    }
    deinit {
        liste.unsafeMutablePointer.deallocate()
        sortieG.deallocate(); sortieD.deallocate()
        position?.deallocate()
    }

    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        entreeG = g; entreeD = d
        let octets = UInt32(n * 4)
        liste[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: octets, mData: UnsafeMutableRawPointer(sortieG))
        liste[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: octets, mData: UnsafeMutableRawPointer(sortieD))
        var drapeaux = AudioUnitRenderActionFlags()
        let statut = rendu(&drapeaux, &horodatage, AUAudioFrameCount(n), 0, liste.unsafeMutablePointer, tirer)
        horodatage.mSampleTime += Double(n)
        position?.pointee = horodatage.mSampleTime
        guard statut == noErr else {
            _ = erreurs.add(1, ordering: .relaxed)
            dernierStatut.store(statut, ordering: .relaxed)
            return
        }
        // Le plugin peut rendre dans ses propres tampons : on lit là où il a écrit.
        if let s = liste[0].mData { g.update(from: s.assumingMemoryBound(to: Float.self), count: n) }
        if let s = liste[1].mData { d.update(from: s.assumingMemoryBound(to: Float.self), count: n) }
    }
}
