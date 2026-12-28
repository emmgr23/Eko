//
//  Graphe.swift
//  Eko
//
//  Modèle de la session : des modules (nœuds) posés sur le canevas et des
//  liaisons entre eux. Enregistré en JSON pour être retrouvé au lancement.
//

import Foundation
import CoreGraphics

enum Categorie: String, CaseIterable, Identifiable {
    case sources = "Sources"
    case effets = "Effets"
    case mesure = "Mesure"
    case routage = "Routage"
    case plugins = "Plugins"
    case sorties = "Sorties"
    var id: String { rawValue }

    /// Nom affiché, dans la langue choisie (rawValue reste pour le journal).
    var nom: String {
        switch self {
        case .sources: L("Sources", "Sources")
        case .effets: L("Effects", "Effets")
        case .mesure: L("Metering", "Mesure")
        case .routage: L("Routing", "Aiguillage")
        case .plugins: L("Audio Units", "Audio Units")
        case .sorties: L("Outputs", "Sorties")
        }
    }
}

enum TypeModule: String, Codable, CaseIterable, Identifiable {
    case entree, tonalite, application, systeme, tableSons
    case volume, balance, canaux, surround, versSurround, spatialCasque, egaliseur, filtre, compresseur, limiteur, delai
    case gravesAigus, panoramique, stereo, boost, antiRonflement, egaliseurParam
    case declick, denoise, voixNette, fir, timeShift, porte, deesseur
    case vumetre, vu, transcription, loudness
    case mixeur, selecteur, ducking
    case audioUnit, vst3
    case sortie, enregistreur, diffusion

    var id: String { rawValue }

    var nom: String {
        switch self {
        case .entree: L("Audio input", "Entrée audio")
        case .tonalite: L("Tone", "Tonalité")
        case .tableSons: L("Sound Board", "Table de sons")
        case .application: L("Application", "Application")
        case .systeme: L("Whole Mac", "Tout le Mac")
        case .volume: L("Volume", "Volume")
        case .balance: L("Balance", "Balance")
        case .canaux: L("Channels", "Canaux")
        case .surround: "Surround"
        case .versSurround: L("To Surround", "Vers surround")
        case .spatialCasque: L("Headphone 3D", "3D au casque")
        case .voixNette: L("Speech Denoise", "Voix nette")
        case .egaliseur: L("10-band EQ", "Égaliseur 10 bandes")
        case .filtre: L("Filter", "Filtre")
        case .compresseur: L("Compressor", "Compresseur")
        case .limiteur: L("Limiter", "Limiteur")
        case .delai: L("Delay", "Délai")
        case .gravesAigus: L("Bass & Treble", "Graves et aigus")
        case .panoramique: L("Pan", "Panoramique")
        case .stereo: L("Stereo Width", "Largeur stéréo")
        case .boost: L("Boost", "Boost")
        case .antiRonflement: L("Dehum", "Anti-ronflement")
        case .egaliseurParam: L("Parametric EQ", "Égaliseur paramétrique")
        case .declick: L("Declick", "Anti-clics")
        case .denoise: L("Denoise", "Réduction de bruit")
        case .fir: L("FIR Filter", "Filtre FIR")
        case .timeShift: L("Time Shift", "Time Shift")
        case .vumetre: L("Meter", "Vumètre")
        case .loudness: L("Loudness", "Loudness")
        case .porte: L("Noise Gate", "Porte de bruit")
        case .deesseur: L("De-esser", "Dé-esseur")
        case .vu: L("VU Meter", "VU-mètre")
        case .transcription: L("Transcribe", "Transcription")
        case .mixeur: L("Mixer", "Mixeur")
        case .selecteur: L("Input Switch", "Sélecteur d'entrée")
        case .ducking: L("Ducking", "Ducking")
        case .audioUnit: L("Audio Unit", "Audio Unit")
        case .vst3: "VST3"
        case .sortie: L("Audio output", "Sortie audio")
        case .enregistreur: L("Recorder", "Enregistreur")
        case .diffusion: L("Broadcast", "Diffusion")
        }
    }

    var description: String {
        switch self {
        case .entree: L("Reads an audio input, Eko or BlackHole", "Lit une entrée audio, Eko ou BlackHole")
        case .tonalite: L("Generates a test sine wave", "Génère une sinusoïde de test")
        case .tableSons: L("Eight sounds to fire in one click: jingles, alerts, effects", "Huit sons à lancer d'un clic : jingles, alertes, bruitages")
        case .application: L("Captures one app's sound, without a virtual device", "Capte le son d'une app, sans carte virtuelle")
        case .systeme: L("Captures everything the Mac plays", "Capte tout ce que joue le Mac")
        case .volume: L("Gain in dB and mute", "Gain en dB et coupure du son")
        case .balance: L("Left right balance", "Répartition gauche droite")
        case .canaux: L("Mono, swap, single channel", "Mono, inversion, un seul canal")
        case .surround: L("Pick the channels of a film, from 2.1 to 7.1.4", "Choisir les canaux d'un film, du 2.1 au 7.1.4")
        case .versSurround: L("Makes center, subwoofer, sides and rear from a stereo sound", "Fabrique centre, basses, côtés et arrière à partir d'un son stéréo")
        case .spatialCasque: L("Places each channel around your head, for headphones", "Place chaque canal autour de ta tête, pour un casque")
        case .voixNette: L("Keeps the voice, removes the rest (fan, keyboard, street), with macOS's learned model", "Garde la voix, retire le reste (ventilateur, clavier, rue), avec le modèle appris de macOS")
        case .egaliseur: L("Ten bands from 31 Hz to 16 kHz", "Dix bandes de 31 Hz à 16 kHz")
        case .filtre: L("High-pass or low-pass", "Passe-haut ou passe-bas")
        case .compresseur: L("Narrows the gap between loud and soft", "Réduit l'écart entre fort et faible")
        case .limiteur: L("Never goes above a ceiling", "Empêche de dépasser un plafond")
        case .delai: L("Delays the sound, to sync speakers", "Retarde le son, pour synchroniser")
        case .gravesAigus: L("Two tone controls, like on a hi-fi amp", "Deux réglages de tonalité, comme sur un ampli hi-fi")
        case .panoramique: L("Places the sound between left and right", "Place le son entre gauche et droite")
        case .stereo: L("Widens or narrows, gives width to mono", "Élargit ou resserre, donne de l'ampleur au mono")
        case .boost: L("Raises quiet sound without pushing loud sound", "Remonte le son faible sans pousser le son fort")
        case .antiRonflement: L("Removes 50 or 60 Hz mains hum", "Retire le ronflement secteur à 50 ou 60 Hz")
        case .egaliseurParam: L("Five free bands, shape the curve by hand", "Cinq bandes libres, la courbe se règle à la main")
        case .declick: L("Removes clicks and crackles", "Retire les clics et craquements")
        case .denoise: L("Lowers steady background noise", "Baisse le bruit de fond régulier")
        case .fir: L("Convolution with an impulse response file", "Convolution par un fichier de réponse impulsionnelle")
        case .timeShift: L("Pause and rewind live sound, up to 5 min", "Pause et retour arrière sur le direct, jusqu'à 5 min")
        case .vumetre: L("Shows peak and average level", "Affiche crête et niveau moyen")
        case .loudness: L("Loudness in LUFS, the measure YouTube and Spotify use", "Loudness en LUFS, la mesure de YouTube et Spotify")
        case .porte: L("Silences the mic between words: keyboard, breath, fan", "Coupe le micro entre les mots : clavier, souffle, ventilateur")
        case .deesseur: L("Softens harsh “s” and “ch” sounds only", "Adoucit seulement les « s » et « ch » qui sifflent")
        case .vu: L("Classic needle meter, 300 ms response", "Aiguille classique, réponse en 300 ms")
        case .transcription: L("Writes what is said, on the Mac, no network", "Écrit ce qui est dit, sur le Mac, sans réseau")
        case .mixeur: L("Mixes up to five sources, a fader each", "Mélange jusqu'à cinq sources, un curseur chacune")
        case .selecteur: L("Picks one of four inputs, without a click", "Choisit une entrée parmi quatre, sans clic")
        case .ducking: L("Lowers the music when the voice speaks", "Baisse la musique quand la voix parle")
        case .audioUnit: L("Any effect plug-in installed on the Mac", "N'importe quel effet installé sur le Mac")
        case .vst3: L("A VST3 effect plug-in (.vst3 file)", "Un effet au format VST3 (fichier .vst3)")
        case .sortie: L("Plays to a speaker or headphones", "Joue vers une enceinte ou un casque")
        case .enregistreur: L("Records to WAV, AIFF, ALAC, FLAC or AAC", "Enregistre en WAV, AIFF, ALAC, FLAC ou AAC")
        case .diffusion: L("Sends the sound to an Icecast radio server", "Envoie le son à un serveur de radio Icecast")
        }
    }

