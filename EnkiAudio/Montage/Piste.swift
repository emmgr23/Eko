//
//  Piste.swift
//  Eko
//
//  Moteur du Montage : un fichier audio entier en mémoire (deux canaux en
//  Float), des modifications réversibles et l'export. Le fichier d'origine
//  n'est jamais touché : on exporte toujours vers un nouveau fichier.
//

import Foundation
import AudioToolbox
import Accelerate

/// Le son en cours de montage. Toujours en stéréo : un fichier mono est
/// recopié sur les deux canaux à l'ouverture.
nonisolated struct Piste: Sendable {
    var g: [Float]
    var d: [Float]
    var fe: Double
    /// Format et canaux d'origine, pour l'afficher (« MP3 · 44,1 kHz · stéréo »).
    var origine: String = ""
    var canauxOrigine: Int = 2

    var images: Int { g.count }
    var duree: Double { fe > 0 ? Double(images) / fe : 0 }

    /// Crête des deux canaux sur une plage. Accelerate : une boucle Swift
    /// mettait 4 s sur 10 min de son en Debug.
    func crete(_ r: Range<Int>) -> Float {
        guard !r.isEmpty else { return 0 }
        var cg: Float = 0, cd: Float = 0
        g.withUnsafeBufferPointer { vDSP_maxmgv($0.baseAddress! + r.lowerBound, 1, &cg, vDSP_Length(r.count)) }
        d.withUnsafeBufferPointer { vDSP_maxmgv($0.baseAddress! + r.lowerBound, 1, &cd, vDSP_Length(r.count)) }
        return max(cg, cd)
    }
}

/// Une modification : la plage [debut, debut + longueur) est remplacée par
/// `g` et `d`, de n'importe quelle longueur. L'appliquer rend son inverse,
/// si bien qu'annuler et rétablir sont la même opération. On ne garde que la
/// plage touchée : un fondu de 2 s sur un morceau de 10 min coûte 2 s de
/// mémoire, pas 10 min.
nonisolated struct Modification: Sendable {
    var debut: Int
    var longueur: Int
    var g: [Float]
    var d: [Float]

    var octets: Int { (g.count + d.count) * MemoryLayout<Float>.size }
}

nonisolated extension Piste {
    @discardableResult
    mutating func appliquer(_ m: Modification) -> Modification {
        let r = m.debut..<(m.debut + m.longueur)
        let inverse = Modification(debut: m.debut, longueur: m.g.count, g: Array(g[r]), d: Array(d[r]))
        g.replaceSubrange(r, with: m.g)
        d.replaceSubrange(r, with: m.d)
        return inverse
    }

    /// Applique une suite et rend la suite inverse, dans l'ordre où il faut
    /// l'appliquer pour revenir en arrière.
    mutating func appliquer(_ suite: [Modification]) -> [Modification] {
        suite.map { appliquer($0) }.reversed()
    }
}

// MARK: Opérations

