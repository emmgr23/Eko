//
//  Diffusion.swift
//  Eko
//
//  Module Diffusion : envoie le son à un serveur de radio Icecast (ou
//  compatible), encodé en AAC. Le son traverse le fil audio sans attente :
//  une copie part dans une file, encodée et envoyée sur un fil à part.
//

import AudioToolbox
import Foundation
import Network
import Security
import Synchronization

/// Côté temps réel : copie du son, comme pour la transcription.
nonisolated final class CopieDiffusion: Traitement, @unchecked Sendable {
    /// 262 144 images (puissance de deux, exigée par la file) : 5,5 s de
    /// réserve à 48 kHz si le réseau traîne. 240 000 faisait planter l'app
    /// (test de diffusion du 25/10).
    let anneau = AnneauAudio(capacite: 262_144, canaux: 2)
    func traiter(_ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        anneau.ecrire(g: g, d: d, images: n)
    }
}

// MARK: Encodeur AAC

/// AAC-LC stéréo par AudioConverter : 1024 images par paquet.
nonisolated final class EncodeurAAC: @unchecked Sendable {
    let fe: Double
    private var convertisseur: AudioConverterRef?
    private var fileG: [Float] = [], fileD: [Float] = []
    /// Tampons donnés au convertisseur pendant un appel.
    private let entreeG = UnsafeMutablePointer<Float>.allocate(capacity: 1024)
    private let entreeD = UnsafeMutablePointer<Float>.allocate(capacity: 1024)
    private let sortie = UnsafeMutablePointer<UInt8>.allocate(capacity: 8192)
    private var liste = AudioBufferList.allocate(maximumBuffers: 2)

    /// Indice de fréquence de l'en-tête ADTS (norme ISO 14496-3).
    static let indices: [Double: UInt8] = [96000: 0, 88200: 1, 64000: 2, 48000: 3, 44100: 4, 32000: 5,
                                           24000: 6, 22050: 7, 16000: 8, 12000: 9, 11025: 10, 8000: 11]

    init(fe: Double, debit: UInt32) throws {
        guard Self.indices[fe] != nil else { throw ErreurGraphe(description: "AAC : fréquence \(fe) Hz non prise en charge") }
        self.fe = fe
        var entree = FormatAudio.client(frequence: fe, canaux: 2)
        var aac = AudioStreamBasicDescription(mSampleRate: fe, mFormatID: kAudioFormatMPEG4AAC,
                                              mFormatFlags: UInt32(MPEG4ObjectID.AAC_LC.rawValue), mBytesPerPacket: 0,
                                              mFramesPerPacket: 1024, mBytesPerFrame: 0, mChannelsPerFrame: 2,
                                              mBitsPerChannel: 0, mReserved: 0)
        var c: AudioConverterRef?
        try verifier(AudioConverterNew(&entree, &aac, &c), "encodeur AAC")
        var d = debit
        AudioConverterSetProperty(c!, kAudioConverterEncodeBitRate, UInt32(MemoryLayout<UInt32>.size), &d)
        convertisseur = c
        entreeG.initialize(repeating: 0, count: 1024); entreeD.initialize(repeating: 0, count: 1024)
    }
    deinit {
        if let c = convertisseur { AudioConverterDispose(c) }
        entreeG.deallocate(); entreeD.deallocate(); sortie.deallocate()
        liste.unsafeMutablePointer.deallocate()
    }

    /// Configuration AAC (AudioSpecificConfig) : profil LC, fréquence, stéréo.
    var configuration: [UInt8] {
        let i = UInt16(Self.indices[fe] ?? 3)
        let v: UInt16 = (2 << 11) | (i << 7) | (2 << 3)
        return [UInt8(v >> 8), UInt8(v & 0xFF)]
    }

    /// Ajoute du son et renvoie les paquets AAC bruts déjà prêts.
    func encoder(_ g: UnsafePointer<Float>, _ d: UnsafePointer<Float>, _ n: Int) -> [Data] {
        fileG.append(contentsOf: UnsafeBufferPointer(start: g, count: n))
        fileD.append(contentsOf: UnsafeBufferPointer(start: d, count: n))
        guard let c = convertisseur else { return [] }
        var paquets: [Data] = []
        while fileG.count >= 1024 {
            var nombre: UInt32 = 1
            var description = AudioStreamPacketDescription()
            var sortieListe = AudioBufferList(mNumberBuffers: 1,
                                              mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: 8192, mData: UnsafeMutableRawPointer(sortie)))
            let statut = AudioConverterFillComplexBuffer(c, { _, ioPaquets, ioDonnees, _, moi in
                let e = Unmanaged<EncodeurAAC>.fromOpaque(moi!).takeUnretainedValue()
                return e.fournir(ioPaquets, ioDonnees)
            }, Unmanaged.passUnretained(self).toOpaque(), &nombre, &sortieListe, &description)
            // 1 = « plus de son pour l'instant », notre propre code : pas une erreur.
            if (statut != noErr && statut != 1) || nombre == 0 { break }
            paquets.append(Data(bytes: sortie, count: Int(description.mDataByteSize)))
        }
        return paquets
    }

    private func fournir(_ ioPaquets: UnsafeMutablePointer<UInt32>, _ ioDonnees: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let n = min(1024, fileG.count, Int(ioPaquets.pointee))
        guard n > 0 else { ioPaquets.pointee = 0; return 1 }
        for i in 0..<n { entreeG[i] = fileG[i]; entreeD[i] = fileD[i] }
        fileG.removeFirst(n); fileD.removeFirst(n)
        let l = UnsafeMutableAudioBufferListPointer(ioDonnees)
        l[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: UnsafeMutableRawPointer(entreeG))
        if l.count > 1 { l[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 4), mData: UnsafeMutableRawPointer(entreeD)) }
        ioPaquets.pointee = UInt32(n)
        return noErr
    }

    /// En-tête ADTS de 7 octets devant un paquet : le flux se lit tel quel.
    func adts(_ paquet: Data) -> Data {
        let longueur = paquet.count + 7
        let i = Self.indices[fe] ?? 3
        var h = Data(count: 7)
        h[0] = 0xFF
        h[1] = 0xF1                                  // MPEG-4, sans CRC
        h[2] = (1 << 6) | (i << 2)                   // profil LC (2 - 1), fréquence, canaux (bit haut 0)
        h[3] = (2 << 6) | UInt8((longueur >> 11) & 0x03)   // 2 canaux
        h[4] = UInt8((longueur >> 3) & 0xFF)
        h[5] = UInt8((longueur & 0x07) << 5) | 0x1F
        h[6] = 0xFC
        return h + paquet
    }
}

