//
//  RechercheCanevas.swift
//  Eko
//
//  Poser un module sans passer par la bibliothèque (demande du 29/10) :
//  câble lâché dans le vide, clic sur un rond, ou Espace sur le canevas.
//  Une petite fenêtre s'ouvre avec un champ de recherche et des suggestions
//  qui peuvent se brancher à cet endroit ; Entrée pose le module et le
//  branche, Échap ou un clic à côté annule.
//

import SwiftUI
import AppKit

/// Où poser le module, et à quoi le brancher.
struct DemandeInsertion: Equatable {
    /// Repère du canevas. Après un module : l'endroit du rond d'entrée du
    /// nouveau bloc ; avant : celui de son rond de sortie ; entre deux ou
    /// sans câble : son centre.
    var point: CGPoint
    /// Module dont la sortie alimentera le nouveau.
    var depuis: UUID?
    /// Module dont le rond `rond` recevra le nouveau.
    var vers: UUID?
    var rond = 0
}

extension DemandeInsertion {
    /// Centre du bloc à poser, aimanté : son rond d'entrée au point après
    /// un module, son rond de sortie au point avant un rond, centré sinon.
    func centre(pour t: TypeModule) -> CGPoint {
        let w = Mesures.taille(t).width
        var x = point.x
        if depuis != nil && vers == nil { x += w / 2 }
        if vers != nil && depuis == nil { x -= w / 2 }
        return CGPoint(x: Mesures.aimanter(x), y: Mesures.aimanter(point.y))
    }
}

extension Graphe {
    /// Branche un module neuf, déjà posé, comme la demande le dit. Entre
    /// deux modules, le câble d'origine est remplacé (relier vide le rond).
    /// Rend ce qui a été branché : (avant lui, après lui).
    mutating func brancher(_ id: UUID, demande d: DemandeInsertion) -> (amont: Bool, aval: Bool) {
        guard let n = noeud(id) else { return (false, false) }
        var amont = false, aval = false
        if let de = d.depuis, let a = noeud(de), let m = a.type.mediaSortie,
           let k = (0..<n.type.nombreEntrees).first(where: { n.type.mediaEntree($0) == m }) {
            amont = relier(de, id, entree: k)
        }
        if let v = d.vers { aval = relier(id, v, entree: d.rond) }
        return (amont, aval)
    }
}

/// Une suggestion : un module d'Eko ou un plugin installé.
enum CandidatInsertion: Identifiable, Equatable {
    case module(TypeModule)
    case plugin(IdentiteAU)

    var id: String {
        switch self {
        case .module(let t): t.rawValue
        case .plugin(let au): "au-\(au.id)"
        }
    }
    var type: TypeModule {
        if case .module(let t) = self { return t }
        return .audioUnit
    }
    var au: IdentiteAU? {
        if case .plugin(let au) = self { return au }
        return nil
    }
    var nom: String {
        switch self {
        case .module(let t): t.nom
        case .plugin(let au): au.nom
        }
    }
    var detail: String {
        switch self {
        case .module(let t): t.famille.nom
        case .plugin(let au): au.marque
        }
    }
}

/// Ce que l'on branche d'habitude après quoi, appris des câbles tirés à la
/// main sur le canevas : « entree>voixNette » → nombre de fois.
enum SuitesModules {
    static let cle = "suitesModules"

    static func toutes() -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: cle) as? [String: Int] ?? [:]
    }

    static func noter(_ a: TypeModule, _ b: TypeModule) {
        var d = toutes()
        d["\(a.rawValue)>\(b.rawValue)", default: 0] += 1
        UserDefaults.standard.set(d, forKey: cle)
    }

    /// Les suites apprises, plus les câbles du profil ouvert : un profil
    /// neuf profite tout de suite de ce qui est déjà branché.
    static func avecGraphe(_ g: Graphe) -> [String: Int] {
        var d = toutes()
        for l in g.liaisons {
            if let a = g.noeud(l.de), let b = g.noeud(l.vers) { d["\(a.type.rawValue)>\(b.type.rawValue)", default: 0] += 1 }
        }
        return d
    }
}

enum Insertion {
    /// 8 suggestions : la fenêtre tient sous le pointeur sans défiler
    /// (8 lignes de 30 pt, 240 pt, plus le champ).
    static let maximum = 8

    /// Un module peut-il se brancher là ? Après un module, il lui faut un
    /// rond qui accepte ce qui en sort ; avant un rond, il doit sortir ce
    /// que ce rond attend.
    static func compatible(_ t: TypeModule, apres: Media?, avant: Media?) -> Bool {
        if let m = apres, !(0..<t.nombreEntrees).contains(where: { t.mediaEntree($0) == m }) { return false }
        if let v = avant, t.mediaSortie != v { return false }
        return true
    }