    var symbole: String {
        switch self {
        case .entree: "mic.and.signal.meter"
        case .tonalite: "waveform.path"
        case .tableSons: "square.grid.4x3.fill"
        case .application: "app.badge"
        case .systeme: "desktopcomputer"
        case .volume: "speaker.wave.2"
        case .balance: "arrow.left.and.right"
        case .canaux: "rectangle.split.2x1"
        case .surround: "hifispeaker.2"
        case .versSurround: "speaker.wave.3"
        case .spatialCasque: "headphones"
        case .voixNette: "person.wave.2"
        case .egaliseur: "slider.vertical.3"
        case .filtre: "line.3.horizontal.decrease"
        case .compresseur: "arrow.down.right.and.arrow.up.left"
        case .limiteur: "rectangle.compress.vertical"
        case .delai: "clock.arrow.circlepath"
        case .gravesAigus: "dial.medium"
        case .panoramique: "arrow.left.and.right.circle"
        case .stereo: "arrow.left.and.right.square"
        case .boost: "wand.and.stars"
        case .antiRonflement: "bolt.slash"
        case .egaliseurParam: "chart.xyaxis.line"
        case .declick: "waveform.path.badge.minus"
        case .denoise: "wind"
        case .fir: "waveform.path.ecg"
        case .timeShift: "gobackward"
        case .vumetre: "gauge.with.dots.needle.33percent"
        case .loudness: "speaker.wave.3"
        case .porte: "door.left.hand.closed"
        case .deesseur: "mouth"
        case .vu: "speedometer"
        case .transcription: "text.bubble"
        case .mixeur: "slider.vertical.3"
        case .selecteur: "switch.2"
        case .ducking: "waveform.badge.minus"
        case .audioUnit: "puzzlepiece.extension"
        case .vst3: "puzzlepiece"
        case .sortie: "hifispeaker"
        case .enregistreur: "record.circle"
        case .diffusion: "antenna.radiowaves.left.and.right"
        }
    }

    var categorie: Categorie {
        switch self {
        case .entree, .tonalite, .application, .systeme, .tableSons: .sources
        case .volume, .balance, .canaux, .surround, .versSurround, .spatialCasque, .egaliseur, .filtre, .compresseur, .limiteur, .delai,
             .gravesAigus, .panoramique, .stereo, .boost, .antiRonflement, .egaliseurParam,
             .declick, .denoise, .voixNette, .fir, .timeShift, .porte, .deesseur: .effets
        case .vumetre, .vu, .transcription, .loudness: .mesure
        case .mixeur, .selecteur, .ducking: .routage
        case .audioUnit, .vst3: .plugins
        case .sortie, .enregistreur, .diffusion: .sorties
        }
    }

    /// Nombre de ronds d'entrée : 0 pour une source, 1 pour un effet, plus
    /// pour les modules d'aiguillage.
    var nombreEntrees: Int {
        switch self {
        case .mixeur: 5
        case .selecteur: 4
        case .ducking: 2
        default: categorie == .sources ? 0 : 1
        }
    }
    var aUneEntree: Bool { nombreEntrees > 0 }

    /// Ce qui sort du module : du son, de l'image, ou rien (sorties).
    var mediaSortie: Media? {
        switch self {
        case .sortie, .enregistreur, .diffusion: nil
        default: .son
        }
    }
    /// Ce qu'attend le rond d'entrée k.
    func mediaEntree(_ k: Int) -> Media { .son }

    /// Agrandissement possible d'un bloc : les images et les textes
    /// gagnent à être vus en grand, comme les courbes qu'on règle au doigt
    /// et les aiguilles. Les autres blocs restent à leur taille.
    var echelleMax: Double {
        switch self {
        case .transcription: 2.5
        case .egaliseur, .egaliseurParam, .gravesAigus, .filtre, .vu, .vumetre, .mixeur, .compresseur, .timeShift: 2
        default: 1
        }
    }
    var redimensionnable: Bool { echelleMax > 1 }

    /// Nom d'un rond d'entrée, pour l'info-bulle.
    func nomEntree(_ k: Int) -> String {
        switch self {
        case .ducking: k == 0 ? L("Music (lowered)", "Musique (baissée)") : L("Voice (triggers)", "Voix (déclenche)")
        case .mixeur, .selecteur: L("Input \(k + 1)", "Entrée \(k + 1)")
        default: L("Input", "Entrée")
        }
    }
    var aUneSortie: Bool { mediaSortie != nil }
}

enum ModeCanaux: Int, Codable, CaseIterable, Identifiable {
    case stereo, mono, inverser, gaucheSeul, droiteSeul
    var id: Int { rawValue }
    var nom: String {
        switch self {
        case .stereo: L("Stereo", "Stéréo")
        case .mono: L("Mono", "Mono")
        case .inverser: L("Swap L and R", "Inverser G et D")
        case .gaucheSeul: L("Left only", "Gauche seul")
        case .droiteSeul: L("Right only", "Droite seul")
        }
    }
}

enum TypeFiltre: Int, Codable, CaseIterable, Identifiable {
    case passeHaut, passeBas
    var id: Int { rawValue }
    var nom: String { self == .passeHaut ? L("High-pass", "Passe-haut") : L("Low-pass", "Passe-bas") }
}

/// Ce que transporte un câble.
/// Ce que transporte un câble. Ouvert (29/10) : une valeur nommée plutôt
/// qu'une liste fermée. On ajoute une sorte de câble (données, MIDI,
/// contrôle…) en déclarant une constante, sans toucher au reste, et un
/// profil écrit par une version plus récente se relit sans erreur.
nonisolated struct Media: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }

    static let son = Media(rawValue: "sound")
    static let image = Media(rawValue: "image")
    /// Nombres, textes, événements : le câble des plugins (à venir).
    static let donnees = Media(rawValue: "data")

    /// Les sortes connues de cette version, dans l'ordre d'affichage.
    static let connues: [Media] = [.son, .image, .donnees]
}

/// Identité d'un Audio Unit : de quoi le retrouver au prochain lancement.
struct IdentiteAU: Codable, Equatable, Hashable, Identifiable {
    var type: UInt32
    var sousType: UInt32
    var fabricant: UInt32
    var nom: String
    var marque: String
    var id: String { "\(type)-\(sousType)-\(fabricant)" }
}

/// Ce que jouent les haut-parleurs d'une sortie (26/10) : la source choisie,
/// puis chaque côté allumé ou éteint, avec son volume. Remplace le menu
/// RepartitionSortie, gardé seulement pour relire les anciens profils.
enum SourceHautParleurs: Int, Codable, CaseIterable, Identifiable {
    case stereo, inversee, gauche, droite, mono
    var id: Int { rawValue }

    var nom: String {
        switch self {
        case .stereo: L("Stereo", "Stéréo")
        case .inversee: L("Swapped", "Inversé")
        case .gauche: L("Left", "Gauche")
        case .droite: L("Right", "Droite")
        case .mono: "Mono"
        }
    }

