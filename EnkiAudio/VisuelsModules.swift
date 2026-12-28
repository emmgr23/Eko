//
//  VisuelsModules.swift
//  Eko
//
//  La zone animée de chaque bloc : ce que le module fait au son, en direct.
//  Les courbes (égaliseur, filtre) restent visibles à l'arrêt, puisqu'elles
//  décrivent le réglage ; les niveaux et mouvements n'apparaissent que quand
//  le son traverse le module.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Hauteur de la zone animée : 44 points, la place libre sous le titre et le
/// résumé dans un bloc de 132 points.
let hauteurVisuel: CGFloat = 44

/// De -60 dB à 0 dB vers 0…1 : en dessous de -60 dB, c'est inaudible dans une pièce.
func fractionNiveau(_ v: Float) -> Double {
    guard v > 0 else { return 0 }
    return min(1, max(0, (20 * log10(Double(v)) + 60) / 60))
}

func texteDB(_ v: Float) -> String {
    v > 0.000_001 ? String(format: "%.1f dB", locale: .interface, 20 * log10(Double(v))) : "Silence"
}

struct VisuelModule: View {
    let noeud: Noeud
    let etat: EtatVisuel
    /// Vrai quand le son traverse ce module.
    let vivant: Bool
    /// Module à régler depuis le bloc ; nil pour un dessin figé (planche de capture).
    var id: UUID? = nil

    private var teinte: Color { noeud.type.categorie.teinte }