/// Chaque opération rend les modifications à appliquer, sans rien changer :
/// le document les applique et garde l'inverse pour Annuler.
nonisolated enum Operations {
    /// Supprimer la sélection.
    static func supprimer(_ p: Piste, _ s: Range<Int>) -> [Modification] {
        [Modification(debut: s.lowerBound, longueur: s.count, g: [], d: [])]
    }

    /// Garder la sélection : la fin d'abord, pour que le début ne bouge pas.
    static func garder(_ p: Piste, _ s: Range<Int>) -> [Modification] {
        [Modification(debut: s.upperBound, longueur: p.images - s.upperBound, g: [], d: []),
         Modification(debut: 0, longueur: s.lowerBound, g: [], d: [])]
    }

    /// Multiplie la plage par un facteur constant.
    private static func multiplier(_ p: Piste, _ s: Range<Int>, _ k: Float) -> [Modification] {
        // Plage vide : rien à changer (baseAddress serait nul, audit du 17/11).
        guard !s.isEmpty else { return [] }
        var g = Array(p.g[s]), d = Array(p.d[s])
        var k = k
        let n = vDSP_Length(s.count)
        g.withUnsafeMutableBufferPointer { vDSP_vsmul($0.baseAddress!, 1, &k, $0.baseAddress!, 1, n) }
        d.withUnsafeMutableBufferPointer { vDSP_vsmul($0.baseAddress!, 1, &k, $0.baseAddress!, 1, n) }
        return [Modification(debut: s.lowerBound, longueur: s.count, g: g, d: d)]
    }

    /// Multiplie la plage, échantillon par échantillon, par une courbe.
    private static func multiplier(_ p: Piste, _ s: Range<Int>, courbe: [Float]) -> [Modification] {
        guard !s.isEmpty, courbe.count >= s.count else { return [] }
        var g = Array(p.g[s]), d = Array(p.d[s])
        let n = vDSP_Length(s.count)
        courbe.withUnsafeBufferPointer { c in
            g.withUnsafeMutableBufferPointer { vDSP_vmul($0.baseAddress!, 1, c.baseAddress!, 1, $0.baseAddress!, 1, n) }
            d.withUnsafeMutableBufferPointer { vDSP_vmul($0.baseAddress!, 1, c.baseAddress!, 1, $0.baseAddress!, 1, n) }
        }
        return [Modification(debut: s.lowerBound, longueur: s.count, g: g, d: d)]
    }

    static func silence(_ p: Piste, _ s: Range<Int>) -> [Modification] {
        [Modification(debut: s.lowerBound, longueur: s.count,
                      g: [Float](repeating: 0, count: s.count), d: [Float](repeating: 0, count: s.count))]
    }

    static func gain(_ p: Piste, _ s: Range<Int>, dB: Double) -> [Modification] {
        multiplier(p, s, Float(pow(10, dB / 20)))
    }

    /// Normaliser : la crête de la plage amenée à `cible` dBFS. -1 dBFS par
    /// défaut (0,891) : la marge que demandent Apple Music et Spotify pour
    /// éviter l'écrêtage au décodage de l'AAC et du MP3. Rien si la plage
    /// est muette.
    static func normaliser(_ p: Piste, _ s: Range<Int>, cible: Double = -1) -> [Modification]? {
        let c = p.crete(s)
        guard c > 0 else { return nil }
        return multiplier(p, s, Float(pow(10, cible / 20)) / c)
    }

    /// Fondu en cosinus surélevé, (1 - cos πt) / 2 : départ et arrivée en
    /// douceur, sans le « clic » de pente d'un fondu linéaire.
    static func fondu(_ p: Piste, _ s: Range<Int>, entree: Bool) -> [Modification] {
        let n = s.count
        // t de 0 à 1 (entrée) ou de 1 à 0 (sortie), puis (1 - cos πt) / 2.
        var courbe = [Float](repeating: 0, count: n)
        var depart: Float = entree ? 0 : 1
        var pas: Float = (entree ? 1 : -1) / Float(max(1, n - 1))
        var pi = Float.pi, moitie: Float = -0.5, decalage: Float = 0.5
        var compte = Int32(n)
        courbe.withUnsafeMutableBufferPointer { c in
            let b = c.baseAddress!
            vDSP_vramp(&depart, &pas, b, 1, vDSP_Length(n))
            vDSP_vsmul(b, 1, &pi, b, 1, vDSP_Length(n))
            vvcosf(b, b, &compte)
            vDSP_vsmsa(b, 1, &moitie, &decalage, b, 1, vDSP_Length(n))
        }
        return multiplier(p, s, courbe: courbe)
    }
}

// MARK: Fichiers

nonisolated enum ErreurMontage: LocalizedError {
    case lecture(String)
    case ecriture(String)
    case tropLong(Double)
    case aacFrequence(Double)

    var errorDescription: String? {
        switch self {
        case .lecture(let s): "Lecture impossible : \(s)"
        case .ecriture(let s): "Écriture impossible : \(s)"
        case .tropLong(let h): String(format: "Fichier trop long pour le Montage (%.1f h, au plus 2 h).", h)
        case .aacFrequence(let fe): String(format: "L'AAC s'arrête à 48 kHz ; ce son est à %.1f kHz. Choisis WAV, AIFF, Apple Lossless ou FLAC.", fe / 1000)
        }
    }

    /// Texte montré dans la fenêtre, dans la langue de l'interface.
    @MainActor var message: String {
        switch self {
        case .lecture(let s): L("Cannot read: \(s)", "Lecture impossible : \(s)")
        case .ecriture(let s): L("Cannot write: \(s)", "Écriture impossible : \(s)")
        case .tropLong(let h): L(String(format: "File too long for Montage (%.1f h, 2 h at most).", h),
                                 String(format: "Fichier trop long pour le Montage (%.1f h, au plus 2 h).", h))
        case .aacFrequence(let fe): L(String(format: "AAC stops at 48 kHz; this sound is at %.1f kHz. Choose WAV, AIFF, Apple Lossless or FLAC.", fe / 1000),
                                      String(format: "L'AAC s'arrête à 48 kHz ; ce son est à %.1f kHz. Choisis WAV, AIFF, Apple Lossless ou FLAC.", fe / 1000))
        }
    }
}