    var aide: String {
        switch self {
        case .stereo: L("Left on the left, right on the right", "La gauche à gauche, la droite à droite")
        case .inversee: L("Left and right swapped", "Gauche et droite échangées")
        case .gauche: L("The left channel on every speaker", "Le canal gauche sur tous les haut-parleurs")
        case .droite: L("The right channel on every speaker", "Le canal droit sur tous les haut-parleurs")
        case .mono: L("Left and right mixed on every speaker", "Gauche et droite mêlées sur tous les haut-parleurs")
        }
    }

    /// Ce que joue un côté (0 gauche, 1 droite) : « G », « D » ou « G+D ».
    func recu(_ cote: Int) -> String {
        let g = L("L", "G"), d = L("R", "D")
        switch self {
        case .stereo: return cote == 0 ? g : d
        case .inversee: return cote == 0 ? d : g
        case .gauche: return g
        case .droite: return d
        case .mono: return L("L+R", "G+D")
        }
    }

    /// Applique la source sur place. Mono : G et D à moitié chacun, le mono
    /// habituel, sans dépasser 0 dBFS quand les deux sont au maximum.
    nonisolated static func appliquer(_ mode: Int, _ g: UnsafeMutablePointer<Float>, _ d: UnsafeMutablePointer<Float>, _ n: Int) {
        switch mode {
        case 1: for i in 0..<n { let x = g[i]; g[i] = d[i]; d[i] = x }
        case 2: d.update(from: g, count: n)
        case 3: g.update(from: d, count: n)
        case 4: for i in 0..<n { let m = (g[i] + d[i]) * 0.5; g[i] = m; d[i] = m }
        default: break
        }
    }
}

/// Ancien réglage des sorties (25/10, un menu), relu seulement pour
/// convertir les profils vers SourceHautParleurs.
enum RepartitionSortie: Int, Codable {
    case stereo, mono, gaucheDesDeuxCotes, droiteDesDeuxCotes, seulementAGauche, seulementADroite, inversee
}

/// Format des fichiers de l'enregistreur. Pas de MP3 : macOS n'a pas
/// d'encodeur MP3 (il sait seulement le lire) ; l'AAC donne la même
/// compatibilité avec un meilleur son à débit égal.
enum FormatFichier: Int, Codable, CaseIterable, Identifiable {
    case wav, aiff, alac, flac, aac, mp3
    var id: Int { rawValue }
    /// Formats avec perte : longueur et niveau relus avec une tolérance.
    nonisolated var compresse: Bool { self == .aac || self == .mp3 }
    nonisolated var nom: String {
        switch self {
        case .wav: "WAV"
        case .aiff: "AIFF"
        case .alac: "Apple Lossless"
        case .flac: "FLAC"
        case .aac: "AAC"
        case .mp3: "MP3"
        }
    }
    nonisolated var extensionFichier: String {
        switch self {
        case .wav: "wav"
        case .aiff: "aif"
        case .alac, .aac: "m4a"
        case .flac: "flac"
        case .mp3: "mp3"
        }
    }
    var detail: String {
        switch self {
        case .wav, .aiff: L("24-bit, uncompressed", "24 bits, sans compression")
        case .alac, .flac: L("24-bit, lossless, about half the size", "24 bits, sans perte, environ moitié moins lourd")
        case .aac: L("256 kbit/s, compressed, very light", "256 kbit/s, compressé, très léger")
        case .mp3: L("Compressed, plays everywhere", "Compressé, se lit partout")
        }
    }
}

/// Qualité des MP3 (LAME 3.100, 28/10). Débit variable (VBR) : LAME donne
/// plus de bits aux passages chargés ; les débits moyens sont ceux annoncés
/// par la documentation de LAME pour de la musique.
enum QualiteMP3: Int, Codable, CaseIterable, Identifiable, Sendable {
    case cbr320, v0, v2, v5, cbr128
    var id: Int { rawValue }
    var nom: String {
        switch self {
        case .cbr320: L("Maximum · 320 kbit/s", "Maximale · 320 kbit/s")
        case .v0: L("Very high · about 245 kbit/s", "Très haute · 245 kbit/s environ")
        case .v2: L("High · about 190 kbit/s", "Haute · 190 kbit/s environ")
        case .v5: L("Medium · about 130 kbit/s", "Moyenne · 130 kbit/s environ")
        case .cbr128: L("Light · 128 kbit/s", "Légère · 128 kbit/s")
        }
    }
    /// (débit variable, valeur) : niveau V de LAME, ou débit constant en kbit/s.
    nonisolated var lame: (vbr: Bool, valeur: Int) {
        switch self {
        case .cbr320: (false, 320)
        case .v0: (true, 0)
        case .v2: (true, 2)
        case .v5: (true, 5)
        case .cbr128: (false, 128)
        }
    }
}

/// Forme d'une bande de l'égaliseur paramétrique.
enum FormeBande: Int, Codable, CaseIterable, Identifiable {
    case graves, cloche, aigus
    var id: Int { rawValue }
    var nom: String {
        switch self {
        case .graves: L("Low shelf", "Plateau grave")
        case .cloche: L("Bell", "Cloche")
        case .aigus: L("High shelf", "Plateau aigu")
        }
    }
}

struct BandeParam: Codable, Equatable {
    var forme: FormeBande
    var frequence: Double
    var gainDB = 0.0
    /// Q de 0,707 par défaut : une bande large et douce, deux octaves environ.
    var q = 0.707

    /// Cinq bandes de départ, à plat : plateau à 80 Hz, cloches à 250 Hz,
    /// 1 kHz et 4 kHz, plateau à 10 kHz. Une par région que l'on corrige
    /// d'habitude (grave, bas médium, présence, brillance, air).
    static let parDefaut: [BandeParam] = [
        BandeParam(forme: .graves, frequence: 80),
        BandeParam(forme: .cloche, frequence: 250),
        BandeParam(forme: .cloche, frequence: 1000),
        BandeParam(forme: .cloche, frequence: 4000),
        BandeParam(forme: .aigus, frequence: 10000),
    ]
}