    var body: some View {
        Group {
            switch noeud.type {
            case .porte: VisuelPorte(etat: etat, seuil: noeud.reglages.porteSeuilDB, teinte: teinte, vivant: vivant)
            case .tableSons: VisuelTableSons(reglages: noeud.reglages, enLecture: etat.sonsEnLecture, teinte: teinte, vivant: vivant, id: id)
            case .deesseur: VisuelReduction(titre: L("Sibilance cut", "Sifflantes réduites"), etat: etat, vivant: vivant)
            case .loudness: VisuelLoudness(etat: etat, cible: noeud.reglages.loudnessCible, teinte: teinte, vivant: vivant)
            case .entree, .application, .systeme: FormeOnde(historique: etat.historique, teinte: teinte, vivant: vivant)
            case .tonalite:
                // Glisser sur l'onde : fréquence de 20 Hz à 20 kHz, au hertz près.
                Glissiere(id: id, changer: { f in regler(id) { $0.tonaliteHz = (20 * pow(10, 3 * f)).rounded() } },
                          remettre: { regler(id) { $0.tonaliteHz = 440 } }) { _, _ in
                    Sinusoide(hz: noeud.reglages.tonaliteHz, db: noeud.reglages.tonaliteDB, teinte: teinte, vivant: vivant)
                }
            case .volume: VisuelVolume(reglages: noeud.reglages, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .balance: VisuelBalance(position: noeud.reglages.balance, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .canaux: VisuelCanaux(mode: noeud.reglages.modeCanaux, teinte: teinte, vivant: vivant)
            case .versSurround, .spatialCasque:
                SalleCanaux(selection: DispositionFilm.d71.masque, compact: true, id: id ?? noeud.id, disposition: .d71) { _ in }
                    .allowsHitTesting(false)
            case .surround:
                SalleCanaux(selection: noeud.reglages.canauxChoisis, compact: true, id: id ?? noeud.id) { m in regler(id) { $0.canauxChoisis = m } }
            case .egaliseur: EgaliseurDirect(bandes: noeud.reglages.bandesDB, teinte: teinte, vivant: vivant, id: id)
            case .filtre: FiltreDirect(type: noeud.reglages.typeFiltre, frequence: noeud.reglages.frequenceFiltre, teinte: teinte, vivant: vivant, id: id)
            case .compresseur: VisuelCompresseur(reglages: noeud.reglages, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .limiteur: VisuelLimiteur(plafondDB: noeud.reglages.plafondDB, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .delai: VisuelDelai(ms: noeud.reglages.delaiMs, teinte: teinte, vivant: vivant, id: id)
            case .vumetre: VisuelVumetre(etat: etat, teinte: teinte, vivant: vivant)
            case .vu: VisuelVU(etat: etat, vivant: vivant)
            case .mixeur: VisuelMixeur(reglages: noeud.reglages, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .selecteur: VisuelSelecteur(choisie: noeud.reglages.entreeChoisie, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .ducking: VisuelDucking(reglages: noeud.reglages, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .audioUnit: VisuelAU(noeud: noeud, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .vst3:
                Text(noeud.reglages.vst3Nom.isEmpty ? L("Choose a .vst3 plug-in in the inspector", "Choisis un plugin .vst3 dans l'inspecteur") : noeud.reglages.vst3Nom)
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(2)
            case .diffusion:
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(etat.diffusion == .antenne && vivant ? Color.red : Color.primary.opacity(0.25))
                            .frame(width: 8, height: 8)
                        Text(vivant ? etat.diffusion.texte : L("Waiting", "En attente"))
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if vivant && etat.diffusion == .antenne {
                            Text(String(format: "%.0f kbit/s", locale: .interface, etat.kbps))
                                .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    BarresGD(g: vivant ? etat.g : 0, d: vivant ? etat.d : 0, teinte: teinte)
                }
            case .transcription:
                if let id {
                    VisuelTranscription(id: id, noeud: noeud, vivant: vivant)
                } else {
                    // Planche de capture : le texte figé.
                    Text(etat.texte).font(.system(size: 11)).lineLimit(4)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            case .timeShift: VisuelTimeShift(etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .declick:
                VStack(alignment: .leading, spacing: 6) {
                    // Sensibilité de 4 (attrape tout) à 30 (seulement les gros clics).
                    Glissiere(id: id, changer: { f in regler(id) { $0.declickSeuil = arrondir(30 - 26 * f, pas: 1) } },
                              remettre: { regler(id) { $0.declickSeuil = 10 } }) { w, enMain in
                        let f = (30 - noeud.reglages.declickSeuil) / 26
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                            Capsule().fill(teinte.opacity(0.6)).frame(width: w * CGFloat(f), height: 4)
                            Poignee(couleur: .white, enMain: enMain).offset(x: w * CGFloat(f) - (enMain ? 6.5 : 5))
                        }
                    }
                    .frame(height: 18)
                    Text(vivant ? L("\(etat.clics) clicks removed", "\(etat.clics) clics retirés") : L("Waiting", "En attente"))
                        .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                }
            case .voixNette:
                VStack(alignment: .leading, spacing: 6) {
                    // Intensité de 0 à 100 %, par pas de 5 %.
                    Glissiere(id: id, changer: { f in regler(id) { $0.voixNetteIntensite = arrondir(f, pas: 0.05) } },
                              remettre: { regler(id) { $0.voixNetteIntensite = 1 } }) { w, enMain in
                        let f = noeud.reglages.voixNetteIntensite
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                            Capsule().fill(teinte.opacity(0.6)).frame(width: w * CGFloat(f), height: 4)
                            Poignee(couleur: .white, enMain: enMain).offset(x: w * CGFloat(f) - (enMain ? 6.5 : 5))
                        }
                    }
                    .frame(height: 18)
                    Text(L("Voice kept, noise removed", "Voix gardée, bruit retiré"))
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                }
            case .denoise:
                VStack(alignment: .leading, spacing: 6) {
                    // Baisse du bruit de 0 à 24 dB, par pas de 1 dB.
                    Glissiere(id: id, changer: { f in regler(id) { $0.denoiseDB = arrondir(24 * f, pas: 1) } },
                              remettre: { regler(id) { $0.denoiseDB = 12 } }) { w, enMain in
                        let f = noeud.reglages.denoiseDB / 24
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                            Capsule().fill(teinte.opacity(0.6)).frame(width: w * CGFloat(f), height: 4)
                            Poignee(couleur: .white, enMain: enMain).offset(x: w * CGFloat(f) - (enMain ? 6.5 : 5))
                        }
                    }
                    .frame(height: 18)
                    BarresGD(g: vivant ? etat.g : 0, d: vivant ? etat.d : 0, teinte: teinte)
                }
            case .fir:
                VStack(alignment: .leading, spacing: 8) {
                    Button { choisirReponse(id) } label: {
                        Label(noeud.reglages.firChemin.isEmpty ? L("Choose a file…", "Choisir un fichier…") : L("Change file…", "Changer de fichier…"),
                              systemImage: "doc.badge.plus")
                            .font(.system(size: 10, weight: .medium))
                            .frame(maxWidth: .infinity).frame(height: 20)
                            .background(teinte.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .foregroundStyle(teinte)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(id == nil)
                    BarresGD(g: vivant ? etat.g : 0, d: vivant ? etat.d : 0, teinte: teinte)
                }
            case .gravesAigus:
                CourbePoints(courbe: Reponse.gravesAigus(noeud.reglages.gravesDB, noeud.reglages.aigusDB), plage: -12...12,
                             points: [(GravesAigus.frequenceGraves, noeud.reglages.gravesDB), (GravesAigus.frequenceAigus, noeud.reglages.aigusDB)],
                             libre: false, teinte: teinte, vivant: vivant, id: id,
                             changer: { i, _, db in regler(id) { if i == 0 { $0.gravesDB = db } else { $0.aigusDB = db } } },
                             remettre: { i in regler(id) { if i == 0 { $0.gravesDB = 0 } else { $0.aigusDB = 0 } } })
            case .egaliseurParam:
                CourbePoints(courbe: Reponse.parametrique(noeud.reglages.bandesParam), plage: -12...12,
                             points: noeud.reglages.bandesParam.map { ($0.frequence, $0.gainDB) },
                             libre: true, teinte: teinte, vivant: vivant, id: id,
                             changer: { i, f, db in regler(id) { $0.bandesParam[i].frequence = f; $0.bandesParam[i].gainDB = db } },
                             remettre: { i in regler(id) { $0.bandesParam[i].gainDB = 0 } })
            case .panoramique: VisuelPanoramique(position: noeud.reglages.pan, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .stereo: VisuelStereo(largeur: noeud.reglages.largeur, enrichir: noeud.reglages.enrichirMono, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .boost: VisuelBoost(cibleDB: noeud.reglages.boostCibleDB, maxDB: noeud.reglages.boostMaxDB, etat: etat, teinte: teinte, vivant: vivant, id: id)
            case .antiRonflement: VisuelAntiRonflement(secteurHz: noeud.reglages.secteurHz, harmoniques: noeud.reglages.harmoniques, teinte: teinte, vivant: vivant, id: id)
            case .sortie: VisuelSortie(etat: etat, teinte: teinte, vivant: vivant)
            case .enregistreur: VisuelEnregistreur(etat: etat, vivant: vivant)
            }
        }
        .overlay(alignment: .topTrailing) {
            if vivant && etat.sature && Session.montreSaturation(noeud.type), let id {
                TemoinSaturation(id: id).offset(y: -2)
            }
        }
        // Hauteur selon l'agrandissement du bloc : 119 points pour un aperçu
        // vidéo 16:9 de 212 de large, 44 pour les autres à la taille de départ.
        .frame(height: Mesures.hauteurVisuel(noeud))
    }
}

// MARK: Réglage direct dans le bloc

/// Écrit un réglage du module ; sans identifiant (dessin figé), ne fait rien.
private func regler(_ id: UUID?, _ changement: (inout Reglages) -> Void) {
    guard let id else { return }
    Session.shared.modifier(id, changement)
}

/// Arrondit au pas donné, et colle à `aimant` quand on passe à moins d'un
/// pas et demi : retrouver le centre ou le 0 dB à la souris sans viser.
private func arrondir(_ v: Double, pas: Double, aimant: Double? = nil) -> Double {
    if let a = aimant, abs(v - a) < pas * 1.5 { return a }
    return (v / pas).rounded() * pas
}

/// Zone réglable à la souris dans un bloc. Son geste passe avant celui du
/// bloc : saisir la poignée règle la valeur sans déplacer le module (vidéo
/// du 25/10, 11:30, la balance emportait tout le bloc). Double-clic : valeur
/// par défaut. Le contenu reçoit sa largeur et l'état « en main » pour
/// grossir la poignée au survol, comme les ronds de connexion.
private struct Glissiere<Contenu: View>: View {
    let id: UUID?
    /// Reçoit la position du pointeur de 0 à 1 (de gauche à droite).
    let changer: (Double) -> Void
    let remettre: () -> Void
    @ViewBuilder let contenu: (_ largeur: CGFloat, _ enMain: Bool) -> Contenu
    @State private var survol = false
    @State private var saisi = false

    var body: some View {
        GeometryReader { g in
            contenu(g.size.width, survol || saisi)
                .frame(width: g.size.width, height: g.size.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if !saisi { saisi = true; Session.shared.selection = id }
                            changer(min(1, max(0, v.location.x / max(1, g.size.width))))
                        }
                        .onEnded { _ in saisi = false },
                    including: id == nil ? .subviews : .all)
                .simultaneousGesture(TapGesture(count: 2).onEnded { remettre() }, including: id == nil ? .subviews : .all)
        }
        .onHover { survol = $0 && id != nil }
        .animation(.snappy(duration: 0.15), value: survol || saisi)
        .help(id == nil ? "" : L("Drag to adjust, double-click to reset", "Glisse pour régler, double-clic pour revenir au réglage de départ"))
    }
}

/// Poignée ronde : 10 points, 13 en main.
private struct Poignee: View {
    let couleur: Color
    let enMain: Bool
    var body: some View {
        Circle().fill(couleur)
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
            .frame(width: enMain ? 13 : 10, height: enMain ? 13 : 10)
    }
}

// MARK: Pièces communes

/// Deux barres fines gauche et droite.
private struct BarresGD: View {
    let g: Float, d: Float
    let teinte: Color
    var body: some View {
        VStack(spacing: 3) {
            Barre(fraction: fractionNiveau(g), teinte: teinte)
            Barre(fraction: fractionNiveau(d), teinte: teinte)
        }
    }
}

private struct Barre: View {
    let fraction: Double
    let teinte: Color
    var epaisseur: CGFloat = 3
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule().fill(fraction > 0.95 ? Color.red : teinte)
                    .frame(width: g.size.width * fraction)
            }
        }
        .frame(height: epaisseur)
        .animation(.linear(duration: 0.05), value: fraction)
    }
}

// MARK: Entrée : forme d'onde défilante

private struct FormeOnde: View {
    let historique: [Float]
    let teinte: Color
    let vivant: Bool

    var body: some View {
        Canvas { ctx, taille in
            let n = EtatVisuel.longueurHistorique
            let pas = taille.width / CGFloat(n)
            let milieu = taille.height / 2
            // Ligne du silence.
            ctx.fill(Path(CGRect(x: 0, y: milieu - 0.5, width: taille.width, height: 1)), with: .color(.primary.opacity(0.12)))
            guard vivant else { return }
            let decalage = n - historique.count
            for (i, v) in historique.enumerated() {
                let h = max(1, CGFloat(fractionNiveau(v)) * taille.height)
                let x = CGFloat(i + decalage) * pas
                let r = CGRect(x: x + pas * 0.2, y: milieu - h / 2, width: pas * 0.6, height: h)
                // Les relevés anciens s'estompent vers la gauche.
                let age = Double(i + decalage) / Double(n)
                ctx.fill(Path(roundedRect: r, cornerRadius: pas * 0.3), with: .color(teinte.opacity(0.25 + 0.75 * age)))
            }
        }
    }
}

// MARK: Tonalité : sinusoïde animée

private struct Sinusoide: View {
    let hz: Double
    let db: Double
    let teinte: Color
    let vivant: Bool

    var body: some View {
        TimelineView(.animation(paused: !vivant)) { contexte in
            Canvas { ctx, taille in
                // 1 période à 20 Hz, 8 à 20 kHz, en échelle logarithmique.
                let periodes = 1 + 7 * log10(max(20, hz) / 20) / 3
                let amplitude = (taille.height / 2 - 2) * CGFloat(max(0.15, (db + 60) / 60))
                let phase = vivant ? contexte.date.timeIntervalSinceReferenceDate * 2 * Double.pi : 0
                var p = Path()
                for i in 0...80 {
                    let x = CGFloat(i) / 80 * taille.width
                    let y = taille.height / 2 - CGFloat(sin(Double(i) / 80 * periodes * 2 * Double.pi - phase)) * amplitude
                    i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
                }
                ctx.stroke(p, with: .color(teinte.opacity(vivant ? 1 : 0.4)), lineWidth: 1.5)
            }
        }
    }
}

// MARK: Volume : gain et niveau de sortie

private struct VisuelVolume: View {
    let reglages: Reglages
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    /// Plage du curseur de l'inspecteur : -40 à +12 dB, soit 52 dB.
    private func position(_ db: Double) -> Double { (db + 40) / 52 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 0,5 dB par pas : l'oreille ne distingue pas moins.
            Glissiere(id: id, changer: { f in regler(id) { $0.gainDB = arrondir(-40 + 52 * f, pas: 0.5, aimant: 0) } },
                      remettre: { regler(id) { $0.gainDB = 0 } }) { largeur, enMain in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                    Capsule().fill(teinte.opacity(reglages.muet ? 0.2 : 0.8))
                        .frame(width: largeur * position(reglages.gainDB), height: 4)
                    // Repère du 0 dB.
                    Rectangle().fill(Color.primary.opacity(0.35))
                        .frame(width: 1, height: 10)
                        .offset(x: largeur * position(0))
                    Poignee(couleur: .white, enMain: enMain)
                        .offset(x: largeur * position(reglages.gainDB) - (enMain ? 6.5 : 5))
                }
            }
            .frame(height: 18)
            HStack(spacing: 6) {
                Button { regler(id) { $0.muet.toggle() } } label: {
                    Image(systemName: reglages.muet ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 9)).foregroundStyle(reglages.muet ? Color.red : .secondary)
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(id == nil)
                .help(L("Mute", "Couper le son"))
                .accessibilityLabel(L("Mute", "Couper le son"))
                BarresGD(g: vivant ? etat.g : 0, d: vivant ? etat.d : 0, teinte: teinte)
            }
        }
    }
}

// MARK: Balance

private struct VisuelBalance: View {
    let position: Double
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(L("L", "G")).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                // Pas de 1 % ; le centre attire à moins de 1,5 %.
                Glissiere(id: id, changer: { f in regler(id) { $0.balance = arrondir(f * 2 - 1, pas: 0.01, aimant: 0) } },
                          remettre: { regler(id) { $0.balance = 0 } }) { largeur, enMain in
                    ZStack {
                        Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                        Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 1, height: 10)
                        Poignee(couleur: teinte, enMain: enMain)
                            .offset(x: CGFloat(position) * (largeur / 2 - 5))
                    }
                }
                .frame(height: 18)
                Text(L("R", "D")).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Barre(fraction: vivant ? fractionNiveau(etat.g) : 0, teinte: teinte)
                Barre(fraction: vivant ? fractionNiveau(etat.d) : 0, teinte: teinte)
            }
        }
    }
}

// MARK: Canaux : voies G et D selon le mode

private struct VisuelCanaux: View {
    let mode: ModeCanaux
    let teinte: Color
    let vivant: Bool

