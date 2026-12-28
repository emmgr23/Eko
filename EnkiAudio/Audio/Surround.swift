//
//  Surround.swift
//  Eko
//
//  Le son d'un film en 5.1 ou 7.1 (27/10). Une source qui reçoit plus de
//  2 canaux (la carte Eko en 7.1) garde ses 8 canaux à part dans un
//  CanauxSource ; le reste du Studio reçoit leur mélange en stéréo, et le
//  module « Canaux 7.1 » en extrait ceux qu'on a choisis.
//
//  Ordre des canaux, celui des fichiers 7.1 et du pilote : 0 avant gauche,
//  1 avant droit, 2 centre, 3 basses (LFE), 4 arrière gauche, 5 arrière
//  droit, 6 côté gauche, 7 côté droit.
//

import Foundation
import Synchronization
import CoreAudio

nonisolated enum CanalFilm: Int, CaseIterable, Identifiable {
    // Les 8 premiers gardent leur bit d'avant le 27/10 (profils enregistrés).
    case avantGauche, avantDroit, centre, basses, surroundGauche, surroundDroit, coteGauche, coteDroit
    case arriereCentre, hautAvantGauche, hautAvantDroit, hautArriereGauche, hautArriereDroit
    var id: Int { rawValue }
    var masque: UInt16 { 1 << UInt16(rawValue) }

    /// 0 : à gauche ; 1 : à droite ; nil : des deux côtés (centre, basses,
    /// arrière centre).
    var cote: Int? {
        switch self {
        case .avantGauche, .surroundGauche, .coteGauche, .hautAvantGauche, .hautArriereGauche: 0
        case .avantDroit, .surroundDroit, .coteDroit, .hautAvantDroit, .hautArriereDroit: 1
        case .centre, .basses, .arriereCentre: nil
        }
    }

    var enHauteur: Bool { rawValue >= CanalFilm.hautAvantGauche.rawValue }

    /// L'étiquette Core Audio que la carte annonce pour ce canal.
    var etiquette: AudioChannelLabel {
        switch self {
        case .avantGauche: kAudioChannelLabel_Left
        case .avantDroit: kAudioChannelLabel_Right
        case .centre: kAudioChannelLabel_Center
        case .basses: kAudioChannelLabel_LFEScreen
        case .surroundGauche: kAudioChannelLabel_LeftSurround
        case .surroundDroit: kAudioChannelLabel_RightSurround
        case .coteGauche: kAudioChannelLabel_LeftSurroundDirect
        case .coteDroit: kAudioChannelLabel_RightSurroundDirect
        case .arriereCentre: kAudioChannelLabel_CenterSurround
        case .hautAvantGauche: kAudioChannelLabel_VerticalHeightLeft
        case .hautAvantDroit: kAudioChannelLabel_VerticalHeightRight
        case .hautArriereGauche: kAudioChannelLabel_TopBackLeft
        case .hautArriereDroit: kAudioChannelLabel_TopBackRight
        }
    }

    static func depuis(etiquette e: AudioChannelLabel) -> CanalFilm? { allCases.first { $0.etiquette == e } }

    /// Où part ce canal dans la sortie stéréo du module.
    @MainActor var destination: String {
        switch cote {
        case 0: L("to the left", "à gauche")
        case 1: L("to the right", "à droite")
        default: L("to both sides", "des deux côtés")
        }
    }

    @MainActor var nom: String {
        switch self {
        case .avantGauche: L("Front left", "Avant gauche")
        case .avantDroit: L("Front right", "Avant droit")
        case .centre: L("Center", "Centre")
        case .basses: L("Subwoofer", "Basses")
        case .surroundGauche: L("Rear left", "Arrière gauche")
        case .surroundDroit: L("Rear right", "Arrière droit")
        case .coteGauche: L("Side left", "Côté gauche")
        case .coteDroit: L("Side right", "Côté droit")
        case .arriereCentre: L("Rear center", "Arrière centre")
        case .hautAvantGauche: L("Top front left", "Haut avant gauche")
        case .hautAvantDroit: L("Top front right", "Haut avant droit")
        case .hautArriereGauche: L("Top rear left", "Haut arrière gauche")
        case .hautArriereDroit: L("Top rear right", "Haut arrière droit")
        }
    }

    /// Nom court sur le schéma de la salle.
    @MainActor var court: String {
        switch self {
        case .avantGauche: L("Front L", "Avant G")
        case .avantDroit: L("Front R", "Avant D")
        case .centre: L("Center", "Centre")
        case .basses: L("Sub", "Basses")
        case .surroundGauche: L("Rear L", "Arrière G")
        case .surroundDroit: L("Rear R", "Arrière D")
        case .coteGauche: L("Side L", "Côté G")
        case .coteDroit: L("Side R", "Côté D")
        case .arriereCentre: L("Rear C", "Arrière C")
        case .hautAvantGauche: L("Top FL", "Haut av. G")
        case .hautAvantDroit: L("Top FR", "Haut av. D")
        case .hautArriereGauche: L("Top RL", "Haut arr. G")
        case .hautArriereDroit: L("Top RR", "Haut arr. D")
        }
    }
}