nonisolated enum FichierMontage {
    /// Extensions acceptées à l'ouverture : tout ce que Core Audio lit.
    static let extensions = ["mp3", "wav", "aif", "aiff", "aifc", "m4a", "m4b", "mp4", "aac", "caf", "flac", "snd", "au"]

    /// 2 h au plus : 2 h en stéréo à 48 kHz font 2,8 Go en Float. Au delà,
    /// il faudrait monter sans tout charger.
    static let dureeMax: Double = 2 * 3600

    /// 65 536 images par lecture : 1,4 s à 48 kHz, peu d'appels.
    private static let bloc = 65_536

    static func lire(_ url: URL) throws -> Piste {
        var ref: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &ref) == noErr, let f = ref else {
            throw ErreurMontage.lecture(url.lastPathComponent)
        }
        defer { ExtAudioFileDispose(f) }
        var source = AudioStreamBasicDescription(), ts = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileDataFormat, &ts, &source)
        let fe = source.mSampleRate > 0 ? source.mSampleRate : 48_000
        // Mono lu en mono puis recopié : on ne laisse pas le convertisseur
        // décider de la répartition.
        let canaux = source.mChannelsPerFrame == 1 ? 1 : 2
        var client = FormatAudio.client(frequence: fe, canaux: UInt32(canaux))
        guard ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat,
                                      UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client) == noErr else {
            throw ErreurMontage.lecture("format client")
        }
        var total: Int64 = 0, tt = UInt32(MemoryLayout<Int64>.size)
        ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileLengthFrames, &tt, &total)
        if Double(total) / fe > dureeMax { throw ErreurMontage.tropLong(Double(total) / fe / 3600) }

        var g: [Float] = [], d: [Float] = []
        g.reserveCapacity(Int(total)); d.reserveCapacity(Int(total))
        let tg = UnsafeMutablePointer<Float>.allocate(capacity: bloc), td = UnsafeMutablePointer<Float>.allocate(capacity: bloc)
        defer { tg.deallocate(); td.deallocate() }
        let liste = AudioBufferList.allocate(maximumBuffers: canaux)
        defer { liste.unsafeMutablePointer.deallocate() }
        while true {
            liste[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bloc * 4), mData: UnsafeMutableRawPointer(tg))
            if canaux == 2 { liste[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bloc * 4), mData: UnsafeMutableRawPointer(td)) }
            var n = UInt32(bloc)
            guard ExtAudioFileRead(f, &n, liste.unsafeMutablePointer) == noErr else { throw ErreurMontage.lecture("décodage") }
            if n == 0 { break }
            g.append(contentsOf: UnsafeBufferPointer(start: tg, count: Int(n)))
            d.append(contentsOf: UnsafeBufferPointer(start: canaux == 2 ? td : tg, count: Int(n)))
        }
        return Piste(g: g, d: d, fe: fe, origine: nomFormat(source, url: url), canauxOrigine: Int(source.mChannelsPerFrame))
    }

    /// « MP3 », « WAV 24 bits »…
    private static func nomFormat(_ s: AudioStreamBasicDescription, url: URL) -> String {
        let nom: String = switch s.mFormatID {
        case kAudioFormatMPEGLayer3: "MP3"
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: "AAC"
        case kAudioFormatAppleLossless: "Apple Lossless"
        case kAudioFormatFLAC: "FLAC"
        case kAudioFormatLinearPCM:
            "\(["aif": "AIFF", "aifc": "AIFF", "aiff": "AIFF"][url.pathExtension.lowercased()] ?? url.pathExtension.uppercased()) \(s.mBitsPerChannel) bits"
        default: url.pathExtension.uppercased()
        }
        return nom
    }

    /// Écrit la piste entière. `bits` ne compte que pour WAV et AIFF ;
    /// le tramage TPDF n'est appliqué qu'en 16 bits, comme l'enregistreur.
    static func ecrire(_ p: Piste, vers url: URL, format: FormatFichier, bits: Int, tramage: Bool, qualiteMP3: QualiteMP3 = .v2) throws {
        if format == .aac && p.fe > 48_000 { throw ErreurMontage.aacFrequence(p.fe) }
        if format == .mp3 {
            // LAME rééchantillonne lui-même au-delà de 48 kHz.
            let e: EncodeurMP3
            do { e = try EncodeurMP3(url: url, fe: p.fe, feFichier: p.fe, qualite: qualiteMP3) } catch {
                throw ErreurMontage.ecriture(url.lastPathComponent)
            }
            p.g.withUnsafeBufferPointer { g in
                p.d.withUnsafeBufferPointer { d in e.encoder(g.baseAddress!, d.baseAddress!, p.images) }
            }
            e.terminer()
            return
        }
        var (formatFichier, typeFichier) = format.descriptionFichier(fe: p.fe, bits: bits)
        var ref: ExtAudioFileRef?
        guard ExtAudioFileCreateWithURL(url as CFURL, typeFichier, &formatFichier, nil,
                                        AudioFileFlags.eraseFile.rawValue, &ref) == noErr, let f = ref else {
            throw ErreurMontage.ecriture(url.lastPathComponent)
        }
        defer { ExtAudioFileDispose(f) }
        var client = FormatAudio.client(frequence: p.fe, canaux: 2)
        ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client)
        if format == .aac {
            // 256 kbit/s, comme l'enregistreur.
            var convertisseur: AudioConverterRef?
            var t = UInt32(MemoryLayout<AudioConverterRef?>.size)
            if ExtAudioFileGetProperty(f, kExtAudioFileProperty_AudioConverter, &t, &convertisseur) == noErr, let c = convertisseur {
                var debit: UInt32 = 256_000
                AudioConverterSetProperty(c, kAudioConverterEncodeBitRate, UInt32(MemoryLayout<UInt32>.size), &debit)
                var vide: UnsafeRawPointer? = nil
                ExtAudioFileSetProperty(f, kExtAudioFileProperty_ConverterConfig, UInt32(MemoryLayout<UnsafeRawPointer?>.size), &vide)
            }
        }
        let tramer = tramage && bits == 16 && (format == .wav || format == .aiff)
        var alea: UInt32 = 0x9E37_79B9
        let tg = UnsafeMutablePointer<Float>.allocate(capacity: bloc), td = UnsafeMutablePointer<Float>.allocate(capacity: bloc)
        defer { tg.deallocate(); td.deallocate() }
        let liste = AudioBufferList.allocate(maximumBuffers: 2)
        defer { liste.unsafeMutablePointer.deallocate() }
        var i = 0
        while i < p.images {
            let n = min(bloc, p.images - i)
            p.g.withUnsafeBufferPointer { tg.update(from: $0.baseAddress! + i, count: n) }
            p.d.withUnsafeBufferPointer { td.update(from: $0.baseAddress! + i, count: n) }
            if tramer {
                // ±1 pas de 16 bits (1/32 768) en bruit triangulaire.
                let pas: Float = 1 / 32_768
                func tirage() -> Float { alea ^= alea << 13; alea ^= alea >> 17; alea ^= alea << 5; return Float(alea) / Float(UInt32.max) - 0.5 }
                for k in 0..<n { tg[k] += (tirage() + tirage()) * pas; td[k] += (tirage() + tirage()) * pas }
            }
            liste[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: UnsafeMutableRawPointer(tg))
            liste[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: UnsafeMutableRawPointer(td))
            let r = ExtAudioFileWrite(f, UInt32(n), liste.unsafeMutablePointer)
            guard r == noErr else { throw ErreurMontage.ecriture("code \(r)") }
            i += n
        }
    }
}