    /// Voies (entrée → sortie) : 0 = gauche (haut), 1 = droite (bas).
    private var voies: [(Int, Int)] {
        switch mode {
        case .stereo: [(0, 0), (1, 1)]
        case .mono: [(0, 0), (0, 1), (1, 0), (1, 1)]
        case .inverser: [(0, 1), (1, 0)]
        case .gaucheSeul: [(0, 0), (0, 1)]
        case .droiteSeul: [(1, 0), (1, 1)]
        }
    }

    var body: some View {
        TimelineView(.animation(paused: !vivant)) { contexte in
            Canvas { ctx, taille in
                let ys = [taille.height * 0.22, taille.height * 0.78]
                let x0: CGFloat = 14, x1 = taille.width - 14
                for (e, s) in voies {
                    var p = Path()
                    p.move(to: CGPoint(x: x0, y: ys[e]))
                    p.addCurve(to: CGPoint(x: x1, y: ys[s]),
                               control1: CGPoint(x: (x0 + x1) / 2, y: ys[e]),
                               control2: CGPoint(x: (x0 + x1) / 2, y: ys[s]))
                    ctx.stroke(p, with: .color(teinte.opacity(0.55)), lineWidth: 1.5)
                    // Impulsion qui parcourt la voie, un aller par seconde.
                    if vivant {
                        let t = contexte.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
                        let point = p.trimmedPath(from: 0, to: max(0.001, t)).currentPoint ?? .zero
                        ctx.fill(Path(ellipseIn: CGRect(x: point.x - 2.5, y: point.y - 2.5, width: 5, height: 5)), with: .color(teinte))
                    }
                }
                for (i, y) in ys.enumerated() {
                    let lettre = ctx.resolve(Text(i == 0 ? L("L", "G") : L("R", "D")).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary))
                    ctx.draw(lettre, at: CGPoint(x: 5, y: y))
                    ctx.draw(lettre, at: CGPoint(x: taille.width - 5, y: y))
                }
            }
        }
    }
}

// MARK: Courbe de réponse (égaliseur, filtre)

private struct CourbeReponse: View {
    let points: [Double]
    let plage: ClosedRange<Double>
    let teinte: Color
    let vivant: Bool
    let marque: Double?

    var body: some View {
        Canvas { ctx, taille in
            let y = { (db: Double) -> CGFloat in
                let f = (min(plage.upperBound, max(plage.lowerBound, db)) - plage.lowerBound) / (plage.upperBound - plage.lowerBound)
                return taille.height * CGFloat(1 - f)
            }
            // Ligne du 0 dB.
            ctx.fill(Path(CGRect(x: 0, y: y(0) - 0.5, width: taille.width, height: 1)), with: .color(.primary.opacity(0.15)))
            if let m = marque {
                // Fréquence de coupure, placée sur l'échelle logarithmique 20 Hz – 20 kHz.
                let x = taille.width * CGFloat(log10(m / 20) / 3)
                ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: taille.height)) },
                           with: .color(.primary.opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
            var courbe = Path()
            for (i, db) in points.enumerated() {
                let p = CGPoint(x: taille.width * CGFloat(i) / CGFloat(points.count - 1), y: y(db))
                i == 0 ? courbe.move(to: p) : courbe.addLine(to: p)
            }
            var surface = courbe
            surface.addLine(to: CGPoint(x: taille.width, y: y(0)))
            surface.addLine(to: CGPoint(x: 0, y: y(0)))
            surface.closeSubpath()
            ctx.fill(surface, with: .color(teinte.opacity(vivant ? 0.22 : 0.10)))
            ctx.stroke(courbe, with: .color(teinte.opacity(vivant ? 1 : 0.6)), lineWidth: 1.5)
        }
    }
}

// MARK: Égaliseur et filtre réglables dans le bloc

/// Courbe de l'égaliseur : glisser verticalement près d'une bande la monte
/// ou la descend. Les dix bandes apparaissent en points au survol.
private struct EgaliseurDirect: View {
    let bandes: [Double]
    let teinte: Color
    let vivant: Bool
    let id: UUID?
    @State private var survol = false
    @State private var bande: Int?