/// Réglages de tous les types dans une seule structure : chaque module ne lit
/// que les siens. Valeurs par défaut neutres (le module ne change rien).
struct Reglages: Codable, Equatable {
    var peripheriqueUID = ""
    var gainDB = 0.0
    var muet = false
    var balance = 0.0                 // -1 gauche, +1 droite
    var modeCanaux = ModeCanaux.stereo
    /// Fréquences centrales ISO des dix bandes : 31, 63, 125, 250, 500 Hz,
    /// 1, 2, 4, 8, 16 kHz.
    var bandesDB = [Double](repeating: 0, count: 10)
    var typeFiltre = TypeFiltre.passeHaut
    var frequenceFiltre = 80.0        // 80 Hz : coupe le grondement sans toucher aux voix
    var seuilDB = -18.0
    var ratio = 3.0
    var attaqueMs = 10.0
    var relacheMs = 120.0
    var compensationDB = 0.0
    var plafondDB = -1.0              // -1 dBFS : marge contre l'écrêtage à la conversion
    var delaiMs = 0.0
    var tonaliteHz = 440.0
    var tonaliteDB = -20.0
    var gravesDB = 0.0
    var aigusDB = 0.0
    var pan = 0.0                     // -1 gauche, +1 droite
    var largeur = 1.0                 // 0 mono, 1 inchangé, 2 deux fois plus large
    var enrichirMono = 0.0            // 0 à 1 : part de stéréo recréée sur un son mono
    /// -20 dBFS efficaces : le niveau moyen d'un programme parlé ou musical
    /// mixé avec de la marge, sans écrêter.
    var boostCibleDB = -20.0
    /// 18 dB au plus : au-delà, on remonte surtout le bruit de fond.
    var boostMaxDB = 18.0
    var secteurHz = 50.0              // 50 Hz en Europe, 60 Hz en Amérique du Nord
    var harmoniques = 4               // 50, 100, 150, 200 Hz
    var bandesParam = BandeParam.parDefaut
    /// Mixeur : un gain par entrée, en dB, et une coupure.
    var gainsMixeur = [Double](repeating: 0, count: 5)
    var muetsMixeur = [Bool](repeating: false, count: 5)
    /// Mixeur : solo, balance (-1 à 1) et fondu (baissée ou non) par entrée ;
    /// 0,5 s de fondu, comme Audio Hijack (Maj : 2 s).
    var solosMixeur = [Bool](repeating: false, count: 5)
    var balancesMixeur = [Double](repeating: 0, count: 5)
    var fondusMixeur = [Bool](repeating: false, count: 5)
    var dureeFonduMixeur = 0.5
    /// Volume : limiteur à anticipation, plafond -1 dBFS.
    var overdrive = false
    var entreeChoisie = 0
    /// Ducking : la voix déclenche au-dessus de -40 dBFS (une voix parlée au
    /// micro dépasse -30 dBFS, le bruit de fond reste sous -50).
    var duckSeuilDB = -40.0
    /// -15 dB : la musique reste audible sous la voix sans la gêner.
    var duckProfondeurDB = -15.0
    /// 600 ms avant de remonter : la musique ne revient pas entre deux mots.
    var duckRelacheMs = 600.0
    var duckMelanger = true
    /// Audio Unit chargé, et son état complet (réglages, préréglage) en plist.
    var au: IdentiteAU?
    var auEtat: Data?
    /// Application captée (identifiant de bundle et nom affiché).
    var appBundle = ""
    var appNom = ""
    /// « Tout le Mac sauf ces apps » : identifiants des apps exclues.
    var appsExclues: [String] = []
    /// Titre donné au bloc par l'utilisateur (vide : le nom du module).
    var titre = ""
    /// Couper le son d'origine de l'app (ou du Mac) : on n'entend que la
    /// version passée par Eko, pas les deux à la fois.
    var couperOriginal = true
    /// Sortie, ancien réglage (25/10) : seulement relu pour la conversion.
    var repartition = RepartitionSortie.stereo
    /// Sortie : ce que jouent les haut-parleurs, chaque côté allumé ou non,
    /// et son volume (0 à 1).
    /// Canaux 7.1 : les canaux choisis, un bit par canal (CanalFilm).
    /// Avant gauche et droit par défaut.
    var canauxChoisis: UInt16 = 0b11
    /// Stéréo vers surround : part de la voix au centre, niveau de
    /// l'ambiance à l'arrière (0 à 1). 70 % : une ambiance présente sans
    /// vider l'avant.
    var upmixCentre = 1.0
    var upmixAmbiance = 0.7
    /// 3D au casque : part de la pièce virtuelle (0 à 1). 20 % : assez pour
    /// sortir le son de la tête, sans entendre une salle.
    var spatialPiece = 0.2
    /// Voix nette : part du son traité (0 à 1). 100 % : le bruit baisse de
    /// 71,5 dB au banc du 27/10, la voix ne bouge pas.
    var voixNetteIntensite = 1.0
    var sourceHP = SourceHautParleurs.stereo
    var hpActifs = [true, true]
    var hpGains = [1.0, 1.0]
    /// Sortie : décalage en millisecondes (-1000 à +1000 depuis le 29/10),
    /// pour aligner les sorties.
    var retardMs = 0.0
    /// Sortie : premier canal de la carte où jouer la stéréo (1, 3, 5…),
    /// pour une carte à plus de 2 canaux ; 0 : la paire stéréo de macOS.
    var paireSortie = 0
    var formatEnregistrement = FormatFichier.wav
    /// Enregistreur : nouveau fichier toutes les N minutes ou N Mo, arrêt
    /// après N minutes ou N Mo (0 : jamais), et ce qu'il fait d'un silence.
    var enrNouveauMinutes = 0.0
    var enrNouveauMo = 0.0
    var enrArretMinutes = 0.0
    var enrArretMo = 0.0
    var enrSilence = ActionSilence.rien
    /// -50 dB : sous le souffle d'un micro dans une pièce calme, au-dessus
    /// d'un silence numérique (app en pause).
    var enrSilenceSeuilDB = -50.0
    var enrSilenceSecondes = 2.0
    /// Fréquence du fichier (0 : celle de la source).
    var enrFrequence = 0.0

    var reglesEnregistrement: ReglesEnregistrement {
        ReglesEnregistrement(nouveauMinutes: enrNouveauMinutes, nouveauMo: enrNouveauMo, arretMinutes: enrArretMinutes, arretMo: enrArretMo,
                             silence: enrSilence, silenceSeuilDB: enrSilenceSeuilDB, silenceSecondes: enrSilenceSecondes,
                             frequence: enrFrequence)
    }
    var declickSeuil = 10.0
    /// 12 dB : un bruit de fond nettement plus bas, sans son « sous l'eau ».
    var denoiseDB = 12.0
    var firChemin = ""
    var firMelange = 1.0
    var firGainDB = 0.0
    var langueTranscription = LangueTranscription.auto
    /// Langue choisie parmi toutes celles de macOS (identifiant, « fr_FR »).
    /// Vide : on garde l'ancien choix (langueTranscription).
    var langueID = ""
    /// Dossier des fichiers texte de ce module Transcription ; vide : celui
    /// des Réglages (Général › Transcriptions).
    var dossierTranscription = ""
    /// Transcription : moteur (Apple ou Whisper) et modèle Whisper.
    var moteurTranscription = MoteurTranscription.apple
    var modeleWhisper = ModeleWhisper.turbo
    /// Qwen3-ASR : le grand modèle (1.7B), celui qu'Emm utilise dans Nemeka.
    var modeleQwen = ModeleQwen.grand
    /// Enregistreur WAV et AIFF : 16, 24 (défaut) ou 32 bits flottants.
    var bitsEnregistrement = 24
    /// MP3 : V2 par défaut, transparent pour la plupart des oreilles (LAME).
    var qualiteMP3 = QualiteMP3.v2
    /// Enregistreur : modèle de nom (vide : « profil date heure ») et dossier
    /// propre (vide : celui des Réglages), 28/10.
    var enrModeleNom = ""
    var enrDossier = ""
    /// Transcription : nom de l'orateur devant chaque passage du fichier
    /// commun (vide : pas d'orateur), et modèle du nom du fichier texte.
    var orateur = ""
    var trModeleNom = ""
    /// Réduction de bruit : profil appris (puissance du bruit par case de
    /// fréquence, 513 cases) et la fréquence à laquelle il a été appris.
    /// Vide : suivi automatique du bruit.
    var denoiseProfil: [Float] = []
    var denoiseProfilFe = 0.0
    /// Tramage en 16 bits.
    var tramage = true
    /// Agrandissement du bloc sur le canevas (1 : taille de départ).
    var echelleBloc = 1.0
    /// Taille libre du bloc Transcription, en points (0 : taille de
    /// l'agrandissement). Demande du 28/10, 10 h 20 : « aucune limite ».
    var largeurBloc = 0.0
    var hauteurBloc = 0.0
    /// Diffusion Icecast : 8000, le port par défaut d'Icecast ; 128 kbit/s,
    /// le débit courant des radios en AAC. Le mot de passe est au trousseau.
    var diffHote = ""
    var diffPort = 8000
    var diffPoint = "/enki"
    var diffUtilisateur = "source"
    var diffNom = "Eko"
    var diffDebit = 128
    /// Écoute directe (14/11) : ce bloc Sortie (le casque de celui qui
    /// parle) passe en petits tampons de carte, 128 images, et en réserve de
    /// deux tampons et demi, pour s'entendre sans écho : 48 ms mesurés en
    /// réglage normal, le 14/11 (micro du MacBook vers le casque).
    var ecouteDirecte = false
    /// Annulation d'écho (14/11) : le micro de ce bloc Entrée passe par le
    /// traitement de voix d'Apple (écho effacé, niveau du micro non touché),
    /// avec la sortie vers les haut-parleurs du Mac qu'il nourrit.
    var annulationEcho = false
    /// Mode hybride : le traitement ne s'allume que quand le larsen menace
    /// (volume des haut-parleurs du Mac à 35 % ou plus, ou sifflement
    /// naissant), et laisse la voix brute le reste du temps.
    var annulationAuto = true
    /// Plugin VST3 (14/11) : fichier .vst3, n° de l'effet dans le fichier,
    /// son nom, et les valeurs normalisées de ses paramètres.
    var vst3Chemin = ""
    var vst3Index = 0
    var vst3Nom = ""
    var vst3Valeurs: [Double] = []
    /// Porte de bruit (13/11) : -45 dB ouvre sur une voix normale à 30 cm
    /// et reste fermée sur un clavier ou un ventilateur ; 80 dB de plage
    /// (silence), 1 ms d'ouverture, 200 ms de maintien entre deux mots,
    /// 150 ms de fermeture.
    var porteSeuilDB = -45.0
    var portePlageDB = 80.0
    var porteAttaqueMs = 1.0
    var porteMaintienMs = 200.0
    var porteRelacheMs = 150.0
    /// Dé-esseur : 6 kHz, le centre des sifflantes ; seuil -30 dB dans la
    /// bande aiguë ; 12 dB de réduction au plus.
    var deesFrequence = 6000.0
    var deesSeuilDB = -30.0
    var deesReductionDB = 12.0
    /// Loudness : cible -14 LUFS (YouTube, Spotify ; Apple Podcasts -16).
    var loudnessCible = -14.0
    /// Table de sons : fichier, nom, volume (dB) et boucle de chacun des 8 sons.
    var sonsChemins: [String] = Array(repeating: "", count: 8)
    var sonsNoms: [String] = Array(repeating: "", count: 8)
    var sonsVolumesDB: [Double] = Array(repeating: 0, count: 8)
    var sonsBoucle: [Bool] = Array(repeating: false, count: 8)

