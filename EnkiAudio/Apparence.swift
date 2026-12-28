//
//  Apparence.swift
//  Eko
//
//  Réglages d'apparence : thème, Liquid Glass, opacité et flou du fond.
//

import SwiftUI
import Observation

enum Theme: String, CaseIterable, Identifiable {
    case systeme, sombre, clair
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .systeme: L("System", "Système")
        case .sombre: L("Dark", "Sombre")
        case .clair: L("Light", "Clair")
        }
    }
    var schema: ColorScheme? {
        switch self {
        case .systeme: nil
        case .sombre: .dark
        case .clair: .light
        }
    }
}

@Observable
final class Apparence {
    static let shared = Apparence()
    private let d = UserDefaults.standard

    var theme: Theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .systeme {
        didSet { d.set(theme.rawValue, forKey: "theme") }
    }
    var verre: Bool = UserDefaults.standard.object(forKey: "verre") as? Bool ?? true {
        didSet { d.set(verre, forKey: "verre") }
    }
    /// 0 : fond entièrement translucide ; 1 : fond opaque.
    var opacite: Double = UserDefaults.standard.object(forKey: "opacite") as? Double ?? 0 {
        didSet { d.set(opacite, forKey: "opacite") }
    }
    /// Palier de flou, de 0 à 4 : les cinq matériaux de macOS, du plus léger
    /// au plus épais. macOS ne permet pas de régler ce flou en continu.
    var flou: Double = UserDefaults.standard.object(forKey: "flou") as? Double ?? 0 {
        didSet { d.set(flou, forKey: "flou") }
    }

    var materiau: Material {
        switch Int(flou.rounded()) {
        case 0: .ultraThinMaterial
        case 1: .thinMaterial
        case 2: .regularMaterial
        case 3: .thickMaterial
        default: .ultraThickMaterial
        }
    }
}

/// Fond d'un bloc : Liquid Glass, ou matériau classique si désactivé.
struct FondBloc: ViewModifier {
    let verre: Bool
    func body(content: Content) -> some View {
        if verre {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            content
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.10)))
        }
    }
}

/// Point qui pulse, pour signaler une action à faire.
struct PointPulsant: View {
    var couleur: Color = .orange
    var body: some View {
        TimelineView(.animation) { c in
            // Une pulsation par seconde.
            let t = c.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
            ZStack {
                Circle().fill(couleur.opacity(0.35 * (1 - t))).frame(width: 8 + 10 * t, height: 8 + 10 * t)
                Circle().fill(couleur).frame(width: 8, height: 8)
            }
            .frame(width: 18, height: 18)
        }
    }
}