    /// Abscisse d'une bande sur l'échelle 20 Hz à 20 kHz (3 décades).
    private func x(_ i: Int, _ largeur: CGFloat) -> CGFloat {
        largeur * CGFloat(log10(Egaliseur.frequences[i] / 20) / 3)
    }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                CourbeReponse(points: Reponse.egaliseur(bandes), plage: -12...12, teinte: teinte, vivant: vivant, marque: nil)
                if survol || bande != nil {
                    ForEach(0..<bandes.count, id: \.self) { i in
                        // ±12 dB sur toute la hauteur.
                        let y = g.size.height * CGFloat(0.5 - bandes[i] / 24)
                        Circle().fill(i == bande ? teinte : Color.primary.opacity(0.55))
                            .frame(width: i == bande ? 7 : 5, height: i == bande ? 7 : 5)
                            .position(x: x(i, g.size.width), y: y)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if bande == nil {
                            bande = (0..<bandes.count).min { abs(x($0, g.size.width) - v.startLocation.x) < abs(x($1, g.size.width) - v.startLocation.x) }
                            Session.shared.selection = id
                        }
                        guard let i = bande else { return }
                        let db = min(12, max(-12, arrondir(12 - 24 * Double(v.location.y / max(1, g.size.height)), pas: 0.5, aimant: 0)))
                        regler(id) { $0.bandesDB[i] = db }
                    }
                    .onEnded { _ in bande = nil },
                including: id == nil ? .subviews : .all)
            .simultaneousGesture(TapGesture(count: 2).onEnded { regler(id) { $0.bandesDB = Array(repeating: 0, count: 10) } },
                                 including: id == nil ? .subviews : .all)
        }
        .onHover { survol = $0 && id != nil }
        .help(id == nil ? "" : L("Drag a band up or down, double-click to flatten", "Glisse une bande vers le haut ou le bas, double-clic pour remettre à plat"))
    }
}

/// Courbe du filtre : glisser horizontalement déplace la fréquence de coupure.
private struct FiltreDirect: View {
    let type: TypeFiltre
    let frequence: Double
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        // De 20 Hz à 20 kHz en 3 décades ; au hertz près. Double-clic : 80 Hz,
        // le réglage de départ.
        Glissiere(id: id, changer: { f in regler(id) { $0.frequenceFiltre = (20 * pow(10, 3 * f)).rounded() } },
                  remettre: { regler(id) { $0.frequenceFiltre = 80 } }) { largeur, enMain in
            ZStack(alignment: .topLeading) {
                CourbeReponse(points: Reponse.filtre(type, frequence), plage: -36...6, teinte: teinte, vivant: vivant, marque: frequence)
                if enMain {
                    Poignee(couleur: teinte, enMain: false)
                        .position(x: largeur * CGFloat(log10(frequence / 20) / 3), y: 5)
                }
            }
        }
    }
}

// MARK: Courbe à points (graves et aigus, égaliseur paramétrique)

/// Courbe de réponse avec des points à saisir. Glisser un point change son
/// gain (vertical) et, si `libre`, sa fréquence (horizontal). Double-clic sur
/// un point : gain remis à 0.
private struct CourbePoints: View {
    let courbe: [Double]
    let plage: ClosedRange<Double>
    let points: [(Double, Double)]
    let libre: Bool
    let teinte: Color
    let vivant: Bool
    let id: UUID?
    let changer: (Int, Double, Double) -> Void
    let remettre: (Int) -> Void
    @State private var survol = false
    @State private var saisi: Int?

    /// Échelle : 20 Hz à 20 kHz en 3 décades.
    private func x(_ f: Double, _ w: CGFloat) -> CGFloat { w * CGFloat(log10(f / 20) / 3) }
    private func y(_ db: Double, _ h: CGFloat) -> CGFloat {
        h * CGFloat(1 - (min(plage.upperBound, max(plage.lowerBound, db)) - plage.lowerBound) / (plage.upperBound - plage.lowerBound))
    }
    private func plusProche(_ p: CGPoint, _ t: CGSize) -> Int? {
        points.indices.min { a, b in
            let da = libre ? hypot(x(points[a].0, t.width) - p.x, y(points[a].1, t.height) - p.y) : abs(x(points[a].0, t.width) - p.x)
            let db = libre ? hypot(x(points[b].0, t.width) - p.x, y(points[b].1, t.height) - p.y) : abs(x(points[b].0, t.width) - p.x)
            return da < db
        }
    }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                CourbeReponse(points: courbe, plage: plage, teinte: teinte, vivant: vivant, marque: nil)
                ForEach(points.indices, id: \.self) { i in
                    let actif = i == saisi
                    Circle()
                        .fill(actif ? teinte : Color.primary.opacity(survol ? 0.75 : 0.4))
                        .frame(width: actif ? 8 : (survol ? 6 : 4), height: actif ? 8 : (survol ? 6 : 4))
                        .position(x: x(points[i].0, g.size.width), y: y(points[i].1, g.size.height))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if saisi == nil { saisi = plusProche(v.startLocation, g.size); Session.shared.selection = id }
                        guard let i = saisi else { return }
                        let h = max(1, g.size.height), w = max(1, g.size.width)
                        let db = arrondir(plage.upperBound - (plage.upperBound - plage.lowerBound) * Double(v.location.y / h), pas: 0.5, aimant: 0)
                        var f = points[i].0
                        if libre {
                            // Fréquence au 1 % près, de 20 Hz à 20 kHz : trois chiffres significatifs.
                            let brute = 20 * pow(10, 3 * Double(min(1, max(0, v.location.x / w))))
                            let echelle = pow(10, floor(log10(brute)) - 2)
                            f = (brute / echelle).rounded() * echelle
                        }
                        changer(i, f, min(plage.upperBound, max(plage.lowerBound, db)))
                    }
                    .onEnded { _ in saisi = nil },
                including: id == nil ? .subviews : .all)
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { v in
                if let i = plusProche(v.location, g.size) { remettre(i) }
            }, including: id == nil ? .subviews : .all)
        }
        .onHover { survol = $0 && id != nil }
        .animation(.snappy(duration: 0.15), value: survol)
        .help(id == nil ? "" : (libre ? L("Drag a point to shape the curve, double-click to reset it", "Glisse un point pour former la courbe, double-clic pour le remettre à zéro")
                                      : L("Drag up or down, double-click to reset", "Glisse vers le haut ou le bas, double-clic pour remettre à zéro")))
    }
}

// MARK: Panoramique

private struct VisuelPanoramique: View {
    let position: Double
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(L("L", "G")).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                Glissiere(id: id, changer: { f in regler(id) { $0.pan = arrondir(f * 2 - 1, pas: 0.01, aimant: 0) } },
                          remettre: { regler(id) { $0.pan = 0 } }) { largeur, enMain in
                    ZStack {
                        // Arc du champ stéréo : le son est un point posé dessus.
                        Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                        Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 1, height: 10)
                        Circle().fill(teinte.opacity(0.25)).frame(width: enMain ? 22 : 18, height: enMain ? 22 : 18)
                            .offset(x: CGFloat(position) * (largeur / 2 - 9))
                        Poignee(couleur: teinte, enMain: enMain)
                            .offset(x: CGFloat(position) * (largeur / 2 - 9))
                    }
                }
                .frame(height: 22)
                Text(L("R", "D")).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Barre(fraction: vivant ? fractionNiveau(etat.g) : 0, teinte: teinte)
                Barre(fraction: vivant ? fractionNiveau(etat.d) : 0, teinte: teinte)
            }
        }
    }
}

// MARK: Largeur stéréo

