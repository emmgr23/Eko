//
//  Etiquettes.swift
//  Eko
//
//  Titre, artiste, album et commentaire d'un enregistrement, lus et écrits
//  dans le fichier : par Core Audio (dictionnaire d'informations) pour WAV,
//  AIFF, FLAC et CAF ; par AVFoundation, sans réencoder, pour M4A (AAC et
//  Apple Lossless).
//

import Foundation
import AudioToolbox
import AVFoundation

nonisolated struct Etiquettes: Equatable, Sendable {
    var titre = ""
    var artiste = ""
    var album = ""
    var commentaire = ""

    nonisolated static func lire(_ url: URL) -> Etiquettes {
        switch url.pathExtension.lowercased() {
        case "wav": return BlocsFichier.lireWAV(url) ?? Etiquettes()
        case "aif", "aiff", "aifc": return BlocsFichier.lireAIFF(url) ?? Etiquettes()
        case "flac": return BlocsFichier.lireFLAC(url) ?? Etiquettes()
        case "mp3": return BlocsFichier.lireMP3(url) ?? Etiquettes()
        default: return lireCoreAudio(url)
        }
    }

    /// M4A et autres : le dictionnaire d'informations de Core Audio.
    nonisolated private static func lireCoreAudio(_ url: URL) -> Etiquettes {
        var f: AudioFileID?
        guard AudioFileOpenURL(url as CFURL, .readPermission, 0, &f) == noErr, let f else { return Etiquettes() }
        defer { AudioFileClose(f) }
        var taille = UInt32(MemoryLayout<Unmanaged<CFDictionary>?>.size)
        var dico: Unmanaged<CFDictionary>?
        guard AudioFileGetProperty(f, kAudioFilePropertyInfoDictionary, &taille, &dico) == noErr,
              let d = dico?.takeRetainedValue() as? [String: Any] else { return Etiquettes() }
        func v(_ cle: String) -> String { d[cle] as? String ?? "" }
        return Etiquettes(titre: v(kAFInfoDictionary_Title), artiste: v(kAFInfoDictionary_Artist),
                          album: v(kAFInfoDictionary_Album), commentaire: v(kAFInfoDictionary_Comments))
    }

    /// Écrit les étiquettes. nil si tout va bien, sinon la raison. Jamais
    /// par Core Audio en écriture : le 27/10, il refusait WAV, AIFF et FLAC
    /// ('pty?') et ouvrir un FLAC en écriture le tronquait (48 000 → 1 920 images).
    nonisolated func ecrire(_ url: URL) async -> String? {
        switch url.pathExtension.lowercased() {
        case "m4a": return await ecrireM4A(url)
        case "wav": return BlocsFichier.ecrireWAV(url, self)
        case "aif", "aiff", "aifc": return BlocsFichier.ecrireAIFF(url, self)
        case "flac": return BlocsFichier.ecrireFLAC(url, self)
        case "mp3": return BlocsFichier.ecrireMP3(url, self)
        default: return "format non pris en charge"
        }
    }

    /// M4A : copie sans réencodage avec les nouvelles métadonnées, puis
    /// remplacement du fichier.
    nonisolated private func ecrireM4A(_ url: URL) async -> String? {
        let a = AVURLAsset(url: url)
        guard let x = AVAssetExportSession(asset: a, presetName: AVAssetExportPresetPassthrough) else { return "export impossible" }
        func item(_ id: AVMetadataIdentifier, _ v: String) -> AVMetadataItem? {
            guard !v.isEmpty else { return nil }
            let m = AVMutableMetadataItem(); m.identifier = id; m.value = v as NSString; m.extendedLanguageTag = "und"
            return m
        }
        x.metadata = [item(.commonIdentifierTitle, titre), item(.commonIdentifierArtist, artiste),
                      item(.commonIdentifierAlbumName, album), item(.iTunesMetadataUserComment, commentaire)].compactMap { $0 }
        let tmp = url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).m4a")
        do {
            try await x.export(to: tmp, as: .m4a)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
            return nil
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            return error.localizedDescription
        }
    }
}

