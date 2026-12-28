#if DEBUG
import Foundation
import Darwin
import Synchronization

/// Blocages du fil principal sans cause connue (14/11 : 1,73, 1,06 et
/// 1,87 s session en marche, la LENTEUR disait combien mais pas quoi). Un
/// fil à part regarde le battement du fil principal toutes les 50 ms ; s'il
/// manque depuis plus de 400 ms, il photographie la pile du fil principal
/// toutes les 100 ms (au plus 20 photos par blocage). Quand le fil
/// principal repart, les fonctions de l'app les plus souvent vues sont
/// écrites au journal. Version de développement seulement.
nonisolated enum EchantillonneurFil {
    /// Heure du dernier battement (en nanosecondes, horloge monotone).
    static let battement = Atomic<UInt64>(0)
    /// Travail long voulu en cours (banc, captures) : pas de photo, la
    /// cause est connue (14/11 : six lignes BLOCAGE pour le seul banc).
    static let voulu = Atomic<Bool>(false)
    private static let photos = Mutex<[[UInt]]>([])
    private static let enCours = Atomic<Bool>(false)
    private static let profondeur = 48
    // Mémoire réservée d'avance : pendant que le fil principal est
    // suspendu, rien ne doit allouer (il peut tenir le verrou de malloc).
    nonisolated(unsafe) private static let tampon = UnsafeMutablePointer<UInt>.allocate(capacity: 48)

    static func marquerVoulu(_ v: Bool) { voulu.store(v, ordering: .relaxed) }

    static func battre() { battement.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed) }

    static func demarrer() {
        guard !enCours.exchange(true, ordering: .relaxed) else { return }
        battre()
        // Appelé depuis le fil principal (VeilleFilPrincipal.demarrer) :
        // son propre fil et son port Mach.
        precondition(Thread.isMainThread)
        let principal = pthread_self()
        let port = mach_thread_self()
        let haut = UInt(bitPattern: pthread_get_stackaddr_np(principal))
        let bas = haut - UInt(pthread_get_stacksize_np(principal))
        let fil = Thread { () -> Void in
            var bloque = false
            while true {
                usleep(50_000)
                let ecart = DispatchTime.now().uptimeNanoseconds &- battement.load(ordering: .relaxed)
                // 400 ms : sous le seuil de 500 ms de la LENTEUR, pour que la
                // première photo tombe avant qu'elle soit notée.
                if ecart > 400_000_000 && !voulu.load(ordering: .relaxed) {
                    bloque = true
                    let n = photographier(port: port, bas: bas, haut: haut)
                    if n > 0 {
                        let pile = Array(UnsafeBufferPointer(start: tampon, count: n))
                        photos.withLock { if $0.count < 20 { $0.append(pile) } }
                    }
                    usleep(50_000)
                } else if bloque {
                    bloque = false
                    let lot = photos.withLock { p -> [[UInt]] in defer { p = [] }; return p }
                    // Noms cherchés ici, hors du fil principal (14/11 : faits
                    // sur lui, ils le bloquaient eux-mêmes 0,7 s).
                    if !lot.isEmpty {
                        let texte = resumer(lot)
                        DispatchQueue.main.async { MainActor.assumeIsolated { Journal.shared.log(texte) } }
                    }
                }
            }
        }
        fil.name = "Eko veille des blocages"
        fil.qualityOfService = .userInteractive
        fil.start()
    }

    /// Suspend le fil principal, lit ses registres et remonte la chaîne des
    /// cadres (fp) dans les bornes de sa pile, puis le relance.
    private static func photographier(port: mach_port_t, bas: UInt, haut: UInt) -> Int {
        guard thread_suspend(port) == KERN_SUCCESS else { return 0 }
        defer { thread_resume(port) }
        var etat = arm_thread_state64_t()
        var compte = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &etat) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(compte)) { thread_get_state(port, ARM_THREAD_STATE64, $0, &compte) }
        }
        guard r == KERN_SUCCESS else { return 0 }
        // Bits d'authentification retirés : adresses utilisateur sur 47 bits.
        let masque: UInt = 0x0000_7FFF_FFFF_FFFF
        var n = 0
        tampon[n] = UInt(etat.__pc) & masque; n += 1
        tampon[n] = UInt(etat.__lr) & masque; n += 1
        var fp = UInt(etat.__fp) & masque
        while n < profondeur, fp >= bas, fp + 16 <= haut, fp % 8 == 0 {
            let p = UnsafePointer<UInt>(bitPattern: fp)!
            let retour = p[1] & masque
            let suivant = p[0] & masque
            if retour == 0 { break }
            tampon[n] = retour; n += 1
            if suivant <= fp { break }
            fp = suivant
        }
        return n
    }

    private typealias Demangle = @convention(c) (UnsafePointer<CChar>?, Int, UnsafeMutablePointer<CChar>?, UnsafeMutablePointer<Int>?, UInt32) -> UnsafeMutablePointer<CChar>?
    private static let demangle: Demangle? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "swift_demangle").map { unsafeBitCast($0, to: Demangle.self) }

    /// Nom du binaire de l'app (Eko, ou EnkiAudio avant le 23/12) : les
    /// adresses du code d'Eko sont dans Eko ou dans Eko.debug.dylib.
    private static let binaire = Bundle.main.executableURL?.lastPathComponent ?? "Eko"

    /// Nom lisible d'une adresse, seulement si elle est dans Eko.
    private static func nom(_ a: UInt) -> String? {
        var info = Dl_info()
        guard dladdr(UnsafeRawPointer(bitPattern: a), &info) != 0, let fichier = info.dli_fname,
              String(cString: fichier).contains(Self.binaire), let s = info.dli_sname else { return nil }
        var texte = String(cString: s)
        if let d = demangle, let c = d(s, strlen(s), nil, nil, 0) { texte = String(cString: c); free(c) }
        // Le nom complet d'une fermeture Swift fait souvent 300 caractères.
        return texte.count > 140 ? String(texte.prefix(140)) + "…" : texte
    }

    private static func resumer(_ lot: [[UInt]]) -> String {
        // Pour chaque photo, les 4 premières fonctions de l'app, du plus
        // profond au plus haut ; puis les piles les plus fréquentes.
        var compte: [String: Int] = [:]
        var systeme: [String: Int] = [:]
        for pile in lot {
            let app = pile.compactMap(nom)
            if app.isEmpty {
                var info = Dl_info()
                let haut = pile.first.flatMap { a -> String? in
                    guard dladdr(UnsafeRawPointer(bitPattern: a), &info) != 0, let s = info.dli_sname else { return nil }
                    return String(cString: s)
                } ?? "?"
                systeme[haut, default: 0] += 1
            } else {
                compte[app.prefix(4).joined(separator: " ← "), default: 0] += 1
            }
        }
        let lignes = compte.sorted { $0.value > $1.value }.prefix(3).map { "\($0.value)/\(lot.count) : \($0.key)" }
            + systeme.sorted { $0.value > $1.value }.prefix(2).map { "\($0.value)/\(lot.count) hors de l'app, dans \($0.key)" }
        return "BLOCAGE : \(lot.count) photo(s) du fil principal ; " + lignes.joined(separator: " ; ")
    }
}
#endif