private struct VisuelStereo: View {
    let largeur: Double
    let enrichir: Double
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        VStack(spacing: 6) {
            // La largeur s'étire à partir du centre : tirer vers un bord élargit.
            Glissiere(id: id, changer: { f in regler(id) { $0.largeur = arrondir(abs(f - 0.5) * 4, pas: 0.05, aimant: 1) } },
                      remettre: { regler(id) { $0.largeur = 1 } }) { w, enMain in
                let demi = w / 2 * CGFloat(min(2, largeur) / 2)
                ZStack {
                    Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                    // Repère du 100 % : le son d'origine.
                    ForEach([-1.0, 1.0], id: \.self) { s in
                        Rectangle().fill(Color.primary.opacity(0.3)).frame(width: 1, height: 8).offset(x: CGFloat(s) * w / 4)
                    }
                    Capsule().fill(teinte.opacity(vivant ? 0.75 : 0.5)).frame(width: max(4, demi * 2), height: 6)
                    if largeur > 0.02 {
                        Poignee(couleur: .white, enMain: enMain).offset(x: demi)
                    }
                }
            }
            .frame(height: 22)
            HStack(spacing: 6) {
                Text(enrichir > 0 ? L("Mono +\(Int((enrichir * 100).rounded())) %", "Mono +\(Int((enrichir * 100).rounded())) %") : L("Stereo", "Stéréo"))
                    .font(.system(size: 9)).foregroundStyle(.secondary)
                BarresGD(g: vivant ? etat.g : 0, d: vivant ? etat.d : 0, teinte: teinte)
            }
        }
    }
}

// MARK: Boost

private struct VisuelBoost: View {
    let cibleDB: Double
    let maxDB: Double
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        // Le moteur renvoie le gain du boost comme une réduction négative.
        let gain = vivant ? Double(max(0, -etat.reductionDB)) : 0
        VStack(alignment: .leading, spacing: 6) {
            // Cible de -40 à -6 dBFS, par pas de 1 dB.
            Glissiere(id: id, changer: { f in regler(id) { $0.boostCibleDB = arrondir(-40 + 34 * f, pas: 1, aimant: -20) } },
                      remettre: { regler(id) { $0.boostCibleDB = -20 } }) { w, enMain in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                    Capsule().fill(teinte.opacity(0.6)).frame(width: w * CGFloat((cibleDB + 40) / 34), height: 4)
                    Poignee(couleur: .white, enMain: enMain)
                        .offset(x: w * CGFloat((cibleDB + 40) / 34) - (enMain ? 6.5 : 5))
                }
            }
            .frame(height: 18)
            HStack(spacing: 8) {
                Text(vivant ? String(format: "+%.1f dB", locale: .interface, gain) : "·")
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .frame(width: 52, alignment: .leading)
                Barre(fraction: maxDB > 0 ? min(1, gain / maxDB) : 0, teinte: teinte)
            }
        }
    }
}

// MARK: Anti-ronflement

private struct VisuelAntiRonflement: View {
    let secteurHz: Double
    let harmoniques: Int
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        HStack(spacing: 10) {
            Canvas { ctx, t in
                // Échelle de 20 Hz à 1 kHz (1,7 décade) : là où vivent le
                // ronflement et ses harmoniques.
                let x = { (f: Double) in t.width * CGFloat(log10(f / 20) / log10(50)) }
                let haut: CGFloat = 4, bas = t.height - 2
                var p = Path()
                p.move(to: CGPoint(x: 0, y: haut))
                for k in 1...max(1, harmoniques) {
                    let f = Double(k) * secteurHz
                    guard f < 1000 else { break }
                    let cx = x(f)
                    p.addLine(to: CGPoint(x: cx - 3, y: haut))
                    p.addLine(to: CGPoint(x: cx, y: bas))
                    p.addLine(to: CGPoint(x: cx + 3, y: haut))
                }
                p.addLine(to: CGPoint(x: t.width, y: haut))
                ctx.stroke(p, with: .color(teinte.opacity(vivant ? 1 : 0.6)), lineWidth: 1.5)
            }
            VStack(spacing: 3) {
                ForEach([50.0, 60.0], id: \.self) { hz in
                    Button { regler(id) { $0.secteurHz = hz } } label: {
                        Text("\(Int(hz)) Hz")
                            .font(.system(size: 9, weight: secteurHz == hz ? .semibold : .regular))
                            .foregroundStyle(secteurHz == hz ? teinte : .secondary)
                            .frame(width: 40, height: 18)
                            .background(secteurHz == hz ? teinte.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(id == nil)
                }
            }
        }
    }
}

// MARK: Mixeur

/// Cinq curseurs verticaux, un par entrée, avec le niveau qui monte derrière.
/// Glisser un curseur règle son gain (-40 à +12 dB) ; double-clic : 0 dB ;
/// clic sur le numéro : coupe ou rouvre l'entrée.
private struct VisuelMixeur: View {
    let reglages: Reglages
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<Mixeur.voies, id: \.self) { k in
                Fader(gainDB: reglages.gainsMixeur[k], muet: reglages.muetsMixeur[k],
                      niveau: vivant && k < etat.entrees.count ? etat.entrees[k] : 0,
                      numero: k + 1, teinte: teinte, id: id,
                      changer: { db in regler(id) { $0.gainsMixeur[k] = db } },
                      basculer: { regler(id) { $0.muetsMixeur[k].toggle() } })
            }
        }
    }

    private struct Fader: View {
        let gainDB: Double
        let muet: Bool
        let niveau: Float
        let numero: Int
        let teinte: Color
        let id: UUID?
        let changer: (Double) -> Void
        let basculer: () -> Void
        @State private var survol = false
        @State private var saisi = false

        /// -40 à +12 dB, la plage du module Volume.
        private var position: CGFloat { CGFloat((gainDB + 40) / 52) }

        var body: some View {
            VStack(spacing: 2) {
                GeometryReader { g in
                    let h = g.size.height
                    ZStack(alignment: .bottom) {
                        Capsule().fill(Color.primary.opacity(0.10)).frame(width: 4)
                        Capsule().fill((muet ? Color.secondary : teinte).opacity(0.75))
                            .frame(width: 4, height: h * CGFloat(fractionNiveau(niveau)))
                            .animation(.linear(duration: 0.05), value: niveau)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(muet ? Color.secondary : .white)
                            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                            .frame(width: survol || saisi ? 14 : 12, height: 5)
                            .offset(y: -(h - 5) * position)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                if !saisi { saisi = true; Session.shared.selection = id }
                                let f = 1 - min(1, max(0, v.location.y / max(1, h)))
                                changer(arrondir(-40 + 52 * Double(f), pas: 0.5, aimant: 0))
                            }
                            .onEnded { _ in saisi = false },
                        including: id == nil ? .subviews : .all)
                    .simultaneousGesture(TapGesture(count: 2).onEnded { changer(0) }, including: id == nil ? .subviews : .all)
                }
                Button(action: basculer) {
                    Text("\(numero)")
                        .font(.system(size: 8, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(muet ? Color.red : .secondary)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(id == nil)
            }
            .onHover { survol = $0 && id != nil }
            .help(id == nil ? "" : L("Input \(numero): drag to set the gain, click the number to mute", "Entrée \(numero) : glisse pour le gain, clic sur le numéro pour couper"))
        }
    }
}

// MARK: Sélecteur d'entrée

/// Quatre touches, une par entrée ; un clic choisit. La touche s'éclaire
/// avec le niveau de son entrée, pour voir où il y a du son avant de choisir.
private struct VisuelSelecteur: View {
    let choisie: Int
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<4, id: \.self) { k in
                let niveau = vivant && k < etat.entrees.count ? fractionNiveau(etat.entrees[k]) : 0
                Button { regler(id) { $0.entreeChoisie = k } } label: {
                    VStack(spacing: 4) {
                        Text("\(k + 1)").font(.system(size: 13, weight: k == choisie ? .semibold : .regular)).monospacedDigit()
                        Capsule().fill(teinte.opacity(0.25 + 0.75 * niveau)).frame(width: 14, height: 3)
                            .opacity(niveau > 0 ? 1 : 0.3)
                    }
                    .foregroundStyle(k == choisie ? teinte : .secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(k == choisie ? teinte.opacity(0.16) : Color.primary.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(id == nil)
            }
        }
        .animation(.snappy(duration: 0.15), value: choisie)
    }
}

// MARK: Ducking

/// En haut, la voix avec le seuil à saisir ; en bas, la baisse appliquée à
/// la musique, en direct.
private struct VisuelDucking: View {
    let reglages: Reglages
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        let voix = vivant && etat.entrees.count > 1 ? fractionNiveau(etat.entrees[1]) : 0
        // Le seuil sur l'échelle des barres : -60 à 0 dBFS.
        let seuil = (reglages.duckSeuilDB + 60) / 60
        let baisse = vivant ? Double(etat.reductionDB) : 0
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "mic.fill").font(.system(size: 8)).foregroundStyle(.secondary).frame(width: 10)
                Glissiere(id: id, changer: { f in regler(id) { $0.duckSeuilDB = arrondir(-60 + 60 * f, pas: 1) } },
                          remettre: { regler(id) { $0.duckSeuilDB = -40 } }) { w, enMain in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                        Capsule().fill(voix >= seuil && voix > 0 ? teinte : teinte.opacity(0.45)).frame(width: w * CGFloat(voix), height: 4)
                        RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.8))
                            .frame(width: enMain ? 3 : 2, height: enMain ? 14 : 12)
                            .offset(x: w * CGFloat(seuil) - 1)
                    }
                }
                .frame(height: 16)
            }
            HStack(spacing: 6) {
                Image(systemName: "music.note").font(.system(size: 8)).foregroundStyle(.secondary).frame(width: 10)
                GeometryReader { g in
                    // La barre se vide de droite à gauche : -0 dB pleine, profondeur au plus bas.
                    let prof = max(1, -reglages.duckProfondeurDB)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                        Capsule().fill(Color.orange.opacity(0.8)).frame(width: g.size.width * CGFloat(1 - min(1, baisse / prof)), height: 4)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 16)
                Text(vivant && baisse > 0.1 ? String(format: "-%.0f dB", locale: .interface, baisse) : "0 dB")
                    .font(.system(size: 9, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .trailing)
            }
        }
        .help(id == nil ? "" : L("Top: the voice, drag the mark to set the threshold. Bottom: how much the music is lowered.",
                                 "En haut : la voix, glisse le repère pour régler le seuil. En bas : de combien la musique est baissée."))
    }
}