    /// Suggestions classées. Sans texte : ce qu'on branche le plus souvent
    /// à cet endroit, puis les modules récents, puis l'ordre de la
    /// bibliothèque. Avec texte : la pertinence d'abord, ce classement ensuite.
    /// Les plugins n'apparaissent qu'avec du texte, pour ne pas noyer les
    /// suggestions sous des dizaines d'effets d'Apple.
    static func candidats(texte: String, apres: TypeModule?, avant: (TypeModule, Int)?,
                          suites: [String: Int], recents: [TypeModule], plugins: [IdentiteAU]) -> [CandidatInsertion] {
        let mApres: Media? = apres.map { $0.mediaSortie } ?? nil
        if apres != nil && mApres == nil { return [] }
        let mAvant: Media? = avant.map { $0.0.mediaEntree($0.1) }
        let tape = !texte.trimmingCharacters(in: .whitespaces).isEmpty

        func compte(_ t: TypeModule) -> Int {
            (apres.map { suites["\($0.rawValue)>\(t.rawValue)"] ?? 0 } ?? 0)
                + (avant.map { suites["\(t.rawValue)>\($0.0.rawValue)"] ?? 0 } ?? 0)
        }
        var notes: [(note: Int, compte: Int, recent: Int, ordre: Int, c: CandidatInsertion)] = []
        for (i, t) in TypeModule.allCases.enumerated() where t != .audioUnit && compatible(t, apres: mApres, avant: mAvant) {
            var note = 0
            if tape {
                guard let n = RechercheModules.note(texte, t) else { continue }
                note = n
            }
            notes.append((note, compte(t), recents.firstIndex(of: t) ?? Int.max, i, .module(t)))
        }
        if tape, compatible(.audioUnit, apres: mApres, avant: mAvant) {
            for (i, au) in plugins.enumerated() {
                guard let n = RechercheModules.note(texte, au) else { continue }
                notes.append((n, 0, Int.max, 1000 + i, .plugin(au)))
            }
        }
        return notes
            .sorted { ($0.note, -$0.compte, $0.recent, $0.ordre) < ($1.note, -$1.compte, $1.recent, $1.ordre) }
            .prefix(maximum).map(\.c)
    }
}

/// La petite fenêtre : un champ, puis les suggestions. Flèches pour
/// choisir, Entrée pour poser, Échap pour annuler.
struct FenetreInsertion: View {
    let titre: String?
    let candidats: (String) -> [CandidatInsertion]
    let choisir: (CandidatInsertion) -> Void
    let annuler: () -> Void
    @State private var texte: String
    @State private var choix = 0
    @FocusState private var champ: Bool

    init(titre: String?, texte: String = "", candidats: @escaping (String) -> [CandidatInsertion],
         choisir: @escaping (CandidatInsertion) -> Void, annuler: @escaping () -> Void) {
        self.titre = titre
        self.candidats = candidats
        self.choisir = choisir
        self.annuler = annuler
        _texte = State(initialValue: texte)
    }

    /// 280 points : un nom de module et sa famille sur une ligne.
    static let largeur: CGFloat = 280

    var body: some View {
        let liste = candidats(texte)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(.secondary)
                TextField(L("Search modules", "Chercher un module"), text: $texte)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($champ)
                    .onSubmit { if liste.indices.contains(choix) { choisir(liste[choix]) } }
                    .onKeyPress(.escape) { annuler(); return .handled }
                    .onKeyPress(.downArrow) { choix = min(choix + 1, max(0, liste.count - 1)); return .handled }
                    .onKeyPress(.upArrow) { choix = max(choix - 1, 0); return .handled }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            Divider()
            VStack(alignment: .leading, spacing: 1) {
                if let titre, texte.isEmpty {
                    Text(titre)
                        .font(.system(size: 10, weight: .semibold)).tracking(0.6)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 4)
                }
                if liste.isEmpty {
                    Text(texte.isEmpty ? L("No module can be plugged here.", "Aucun module ne se branche ici.")
                                       : L("No module matches.", "Aucun module ne correspond."))
                        .font(.callout).foregroundStyle(.secondary)
                        .padding(8)
                }
                ForEach(Array(liste.enumerated()), id: \.element.id) { i, c in
                    HStack(spacing: 9) {
                        Icone(type: c.type, taille: 22)
                        Text(c.nom).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(c.detail).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 30)
                    .background(i == choix ? Color.accentColor.opacity(0.18) : .clear,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                    .onHover { if $0 { choix = i } }
                    .onTapGesture { choisir(c) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { choisir(c) }
                }
            }
            .padding(6)
            Divider()
            Text(L("↩ add   ↑↓ choose   esc cancel", "↩ poser   ↑↓ choisir   échap annuler"))
                .font(.system(size: 10.5)).foregroundStyle(.tertiary)
                .padding(.horizontal, 12).frame(height: 26)
        }
        .frame(width: Self.largeur)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
        .onAppear { champ = true }
        .onChange(of: texte) { choix = 0 }
    }
}