// MARK: Mot de passe dans le trousseau

/// Le mot de passe du serveur est rangé dans le trousseau de macOS, pas dans
/// le fichier du profil.
enum Trousseau {
    private static let service = "com.emm.EnkiAudio.diffusion"

    static func lire(_ compte: String) -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: compte, kSecReturnData as String: true]
        var r: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }

    static func ecrire(_ valeur: String, _ compte: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: compte]
        SecItemDelete(q as CFDictionary)
        guard !valeur.isEmpty else { return }
        var a = q
        a[kSecValueData as String] = Data(valeur.utf8)
        SecItemAdd(a as CFDictionary, nil)
    }
}

// MARK: Envoi vers Icecast

/// État d'une diffusion, traduit par l'interface (le journal reste en français).
enum EtatDiffusion: Sendable, Equatable {
    case arret, connexion, antenne, refus(String), coupure

    @MainActor var texte: String {
        switch self {
        case .arret: L("Stopped", "Arrêtée")
        case .connexion: L("Connecting…", "Connexion…")
        case .antenne: L("On air", "À l'antenne")
        case .refus(let r): L("Refused: \(r)", "Refusée : \(r)")
        case .coupure: L("Connection lost, retrying", "Coupure, nouvel essai")
        }
    }
}

/// Une diffusion : connexion, en-têtes Icecast (méthode PUT), puis le flux
/// AAC en continu. Se reconnecte seule 5 s après une coupure.
nonisolated final class DiffuseurIcecast: @unchecked Sendable {
    struct Cible: Sendable {
        var hote: String, port: UInt16, point: String, utilisateur: String, motDePasse: String, nom: String
    }
    private let cible: Cible
    private let copie: CopieDiffusion
    private let encodeur: EncodeurAAC
    private let file = DispatchQueue(label: "enki.diffusion", qos: .userInitiated)
    private var connexion: NWConnection?
    private var minuteur: DispatchSourceTimer?
    private var pret = false
    private var arrete = false
    private let tg = UnsafeMutablePointer<Float>.allocate(capacity: 48_000)
    private let td = UnsafeMutablePointer<Float>.allocate(capacity: 48_000)
    /// État lisible, et octets envoyés, pour le bloc.
    private let verrou = Mutex<EtatDiffusion>(.arret)
    let octets = Atomic<Int>(0)
    var etat: EtatDiffusion { verrou.withLock { $0 } }

    init(cible: Cible, copie: CopieDiffusion, fe: Double, debit: UInt32) throws {
        self.cible = cible; self.copie = copie
        encodeur = try EncodeurAAC(fe: fe, debit: debit)
    }
    deinit { tg.deallocate(); td.deallocate() }

    private func dire(_ e: EtatDiffusion, _ journal: String) {
        verrou.withLock { $0 = e }
        Task { @MainActor in Journal.shared.log("Diffusion : \(journal)") }
    }

    func demarrer() {
        file.async { self.connecter() }
        // Relevé toutes les 20 ms : un paquet AAC dure 21 ms à 48 kHz.
        let t = DispatchSource.makeTimerSource(queue: file)
        t.schedule(deadline: .now() + 0.02, repeating: 0.02)
        t.setEventHandler { [weak self] in self?.relever() }
        t.resume()
        minuteur = t
    }

    func arreter() {
        file.sync {
            arrete = true
            minuteur?.cancel(); minuteur = nil
            connexion?.cancel(); connexion = nil
        }
    }

    private func connecter() {
        guard !arrete else { return }
        pret = false
        dire(.connexion, "connexion à \(cible.hote):\(cible.port)")
        let c = NWConnection(host: NWEndpoint.Host(cible.hote), port: NWEndpoint.Port(rawValue: cible.port) ?? 8000, using: .tcp)
        connexion = c
        c.stateUpdateHandler = { [weak self] s in
            guard let self else { return }
            switch s {
            case .ready: self.envoyerEntetes(c)
            case .failed(let e): self.dire(.coupure, "échec de connexion (\(e)), nouvel essai dans 5 s"); self.reessayer()
            case .cancelled: break
            default: break
            }
        }
        c.start(queue: file)
    }

    private func reessayer() {
        connexion?.cancel(); connexion = nil; pret = false
        // 5 s : assez pour ne pas marteler un serveur arrêté.
        file.asyncAfter(deadline: .now() + 5) { [weak self] in self?.connecter() }
    }

    private func envoyerEntetes(_ c: NWConnection) {
        let point = cible.point.hasPrefix("/") ? cible.point : "/" + cible.point
        let jeton = Data("\(cible.utilisateur):\(cible.motDePasse)".utf8).base64EncodedString()
        let entetes = "PUT \(point) HTTP/1.1\r\nHost: \(cible.hote):\(cible.port)\r\nAuthorization: Basic \(jeton)\r\n"
            + "User-Agent: Eko\r\nContent-Type: audio/aac\r\nIce-Name: \(cible.nom)\r\nIce-Public: 0\r\nExpect: 100-continue\r\n\r\n"
        c.send(content: Data(entetes.utf8), completion: .contentProcessed { _ in })
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] d, _, _, _ in
            guard let self else { return }
            let reponse = d.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let ligne = reponse.components(separatedBy: "\r\n").first ?? ""
            if ligne.contains(" 100") || ligne.contains(" 200") {
                self.pret = true
                self.dire(.antenne, "à l'antenne sur \(self.cible.hote)\(point)")
            } else {
                self.dire(.refus(ligne.isEmpty ? "?" : ligne), "refusée par le serveur : \(ligne.isEmpty ? "pas de réponse" : ligne)")
                self.reessayer()
            }
        }
    }

    private func relever() {
        while true {
            let n = copie.anneau.lire(g: tg, d: td, images: 48_000)
            if n == 0 { break }
            let paquets = encodeur.encoder(tg, td, n)
            // Pas encore connecté : le son est encodé puis jeté, pour rester en direct.
            guard pret, let c = connexion else { continue }
            var bloc = Data()
            for p in paquets { bloc.append(encodeur.adts(p)) }
            guard !bloc.isEmpty else { continue }
            _ = octets.add(bloc.count, ordering: .relaxed)
            c.send(content: bloc, completion: .contentProcessed { [weak self] e in
                if let e, let self {
                    self.file.async {
                        guard self.pret else { return }
                        self.dire(.coupure, "connexion perdue (\(e)), nouvel essai dans 5 s")
                        self.reessayer()
                    }
                }
            })
        }
    }
}
