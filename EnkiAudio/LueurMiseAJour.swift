//
//  LueurMiseAJour.swift
//  Eko
//
//  L'ICÔNE DE LA BARRE QUAND UNE MISE À JOUR EST PRÊTE (29/12), reprise de
//  Vigyl à la demande d'emm : elle clignote entre le rose et le violet. Même
//  cadence : chaque couleur tenue 1,4 s, puis 4 teintes de passage de 0,14 s,
//  soit 2 s par couleur. L'icône garde sa forme (symbole, dessin Eko,
//  égaliseur ou vumètre animés) : seule sa couleur change.
//
//  La carte « Nouvelle version » du panneau prend la même teinte au même
//  instant : les deux lisent leur place dans le cycle à l'horloge.
//

import AppKit
import SwiftUI

enum LueurMiseAJour {
    /// 1,4 s par couleur, puis 4 teintes de passage de 0,14 s.
    nonisolated static let tenue = 1.4, passage = 0.14, teintes = 4

    /// Les couleurs vives de Vigyl : rose FF5FA8 et violet B15CFF sur une
    /// barre sombre, E0287A et 8A2BE2 sur une barre claire (plus foncées pour
    /// rester lisibles sur le blanc).
    static func couleurs(sombre: Bool) -> [NSColor] {
        sombre ? [hex(0xFF5FA8), hex(0xB15CFF)] : [hex(0xE0287A), hex(0x8A2BE2)]
    }
    private static func hex(_ v: Int) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    /// Réduire les animations : une seule couleur, fixe.
    nonisolated static var calme: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Où en est le cycle à cet instant, et quand vient la teinte suivante.
    /// 10 rangs : rose, 4 passages, violet, 4 passages.
    nonisolated static func rang(_ d: Date, calme: Bool = LueurMiseAJour.calme) -> (rang: Int, suivant: Date) {
        if calme { return (0, d.addingTimeInterval(60)) }
        let moitie = tenue + Double(teintes) * passage
        let s = d.timeIntervalSinceReferenceDate, n = (s / moitie).rounded(.down), dedans = s - n * moitie
        let k = dedans < tenue ? 0 : min(teintes, 1 + Int((dedans - tenue) / passage))
        // Un millième de plus : sans lui, un réveil pile sur la limite relisait le même rang.
        return (Int(n.truncatingRemainder(dividingBy: 2)) * (teintes + 1) + k,
                d.addingTimeInterval(tenue + Double(k) * passage - dedans + 0.001))
    }

    static func teinte(_ rang: Int, sombre: Bool) -> NSColor {
        let (c, t) = rang.quotientAndRemainder(dividingBy: teintes + 1)
        let l = couleurs(sombre: sombre)
        return l[c].blended(withFraction: CGFloat(t) / CGFloat(teintes + 1), of: l[1 - c]) ?? l[c]
    }

    /// Peint une image modèle de la couleur donnée. Le résultat n'est plus
    /// un modèle : la barre des menus le repeindrait de sa propre couleur.
    static func teinter(_ modele: NSImage, _ couleur: NSColor) -> NSImage {
        let i = NSImage(size: modele.size, flipped: false) { r in
            modele.draw(in: r)
            couleur.set()
            r.fill(using: .sourceAtop)
            return true
        }
        i.isTemplate = false
        return i
    }

    /// Les instants où une vue change de teinte : ceux de l'icône.
    struct Cadence: TimelineSchedule {
        func entries(from debut: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
            var d = debut
            return AnyIterator { defer { d = LueurMiseAJour.rang(d).suivant }; return d }
        }
    }
}

/// LA NOUVELLE VERSION, DANS LE PANNEAU DE LA BARRE DES MENUS : une ligne et
/// un bouton, absente quand il n'y a rien à installer. Sa couleur suit celle
/// de l'icône : c'est elle qui dit pourquoi l'icône clignotait.
struct CarteMiseAJour: View {
    private let maj = MisesAJour.shared
    @Environment(\.colorScheme) private var schema

    var body: some View {
        switch maj.installation {
        case .enCours(let e):
            Button { FenetreMiseAJour.shared.ouvrir() } label: {
                ligne(nil, .accentColor, FenetreMiseAJour.titre(e), "\(Int(maj.avancement * 100)) %") { EmptyView() }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        case .echec(let t):
            ligne("exclamationmark.triangle", .orange, L("Update stopped", "Mise à jour arrêtée"), L("Nothing changed: \(t).", "Rien n'a changé : \(t).")) {
                Button(L("Retry", "Réessayer")) { FenetreMiseAJour.shared.ouvrir(); maj.installer() }.controlSize(.small)
            }
        case .aucune:
            if maj.prete, let v = maj.publiee {
                TimelineView(LueurMiseAJour.Cadence()) { i in
                    let c = Color(nsColor: LueurMiseAJour.teinte(LueurMiseAJour.rang(i.date).rang, sombre: schema == .dark))
                    ligne("arrow.down.circle.fill", c, L("Eko \(v.numero) is available", "Eko \(v.numero) est disponible"),
                          L("\(FenetreMiseAJour.taille(v.octets)) to download", "\(FenetreMiseAJour.taille(v.octets)) à télécharger")) {
                        Button(L("Update", "Mettre à jour")) { FenetreMiseAJour.shared.ouvrir() }
                            .buttonStyle(.borderedProminent).tint(c).controlSize(.small)
                    }
                }
            }
        }
    }

    private func ligne<Geste: View>(_ symbole: String?, _ couleur: Color, _ titre: String, _ detail: String, @ViewBuilder _ geste: () -> Geste) -> some View {
        HStack(spacing: 10) {
            Group {
                if let symbole { Image(systemName: symbole).font(.system(size: 17, weight: .medium)).foregroundStyle(couleur) }
                else { ProgressView().controlSize(.small) }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(titre).font(.system(size: 12.5, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            geste()
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(couleur.opacity(0.10), in: .rect(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(couleur.opacity(0.30), lineWidth: 1))
    }
}
