//
//  SalleCanaux.swift
//  Eko
//
//  Le module Canaux surround dessiné comme une salle vue de dessus : l'écran
//  en haut, les enceintes de la disposition choisie (du 2.0 au 7.1.4) autour
//  de la place d'écoute, celles en hauteur en pointillé. Un clic sur une
//  enceinte l'ajoute ou la retire de ce que le module envoie ; en marche,
//  chacune s'éclaire selon son niveau, pour voir ce que le film envoie vraiment.
//

import SwiftUI

struct SalleCanaux: View {
    let selection: UInt16
    var compact = false
    let id: UUID
    /// Enceinte survolée, ici ou dans la liste : les deux s'éclairent ensemble.
    var survol: Binding<CanalFilm?>? = nil
    /// Disposition imposée (captures) ; sinon celle de la carte Eko.
    var disposition: DispositionFilm? = nil
    let changer: (UInt16) -> Void
    private let session = Session.shared

    /// Enceintes dessinées : celles de la disposition de la carte Eko,
    /// plus celles déjà choisies ou que la source envoie vraiment.
    static func visibles(selection: UInt16, presents: UInt16, disposition: DispositionFilm? = nil) -> [CanalFilm] {
        let base = (disposition ?? Session.shared.dispositionEnki ?? .d71).masque
        return CanalFilm.allCases.filter { (base | selection | presents) & $0.masque != 0 }
    }