/// Les dispositions de la carte Eko, les mêmes que dans le pilote.
nonisolated enum DispositionFilm: String, CaseIterable, Identifiable {
    case d20 = "2.0", d21 = "2.1", d30 = "3.0", d31 = "3.1", d40 = "4.0", d41 = "4.1"
    case d50 = "5.0", d51 = "5.1", d61 = "6.1", d71 = "7.1", d714 = "7.1.4"
    var id: String { rawValue }

    var canaux: [CanalFilm] {
        switch self {
        case .d20: [.avantGauche, .avantDroit]
        case .d21: [.avantGauche, .avantDroit, .basses]
        case .d30: [.avantGauche, .avantDroit, .centre]
        case .d31: [.avantGauche, .avantDroit, .centre, .basses]
        case .d40: [.avantGauche, .avantDroit, .surroundGauche, .surroundDroit]
        case .d41: [.avantGauche, .avantDroit, .basses, .surroundGauche, .surroundDroit]
        case .d50: [.avantGauche, .avantDroit, .centre, .surroundGauche, .surroundDroit]
        case .d51: [.avantGauche, .avantDroit, .centre, .basses, .surroundGauche, .surroundDroit]
        case .d61: [.avantGauche, .avantDroit, .centre, .basses, .surroundGauche, .surroundDroit, .arriereCentre]
        case .d71: [.avantGauche, .avantDroit, .centre, .basses, .surroundGauche, .surroundDroit, .coteGauche, .coteDroit]
        case .d714: [.avantGauche, .avantDroit, .centre, .basses, .surroundGauche, .surroundDroit, .coteGauche, .coteDroit,
                     .hautAvantGauche, .hautAvantDroit, .hautArriereGauche, .hautArriereDroit]
        }
    }

    var masque: UInt16 { canaux.reduce(0) { $0 | $1.masque } }

    @MainActor var detail: String {
        switch self {
        case .d20: L("Stereo", "Stéréo")
        case .d21: L("Stereo and subwoofer", "Stéréo et caisson")
        case .d30: L("Stereo and center", "Stéréo et centre")
        case .d31: L("Stereo, center and subwoofer", "Stéréo, centre et caisson")
        case .d40: L("Quadraphonic", "Quadriphonie")
        case .d41: L("Quadraphonic and subwoofer", "Quadriphonie et caisson")
        case .d50: L("Home cinema without subwoofer", "Home cinéma sans caisson")
        case .d51: L("Home cinema", "Home cinéma")
        case .d61: L("Home cinema with rear center", "Home cinéma et arrière centre")
        case .d71: L("Home cinema with sides", "Home cinéma et côtés")
        case .d714: L("Dolby Atmos, 4 speakers up high", "Dolby Atmos, 4 enceintes en hauteur")
        }
    }
}