// MARK: Aperçu

/// Crêtes par blocs de 256 images, pour dessiner l'onde sans relire chaque
/// échantillon : 10 min à 48 kHz font 28,8 millions d'échantillons, 112 500
/// blocs. En dessous de 256 images par point, on lit les échantillons.
nonisolated struct ApercuOnde: Sendable {
    static let bloc = 256
    var bas: [Float] = []
    var haut: [Float] = []

    init() {}
    init(_ p: Piste) {
        let n = (p.images + Self.bloc - 1) / Self.bloc
        bas = [Float](repeating: 0, count: n); haut = [Float](repeating: 0, count: n)
        // Accelerate : 4,5 s en boucle Swift (Debug) pour 10 min de son.
        p.g.withUnsafeBufferPointer { g in
            p.d.withUnsafeBufferPointer { d in
                for b in 0..<n {
                    let i = b * Self.bloc, k = vDSP_Length(min(Self.bloc, p.images - i))
                    var lg: Float = 0, ld: Float = 0, hg: Float = 0, hd: Float = 0
                    vDSP_minv(g.baseAddress! + i, 1, &lg, k); vDSP_minv(d.baseAddress! + i, 1, &ld, k)
                    vDSP_maxv(g.baseAddress! + i, 1, &hg, k); vDSP_maxv(d.baseAddress! + i, 1, &hd, k)
                    bas[b] = min(0, lg, ld); haut[b] = max(0, hg, hd)
                }
            }
        }
    }

    /// Minimum et maximum entre deux images.
    func plage(_ p: Piste, _ a: Int, _ b: Int) -> (Float, Float) {
        let a = max(0, a), b = min(p.images, max(a + 1, b))
        guard a < b else { return (0, 0) }
        if b - a >= Self.bloc {
            var lo: Float = 0, hi: Float = 0
            for k in (a / Self.bloc)..<min(bas.count, (b + Self.bloc - 1) / Self.bloc) { lo = min(lo, bas[k]); hi = max(hi, haut[k]) }
            return (lo, hi)
        }
        var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
        for i in a..<b { lo = min(lo, p.g[i], p.d[i]); hi = max(hi, p.g[i], p.d[i]) }
        return (lo, hi)
    }
}