    /// Place de chaque enceinte dans la salle (0 à 1), l'écran en haut.
    private func position(_ c: CanalFilm) -> CGPoint {
        switch c {
        case .avantGauche: CGPoint(x: 0.16, y: 0.16)
        case .centre: CGPoint(x: 0.5, y: 0.1)
        case .avantDroit: CGPoint(x: 0.84, y: 0.16)
        case .basses: CGPoint(x: 0.5, y: 0.33)
        case .coteGauche: CGPoint(x: compact ? 0.07 : 0.1, y: 0.58)
        case .coteDroit: CGPoint(x: compact ? 0.93 : 0.9, y: 0.58)
        case .surroundGauche: CGPoint(x: 0.2, y: 0.9)
        case .surroundDroit: CGPoint(x: 0.8, y: 0.9)
        case .arriereCentre: CGPoint(x: 0.5, y: 0.93)
        case .hautAvantGauche: CGPoint(x: 0.32, y: 0.36)
        case .hautAvantDroit: CGPoint(x: 0.68, y: 0.36)
        case .hautArriereGauche: CGPoint(x: 0.32, y: 0.8)
        case .hautArriereDroit: CGPoint(x: 0.68, y: 0.8)
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !session.enMarche)) { _ in
            let mesure = session.niveauxCanaux(id)
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                ZStack {
                    // L'écran, en haut de la salle.
                    Capsule()
                        .fill(Color.primary.opacity(0.18))
                        .frame(width: w * 0.42, height: compact ? 2 : 3)
                        .position(x: w / 2, y: compact ? 2 : 4)
                    // La place d'écoute.
                    Image(systemName: "person.fill")
                        .font(.system(size: compact ? 9 : 14))
                        .foregroundStyle(Color.primary.opacity(0.22))
                        .position(x: w / 2, y: h * 0.62)
                    ForEach(Self.visibles(selection: selection, presents: mesure?.presents ?? 0, disposition: disposition)) { c in
                        let choisi = selection & c.masque != 0
                        let niveau = mesure.map { Double($0.niveaux[c.rawValue]) } ?? 0
                        enceinte(c, choisi: choisi, niveau: niveau)
                            .position(x: w * position(c).x, y: h * position(c).y)
                    }
                }
            }
        }
        .aspectRatio(compact ? 1.9 : 1.35, contentMode: .fit)
    }

    private func enceinte(_ c: CanalFilm, choisi: Bool, niveau: Double) -> some View {
        let taille: CGFloat = (compact ? 13 : 28) * (c.enHauteur ? 0.8 : 1)
        let survole = survol?.wrappedValue == c
        // Niveau en dB de -60 à 0 ramené de 0 à 1, pour la lueur.
        let lueur = niveau > 0 ? max(0, min(1, (20 * log10(niveau) + 60) / 60)) : 0
        return Button { changer(selection ^ c.masque) } label: {
            VStack(spacing: 2) {
                ZStack {
                    Circle()
                        .fill(choisi ? Color.accentColor : Color.primary.opacity(0.08))
                    // En hauteur : un contour en pointillé.
                    Circle()
                        .strokeBorder(choisi ? Color.accentColor : Color.primary.opacity(0.25),
                                      style: StrokeStyle(lineWidth: 1, dash: c.enHauteur && !choisi ? [2, 2] : []))
                    if lueur > 0 {
                        Circle()
                            .strokeBorder(Color.green.opacity(0.35 + 0.65 * lueur), lineWidth: compact ? 1.5 : 2.5)
                            .padding(-3 * lueur)
                    }
                    if !compact {
                        Image(systemName: c == .basses ? "speaker.wave.3.fill" : "hifispeaker.fill")
                            .font(.system(size: c.enHauteur ? 9 : 12))
                            .foregroundStyle(choisi ? Color.white : Color.secondary)
                    }
                }
                .frame(width: taille, height: taille)
                .overlay {
                    if survole { Circle().strokeBorder(Color.primary.opacity(0.7), lineWidth: 1.5).padding(-3) }
                }
                .scaleEffect(survole ? 1.12 : 1)
                if !compact {
                    Text(c.court)
                        .font(.system(size: 9.5, weight: choisi || survole ? .semibold : .regular))
                        .foregroundStyle(choisi || survole ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .contentShape(Rectangle())
            .animation(.snappy(duration: 0.15), value: survole)
        }
        .buttonStyle(.plain)
        .onHover { dedans in
            guard let survol else { return }
            if dedans { survol.wrappedValue = c } else if survol.wrappedValue == c { survol.wrappedValue = nil }
        }
        .help(c.nom + " : " + (choisi ? L("sent by this module, click to remove", "envoyé par ce module, clic pour le retirer")
                                      : L("click to send it", "clic pour l'envoyer")))
        .accessibilityLabel(c.nom)
        .accessibilityAddTraits(choisi ? .isSelected : [])
    }
}

/// Inspecteur du module Canaux surround : la disposition de la carte, la
/// salle en grand, des raccourcis, et ce que la source envoie vraiment.
struct ReglagesCanauxFilm: View {
    let noeud: Noeud
    /// Disposition imposée (captures) ; sinon celle de la carte Eko.
    var apercu: DispositionFilm? = nil
    private let session = Session.shared
    @State private var survol: CanalFilm?

    private struct Raccourci: Identifiable { let en, fr: String; let masque: UInt16; var id: UInt16 { masque } }
    private var raccourcis: [Raccourci] {
        func m(_ c: [CanalFilm]) -> UInt16 { c.reduce(0) { $0 | $1.masque } }
        return [
            Raccourci(en: "Front", fr: "Avant", masque: m([.avantGauche, .avantDroit])),
            Raccourci(en: "Center", fr: "Centre", masque: m([.centre])),
            Raccourci(en: "Subwoofer", fr: "Basses", masque: m([.basses])),
            Raccourci(en: "Sides", fr: "Côtés", masque: m([.coteGauche, .coteDroit])),
            Raccourci(en: "Rear", fr: "Arrière", masque: m([.surroundGauche, .surroundDroit, .arriereCentre])),
            Raccourci(en: "Height", fr: "Hauteur", masque: m([.hautAvantGauche, .hautAvantDroit, .hautArriereGauche, .hautArriereDroit])),
            Raccourci(en: "All", fr: "Tout", masque: CanauxSource.tous)
        ]
    }

    var body: some View {
        let sel = session.graphe.noeud(noeud.id)?.reglages.canauxChoisis ?? noeud.reglages.canauxChoisis
        let liste = SalleCanaux.visibles(selection: sel, presents: 0, disposition: apercu)
        let visibles = liste.reduce(UInt16(0)) { $0 | $1.masque }
        VStack(alignment: .leading, spacing: 12) {
            disposition
            SalleCanaux(selection: sel, id: noeud.id, survol: $survol, disposition: apercu) { m in session.modifier(noeud.id) { $0.canauxChoisis = m } }
                .padding(.horizontal, 6)
            ListeCanaux(canaux: liste, selection: sel, id: noeud.id, survol: $survol) { m in session.modifier(noeud.id) { $0.canauxChoisis = m } }
            // Raccourcis : un groupe d'enceintes d'un clic, ceux de la disposition.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(raccourcis.filter { $0.masque & visibles != 0 }) { r in
                    Button(L(r.en, r.fr)) { session.modifier(noeud.id) { $0.canauxChoisis = r.masque } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(sel == r.masque ? .accentColor : nil)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                if let m = session.niveauxCanaux(noeud.id) {
                    Text(m.nombre > 2
                         ? L("The source sends \(m.nombre) channels.", "La source envoie \(m.nombre) canaux.")
                         : L("The source sends stereo only: the other speakers stay silent. Play the film on the Eko device.",
                             "La source n'envoie que de la stéréo : les autres enceintes restent muettes. Lis le film vers la carte Eko."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(visibles & DispositionFilm.d714.masque & ~DispositionFilm.d71.masque != 0
                 ? L("Dotted speakers are up high. Link this module to the output of your choice.",
                     "En pointillé : les enceintes en hauteur. Relie ce module à la sortie de ton choix.")
                 : L("Link this module to the output of your choice.", "Relie ce module à la sortie de ton choix."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// La disposition de la carte Eko, celle que macOS et le lecteur
    /// du film voient.
    @ViewBuilder private var disposition: some View {
        if let actuelle = session.dispositionEnki {
            VStack(alignment: .leading, spacing: 4) {
                Picker(L("Eko device", "Carte Eko"), selection: Binding(get: { actuelle }, set: { session.choisirDisposition($0) })) {
                    ForEach(DispositionFilm.allCases) { d in
                        Text("\(d.rawValue)  \(d.detail)").tag(d)
                    }
                }
                .pickerStyle(.menu)
                Text(L("Pick the layout of your film. The player then sends one channel per speaker.",
                       "Choisis la disposition de ton film. Le lecteur envoie alors un canal par enceinte."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } else if session.piloteInstalle {
            Text(L("Update the driver to choose 2.1, 5.1, 7.1.4… (Settings › Driver).",
                   "Mets à jour le pilote pour choisir 2.1, 5.1, 7.1.4… (Réglages › Pilote)."))
                .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Chaque canal de la disposition, en toutes lettres : coché ou non, où il
/// part dans la sortie, et son niveau en marche. Survoler une ligne éclaire
/// l'enceinte sur la salle, et inversement.
private struct ListeCanaux: View {
    let canaux: [CanalFilm]
    let selection: UInt16
    let id: UUID
    @Binding var survol: CanalFilm?
    let changer: (UInt16) -> Void
    private let session = Session.shared

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !session.enMarche)) { _ in
            let mesure = session.niveauxCanaux(id)
            VStack(spacing: 1) {
                ForEach(canaux) { c in
                    ligne(c, niveau: mesure.map { Double($0.niveaux[c.rawValue]) } ?? 0)
                }
            }
            .padding(4)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func ligne(_ c: CanalFilm, niveau: Double) -> some View {
        let choisi = selection & c.masque != 0
        // Niveau en dB de -60 à 0 ramené de 0 à 1.
        let barre = niveau > 0 ? max(0, min(1, (20 * log10(niveau) + 60) / 60)) : 0
        return Button { changer(selection ^ c.masque) } label: {
            HStack(spacing: 8) {
                Image(systemName: choisi ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(choisi ? Color.accentColor : Color.secondary.opacity(0.6))
                Text(c.nom)
                    .font(.system(size: 12, weight: choisi ? .medium : .regular))
                    .foregroundStyle(choisi ? Color.primary : Color.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if choisi {
                    Text(c.destination)
                        .font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Capsule().fill(Color.primary.opacity(0.08))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color.green.opacity(0.8)).frame(width: 28 * barre)
                    }
                    .frame(width: 28, height: 4)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 24)
            .background(survol == c ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { dedans in
            if dedans { survol = c } else if survol == c { survol = nil }
        }
        .accessibilityLabel(c.nom)
        .accessibilityValue(choisi ? c.destination : L("off", "éteint"))
        .accessibilityAddTraits(choisi ? .isSelected : [])
    }
}