/// Les canaux d'une source, valables pendant le traitement d'un tampon.
nonisolated final class CanauxSource: @unchecked Sendable {
    /// 12 canaux reçus au plus (7.1.4), 13 canaux connus.
    static let maximum = 12
    static let connus = CanalFilm.allCases.count
    /// -3 dB pour le centre et les basses envoyés des deux côtés : le
    /// coefficient du mélange stéréo de la norme ITU-R BS.775.
    static let coefCentre: Float = 0.7071
    /// Tous les canaux : le mélange stéréo complet.
    static let tous: UInt16 = 0x1FFF

    /// Un plan par canal connu (CanalFilm), zéro s'il n'est pas reçu.
    private let plans = UnsafeMutablePointer<UnsafeMutablePointer<Float>>.allocate(capacity: connus)
    /// Canal de chaque tampon reçu, d'après la disposition annoncée par la
    /// carte ; posé avant le démarrage.
    var roles: [CanalFilm?] = [.avantGauche, .avantDroit]
    private let zeros = UnsafeMutablePointer<Float>.allocate(capacity: imagesMaxParTampon)
    /// Canaux réellement reçus (2 pour une source stéréo, 8 en 7.1).
    private(set) var nombre = 2
    /// Crête de chaque canal connu, qui retombe doucement (schéma, journal).
    let niveaux = (0..<connus).map { _ in FlottantAtomique(0) }
    let nombreVu = Atomic<Int>(2)
    /// Canaux reçus, un bit par CanalFilm.
    let presentsVus = Atomic<UInt16>(0b11)

    init() {
        zeros.initialize(repeating: 0, count: imagesMaxParTampon)
        for i in 0..<Self.connus { plans[i] = zeros }
    }
    deinit { plans.deallocate(); zeros.deallocate() }

    /// Les canaux du tampon qui arrive ; les absents valent zéro.
    func annoncer(_ liste: UnsafeMutableAudioBufferListPointer, _ n: Int) {
        nombre = min(Self.maximum, liste.count)
        for i in 0..<Self.connus { plans[i] = zeros }
        var presents: UInt16 = 0
        for i in 0..<nombre {
            guard i < roles.count, let c = roles[i], let p = liste[i].mData?.assumingMemoryBound(to: Float.self) else { continue }
            plans[c.rawValue] = p
            presents |= c.masque
        }
        presentsVus.store(presents, ordering: .relaxed)
        mesurer(n)
    }

    /// Source stéréo : gauche et droite seulement.
    func annoncer(g: UnsafeMutablePointer<Float>, d: UnsafeMutablePointer<Float>, _ n: Int) {
        nombre = 2
        plans[0] = g; plans[1] = d
        for i in 2..<Self.connus { plans[i] = zeros }
        presentsVus.store(0b11, ordering: .relaxed)
        mesurer(n)
    }

    /// Canaux fabriqués par un module (Stéréo vers surround) : posés une fois,
    /// avant le démarrage ; leurs tampons restent les mêmes.
    func fixer(_ donnes: [CanalFilm: UnsafeMutablePointer<Float>]) {
        var presents: UInt16 = 0
        for i in 0..<Self.connus { plans[i] = zeros }
        for (c, p) in donnes { plans[c.rawValue] = p; presents |= c.masque }
        nombre = donnes.count
        presentsVus.store(presents, ordering: .relaxed)
    }

    /// Le plan d'un canal reçu, nil s'il est absent (pour le 3D au casque).
    func plan(_ c: CanalFilm) -> UnsafeMutablePointer<Float>? {
        let p = plans[c.rawValue]
        return p == zeros ? nil : p
    }

    /// Les plans fixés viennent d'être remplis.
    func publier(_ n: Int) { mesurer(n) }

    private func mesurer(_ n: Int) {
        nombreVu.store(nombre, ordering: .relaxed)
        for i in 0..<Self.connus where plans[i] != zeros {
            let p = plans[i]
            var c: Float = 0
            for k in 0..<n { c = max(c, abs(p[k])) }
            // Retombée de 10 % par tampon (environ 1 s pour disparaître).
            niveaux[i].valeur = max(c, niveaux[i].valeur * 0.9)
        }
    }

    /// Mélange les canaux choisis en stéréo : ceux de gauche à gauche, ceux
    /// de droite à droite, centre, basses et arrière centre des deux côtés à
    /// -3 dB. Échantillon par échantillon : g et d peuvent être des plans.
    func mixer(_ selection: UInt16, _ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        var gauche: [UnsafeMutablePointer<Float>] = [], droite: [UnsafeMutablePointer<Float>] = [], milieu: [UnsafeMutablePointer<Float>] = []
        for c in CanalFilm.allCases where selection & c.masque != 0 && plans[c.rawValue] != zeros {
            switch c.cote {
            case 0: gauche.append(plans[c.rawValue])
            case 1: droite.append(plans[c.rawValue])
            default: milieu.append(plans[c.rawValue])
            }
        }
        let k = Self.coefCentre
        for i in 0..<n {
            var l: Float = 0, r: Float = 0
            for p in gauche { l += p[i] }
            for p in droite { r += p[i] }
            for p in milieu { let x = p[i] * k; l += x; r += x }
            g[i] = l; d[i] = r
        }
    }
}

/// Le module « Canaux 7.1 » : remplace le son reçu par les canaux choisis
/// de la source, mélangés en stéréo.
nonisolated final class ExtraitCanaux: Traitement {
    let source: CanauxSource
    let selection = Atomic<UInt16>(0b11)
    init(source: CanauxSource) { self.source = source }
    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        source.mixer(selection.load(ordering: .relaxed), g, d, n)
    }
}