    init() {}

    /// « Avant gauche, Avant droit », « Centre », « Tous les canaux »…
    static func nomCanaux(_ m: UInt16) -> String {
        if m == CanauxSource.tous { return L("All channels", "Tous les canaux") }
        let noms = CanalFilm.allCases.filter { m & $0.masque != 0 }.map(\.nom)
        return noms.isEmpty ? L("No channel", "Aucun canal") : noms.joined(separator: ", ")
    }

    /// Décodage tolérant : une session enregistrée avant l'ajout d'un réglage
    /// se charge avec la valeur par défaut au lieu d'échouer.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func lire<T: Decodable>(_ cle: CodingKeys, _ v: inout T) throws {
            if let x = try c.decodeIfPresent(T.self, forKey: cle) { v = x }
        }
        try lire(.peripheriqueUID, &peripheriqueUID); try lire(.gainDB, &gainDB); try lire(.muet, &muet)
        try lire(.appsExclues, &appsExclues); try lire(.titre, &titre)
        try lire(.balance, &balance); try lire(.modeCanaux, &modeCanaux); try lire(.bandesDB, &bandesDB)
        try lire(.typeFiltre, &typeFiltre); try lire(.frequenceFiltre, &frequenceFiltre)
        try lire(.seuilDB, &seuilDB); try lire(.ratio, &ratio); try lire(.attaqueMs, &attaqueMs)
        try lire(.relacheMs, &relacheMs); try lire(.compensationDB, &compensationDB); try lire(.plafondDB, &plafondDB)
        try lire(.delaiMs, &delaiMs); try lire(.tonaliteHz, &tonaliteHz); try lire(.tonaliteDB, &tonaliteDB)
        try lire(.gravesDB, &gravesDB); try lire(.aigusDB, &aigusDB); try lire(.pan, &pan)
        try lire(.largeur, &largeur); try lire(.enrichirMono, &enrichirMono)
        try lire(.boostCibleDB, &boostCibleDB); try lire(.boostMaxDB, &boostMaxDB)
        try lire(.secteurHz, &secteurHz); try lire(.harmoniques, &harmoniques); try lire(.bandesParam, &bandesParam)
        try lire(.gainsMixeur, &gainsMixeur); try lire(.muetsMixeur, &muetsMixeur);
        try lire(.solosMixeur, &solosMixeur); try lire(.balancesMixeur, &balancesMixeur); try lire(.fondusMixeur, &fondusMixeur)
        try lire(.dureeFonduMixeur, &dureeFonduMixeur); try lire(.overdrive, &overdrive); try lire(.entreeChoisie, &entreeChoisie)
        try lire(.duckSeuilDB, &duckSeuilDB); try lire(.duckProfondeurDB, &duckProfondeurDB)
        try lire(.duckRelacheMs, &duckRelacheMs); try lire(.duckMelanger, &duckMelanger)
        try lire(.au, &au); try lire(.auEtat, &auEtat)
        try lire(.appBundle, &appBundle); try lire(.appNom, &appNom); try lire(.couperOriginal, &couperOriginal)
        try lire(.repartition, &repartition)
        try lire(.canauxChoisis, &canauxChoisis); try lire(.retardMs, &retardMs); try lire(.paireSortie, &paireSortie)
        try lire(.upmixCentre, &upmixCentre); try lire(.upmixAmbiance, &upmixAmbiance); try lire(.moteurTranscription, &moteurTranscription); try lire(.modeleWhisper, &modeleWhisper); try lire(.modeleQwen, &modeleQwen); try lire(.spatialPiece, &spatialPiece); try lire(.voixNetteIntensite, &voixNetteIntensite)
        // Avant le 27/10, 0xFF voulait dire « tous les canaux » (8 au plus).
        if canauxChoisis == 0xFF { canauxChoisis = CanauxSource.tous }
        try lire(.sourceHP, &sourceHP); try lire(.hpActifs, &hpActifs); try lire(.hpGains, &hpGains)
        if hpActifs.count != 2 { hpActifs = [true, true] }
        if hpGains.count != 2 { hpGains = [1, 1] }
        // Profil enregistré avec l'ancien menu : on le traduit une fois.
        if !c.contains(.sourceHP) && repartition != .stereo {
            switch repartition {
            case .mono: sourceHP = .mono
            case .gaucheDesDeuxCotes: sourceHP = .gauche
            case .droiteDesDeuxCotes: sourceHP = .droite
            case .seulementAGauche: sourceHP = .mono; hpActifs = [true, false]
            case .seulementADroite: sourceHP = .mono; hpActifs = [false, true]
            case .inversee: sourceHP = .inversee
            case .stereo: break
            }
            repartition = .stereo
        }
        try lire(.formatEnregistrement, &formatEnregistrement)
        try lire(.enrNouveauMinutes, &enrNouveauMinutes); try lire(.enrNouveauMo, &enrNouveauMo)
        try lire(.enrArretMinutes, &enrArretMinutes); try lire(.enrArretMo, &enrArretMo)
        try lire(.enrSilence, &enrSilence); try lire(.enrSilenceSeuilDB, &enrSilenceSeuilDB); try lire(.enrSilenceSecondes, &enrSilenceSecondes); try lire(.enrFrequence, &enrFrequence)
        try lire(.declickSeuil, &declickSeuil); try lire(.denoiseDB, &denoiseDB)
        try lire(.firChemin, &firChemin); try lire(.firMelange, &firMelange); try lire(.firGainDB, &firGainDB)
        try lire(.langueTranscription, &langueTranscription); try lire(.langueID, &langueID); try lire(.dossierTranscription, &dossierTranscription)
        try lire(.bitsEnregistrement, &bitsEnregistrement); try lire(.tramage, &tramage); try lire(.qualiteMP3, &qualiteMP3)
        try lire(.enrModeleNom, &enrModeleNom); try lire(.enrDossier, &enrDossier)
        try lire(.orateur, &orateur); try lire(.trModeleNom, &trModeleNom)
        try lire(.denoiseProfil, &denoiseProfil); try lire(.denoiseProfilFe, &denoiseProfilFe)
        try lire(.echelleBloc, &echelleBloc); try lire(.largeurBloc, &largeurBloc); try lire(.hauteurBloc, &hauteurBloc)
        try lire(.diffHote, &diffHote); try lire(.diffPort, &diffPort); try lire(.diffPoint, &diffPoint)
        try lire(.diffUtilisateur, &diffUtilisateur); try lire(.diffNom, &diffNom); try lire(.diffDebit, &diffDebit)
        try lire(.ecouteDirecte, &ecouteDirecte); try lire(.annulationEcho, &annulationEcho); try lire(.annulationAuto, &annulationAuto)
        try lire(.vst3Chemin, &vst3Chemin); try lire(.vst3Index, &vst3Index); try lire(.vst3Nom, &vst3Nom); try lire(.vst3Valeurs, &vst3Valeurs)
        try lire(.porteSeuilDB, &porteSeuilDB); try lire(.portePlageDB, &portePlageDB); try lire(.porteAttaqueMs, &porteAttaqueMs)
        try lire(.porteMaintienMs, &porteMaintienMs); try lire(.porteRelacheMs, &porteRelacheMs)
        try lire(.deesFrequence, &deesFrequence); try lire(.deesSeuilDB, &deesSeuilDB); try lire(.deesReductionDB, &deesReductionDB)
        try lire(.loudnessCible, &loudnessCible)
        try lire(.sonsChemins, &sonsChemins); try lire(.sonsNoms, &sonsNoms); try lire(.sonsVolumesDB, &sonsVolumesDB); try lire(.sonsBoucle, &sonsBoucle)
        if sonsChemins.count != 8 { sonsChemins = Array((sonsChemins + Array(repeating: "", count: 8)).prefix(8)) }
        if sonsNoms.count != 8 { sonsNoms = Array((sonsNoms + Array(repeating: "", count: 8)).prefix(8)) }
        if sonsVolumesDB.count != 8 { sonsVolumesDB = Array((sonsVolumesDB + Array(repeating: 0, count: 8)).prefix(8)) }
        if sonsBoucle.count != 8 { sonsBoucle = Array((sonsBoucle + Array(repeating: false, count: 8)).prefix(8)) }
    }
}