/// Lecture et écriture des étiquettes dans les blocs des fichiers, d'après
/// leurs spécifications : RIFF LIST INFO (WAV), chunks NAME, AUTH, ANNO et
/// « ID3 » (AIFF), commentaires Vorbis (FLAC). Seuls les blocs d'étiquettes
/// changent ; le son est recopié tel quel.
nonisolated enum BlocsFichier {
    // MARK: Outils

    static func le32(_ d: Data, _ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 | Int(d[i + 2]) << 16 | Int(d[i + 3]) << 24 }
    static func be32(_ d: Data, _ i: Int) -> Int { Int(d[i]) << 24 | Int(d[i + 1]) << 16 | Int(d[i + 2]) << 8 | Int(d[i + 3]) }
    static func ecrireLE32(_ v: Int) -> Data { Data([UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24 & 0xFF)]) }
    static func ecrireBE32(_ v: Int) -> Data { Data([UInt8(v >> 24 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]) }
    static func texte(_ d: Data) -> String {
        String(decoding: d.prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    /// Les blocs d'un fichier RIFF (WAV) ou IFF (AIFF) : identifiant, début
    /// des données, taille. Lecture de l'en-tête seulement, bloc par bloc.
    static func blocs(_ h: FileHandle, debut: Int, fin: Int, grandBoutiste: Bool) -> [(id: String, donnees: Int, taille: Int)] {
        var r: [(String, Int, Int)] = []
        var p = debut
        while p + 8 <= fin {
            try? h.seek(toOffset: UInt64(p))
            guard let t = try? h.read(upToCount: 8), t.count == 8 else { break }
            let id = String(decoding: t.prefix(4), as: UTF8.self)
            let n = grandBoutiste ? be32(t, 4) : le32(t, 4)
            r.append((id, p + 8, n))
            p += 8 + n + (n & 1)
        }
        return r
    }

    static func lireBloc(_ h: FileHandle, _ b: (id: String, donnees: Int, taille: Int)) -> Data {
        try? h.seek(toOffset: UInt64(b.donnees))
        return (try? h.read(upToCount: b.taille)) ?? Data()
    }

    /// Remplace les blocs d'étiquettes : ceux à la fin du fichier sont
    /// coupés, les autres renommés « JUNK » (ignorés par les lecteurs) ;
    /// les nouveaux sont ajoutés à la fin, puis la taille de l'en-tête suit.
    static func remplacer(_ url: URL, grandBoutiste: Bool, anciens: (String, Data) -> Bool, nouveaux: Data) -> String? {
        guard let h = try? FileHandle(forUpdating: url) else { return "ouverture impossible" }
        defer { try? h.close() }
        let fin = Int((try? h.seekToEnd()) ?? 0)
        let liste = blocs(h, debut: 12, fin: fin, grandBoutiste: grandBoutiste)
        var coupe = fin
        for b in liste.reversed() {
            let suite = b.donnees + b.taille + (b.taille & 1)
            guard anciens(b.id, lireBloc(h, b)) else { break }
            if suite >= coupe || suite == fin { coupe = b.donnees - 8 } else { break }
        }
        for b in liste where b.donnees - 8 < coupe && anciens(b.id, lireBloc(h, b)) {
            try? h.seek(toOffset: UInt64(b.donnees - 8)); h.write(Data("JUNK".utf8))
        }
        try? h.truncate(atOffset: UInt64(coupe))
        try? h.seek(toOffset: UInt64(coupe))
        h.write(nouveaux)
        let total = coupe + nouveaux.count
        try? h.seek(toOffset: 4)
        h.write(grandBoutiste ? ecrireBE32(total - 8) : ecrireLE32(total - 8))
        return nil
    }

    static func bloc(_ id: String, _ contenu: Data, grandBoutiste: Bool) -> Data {
        var d = Data(id.utf8)
        d += grandBoutiste ? ecrireBE32(contenu.count) : ecrireLE32(contenu.count)
        d += contenu
        if contenu.count & 1 == 1 { d.append(0) }
        return d
    }

    // MARK: WAV : LIST INFO (INAM titre, IART artiste, IPRD album, ICMT commentaire)

    static let clesWAV = ["INAM", "IART", "IPRD", "ICMT"]

    static func lireWAV(_ url: URL) -> Etiquettes? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        let fin = Int((try? h.seekToEnd()) ?? 0)
        var e = Etiquettes()
        for b in blocs(h, debut: 12, fin: fin, grandBoutiste: false) where b.id == "LIST" {
            let d = lireBloc(h, b)
            guard d.count >= 4, String(decoding: d.prefix(4), as: UTF8.self) == "INFO" else { continue }
            var p = 4
            while p + 8 <= d.count {
                let id = String(decoding: d[p..<p + 4], as: UTF8.self), n = le32(d, p + 4)
                guard p + 8 + n <= d.count else { break }
                let v = texte(d[(p + 8)..<(p + 8 + n)])
                switch id { case "INAM": e.titre = v; case "IART": e.artiste = v; case "IPRD": e.album = v; case "ICMT": e.commentaire = v; default: break }
                p += 8 + n + (n & 1)
            }
        }
        return e
    }

    static func ecrireWAV(_ url: URL, _ e: Etiquettes) -> String? {
        var info = Data("INFO".utf8)
        for (cle, v) in zip(clesWAV, [e.titre, e.artiste, e.album, e.commentaire]) where !v.isEmpty {
            info += bloc(cle, Data(v.utf8) + Data([0]), grandBoutiste: false)
        }
        // LIST INFO pour les éditeurs audio, et un bloc « id3 » (ID3v2.4)
        // pour macOS, Musique et le Finder, qui ne lisent pas LIST INFO.
        let nouveau = (info.count > 4 ? bloc("LIST", info, grandBoutiste: false) : Data()) + bloc("id3 ", id3(e), grandBoutiste: false)
        return remplacer(url, grandBoutiste: false, anciens: { id, d in (id == "LIST" && d.prefix(4) == Data("INFO".utf8)) || id == "id3 " || id == "ID3 " },
                         nouveaux: nouveau)
    }

    // MARK: AIFF : NAME (titre), AUTH (artiste), ANNO (commentaire), et un
    // bloc « ID3 » (ID3v2.4) qui porte aussi l'album, lu par Musique.

    static func id3(_ e: Etiquettes) -> Data {
        func cadre(_ id: String, _ v: String, commentaire: Bool = false) -> Data {
            guard !v.isEmpty else { return Data() }
            var contenu = Data([3])                       // UTF-8
            if commentaire { contenu += Data("und".utf8) + Data([0]) }  // langue, description vide
            contenu += Data(v.utf8)
            return Data(id.utf8) + synchsafe(contenu.count) + Data([0, 0]) + contenu
        }
        let cadres = cadre("TIT2", e.titre) + cadre("TPE1", e.artiste) + cadre("TALB", e.album) + cadre("COMM", e.commentaire, commentaire: true)
        return Data("ID3".utf8) + Data([4, 0, 0]) + synchsafe(cadres.count) + cadres
    }

    static func synchsafe(_ v: Int) -> Data { Data([UInt8(v >> 21 & 0x7F), UInt8(v >> 14 & 0x7F), UInt8(v >> 7 & 0x7F), UInt8(v & 0x7F)]) }
    static func lireSynchsafe(_ d: Data, _ i: Int) -> Int { Int(d[i]) << 21 | Int(d[i + 1]) << 14 | Int(d[i + 2]) << 7 | Int(d[i + 3]) }

    static func lireID3(_ d: Data) -> Etiquettes {
        var e = Etiquettes()
        guard d.count >= 10, d.prefix(3) == Data("ID3".utf8) else { return e }
        let fin = min(d.count, 10 + lireSynchsafe(d, d.startIndex + 6))
        var p = d.startIndex + 10
        while p + 10 <= fin {
            let id = String(decoding: d[p..<p + 4], as: UTF8.self), n = lireSynchsafe(d, p + 4)
            guard n > 0, p + 10 + n <= fin else { break }
            var c = d[(p + 11)..<(p + 10 + n)]
            if id == "COMM" { c = c.dropFirst(3); c = c.drop { $0 != 0 }.dropFirst() }
            let v = texte(Data(c))
            switch id { case "TIT2": e.titre = v; case "TPE1": e.artiste = v; case "TALB": e.album = v; case "COMM": e.commentaire = v; default: break }
            p += 10 + n
        }
        return e
    }

    // MARK: MP3 : une étiquette ID3v2.4 en tête du fichier, lue par Musique,
    // le Finder et tous les lecteurs.

    /// Taille de l'étiquette ID3v2 en tête de `d` (en-tête, cadres et pied
    /// éventuel), 0 s'il n'y en a pas.
    static func tailleID3(_ d: Data) -> Int {
        guard d.count >= 10, d.prefix(3) == Data("ID3".utf8) else { return 0 }
        let pied = d[d.startIndex + 5] & 0x10 != 0 ? 10 : 0
        return 10 + lireSynchsafe(d, d.startIndex + 6) + pied
    }

    static func lireMP3(_ url: URL) -> Etiquettes? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        guard let tete = try? h.read(upToCount: 10), tailleID3(tete) > 0 else { return Etiquettes() }
        try? h.seek(toOffset: 0)
        guard let tag = try? h.read(upToCount: tailleID3(tete)) else { return nil }
        return lireID3(tag)
    }

    /// Remplace l'étiquette en tête sans toucher au son : le fichier est
    /// réécrit à côté puis échangé, jamais laissé à moitié écrit.
    static func ecrireMP3(_ url: URL, _ e: Etiquettes) -> String? {
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe) else { return "lecture impossible" }
        let son = d.dropFirst(tailleID3(d))
        let provisoire = url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).mp3")
        do {
            try (id3(e) + son).write(to: provisoire)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: provisoire)
        } catch {
            try? FileManager.default.removeItem(at: provisoire)
            return "écriture impossible : \(error.localizedDescription)"
        }
        return nil
    }

    static func lireAIFF(_ url: URL) -> Etiquettes? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        let fin = Int((try? h.seekToEnd()) ?? 0)
        var e = Etiquettes()
        for b in blocs(h, debut: 12, fin: fin, grandBoutiste: true) {
            switch b.id {
            case "ID3 ": let x = lireID3(lireBloc(h, b)); if !x.album.isEmpty || !x.titre.isEmpty { e = x }
            case "NAME" where e.titre.isEmpty: e.titre = texte(lireBloc(h, b))
            case "AUTH" where e.artiste.isEmpty: e.artiste = texte(lireBloc(h, b))
            case "ANNO" where e.commentaire.isEmpty: e.commentaire = texte(lireBloc(h, b))
            default: break
            }
        }
        return e
    }

    static func ecrireAIFF(_ url: URL, _ e: Etiquettes) -> String? {
        var d = Data()
        if !e.titre.isEmpty { d += bloc("NAME", Data(e.titre.utf8), grandBoutiste: true) }
        if !e.artiste.isEmpty { d += bloc("AUTH", Data(e.artiste.utf8), grandBoutiste: true) }
        if !e.commentaire.isEmpty { d += bloc("ANNO", Data(e.commentaire.utf8), grandBoutiste: true) }
        d += bloc("ID3 ", id3(e), grandBoutiste: true)
        return remplacer(url, grandBoutiste: true, anciens: { id, _ in ["NAME", "AUTH", "ANNO", "ID3 "].contains(id) }, nouveaux: d)
    }

    // MARK: FLAC : bloc de commentaires Vorbis (type 4), après STREAMINFO.

    static func lireFLAC(_ url: URL) -> Etiquettes? {
        guard let h = try? FileHandle(forReadingFrom: url), let tete = try? h.read(upToCount: 4), tete == Data("fLaC".utf8) else { return nil }
        defer { try? h.close() }
        var e = Etiquettes()
        while let t = try? h.read(upToCount: 4), t.count == 4 {
            let dernier = t[0] & 0x80 != 0, type = t[0] & 0x7F
            let n = Int(t[1]) << 16 | Int(t[2]) << 8 | Int(t[3])
            guard let c = try? h.read(upToCount: n), c.count == n else { break }
            if type == 4, c.count >= 8 {
                var p = 4 + le32(c, 0)
                guard p + 4 <= c.count else { break }
                let nombre = le32(c, p); p += 4
                for _ in 0..<nombre where p + 4 <= c.count {
                    let l = le32(c, p); p += 4
                    guard p + l <= c.count else { break }
                    let champ = String(decoding: c[p..<p + l], as: UTF8.self); p += l
                    let parts = champ.split(separator: "=", maxSplits: 1).map(String.init)
                    guard parts.count == 2 else { continue }
                    switch parts[0].uppercased() {
                    case "TITLE": e.titre = parts[1]; case "ARTIST": e.artiste = parts[1]
                    case "ALBUM": e.album = parts[1]; case "COMMENT", "DESCRIPTION": e.commentaire = parts[1]
                    default: break
                    }
                }
            }
            if dernier { break }
        }
        return e
    }

    /// Le fichier est réécrit dans un fichier voisin (métadonnées nouvelles,
    /// trames recopiées par morceaux de 1 Mo), puis remplace l'original.
    static func ecrireFLAC(_ url: URL, _ e: Etiquettes) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url), let tete = try? h.read(upToCount: 4), tete == Data("fLaC".utf8) else { return "pas un fichier FLAC" }
        defer { try? h.close() }
        var gardes: [(UInt8, Data)] = []
        while let t = try? h.read(upToCount: 4), t.count == 4 {
            let dernier = t[0] & 0x80 != 0, type = t[0] & 0x7F
            let n = Int(t[1]) << 16 | Int(t[2]) << 8 | Int(t[3])
            guard let c = try? h.read(upToCount: n), c.count == n else { return "métadonnées illisibles" }
            if type != 4 { gardes.append((type, c)) }
            if dernier { break }
        }
        guard gardes.first?.0 == 0 else { return "STREAMINFO absent" }
        let fournisseur = Data(NomApp.nom.utf8)
        var vorbis = ecrireLE32(fournisseur.count) + fournisseur
        let champs = [("TITLE", e.titre), ("ARTIST", e.artiste), ("ALBUM", e.album), ("COMMENT", e.commentaire)].filter { !$0.1.isEmpty }
        vorbis += ecrireLE32(champs.count)
        for (k, v) in champs { let c = Data("\(k)=\(v)".utf8); vorbis += ecrireLE32(c.count) + c }
        gardes.insert((4, vorbis), at: 1)
        var tete2 = Data("fLaC".utf8)
        for (i, (type, c)) in gardes.enumerated() {
            let fanion: UInt8 = i == gardes.count - 1 ? 0x80 : 0
            tete2 += Data([fanion | type, UInt8(c.count >> 16 & 0xFF), UInt8(c.count >> 8 & 0xFF), UInt8(c.count & 0xFF)]) + c
        }
        let tmp = url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).flac")
        guard FileManager.default.createFile(atPath: tmp.path, contents: tete2), let w = try? FileHandle(forWritingTo: tmp) else { return "écriture impossible" }
        _ = try? w.seekToEnd()
        while let morceau = try? h.read(upToCount: 1 << 20), !morceau.isEmpty { w.write(morceau) }
        try? w.close()
        do { _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp) } catch { try? FileManager.default.removeItem(at: tmp); return error.localizedDescription }
        return nil
    }
}