/// Choix du fichier de réponse impulsionnelle (WAV, AIFF, CAF…).
@MainActor private func choisirReponse(_ id: UUID?) {
    guard let id else { return }
    let p = NSOpenPanel()
    p.allowedContentTypes = [.audio]
    p.message = L("Choose an impulse response (a short audio file)", "Choisis une réponse impulsionnelle (un court fichier audio)")
    if p.runModal() == .OK, let u = p.url { Session.shared.modifier(id) { $0.firChemin = u.path } }
}

// MARK: Time Shift

/// Commandes de lecture : reculer de 10 s, pause, avancer de 10 s, direct ;
/// en dessous, le retard sur le direct.
private struct VisuelTimeShift: View {
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    private var retard: String {
        let s = Int(etat.retard.rounded())
        return s == 0 ? L("Live", "Direct") : String(format: "-%d:%02d", s / 60, s % 60)
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                bouton("gobackward.10", L("Back 10 s", "Reculer de 10 s")) { commande(.reculer) }
                bouton(etat.enPause ? "play.fill" : "pause.fill", etat.enPause ? L("Play", "Lire") : L("Pause", "Pause")) { commande(.pause) }
                bouton("goforward.10", L("Forward 10 s", "Avancer de 10 s")) { commande(.avancer) }
                bouton("forward.end.fill", L("Back to live", "Revenir au direct")) { commande(.direct) }
            }
            Text(vivant ? retard : "·")
                .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                .foregroundStyle(etat.retard < 0.5 ? Color.red : .secondary)
        }
    }

    private func commande(_ c: Session.CommandeTimeShift) {
        if let id { Session.shared.timeShift(id, c) }
    }

    private func bouton(_ symbole: String, _ aide: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbole)
                .font(.system(size: 11, weight: .semibold))
                .frame(maxWidth: .infinity).frame(height: 22)
                .background(teinte.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(teinte)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(id == nil || !vivant)
        .help(aide)
        .accessibilityLabel(aide)
    }
}

// MARK: Audio Unit

/// Bouton pour ouvrir l'interface du plugin, et le niveau qui en sort.
private struct VisuelAU: View {
    let noeud: Noeud
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { HoteAU.shared.ouvrirInterface(noeud) } label: {
                Label(L("Open interface", "Ouvrir l'interface"), systemImage: "macwindow")
                    .font(.system(size: 10, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 20)
                    .background(teinte.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .foregroundStyle(teinte)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(id == nil)
            BarresGD(g: vivant ? etat.g : 0, d: vivant ? etat.d : 0, teinte: teinte)
        }
    }
}

// MARK: VU-mètre à aiguille

/// Deux cadrans, gauche et droite, de -20 à +3 VU ; zone rouge au-dessus de 0.
private struct VisuelVU: View {
    let etat: EtatVisuel
    let vivant: Bool

    var body: some View {
        HStack(spacing: 8) {
            Cadran(vu: vivant ? etat.vuG : -40, lettre: L("L", "G"))
            Cadran(vu: vivant ? etat.vuD : -40, lettre: L("R", "D"))
        }
    }

    private struct Cadran: View {
        let vu: Float
        let lettre: String

        /// Position de l'aiguille de 0 à 1 : l'échelle d'un VU suit
        /// l'amplitude, pas les décibels (-20 VU tout à gauche, +3 tout à droite).
        static func position(_ vu: Double) -> Double {
            let a = pow(10, min(3, max(-20, vu)) / 20), mini = pow(10, -20.0 / 20), maxi = pow(10, 3.0 / 20)
            return (a - mini) / (maxi - mini)
        }

        var body: some View {
            Canvas { ctx, t in
                let centre = CGPoint(x: t.width / 2, y: t.height + 6)
                let rayon = min(t.width / 2 - 2, t.height + 2)
                // Arc de 100° : de 140° à 40° (sens trigonométrique, y vers le bas).
                let angle = { (p: Double) in Angle.degrees(-140 + 100 * p) }
                let zero = Self.position(0)
                var arc = Path()
                arc.addArc(center: centre, radius: rayon, startAngle: angle(0), endAngle: angle(zero), clockwise: false)
                ctx.stroke(arc, with: .color(.primary.opacity(0.35)), lineWidth: 1.5)
                var rouge = Path()
                rouge.addArc(center: centre, radius: rayon, startAngle: angle(zero), endAngle: angle(1), clockwise: false)
                ctx.stroke(rouge, with: .color(.red.opacity(0.8)), lineWidth: 2.5)
                // Graduations à -20, -10, -7, -5, -3, 0 et +3 VU.
                for v in [-20.0, -10, -7, -5, -3, 0, 3] {
                    let a = angle(Self.position(v)).radians
                    let p1 = CGPoint(x: centre.x + cos(a) * rayon, y: centre.y + sin(a) * rayon)
                    let p2 = CGPoint(x: centre.x + cos(a) * (rayon - 4), y: centre.y + sin(a) * (rayon - 4))
                    ctx.stroke(Path { $0.move(to: p1); $0.addLine(to: p2) }, with: .color(.primary.opacity(0.5)), lineWidth: 1)
                }
                let a = angle(Self.position(Double(vu))).radians
                let bout = CGPoint(x: centre.x + cos(a) * (rayon + 1), y: centre.y + sin(a) * (rayon + 1))
                ctx.stroke(Path { $0.move(to: centre); $0.addLine(to: bout) }, with: .color(.primary.opacity(0.85)), lineWidth: 1.2)
                let l = ctx.resolve(Text(lettre).font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary))
                ctx.draw(l, at: CGPoint(x: 6, y: t.height - 6))
            }
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.12)))
        }
    }
}

// MARK: Compresseur

