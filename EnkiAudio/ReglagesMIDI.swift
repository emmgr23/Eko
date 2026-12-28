//
//  ReglagesMIDI.swift
//  Eko
//
//  Section MIDI de l'inspecteur (14/11, point 5) : associer un potard ou
//  un bouton d'un contrôleur à un réglage du bloc, en un clic.
//

import SwiftUI

struct ReglagesMIDI: View {
    let noeud: Noeud
    @State private var cle = ""
    private let midi = PiloteMIDI.shared

    /// Réglages pilotables par bloc, avec leur nom affiché.
    static func cles(_ t: TypeModule) -> [(String, String)] {
        switch t {
        case .volume: [("gainDB", L("Volume", "Volume")), ("muet", L("Mute", "Couper le son"))]
        case .porte: [("porteSeuilDB", L("Opens above", "S'ouvre au-dessus de")), ("portePlageDB", L("Closed: lowers by", "Fermée : baisse de"))]
        case .deesseur: [("deesSeuilDB", L("Threshold", "Seuil")), ("deesReductionDB", L("At most", "Au plus"))]
        case .tonalite: [("tonaliteDB", L("Level", "Niveau"))]
        case .sortie: [("ecouteDirecte", L("Direct monitoring", "Écoute directe"))]
        default: []
        }
    }

    var body: some View {
        let liste = Self.cles(noeud.type)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("MIDI").font(.callout.weight(.semibold))
                Spacer()
                Text(midi.sources.isEmpty ? L("No controller", "Aucun contrôleur") : midi.sources.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            ForEach(midi.affectations(bloc: noeud.id)) { a in
                HStack(spacing: 6) {
                    Image(systemName: a.sorte == .cc ? "dial.medium" : "button.programmable").foregroundStyle(.secondary)
                    Text(a.nomControle).monospacedDigit()
                    Text("→ " + (liste.first { $0.0 == a.cle }?.1 ?? a.cle)).foregroundStyle(.secondary)
                    Spacer()
                    Button { midi.supprimer(a) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                        .help(L("Remove this assignment", "Retirer cette association"))
                }
                .font(.callout)
            }
            HStack(spacing: 8) {
                Picker(L("Setting", "Réglage"), selection: $cle) {
                    ForEach(liste, id: \.0) { Text($0.1).tag($0.0) }
                }
                .labelsHidden()
                .frame(maxWidth: 170)
                if let a = midi.apprentissage, a.bloc == noeud.id {
                    Button(L("Cancel", "Annuler")) { midi.annulerApprentissage() }
                    Text(L("Move a knob or press a button…", "Tourne un potard ou appuie sur un bouton…"))
                        .font(.caption).foregroundStyle(.orange)
                } else {
                    Button(L("Learn", "Apprendre")) { midi.apprendre(bloc: noeud.id, cle: cle.isEmpty ? (liste.first?.0 ?? "") : cle) }
                }
            }
            Text(L("A knob covers the whole range of the setting; a button switches an on/off setting.",
                   "Un potard parcourt toute la plage du réglage ; un bouton allume ou éteint un réglage oui/non."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { if cle.isEmpty { cle = liste.first?.0 ?? "" } }
    }
}
