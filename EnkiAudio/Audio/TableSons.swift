//
//  TableSons.swift
//  Eko
//
//  Table de sons (13/11) : 8 sons (jingles, alertes, bruitages) lancés d'un
//  clic sur le bloc, d'une touche de Stream Deck ou d'une commande, joués
//  dans la chaîne comme n'importe quelle source.
//

import AVFoundation
import Foundation
import Synchronization

/// Ce qui produit du son sans carte (Tonalité, Table de sons) : appelé par
/// le minuteur de la source toutes les 5 ms.
nonisolated protocol ProducteurSon: AnyObject {
    func remplir(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int, fe: Double)
}

extension Generateur: ProducteurSon {}

nonisolated final class TableSons: ProducteurSon, @unchecked Sendable {
    /// 8 sons : deux rangées de 4 touches, comme une Stream Deck Mini à deux pages.
    static let nombre = 8
    /// 30 s au plus par son : 11,5 Mo à 48 kHz en stéréo, 92 Mo pour les 8.
    static let dureeMax = 30.0

    /// Sons décodés à la fréquence de la session, remplacés d'un bloc.
    private let sons = Mutex<[(g: [Float], d: [Float])?]>(Array(repeating: nil, count: nombre))
    /// Appuis en attente (numéro de son, -1 : tout arrêter), lus par le fil audio.
    private let appuis = Mutex<[Int]>([])
    let gains = (0..<nombre).map { _ in FlottantAtomique(1) }
    let boucles = Atomic<UInt32>(0)
    /// Sons en cours, un bit par son, pour le bloc.
    let enLecture = Atomic<UInt32>(0)
    /// Fil audio seulement : position de lecture de chaque son (nil : arrêté).
    private var positions: [Int?] = Array(repeating: nil, count: nombre)

    func regler(volumesDB: [Double], boucle: [Bool]) {
        for k in 0..<Self.nombre { gains[k].valeur = dbVersLineaire(k < volumesDB.count ? volumesDB[k] : 0) }
        var m: UInt32 = 0
        for k in 0..<min(Self.nombre, boucle.count) where boucle[k] { m |= 1 << k }
        boucles.store(m, ordering: .relaxed)
    }

    /// Un appui : lance le son, ou l'arrête s'il joue déjà.
    func appuyer(_ k: Int) { appuis.withLock { $0.append(k) } }
    func toutArreter() { appuis.withLock { $0.append(-1) } }

    /// Décode les fichiers hors du fil audio, à la fréquence fe, en stéréo.
    /// Rend, pour chaque son, sa durée lue ou la raison de l'échec.
    @concurrent
    func charger(_ chemins: [String], fe: Double) async -> [String] {
        var lus: [(g: [Float], d: [Float])?] = Array(repeating: nil, count: Self.nombre)
        var bilan: [String] = []
        for k in 0..<min(Self.nombre, chemins.count) where !chemins[k].isEmpty {
            do {
                lus[k] = try Self.decoder(URL(fileURLWithPath: chemins[k]), fe: fe)
                bilan.append(String(format: "%d : %.1f s", k + 1, Double(lus[k]!.g.count) / fe))
            } catch {
                bilan.append("\(k + 1) : \(error.localizedDescription)")
            }
        }
        sons.withLock { $0 = lus }
        return bilan
    }

    static func decoder(_ url: URL, fe: Double) throws -> (g: [Float], d: [Float]) {
        let f = try AVAudioFile(forReading: url)
        guard let sortie = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: fe, channels: 2, interleaved: false),
              let conv = AVAudioConverter(from: f.processingFormat, to: sortie) else { throw ErreurGraphe(description: "format non lu") }
        let max = Int(dureeMax * fe)
        guard let out = AVAudioPCMBuffer(pcmFormat: sortie, frameCapacity: AVAudioFrameCount(max)) else { throw ErreurGraphe(description: "mémoire") }
        var fini = false
        var erreur: NSError?
        let lot = AVAudioFrameCount(8192)
        conv.convert(to: out, error: &erreur) { _, statut in
            guard !fini, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: lot) else { statut.pointee = .endOfStream; return nil }
            do { try f.read(into: b, frameCount: lot) } catch { fini = true; statut.pointee = .endOfStream; return nil }
            if b.frameLength == 0 { fini = true; statut.pointee = .endOfStream; return nil }
            statut.pointee = .haveData
            return b
        }
        if let erreur { throw erreur }
        let n = Int(out.frameLength)
        guard n > 0, let c = out.floatChannelData else { throw ErreurGraphe(description: "fichier vide") }
        return (Array(UnsafeBufferPointer(start: c[0], count: n)), Array(UnsafeBufferPointer(start: c[1], count: n)))
    }

    func remplir(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int, fe: Double) {
        g.update(repeating: 0, count: n); d.update(repeating: 0, count: n)
        // Le verrou ne protège qu'un échange de tableau : quelques
        // microsecondes, jamais d'allocation sur ce fil.
        let a = appuis.withLock { l -> [Int] in let x = l; l.removeAll(keepingCapacity: true); return x }
        for k in a {
            if k < 0 { for j in 0..<Self.nombre { positions[j] = nil }; continue }
            guard k < Self.nombre else { continue }
            positions[k] = positions[k] == nil ? 0 : nil
        }
        let boucle = boucles.load(ordering: .relaxed)
        var masque: UInt32 = 0
        sons.withLock { s in
            for k in 0..<Self.nombre {
                guard let p0 = positions[k], let son = s[k] else { positions[k] = nil; continue }
                let gain = gains[k].valeur, total = son.g.count
                var p = p0, i = 0
                while i < n {
                    if p >= total {
                        if boucle & (1 << k) != 0 { p = 0 } else { break }
                    }
                    let m = min(n - i, total - p)
                    son.g.withUnsafeBufferPointer { sg in son.d.withUnsafeBufferPointer { sd in
                        for j in 0..<m { g[i + j] += sg[p + j] * gain; d[i + j] += sd[p + j] * gain }
                    } }
                    i += m; p += m
                }
                if p >= total && boucle & (1 << k) == 0 { positions[k] = nil } else { positions[k] = p; masque |= 1 << k }
            }
        }
        enLecture.store(masque, ordering: .relaxed)
    }
}
