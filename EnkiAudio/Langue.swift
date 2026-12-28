//
//  Langue.swift
//  Eko
//
//  Deux langues, anglais (par défaut) et français, choisies dans les réglages.
//  Chaque texte de l'interface s'écrit en paire : L("anglais", "français").
//  On ne peut donc pas ajouter un texte sans sa traduction. Le journal reste
//  en français : il sert au développement.
//

import Foundation
import Observation

enum Langue: String, CaseIterable, Identifiable {
    case anglais = "en"
    case francais = "fr"
    var id: String { rawValue }
    /// Chaque langue s'affiche dans sa propre langue, comme dans macOS.
    var nom: String { self == .anglais ? "English" : "Français" }
}

@Observable
final class Langues {
    static let shared = Langues()
    var langue: Langue = Langue(rawValue: UserDefaults.standard.string(forKey: "langue") ?? "") ?? .anglais {
        didSet { UserDefaults.standard.set(langue.rawValue, forKey: "langue") }
    }
}

/// Texte de l'interface dans la langue choisie. Lu dans le corps d'une vue,
/// il suit le changement de langue sans relancer l'app.
/// nonisolated (15/11) : aussi appelé hors du fil principal (noms de
/// fichiers, plugins) ; là, la langue est lue dans les préférences.
nonisolated func L(_ anglais: String, _ francais: String) -> String {
    let fr = Thread.isMainThread
        ? MainActor.assumeIsolated { Langues.shared.langue == .francais }
        : UserDefaults.standard.string(forKey: "langue") == "fr"
    return fr ? francais : anglais
}

extension Locale {
    /// Format des nombres de l'interface : « 44.1 kHz » en anglais,
    /// « 44,1 kHz » en français.
    static var interface: Locale {
        Langues.shared.langue == .francais ? Locale(identifier: "fr_FR") : Locale(identifier: "en_US")
    }
}