struct Noeud: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: TypeModule
    var x: Double
    var y: Double
    var reglages = Reglages()

    /// Nom affiché : celui du plugin pour un Audio Unit.
    var nom: String {
        if !reglages.titre.isEmpty { return reglages.titre }
        return nomDuType
    }
    /// Le nom du module sans titre personnalisé.
    var nomDuType: String { type == .audioUnit ? (reglages.au?.nom ?? type.nom) : type.nom }

    var resume: String {
        let r = reglages
        let f = { (v: Double, d: Int) in String(format: "%.\(d)f", locale: .interface, v) }
        switch type {
        case .entree, .sortie:
            return r.peripheriqueUID.isEmpty ? L("No device", "Aucune carte") : (Peripheriques.nomReglage(r.peripheriqueUID, sortie: type == .sortie)
                ?? Peripheriques.nomVu(r.peripheriqueUID).map { L("\($0) · unplugged", "\($0) · débranchée") }
                ?? L("Device missing", "Carte absente"))
        case .tonalite: return "\(f(r.tonaliteHz, 0)) Hz · \(f(r.tonaliteDB, 0)) dB"
        case .application: return r.appNom.isEmpty ? L("Choose an app", "Choisir une app") : r.appNom
        case .systeme:
            return r.appsExclues.isEmpty ? L("Everything the Mac plays", "Tout ce que joue le Mac")
                : L("All except \(r.appsExclues.count) app(s)", "Tout sauf \(r.appsExclues.count) app(s)")
        case .volume: return r.muet ? L("Muted", "Coupé") : "\(r.gainDB >= 0 ? "+" : "")\(f(r.gainDB, 1)) dB"
        case .balance: return r.balance == 0 ? L("Center", "Centre") : (r.balance < 0 ? L("L", "G") + " \(Int(-r.balance * 100)) %" : L("R", "D") + " \(Int(r.balance * 100)) %")
        case .canaux: return r.modeCanaux.nom
        case .surround: return Reglages.nomCanaux(r.canauxChoisis)
        case .versSurround: return L("Voice \(Int(r.upmixCentre * 100)) % · ambience \(Int(r.upmixAmbiance * 100)) %",
                                     "Voix \(Int(r.upmixCentre * 100)) % · ambiance \(Int(r.upmixAmbiance * 100)) %")
        case .voixNette: return "\(Int(r.voixNetteIntensite * 100)) %"
        case .spatialCasque: return L("Room \(Int(r.spatialPiece * 100)) %", "Pièce \(Int(r.spatialPiece * 100)) %")
        case .egaliseur: return r.bandesDB.allSatisfy { $0 == 0 } ? L("Flat", "Neutre") : L("Adjusted", "Réglé")
        case .filtre: return "\(r.typeFiltre.nom) \(f(r.frequenceFiltre, 0)) Hz"
        case .compresseur: return "\(f(r.seuilDB, 0)) dB · \(f(r.ratio, 1)):1"
        case .limiteur: return L("Ceiling", "Plafond") + " \(f(r.plafondDB, 1)) dB"
        case .delai: return "\(f(r.delaiMs, 0)) ms"
        case .vumetre: return L("Peak and average", "Crête et moyenne")
        case .vu: return L("0 VU = -18 dBFS", "0 VU = -18 dBFS")
        case .gravesAigus:
            let s = { (v: Double) in (v >= 0 ? "+" : "") + f(v, 1) }
            return L("Bass", "Graves") + " \(s(r.gravesDB)) · " + L("Treble", "Aigus") + " \(s(r.aigusDB))"
        case .panoramique: return r.pan == 0 ? L("Center", "Centre") : (r.pan < 0 ? L("L", "G") + " \(Int(-r.pan * 100)) %" : L("R", "D") + " \(Int(r.pan * 100)) %")
        case .stereo:
            let base = L("Width", "Largeur") + " \(Int((r.largeur * 100).rounded())) %"
            return r.enrichirMono > 0 ? base + " · " + L("mono", "mono") + " +\(Int((r.enrichirMono * 100).rounded())) %" : base
        case .boost: return L("Target", "Cible") + " \(f(r.boostCibleDB, 0)) dB · max +\(f(r.boostMaxDB, 0))"
        case .antiRonflement: return "\(f(r.secteurHz, 0)) Hz · \(r.harmoniques) " + L("harmonics", "harmoniques")
        case .egaliseurParam: return r.bandesParam.allSatisfy { $0.gainDB == 0 } ? L("Flat", "Neutre") : L("Adjusted", "Réglé")
        case .mixeur:
            let ouvertes = (0..<5).filter { !r.muetsMixeur[$0] }.count
            return L("\(ouvertes) of 5 inputs open", "\(ouvertes) entrées sur 5 ouvertes")
        case .selecteur: return L("Input \(r.entreeChoisie + 1)", "Entrée \(r.entreeChoisie + 1)")
        case .audioUnit: return r.au?.marque ?? L("No plug-in", "Aucun plugin")
        case .vst3: return r.vst3Nom.isEmpty ? L("No plug-in", "Aucun plugin") : r.vst3Nom
        case .declick: return L("Sensitivity", "Sensibilité") + " \(f(r.declickSeuil, 0))"
        case .porte: return L("Opens at", "S'ouvre à") + " \(f(r.porteSeuilDB, 0)) dB"
        case .deesseur: return "\(f(r.deesFrequence / 1000, 1)) kHz · -\(f(r.deesReductionDB, 0)) dB max"
        case .loudness: return L("Target", "Cible") + " \(f(r.loudnessCible, 0)) LUFS"
        case .tableSons:
            let n = r.sonsChemins.filter { !$0.isEmpty }.count
            return n == 0 ? L("Choose sounds", "Choisir des sons") : L("\(n) sounds", "\(n) sons")
        case .denoise: return "-\(f(r.denoiseDB, 0)) dB " + L("of noise", "de bruit")
        case .fir: return r.firChemin.isEmpty ? L("Choose a file", "Choisir un fichier") : URL(fileURLWithPath: r.firChemin).deletingPathExtension().lastPathComponent
        case .timeShift: return L("5 min buffer", "5 min en réserve")
        case .transcription: return r.langueID.isEmpty ? r.langueTranscription.nom : Transcriptions.nomLangue(r.langueID)
        case .diffusion: return r.diffHote.isEmpty ? L("Set up the server", "Régler le serveur") : "\(r.diffHote)\(r.diffPoint)"
        case .ducking: return L("Voice lowers music by \(f(-r.duckProfondeurDB, 0)) dB", "La voix baisse la musique de \(f(-r.duckProfondeurDB, 0)) dB")
        case .enregistreur: return r.formatEnregistrement.nom
        }
    }
}

