//
//  EncodeurMP3.swift
//  Eko
//
//  Fichier MP3 écrit avec LAME 3.100 (LAME.framework, licence LGPL) : utilisé
//  par l'Enregistreur et par l'export de l'Éditeur (28/10).
//

import Foundation
import LAME

nonisolated final class EncodeurMP3: @unchecked Sendable {
    /// 4096 images par appel à LAME : la taille des tampons d'Eko.
    static let bloc = 4096
    /// Place sûre en sortie selon la documentation de LAME : 1,25 × images
    /// + 7200 octets.
    static let tailleSortie = 5 * bloc / 4 + 7200

    private let encodeur: OpaquePointer
    private let fichier: FileHandle
    private let sortie = UnsafeMutablePointer<UInt8>.allocate(capacity: tailleSortie)
    private var ferme = false
    let url: URL

    static var version: String { String(cString: enki_mp3_version()) }

    /// MP3 ne connaît que 32, 44,1 et 48 kHz (MPEG-1) : au-delà, LAME
    /// rééchantillonne vers 48 kHz.
    static func frequenceFichier(_ voulue: Double) -> Double { min(voulue, 48_000) }

    init(url: URL, fe: Double, feFichier: Double, qualite: QualiteMP3) throws {
        let (vbr, valeur) = qualite.lame
        guard let e = enki_mp3_ouvrir(Int32(fe), Int32(Self.frequenceFichier(feFichier)), vbr ? 1 : 0, Int32(valeur)) else {
            throw ErreurMP3(message: "réglages refusés par LAME (\(Int(fe)) Hz, \(qualite))")
        }
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let h = try? FileHandle(forWritingTo: url) else {
            enki_mp3_fermer(e)
            throw ErreurMP3(message: "fichier impossible à créer : \(url.lastPathComponent)")
        }
        encodeur = e; fichier = h; self.url = url
    }

    deinit {
        if !ferme { terminer() }
        sortie.deallocate()
    }

    /// Encode des échantillons de -1 à 1, par blocs de 4096 images.
    func encoder(_ g: UnsafePointer<Float>, _ d: UnsafePointer<Float>, _ n: Int) {
        var i = 0
        while i < n {
            let m = min(Self.bloc, n - i)
            let k = enki_mp3_encoder(encodeur, g + i, d + i, Int32(m), sortie, Int32(Self.tailleSortie))
            if k > 0 { fichier.write(Data(bytesNoCopy: sortie, count: Int(k), deallocator: .none)) }
            i += m
        }
    }

    /// Vide LAME, réécrit la première trame (durée et lecture sans blanc),
    /// puis ferme le fichier.
    func terminer() {
        guard !ferme else { return }
        ferme = true
        let k = enki_mp3_finir(encodeur, sortie, Int32(Self.tailleSortie))
        if k > 0 { fichier.write(Data(bytesNoCopy: sortie, count: Int(k), deallocator: .none)) }
        let t = enki_mp3_entete(encodeur, sortie, Int32(Self.tailleSortie))
        if t > 0 {
            try? fichier.seek(toOffset: 0)
            fichier.write(Data(bytesNoCopy: sortie, count: Int(t), deallocator: .none))
        }
        try? fichier.close()
        enki_mp3_fermer(encodeur)
    }
}

struct ErreurMP3: Error, CustomStringConvertible {
    let message: String
    var description: String { "MP3 : " + message }
}