private struct VisuelCompresseur: View {
    let reglages: Reglages
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        HStack(spacing: 12) {
            // Courbe de transfert : entrée (x) contre sortie (y), de -60 à 0 dB.
            // Glisser dessus déplace le seuil, au décibel près.
            Glissiere(id: id, changer: { f in regler(id) { $0.seuilDB = arrondir(-60 + 60 * f, pas: 1) } },
                      remettre: { regler(id) { $0.seuilDB = -18 } }) { w, enMain in
              ZStack(alignment: .topLeading) {
              Canvas { ctx, t in
                let s = reglages.seuilDB, r = max(1, reglages.ratio)
                let vers = { (db: Double) -> Double in db <= s ? db : s + (db - s) / r }
                let pt = { (db: Double) in CGPoint(x: t.width * CGFloat((db + 60) / 60), y: t.height * CGFloat(1 - (vers(db) + 60) / 60)) }
                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: t.height)); $0.addLine(to: CGPoint(x: t.width, y: 0)) },
                           with: .color(.primary.opacity(0.15)), lineWidth: 1)
                ctx.stroke(Path { $0.move(to: pt(-60)); $0.addLine(to: pt(s)); $0.addLine(to: pt(0)) },
                           with: .color(teinte), lineWidth: 1.5)
              }
                if enMain {
                    // Le genou de la courbe : le point que l'on déplace.
                    Poignee(couleur: teinte, enMain: false)
                        .position(x: w * CGFloat((reglages.seuilDB + 60) / 60), y: w * CGFloat(1 - (reglages.seuilDB + 60) / 60))
                }
              }
            }
            .frame(width: hauteurVisuel, height: hauteurVisuel)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.12)))

            VStack(alignment: .leading, spacing: 4) {
                Text(L("Reduction", "Réduction")).font(.system(size: 9)).foregroundStyle(.secondary)
                Text(vivant ? String(format: "%.1f dB", locale: .interface, -etat.reductionDB) : "·")
                    .font(.system(size: 13, weight: .medium)).monospacedDigit()
                // Barre de réduction, pleine à 20 dB.
                Barre(fraction: vivant ? min(1, Double(etat.reductionDB) / 20) : 0, teinte: .orange)
            }
        }
    }
}

// MARK: Limiteur

private struct VisuelLimiteur: View {
    let plafondDB: Double
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Échelle de -60 à 0 dB ; le plafond reste dans la plage de
            // l'inspecteur, -24 à 0 dB, par pas de 0,5 dB.
            Glissiere(id: id, changer: { f in regler(id) { $0.plafondDB = min(0, max(-24, arrondir(-60 + 60 * f, pas: 0.5))) } },
                      remettre: { regler(id) { $0.plafondDB = -1 } }) { largeur, enMain in
                let xPlafond = largeur * CGFloat((plafondDB + 60) / 60)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10)).frame(height: 6)
                    Capsule().fill(teinte).frame(width: largeur * (vivant ? fractionNiveau(max(etat.g, etat.d)) : 0), height: 6)
                    RoundedRectangle(cornerRadius: 1).fill(Color.red)
                        .frame(width: enMain ? 3 : 2, height: enMain ? 16 : 14)
                        .offset(x: xPlafond - (enMain ? 1.5 : 1))
                }
            }
            .frame(height: 18)
            HStack {
                Text(L("Reduction", "Réduction")).font(.system(size: 9)).foregroundStyle(.secondary)
                Spacer()
                Text(vivant ? String(format: "%.1f dB", locale: .interface, -etat.reductionDB) : "·")
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(vivant && etat.reductionDB > 0.1 ? Color.orange : .primary)
            }
        }
    }
}

// MARK: Délai : impulsions espacées selon le retard

private struct VisuelDelai: View {
    let ms: Double
    let teinte: Color
    let vivant: Bool
    let id: UUID?

    /// Échelle logarithmique de 0 à 2000 ms, la même que l'animation.
    private var fraction: Double { log10(1 + ms) / log10(2001) }

    var body: some View {
        VStack(spacing: 4) {
            impulsions.frame(height: 22)
            // Au milliseconde près ; double-clic : pas de retard.
            Glissiere(id: id, changer: { f in regler(id) { $0.delaiMs = (pow(10, f * log10(2001)) - 1).rounded() } },
                      remettre: { regler(id) { $0.delaiMs = 0 } }) { w, enMain in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10)).frame(height: 4)
                    Capsule().fill(teinte.opacity(0.6)).frame(width: w * CGFloat(fraction), height: 4)
                    Poignee(couleur: .white, enMain: enMain).offset(x: w * CGFloat(fraction) - (enMain ? 6.5 : 5))
                }
            }
            .frame(height: 18)
        }
    }

    private var impulsions: some View {
        TimelineView(.animation(paused: !vivant)) { contexte in
            Canvas { ctx, t in
                let y = t.height / 2
                ctx.fill(Path(CGRect(x: 0, y: y - 0.5, width: t.width, height: 1)), with: .color(.primary.opacity(0.15)))
                // Écart entre l'impulsion d'origine et son écho : de 4 points (0 ms)
                // à toute la largeur (2000 ms), en échelle logarithmique.
                let ecart = 4 + (t.width - 16) * CGFloat(log10(1 + ms) / log10(2001))
                let avance = vivant ? CGFloat(contexte.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5) : 0.2
                let x0 = (t.width + ecart) * avance - ecart
                for (i, x) in [x0, x0 + ecart].enumerated() where x > -6 && x < t.width + 6 {
                    let r: CGFloat = i == 0 ? 4 : 3
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                             with: .color(teinte.opacity(i == 0 ? 0.45 : (vivant ? 1 : 0.5))))
                }
            }
        }
    }
}

// MARK: Vumètre

private struct VisuelVumetre: View {
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool

    var body: some View {
        VStack(spacing: 6) {
            ligne(L("L", "G"), vivant ? etat.g : 0)
            ligne(L("R", "D"), vivant ? etat.d : 0)
            HStack {
                Text(L("Peak", "Crête")).font(.system(size: 9)).foregroundStyle(.secondary)
                Spacer()
                Text(vivant ? texteDB(etat.crete) : "·").font(.system(size: 10, weight: .medium)).monospacedDigit()
            }
        }
    }

    private func ligne(_ c: String, _ v: Float) -> some View {
        HStack(spacing: 6) {
            Text(c).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).frame(width: 8)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Barre(fraction: fractionNiveau(v), teinte: teinte, epaisseur: 5)
                    // Tenue de crête.
                    if vivant && etat.crete > 0 {
                        Rectangle().fill(Color.primary.opacity(0.7))
                            .frame(width: 1.5, height: 7)
                            .offset(x: g.size.width * fractionNiveau(etat.crete))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 7)
        }
    }
}

// MARK: Sortie : enceinte qui rayonne

private struct VisuelSortie: View {
    let etat: EtatVisuel
    let teinte: Color
    let vivant: Bool

    var body: some View {
        let niveau = vivant ? fractionNiveau(max(etat.g, etat.d)) : 0
        HStack(spacing: 12) {
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .strokeBorder(teinte.opacity(niveau > Double(i) / 3 ? 0.7 - Double(i) * 0.2 : 0.08), lineWidth: 1.5)
                        .frame(width: 18 + CGFloat(i) * 12, height: 18 + CGFloat(i) * 12)
                }
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 10)).foregroundStyle(teinte)
            }
            .frame(width: hauteurVisuel, height: hauteurVisuel)
            .animation(.easeOut(duration: 0.08), value: niveau)
            BarresGD(g: vivant ? etat.g : 0, d: vivant ? etat.d : 0, teinte: teinte)
        }
    }
}

// MARK: Enregistreur

