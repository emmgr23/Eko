//
//  Peripheriques.swift
//  Lecture des cartes son de macOS (Core Audio).
//

import CoreAudio
import AudioToolbox
import Foundation
import Synchronization

nonisolated enum Peripheriques {
    static func tous() -> [AudioDeviceID] {
        var adresse = adr(kAudioHardwarePropertyDevices)
        var taille: UInt32 = 0
        let systeme = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systeme, &adresse, 0, nil, &taille) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(taille) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(systeme, &adresse, 0, nil, &taille, &ids) == noErr else { return [] }
        return ids
    }

    static func nom(_ id: AudioDeviceID) -> String {
        var adresse = adr(kAudioObjectPropertyName)
        var nom: Unmanaged<CFString>?
        var taille = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, &nom) == noErr, let n = nom else { return "?" }
        return n.takeRetainedValue() as String
    }

    /// Identifiant stable d'une carte : contrairement à AudioDeviceID, il ne
    /// change pas d'un redémarrage à l'autre (BlackHole est passé de 97 à 99
    /// entre deux lancements le 25/10).
    static func uid(_ id: AudioDeviceID) -> String {
        var adresse = adr(kAudioDevicePropertyDeviceUID)
        var uid: Unmanaged<CFString>?
        var taille = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, &uid) == noErr, let u = uid else { return "" }
        return u.takeRetainedValue() as String
    }

    static func trouver(uid: String) -> AudioDeviceID? {
        guard !uid.isEmpty else { return nil }
        return tous().first { self.uid($0) == uid }
    }

    /// Valeur de réglage « la carte choisie dans macOS » : le bloc suit la
    /// sortie (ou l'entrée) du système au lieu d'une carte fixe.
    static let uidSysteme = "@macos"

    static func entreeParDefaut() -> AudioDeviceID {
        var adresse = adr(kAudioHardwarePropertyDefaultInputDevice)
        var id: AudioDeviceID = 0
        var taille = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &adresse, 0, nil, &taille, &id)
        return id
    }

    /// La carte d'un réglage : fixe, ou celle de macOS si le bloc la suit.
    /// Une sortie qui suit macOS ne va jamais vers notre carte virtuelle
    /// (Eko la met en sortie du Mac pendant le routage) : le son reviendrait
    /// en entrée et tournerait en boucle. On prend alors la sortie d'avant.
    static func resoudre(_ uid: String, sortie: Bool) -> AudioDeviceID? {
        guard uid == uidSysteme else { return trouver(uid: uid) }
        let d = sortie ? sortieParDefaut() : entreeParDefaut()
        guard d != 0 else { return nil }
        if sortie && self.uid(d) == Pilote.uid {
            if let avant = UserDefaults.standard.string(forKey: "sortieMacAvant"), let a = trouver(uid: avant) { return a }
            return tous().first { canaux($0, sortie: true) > 0 && self.uid($0) != Pilote.uid && !nom($0).contains("BlackHole") }
        }
        return d
    }

    #if DEBUG
    /// Cartes de démonstration du tournage : identifiant vers nom affiché.
    nonisolated(unsafe) static var nomsDemo: [String: String] = [:]
    #endif

    /// Nom à afficher pour un réglage de carte.
    static func nomReglage(_ uid: String, sortie: Bool) -> String? {
        #if DEBUG
        // Tournage de la vidéo (01/01) : des cartes de démonstration nommées.
        if let n = nomsDemo[uid] { return n }
        #endif
        guard let id = resoudre(uid, sortie: sortie) else { return nil }
        let n = nom(id)
        if uid != uidSysteme { retenirNom(uid, n) }
        return uid == uidSysteme ? "macOS · " + n : n
    }

    // MARK: Noms des cartes déjà vues (29/10)
    //
    // Une carte débranchée n'a plus de nom pour macOS : le journal du 29/10
    // disait « « Sortie audio » est débranchée » au lieu de « JMGO ». On garde
    // le dernier nom vu de chaque carte, sur disque.

    private static let cleNoms = "enki.nomsCartes"
    private static let nomsVus = Mutex<[String: String]>(UserDefaults.standard.dictionary(forKey: "enki.nomsCartes") as? [String: String] ?? [:])

    private static func retenirNom(_ uid: String, _ n: String) {
        let change = nomsVus.withLock { d -> [String: String]? in
            guard d[uid] != n else { return nil }
            d[uid] = n
            return d
        }
        if let change { UserDefaults.standard.set(change, forKey: cleNoms) }
    }

    /// Dernier nom vu d'une carte, même débranchée.
    static func nomVu(_ uid: String) -> String? { nomsVus.withLock { $0[uid] } }

    @discardableResult
    static func definirSortieParDefaut(_ id: AudioDeviceID) -> OSStatus {
        var adresse = adr(kAudioHardwarePropertyDefaultOutputDevice)
        var v = id
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &adresse, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &v)
    }

    static func adresseSysteme(_ selecteur: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        adr(selecteur)
    }

    static func trouver(contenant texte: String) -> AudioDeviceID? {
        tous().first { nom($0).localizedCaseInsensitiveContains(texte) }
    }

    /// Nombre de canaux en entrée ou en sortie.
    static func canaux(_ id: AudioDeviceID, sortie: Bool) -> Int {
        var adresse = adr(kAudioDevicePropertyStreamConfiguration,
                          portee: sortie ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput)
        var taille: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &adresse, 0, nil, &taille) == noErr, taille > 0 else { return 0 }
        let brut = UnsafeMutableRawPointer.allocate(byteCount: Int(taille), alignment: 16)
        defer { brut.deallocate() }
        guard AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, brut) == noErr else { return 0 }
        let liste = UnsafeMutableAudioBufferListPointer(brut.assumingMemoryBound(to: AudioBufferList.self))
        return liste.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static func frequence(_ id: AudioDeviceID) -> Double {
        var adresse = adr(kAudioDevicePropertyNominalSampleRate)
        var f: Float64 = 0
        var taille = UInt32(MemoryLayout<Float64>.size)
        AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, &f)
        return f
    }

    /// Latence matérielle + marge de sécurité + taille de tampon, en images.
    static func latenceImages(_ id: AudioDeviceID, sortie: Bool) -> Int {
        let portee = sortie ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput
        return Int(lireUInt32(id, kAudioDevicePropertyLatency, portee))
            + Int(lireUInt32(id, kAudioDevicePropertySafetyOffset, portee))
            + Int(lireUInt32(id, kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal))
    }

    /// Tampon le plus petit que la carte accepte (images).
    static func tamponMinimum(_ id: AudioDeviceID) -> Int {
        var adresse = adr(kAudioDevicePropertyBufferFrameSizeRange)
        var plage = AudioValueRange()
        var taille = UInt32(MemoryLayout<AudioValueRange>.size)
        guard AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, &plage) == noErr else { return 512 }
        return Int(plage.mMinimum)
    }

    /// Images demandées à chaque appel par la carte (512 en général sur Mac).
    static func tailleTampon(_ id: AudioDeviceID) -> Int {
        Int(lireUInt32(id, kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal))
    }

    static func sortieParDefaut() -> AudioDeviceID {
        var adresse = adr(kAudioHardwarePropertyDefaultOutputDevice)
        var id: AudioDeviceID = 0
        var taille = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &adresse, 0, nil, &taille, &id)
        return id
    }

    /// Fiche de debug d'une carte, écrite au démarrage de la session :
    /// Carte virtuelle qui renvoie sa sortie dans son entrée : celle d'Eko,
    /// ou toute carte déclarée virtuelle par son pilote (BlackHole…).
    /// Carte Bluetooth (AirPods, casques sans fil).
    static func estBluetooth(_ id: AudioDeviceID) -> Bool {
        let t = lireUInt32(id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal)
        return t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE
    }

    /// Micro intégré du Mac, s'il y en a un.
    static func microIntegre() -> AudioDeviceID? {
        tous().first { estIntegree($0) && canaux($0, sortie: false) > 0 }
    }

    /// Carte intégrée au Mac (haut-parleurs, prise casque, micro).
    static func estIntegree(_ id: AudioDeviceID) -> Bool {
        lireUInt32(id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal) == kAudioDeviceTransportTypeBuiltIn
    }

    static func estVirtuelle(_ id: AudioDeviceID) -> Bool {
        uid(id) == Pilote.uid || lireUInt32(id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal) == kAudioDeviceTransportTypeVirtual
    }

    /// fréquences nominale et réelle, liaison, tampon, latences, canaux.
    static func diagnostic(_ id: AudioDeviceID, sortie: Bool) -> String {
        let portee = sortie ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput
        var a = adr(kAudioDevicePropertyActualSampleRate)
        var reelle: Float64 = 0, t = UInt32(MemoryLayout<Float64>.size)
        AudioObjectGetPropertyData(id, &a, 0, nil, &t, &reelle)
        let transport = Code.texte(OSStatus(bitPattern: lireUInt32(id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal)))
        let latence = lireUInt32(id, kAudioDevicePropertyLatency, portee)
        let securite = lireUInt32(id, kAudioDevicePropertySafetyOffset, portee)
        let tampon = lireUInt32(id, kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal)
        // Canaux gauche et droite d'après macOS (numérotés à partir de 1).
        var stereo: [UInt32] = [0, 0]
        var s = adr(kAudioDevicePropertyPreferredChannelsForStereo, portee: portee)
        var ts = UInt32(MemoryLayout<UInt32>.size * 2)
        AudioObjectGetPropertyData(id, &s, 0, nil, &ts, &stereo)
        let fe = frequence(id)
        let total = Double(latence + securite + tampon)
        return String(format: "« %@ » liaison %@, nominale %.0f Hz, réelle %.1f Hz, tampon %d, latence %d + sécurité %d images (%.1f ms en tout), %d canaux, stéréo sur %d et %d",
                      nom(id), transport, fe, reelle, tampon, latence, securite, fe > 0 ? total / fe * 1000 : 0,
                      canaux(id, sortie: sortie), stereo[0], stereo[1])
    }

    /// Canal film de chaque canal de la carte, d'après sa disposition
    /// préférée (PreferredChannelLayout). Sans disposition lisible : l'ordre
    /// 7.1.4 du pilote (avant gauche et droit d'abord).
    static func roles(_ id: AudioDeviceID, sortie: Bool) -> [CanalFilm?] {
        let nb = min(CanauxSource.maximum, max(2, canaux(id, sortie: sortie)))
        let defaut = Array(DispositionFilm.d714.canaux.prefix(nb)).map { Optional($0) }
        var adresse = adr(kAudioDevicePropertyPreferredChannelLayout,
                          portee: sortie ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput)
        var taille: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &adresse, 0, nil, &taille) == noErr,
              Int(taille) >= MemoryLayout<AudioChannelLayout>.size else { return defaut }
        let brut = UnsafeMutableRawPointer.allocate(byteCount: Int(taille), alignment: 16)
        defer { brut.deallocate() }
        guard AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, brut) == noErr else { return defaut }
        let l = brut.assumingMemoryBound(to: AudioChannelLayout.self)
        guard l.pointee.mChannelLayoutTag == kAudioChannelLayoutTag_UseChannelDescriptions else { return defaut }
        let n = Int(l.pointee.mNumberChannelDescriptions)
        // Les descriptions suivent l'en-tête, en tableau de n éléments.
        let decalage = MemoryLayout<AudioChannelLayout>.offset(of: \AudioChannelLayout.mChannelDescriptions) ?? 12
        guard Int(taille) >= decalage + n * MemoryLayout<AudioChannelDescription>.stride else { return defaut }
        let descr = (brut + decalage).assumingMemoryBound(to: AudioChannelDescription.self)
        let lus = (0..<min(n, nb)).map { CanalFilm.depuis(etiquette: descr[$0].mChannelLabel) }
        // Une carte qui ne nomme aucun canal connu garde l'ordre par défaut.
        return lus.contains { $0 != nil } ? lus + defaut.dropFirst(lus.count) : defaut
    }

    /// Disposition de la carte Eko (« 5.1 »…), nil sans pilote récent.
    static func disposition(_ id: AudioDeviceID) -> DispositionFilm? {
        var adresse = adr(Pilote.proprieteDisposition)
        var nom: Unmanaged<CFString>?
        var taille = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, &nom) == noErr, let nom else { return nil }
        return DispositionFilm(rawValue: nom.takeRetainedValue() as String)
    }

    /// Demande au pilote une autre disposition ; macOS recrée alors les canaux.
    @discardableResult
    static func choisirDisposition(_ id: AudioDeviceID, _ d: DispositionFilm) -> OSStatus {
        var adresse = adr(Pilote.proprieteDisposition)
        // Le pilote attend un CFStringRef : on passe le pointeur, pas l'objet.
        let nom = Unmanaged.passRetained(d.rawValue as CFString)
        defer { nom.release() }
        var brut: UnsafeMutableRawPointer = nom.toOpaque()
        return AudioObjectSetPropertyData(id, &adresse, 0, nil, UInt32(MemoryLayout<UnsafeMutableRawPointer>.size), &brut)
    }

    /// Cartes ajoutées dans le pilote ; nil avec un pilote plus ancien,
    /// qui n'a pas la propriété.
    static func cartesVirtuelles(_ id: AudioDeviceID) -> [CarteVirtuelle]? {
        var adresse = adr(Pilote.proprieteCartes)
        guard AudioObjectHasProperty(id, &adresse) else { return nil }
        var texte: Unmanaged<CFString>?
        var taille = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, &texte) == noErr, let texte else { return nil }
        return CarteVirtuelle.lire(texte.takeRetainedValue() as String)
    }

    /// Donne au pilote la liste complète des cartes ajoutées : il ajoute,
    /// retire ou renomme, et macOS suit aussitôt, sans relancer le son.
    @discardableResult
    static func reglerCartesVirtuelles(_ id: AudioDeviceID, _ cartes: [CarteVirtuelle]) -> OSStatus {
        var adresse = adr(Pilote.proprieteCartes)
        // Le pilote attend un CFStringRef : on passe le pointeur, pas l'objet.
        let ref = Unmanaged.passRetained(CarteVirtuelle.texte(cartes) as CFString)
        defer { ref.release() }
        var brut: UnsafeMutableRawPointer = ref.toOpaque()
        return AudioObjectSetPropertyData(id, &adresse, 0, nil, UInt32(MemoryLayout<UnsafeMutableRawPointer>.size), &brut)
    }

    static func description(_ id: AudioDeviceID) -> String {
        "\"\(nom(id))\" id=\(id) entrées=\(canaux(id, sortie: false)) sorties=\(canaux(id, sortie: true)) \(Int(frequence(id))) Hz"
    }

    private static func lireUInt32(_ id: AudioDeviceID, _ selecteur: AudioObjectPropertySelector,
                                   _ portee: AudioObjectPropertyScope) -> UInt32 {
        var adresse = adr(selecteur, portee: portee)
        var v: UInt32 = 0
        var taille = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &adresse, 0, nil, &taille, &v)
        return v
    }

    private static func adr(_ selecteur: AudioObjectPropertySelector,
                            portee: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selecteur, mScope: portee, mElement: kAudioObjectPropertyElementMain)
    }
}
