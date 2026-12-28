//
//  JournalView.swift
//  Eko
//

import SwiftUI
import AppKit

struct JournalView: View {
    enum Vue: String, CaseIterable, Identifiable {
        case live, today
        var id: Self { self }
        var titre: String { self == .live ? "Live" : L("Today", "Aujourd'hui") }
    }

    @State private var vue: Vue = .live
    @State private var copie = false
    private let journal = Journal.shared

    private var lignes: [String] { vue == .live ? journal.live : journal.today }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker(L("Log view", "Vue du journal"), selection: $vue) {
                    ForEach(Vue.allCases) { Text($0.titre).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)

                Text(L("\(lignes.count) lines", "\(lignes.count) lignes"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer()

                Button(copie ? L("Copied", "Copié") : L("Copy", "Copier")) {
                    guard Journal.copier(lignes) else { return }
                    // En direct : copié, donc vidé (31/10), tout reste dans Aujourd'hui.
                    if vue == .live { journal.effacerLive() }
                    copie = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copie = false }
                }
                if vue == .live {
                    Button(L("Clear", "Effacer")) { journal.effacerLive() }
                }
            }
            .padding(12)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(lignes.enumerated()), id: \.offset) { i, ligne in
                            Text(ligne)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(i)
                        }
                    }
                    .textSelection(.enabled)
                    .padding(12)
                }
                .defilementFin()
                .onChange(of: lignes.count) { _, n in
                    if n > 0 { proxy.scrollTo(n - 1, anchor: .bottom) }
                }
            }
        }
        .frame(minWidth: 640, minHeight: 360)
        .preferredColorScheme(Apparence.shared.theme.schema)
    }
}