/// Pastille rouge « 0 dB » : un son a dépassé 0 dBFS. Clic : on l'éteint.
private struct TemoinSaturation: View {
    let id: UUID
    var body: some View {
        Button { Session.shared.effacerSaturation(id) } label: {
            Text("0 dB")
                .font(.system(size: 8, weight: .bold)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4).padding(.vertical, 1.5)
                .background(Color.red, in: Capsule())
        }
        .buttonStyle(.plain)
        .help(L("The sound went over 0 dBFS and was clipped. Click to reset.",
                "Le son a dépassé 0 dBFS et a été écrêté. Clique pour éteindre."))
    }
}

private struct VisuelEnregistreur: View {
    let etat: EtatVisuel
    let vivant: Bool
    private var secondes: Double { etat.secondesEnregistrees }

    /// « 12,4 Mo · 41 h libres » : la taille et le temps qui reste sur le
    /// disque à ce débit.
    private var ligneEtat: String {
        guard vivant else { return L("Waiting", "En attente") }
        if etat.termine { return L("Stopped", "Arrêté") + " · \(etat.fichiers) " + L("file(s)", "fichier(s)") }
        if etat.enPause { return L("Paused", "En pause") }
        let taille = ByteCountFormatter.string(fromByteCount: etat.octetsFichier, countStyle: .file)
        guard etat.octetsFichier > 0, secondes > 1, etat.placeLibre > 0 else { return taille }
        let reste = Double(etat.placeLibre) / (Double(etat.octetsFichier) / secondes)
        let duree = reste >= 3600 ? "\(Int(reste / 3600)) h" : "\(Int(reste / 60)) min"
        return taille + " · " + duree + L(" left", " libres")
    }

    var body: some View {
        HStack(spacing: 10) {
            TimelineView(.animation(paused: !vivant)) { contexte in
                // Battement d'une seconde, comme un voyant d'enregistrement.
                let t = contexte.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
                let actif = vivant && !etat.enPause && !etat.termine
                Circle().fill((etat.enPause ? Color.orange : Color.red).opacity(actif ? 0.45 + 0.55 * (t < 0.5 ? 1 : 0.3) : 0.25))
                    .frame(width: 12, height: 12)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: "%d:%02d", locale: .interface, Int(secondes) / 60, Int(secondes) % 60))
                    .font(.system(size: 18, weight: .light)).monospacedDigit()
                Text(ligneEtat).font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}


/// Porte de bruit (13/11) : ouverte (vert) ou fermée, et ce qu'elle retire.
private struct VisuelPorte: View {
    let etat: EtatVisuel
    let seuil: Double
    let teinte: Color
    let vivant: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: vivant && etat.porteOuverte ? "door.left.hand.open" : "door.left.hand.closed")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(vivant && etat.porteOuverte ? Color.green : Color.secondary)
                .frame(width: hauteurVisuel)
            VStack(alignment: .leading, spacing: 4) {
                Text(!vivant ? "·" : etat.porteOuverte ? L("Open", "Ouverte") : L("Closed", "Fermée"))
                    .font(.system(size: 13, weight: .medium))
                // Jauge du son qui arrive, de -80 à 0 dB, avec le seuil en
                // trait blanc (14/11 : sans voir où tombaient voix et
                // clavier, le seuil se réglait à l'aveugle, et à l'envers).
                JaugePorte(niveauDB: vivant ? Double(etat.porteNiveauDB) : -120, seuilDB: seuil)
            }
        }
    }
}

/// Jauge de la porte : ce qui dépasse le trait passe (vert), le reste est
/// coupé (gris). Retombée lente pour que l'œil suive un coup de clavier.
private struct JaugePorte: View {
    let niveauDB: Double
    let seuilDB: Double
    @State private var affiche: Double = -120
    /// Échelle de -80 à 0 dB, celle du curseur « S'ouvre au-dessus de ».
    private func x(_ db: Double) -> Double { min(1, max(0, (db + 80) / 80)) }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule().fill(affiche >= seuilDB ? Color.green : Color.secondary.opacity(0.6))
                    .frame(width: g.size.width * x(affiche))
                Rectangle().fill(Color.primary).frame(width: 2, height: 9)
                    .offset(x: g.size.width * x(seuilDB) - 1)
            }
        }
        .frame(height: 5)
        .onChange(of: niveauDB) { _, v in
            // Montée immédiate, descente de 3 dB par image (environ 90 dB/s à 30 images/s).
            affiche = v >= affiche ? v : max(v, affiche - 3)
        }
        .accessibilityLabel(L("Level \(Int(niveauDB)) dB, opens above \(Int(seuilDB)) dB", "Niveau \(Int(niveauDB)) dB, s'ouvre au-dessus de \(Int(seuilDB)) dB"))
    }
}

/// Réduction en direct, pour le dé-esseur.
private struct VisuelReduction: View {
    let titre: String
    let etat: EtatVisuel
    let vivant: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titre).font(.system(size: 9)).foregroundStyle(.secondary)
            Text(vivant ? String(format: "%.1f dB", locale: .interface, -etat.reductionDB) : "·")
                .font(.system(size: 13, weight: .medium)).monospacedDigit()
            // Pleine à 12 dB, la réduction maximale par défaut.
            Barre(fraction: vivant ? min(1, Double(etat.reductionDB) / 12) : 0, teinte: .orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Loudness (13/11) : court terme en grand, instantanée et intégrée en
/// petit, barre de -40 à 0 LUFS avec la cible marquée.
private struct VisuelLoudness: View {
    let etat: EtatVisuel
    let cible: Double
    let teinte: Color
    let vivant: Bool
    private func texte(_ v: Float) -> String { v > -70 ? String(format: "%.1f", locale: .interface, v) : "−∞" }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(vivant ? texte(etat.lufsS) : "·").font(.system(size: 16, weight: .semibold)).monospacedDigit()
                Text("LUFS").font(.system(size: 9)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("M \(vivant ? texte(etat.lufsM ?? -120) : "·")  I \(vivant ? texte(etat.lufsI) : "·")")
                    .font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                let x = { (v: Double) in geo.size.width * CGFloat(min(1, max(0, (v + 40) / 40))) }
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    // À 1 LU de la cible : vert ; au-dessus : orange ; dessous : la teinte.
                    let s = Double(etat.lufsS)
                    Capsule().fill(abs(s - cible) <= 1 ? Color.green : (s > cible ? Color.orange : teinte))
                        .frame(width: vivant ? x(s) : 0)
                    Rectangle().fill(Color.primary.opacity(0.7)).frame(width: 1.5, height: 9).offset(x: x(cible) - 0.75)
                }
            }
            .frame(height: 5)
        }
    }
}


/// Table de sons (13/11) : 8 touches, allumées pendant que leur son joue ;
/// un clic lance le son ou l'arrête.
private struct VisuelTableSons: View {
    let reglages: Reglages
    let enLecture: UInt32
    let teinte: Color
    let vivant: Bool
    let id: UUID?
    var body: some View {
        let colonnes = Array(repeating: GridItem(.flexible(), spacing: 3), count: 4)
        LazyVGrid(columns: colonnes, spacing: 3) {
            ForEach(0..<TableSons.nombre, id: \.self) { k in
                let present = !reglages.sonsChemins[k].isEmpty
                let joue = vivant && enLecture & (1 << k) != 0
                Button {
                    if let id { Session.shared.jouerSon(id, k) }
                } label: {
                    Text(reglages.sonsNoms[k].isEmpty ? "\(k + 1)" : reglages.sonsNoms[k])
                        .font(.system(size: 8, weight: .semibold)).lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 19)
                        .foregroundStyle(joue ? Color.white : (present ? Color.primary : Color.secondary.opacity(0.5)))
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(joue ? teinte : Color.primary.opacity(present ? 0.1 : 0.04)))
                }
                .buttonStyle(.plain)
                .disabled(!vivant || !present || id == nil)
                .help(present ? URL(fileURLWithPath: reglages.sonsChemins[k]).lastPathComponent : L("No sound: choose one in the inspector", "Pas de son : choisis-en un dans l'inspecteur"))
            }
        }
    }
}