struct Liaison: Codable, Identifiable, Equatable {
    var id = UUID()
    var de: UUID
    var vers: UUID
    /// Rond d'entrée du module d'arrivée (0 pour un module à une entrée).
    var entree = 0

    init(de: UUID, vers: UUID, entree: Int = 0) { self.de = de; self.vers = vers; self.entree = entree }

    /// Les sessions d'avant les entrées multiples n'ont pas « entree ».
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        de = try c.decode(UUID.self, forKey: .de)
        vers = try c.decode(UUID.self, forKey: .vers)
        entree = try c.decodeIfPresent(Int.self, forKey: .entree) ?? 0
    }
}

/// Un créneau de programmation : certains jours, à une heure, pour une durée.
struct Creneau: Codable, Equatable, Identifiable {
    var id = UUID()
    var actif = true
    /// Jours de la semaine, 1 = dimanche … 7 = samedi (comme Calendar).
    var jours: Set<Int> = [2, 3, 4, 5, 6]
    var heure = 20
    var minute = 0
    /// 120 minutes par défaut : la durée d'un film.
    var dureeMinutes = 120
}

/// Moment où une règle de script se déclenche.
enum EvenementScript: Int, Codable, CaseIterable, Identifiable {
    case demarrage, arret, enregistrement, transcription
    var id: Int { rawValue }
    var nom: String {
        switch self {
        case .demarrage: L("Session Start", "Démarrage de la session")
        case .arret: L("Session Stop", "Arrêt de la session")
        case .enregistrement: L("Recording Stop", "Fin d'un enregistrement")
        case .transcription: L("Transcript Written", "Transcription écrite")
        }
    }
}

/// Ce qu'une règle lance : un raccourci de l'app Raccourcis, ou un script
/// (JavaScript, AppleScript ou shell, selon l'extension du fichier).
enum ActionScript: Int, Codable, CaseIterable, Identifiable {
    case raccourci, script, integree
    var id: Int { rawValue }
    var nom: String {
        switch self {
        case .raccourci: L("Shortcut", "Raccourci")
        case .script: L("Script file", "Fichier de script")
        case .integree: L("Built-in", "Intégré")
        }
    }
}

/// Automatisations toutes faites (28/10), sans code, comme les scripts
/// fournis avec Audio Hijack : sur le fichier que l'événement vient d'écrire.
enum ActionIntegree: String, Codable, CaseIterable, Identifiable {
    case montrer, editeur, musique, copier, mp3, podcast
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .montrer: L("Show in Finder", "Montrer dans le Finder")
        case .editeur: L("Open in Eko's Editor", "Ouvrir dans l'Éditeur d'Eko")
        case .musique: L("Add to Music", "Ajouter à Musique")
        case .copier: L("Copy to a Folder", "Copier dans un dossier")
        case .mp3: L("Make an MP3 Copy", "En faire une copie MP3")
        case .podcast: L("Make a Podcast Version (−16 LUFS, MP3)", "En faire une version podcast (−16 LUFS, MP3)")
        }
    }
    /// Utilisable sur une transcription (fichier texte) aussi.
    var pourTexte: Bool { self == .montrer || self == .copier }
}

struct RegleScript: Codable, Equatable, Identifiable {
    var id = UUID()
    var actif = true
    var evenement = EvenementScript.enregistrement
    var action = ActionScript.raccourci
    /// Nom du raccourci, chemin du script, ou action intégrée (son nom).
    var cible = ""
    /// Action intégrée « Copier dans un dossier » : le dossier. Optionnel :
    /// les règles d'avant le 28/10 n'ont pas ce champ.
    var parametre: String?
}

/// Automatismes d'un profil : créneaux horaires et règles de scripts.
struct Automatismes: Codable, Equatable {
    var creneaux: [Creneau] = []
    var regles: [RegleScript] = []
    /// Ce profil démarre tout seul à l'ouverture d'Eko.
    var demarrageAuto = false

    init() {}

    /// Les trois raccourcis fixes de la première version deviennent des règles.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Cles.self)
        creneaux = try c.decodeIfPresent([Creneau].self, forKey: .creneaux) ?? []
        regles = try c.decodeIfPresent([RegleScript].self, forKey: .regles) ?? []
        demarrageAuto = try c.decodeIfPresent(Bool.self, forKey: .demarrageAuto) ?? false
        for (cle, ev) in [(Cles.raccourciDemarrage, EvenementScript.demarrage), (.raccourciArret, .arret), (.raccourciEnregistrement, .enregistrement)] {
            if let nom = try c.decodeIfPresent(String.self, forKey: cle), !nom.isEmpty {
                regles.append(RegleScript(evenement: ev, action: .raccourci, cible: nom))
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Cles.self)
        try c.encode(creneaux, forKey: .creneaux)
        try c.encode(regles, forKey: .regles)
        try c.encode(demarrageAuto, forKey: .demarrageAuto)
    }

    private enum Cles: String, CodingKey { case creneaux, regles, demarrageAuto, raccourciDemarrage, raccourciArret, raccourciEnregistrement }
}

struct Graphe: Codable, Equatable {
    var noeuds: [Noeud] = []
    var liaisons: [Liaison] = []
    var automatismes = Automatismes()
    /// Fréquence de la session (28/10, comme l'onglet Infos de Hijack) :
    /// les cartes y passent pendant la session. 0 : celle de chaque carte.
    var frequence = 0.0

    init() {}

