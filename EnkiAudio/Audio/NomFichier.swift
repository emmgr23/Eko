//
//  NomFichier.swift
//  Eko
//
//  Nom et dossier de chaque enregistreur (28/10) : un modèle de nom avec des
//  variables, comme Audio Hijack, et le registre des fichiers écrits, pour que
//  l'onglet Enregistrements les retrouve même rangés ailleurs.
//

import Foundation
import Synchronization

/// Modèle de nom : du texte libre et des variables entre accolades, en
/// français ou en anglais ({profil} ou {profile}…).
nonisolated struct ModeleNom: Sendable {
    struct Variable: Identifiable {
        let id: String
        let fr: String
        let en: String
        var jeton: String { "{" + L(en, fr) + "}" }
        var nom: String {
            switch id {
            case "profil": L("Profile", "Profil")
            case "bloc": L("Block title", "Titre du bloc")
            case "source": L("Source", "Source")
            case "date": L("Date", "Date")
            default: L("Time", "Heure")
            }
        }
    }

    static let variables = [
        Variable(id: "profil", fr: "profil", en: "profile"),
        Variable(id: "bloc", fr: "bloc", en: "block"),
        Variable(id: "source", fr: "source", en: "source"),
        Variable(id: "date", fr: "date", en: "date"),
        Variable(id: "heure", fr: "heure", en: "time")
    ]

    /// Le nom d'avant (28/10) : profil, date, heure. L'onglet Enregistrements
    /// sait le relire sans registre.
    static var defaut: String { "{\(L("profile", "profil"))} {date} {\(L("time", "heure"))}" }

    /// Résout le modèle. Une barre ou deux points (interdits dans un nom de
    /// fichier sur Mac) deviennent un tiret ; vide, le nom reste « Eko ».
    static func resoudre(_ modele: String, profil: String, bloc: String, source: String, date: Date = .now) -> String {
        let jour = DateFormatter(); jour.dateFormat = "yyyy-MM-dd"
        let heure = DateFormatter(); heure.dateFormat = "HH.mm.ss"
        let valeurs = ["profil": profil, "bloc": bloc, "source": source,
                       "date": jour.string(from: date), "heure": heure.string(from: date)]
        var nom = modele.trimmingCharacters(in: .whitespaces).isEmpty ? "{profil} {date} {heure}" : modele
        for v in variables {
            for jeton in ["{\(v.fr)}", "{\(v.en)}"] {
                nom = nom.replacingOccurrences(of: jeton, with: valeurs[v.id] ?? "", options: .caseInsensitive)
            }
        }
        nom = nom.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        // Espaces doublés par une variable vide, et points en tête (fichier caché).
        while nom.contains("  ") { nom = nom.replacingOccurrences(of: "  ", with: " ") }
        nom = nom.trimmingCharacters(in: .whitespaces)
        while nom.hasPrefix(".") { nom.removeFirst() }
        return nom.isEmpty ? "Eko" : nom
    }
}

/// Les fichiers écrits par les enregistreurs, avec leur profil : l'onglet
/// Enregistrements les liste même hors du dossier par défaut ou sous un
/// autre nom. Un fichier JSON dans Application Support › Eko.
nonisolated enum RegistreEnregistrements {
    struct Entree: Codable, Sendable {
        let chemin: String
        let profil: String
        let date: Date
    }

    static let url: URL = NomApp.support.appending(path: "Enregistrements.json")
    /// 2000 fichiers au plus : les plus anciens sortent du registre (le
    /// fichier, lui, reste sur le disque).
    static let maximum = 2000
    private static let verrou = Mutex<[Entree]?>(nil)

    static func ajouter(_ fichier: URL, profil: String) {
        verrou.withLock { cache in
            var liste = cache ?? lire()
            liste.removeAll { $0.chemin == fichier.path }
            liste.append(Entree(chemin: fichier.path, profil: profil, date: .now))
            if liste.count > maximum { liste.removeFirst(liste.count - maximum) }
            cache = liste
            if let d = try? JSONEncoder().encode(liste) { try? d.write(to: url, options: .atomic) }
        }
    }

    static func entrees() -> [Entree] {
        verrou.withLock { cache in
            if cache == nil { cache = lire() }
            return cache ?? []
        }
    }

    private static func lire() -> [Entree] {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([Entree].self, from: $0) } ?? []
    }
}