    /// Les profils d'avant les automatismes n'ont pas ce champ.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Un bloc d'un type disparu (blocs vidéo retirés le 24/11) est sauté,
        // avec ses câbles, au lieu de rendre tout le profil illisible.
        noeuds = try c.decode([NoeudTolerant].self, forKey: .noeuds).compactMap(\.noeud)
        let ids = Set(noeuds.map(\.id))
        liaisons = try c.decode([Liaison].self, forKey: .liaisons).filter { ids.contains($0.de) && ids.contains($0.vers) }
        automatismes = try c.decodeIfPresent(Automatismes.self, forKey: .automatismes) ?? Automatismes()
        frequence = try c.decodeIfPresent(Double.self, forKey: .frequence) ?? 0
    }

    func noeud(_ id: UUID) -> Noeud? { noeuds.first { $0.id == id } }
    func entreeDe(_ id: UUID) -> Liaison? { liaisons.first { $0.vers == id } }
    func entreeDe(_ id: UUID, rond k: Int) -> Liaison? { liaisons.first { $0.vers == id && $0.entree == k } }
    func entrees(_ id: UUID) -> [Liaison] { liaisons.filter { $0.vers == id }.sorted { $0.entree < $1.entree } }
    /// La source en tête de la chaîne qui mène à ce module (première entrée
    /// à chaque étage), nil si rien n'y arrive.
    func sourceDe(_ id: UUID) -> Noeud? {
        var vus: Set<UUID> = []
        var courant = id
        while let l = entreeDe(courant), !vus.contains(l.de), let n = noeud(l.de) {
            if n.type.categorie == .sources { return n }
            vus.insert(courant); courant = n.id
        }
        return nil
    }

    func enfants(_ id: UUID) -> [Noeud] { liaisons.filter { $0.de == id }.compactMap { noeud($0.vers) } }

    /// Relie deux modules, sur le rond d'entrée `entree` du module d'arrivée.
    /// Un rond ne reçoit qu'un câble : un nouveau remplace l'ancien. Refuse les boucles.
    /// Copie des modules à la même place, réglages compris, avec les câbles
    /// qui les relient entre eux. Rend l'ancien identifiant → le nouveau.
    mutating func dupliquer(_ ids: Set<UUID>) -> [UUID: UUID] {
        var nouveaux: [UUID: UUID] = [:]
        for n in noeuds where ids.contains(n.id) {
            var c = n
            c.id = UUID()
            nouveaux[n.id] = c.id
            noeuds.append(c)
        }
        for l in liaisons {
            if let de = nouveaux[l.de], let vers = nouveaux[l.vers] {
                liaisons.append(Liaison(de: de, vers: vers, entree: l.entree))
            }
        }
        return nouveaux
    }

    mutating func relier(_ de: UUID, _ vers: UUID, entree: Int = 0) -> Bool {
        guard de != vers, let a = noeud(de), let b = noeud(vers), a.type.aUneSortie, b.type.aUneEntree,
              entree >= 0, entree < b.type.nombreEntrees, a.type.mediaSortie == b.type.mediaEntree(entree),
              !estAncetre(vers, de) else { return false }
        liaisons.removeAll { $0.vers == vers && $0.entree == entree }
        liaisons.append(Liaison(de: de, vers: vers, entree: entree))
        return true
    }

    /// Vrai si `a` se trouve en amont de `b` (ou est `b`).
    /// En remontant toutes les entrées : un module d'aiguillage en a plusieurs.
    func estAncetre(_ a: UUID, _ b: UUID) -> Bool {
        var vus: Set<UUID> = []
        var file = [b]
        while let c = file.popLast() {
            if c == a { return true }
            guard vus.insert(c).inserted else { continue }
            file += liaisons.filter { $0.vers == c }.map(\.de)
        }
        return false
    }

    mutating func supprimer(_ id: UUID) {
        noeuds.removeAll { $0.id == id }
        liaisons.removeAll { $0.de == id || $0.vers == id }
    }

    /// Range les modules en colonnes selon leur profondeur depuis la source :
    /// 240 points entre colonnes (bloc de 172 + câble lisible), 168 entre
    /// lignes (bloc de 132 + 36 de marge). Les modules non reliés vont à la fin.
    mutating func ranger() {
        var profondeur: [UUID: Int] = [:]
        var file = noeuds.filter { $0.type.categorie == .sources }.map(\.id)
        for id in file { profondeur[id] = 0 }
        while !file.isEmpty {
            let id = file.removeFirst()
            for e in enfants(id) where profondeur[e.id] == nil {
                profondeur[e.id] = (profondeur[id] ?? 0) + 1
                file.append(e.id)
            }
        }
        let derniere = (profondeur.values.max() ?? -1) + 1
        // Colonnes et lignes à la taille des blocs (un bloc vidéo est plus
        // grand) : 68 points entre colonnes pour le câble, 36 entre lignes.
        var colonnes: [Int: [Int]] = [:]
        for i in noeuds.indices { colonnes[profondeur[noeuds[i].id] ?? derniere, default: []].append(i) }
        var x = 46.0
        for col in colonnes.keys.sorted() {
            let membres = colonnes[col] ?? []
            let largeur = membres.map { Double(Mesures.taille(noeuds[$0]).width) }.max() ?? 172
            var y = 54.0
            for i in membres {
                let t = Mesures.taille(noeuds[i])
                noeuds[i].x = x + largeur / 2
                noeuds[i].y = y + Double(t.height) / 2
                y += Double(t.height) + 36
            }
            x += largeur + 68
        }
    }

    /// Session de départ : BlackHole → Volume → enceinte.
    /// Graphe d'un modèle de session. Les cartes « de macOS » suivent le
    /// système ; la carte virtuelle d'Eko sert de micro pour les autres apps.
    static func modele(_ m: ModeleSession) -> Graphe {
        var g = Graphe()
        func bloc(_ t: TypeModule, _ regler: (inout Reglages) -> Void = { _ in }) -> UUID {
            var n = Noeud(type: t, x: 0, y: 0)
            regler(&n.reglages)
            g.noeuds.append(n)
            return n.id
        }
        let micro: (inout Reglages) -> Void = { $0.peripheriqueUID = Peripheriques.uidSysteme }
        switch m {
        case .podcast:
            // Micro → compresseur → limiteur → enregistreur.
            let e = bloc(.entree, micro), c = bloc(.compresseur), l = bloc(.limiteur), r = bloc(.enregistreur)
            _ = g.relier(e, c); _ = g.relier(c, l); _ = g.relier(l, r)
        case .appel:
            // L'app de l'appel et le micro, mélangés dans un enregistrement.
            let a = bloc(.application), e = bloc(.entree, micro), x = bloc(.mixeur), r = bloc(.enregistreur)
            _ = g.relier(a, x, entree: 0); _ = g.relier(e, x, entree: 1); _ = g.relier(x, r)
        case .stream:
            // Micro et son d'une app vers la carte Eko : le logiciel de
            // stream la choisit comme micro.
            let e = bloc(.entree, micro), b = bloc(.boost), a = bloc(.application), x = bloc(.mixeur)
            let s = bloc(.sortie) { $0.peripheriqueUID = Pilote.uid }
            _ = g.relier(e, b); _ = g.relier(b, x, entree: 0); _ = g.relier(a, x, entree: 1); _ = g.relier(x, s)
        case .transcription:
            let e = bloc(.entree, micro), t = bloc(.transcription), r = bloc(.enregistreur)
            _ = g.relier(e, t); _ = g.relier(t, r)
        }
        g.ranger()
        return g
    }

    static func parDefaut(source: String, sortie: String) -> Graphe {
        var g = Graphe()
        // Abscisses 132, 372, 612 : les trois blocs (172 points) tiennent dans
        // le canevas de la fenêtre par défaut (1240 - 236 - 290 = 714 points).
        var e = Noeud(type: .entree, x: 132, y: 240); e.reglages.peripheriqueUID = source
        let v = Noeud(type: .volume, x: 372, y: 240)
        var s = Noeud(type: .sortie, x: 612, y: 240); s.reglages.peripheriqueUID = sortie
        g.noeuds = [e, v, s]
        g.liaisons = [Liaison(de: e.id, vers: v.id), Liaison(de: v.id, vers: s.id)]
        return g
    }
}

/// Modèles proposés pour un nouveau profil.
enum ModeleSession: String, CaseIterable, Identifiable {
    case podcast, appel, stream, transcription
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .podcast: L("Podcast", "Podcast")
        case .appel: L("Call recording", "Enregistrer un appel")
        case .stream: L("Live stream mic", "Micro pour un live")
        case .transcription: L("Transcription", "Transcription")
        }
    }
    var detail: String {
        switch self {
        case .podcast: L("Mic, compressor, limiter, recorder", "Micro, compresseur, limiteur, enregistreur")
        case .appel: L("An app and the mic, mixed and recorded", "Une app et le micro, mélangés et enregistrés")
        case .stream: L("Mic and an app sent to the Eko device, to pick as mic in your streaming app",
                        "Micro et une app envoyés vers la carte Eko, à choisir comme micro dans ton logiciel de live")
        case .transcription: L("Mic, live transcription, recorder", "Micro, transcription en direct, enregistreur")
        }
    }
    var nombreLiaisons: Int {
        switch self {
        case .podcast: 3
        case .appel: 3
        case .stream: 4
        case .transcription: 2
        }
    }
}


/// Un bloc relu s'il est encore connu, nil sinon (type retiré de l'app).
private struct NoeudTolerant: Decodable {
    let noeud: Noeud?
    init(from decoder: Decoder) throws { noeud = try? Noeud(from: decoder) }
}
