//
//  VisuelTranscription.swift
//  Eko
//
//  Le bloc Transcription (refait le 28/10, 10 h 20) : tout le texte, qui
//  défile tout seul pendant la reconnaissance, corrigeable dans le bloc, et
//  une barre d'actions : copier, enregistrer sous, afficher le fichier.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct VisuelTranscription: View {
    let id: UUID
    let noeud: Noeud
    let vivant: Bool
    private let transcriptions = Transcriptions.shared
    @State private var edition = false
    @State private var copie = false
    @FocusState private var focalise: Bool

    private var document: String { transcriptions.document(id) }
    private var provisoire: String { transcriptions.provisoire(id) }

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if edition {
                    TextEditor(text: Binding(get: { transcriptions.document(id) },
                                             set: { transcriptions.modifierDocument(id, $0) }))
                        .font(.system(size: 12))
                        .scrollContentBackground(.hidden)
                        .focused($focalise)
                        .onAppear { focalise = true }
                } else {
                    lecture
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.primary.opacity(edition ? 0.07 : 0.035), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(edition ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1)
            }
            barre
        }
    }

    /// Lecture : le texte sélectionnable, le provisoire en gris, et le
    /// défilement qui suit le dernier mot tant qu'on ne corrige pas.
    private var lecture: some View {
        ScrollViewReader { lecteur in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if document.isEmpty && provisoire.isEmpty {
                        Text(vivant ? L("Waiting for speech", "En attente de parole") : L("The text will appear here.", "Le texte s'affichera ici."))
                            .foregroundStyle(.secondary)
                    } else {
                        let suite = provisoire.isEmpty ? "" : (document.isEmpty ? "" : " ") + provisoire
                        Text("\(Text(verbatim: document))\(Text(verbatim: suite).foregroundStyle(.secondary))")
                            .textSelection(.enabled)
                    }
                    Color.clear.frame(height: 1).id("fin")
                }
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.automatic)
            .onChange(of: document.count + provisoire.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { lecteur.scrollTo("fin", anchor: .bottom) }
            }
            .onAppear { lecteur.scrollTo("fin", anchor: .bottom) }
        }
        .onTapGesture(count: 2) { edition = true }
        .accessibilityAction(named: L("Edit the Text", "Modifier le texte")) { edition = true }
    }

    private var barre: some View {
        HStack(spacing: 2) {
            Text(L("\(mots) words", "\(mots) mots"))
                .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
            Spacer(minLength: 4)
            bouton(edition ? "checkmark" : "pencil", edition ? L("Done", "Terminé") : L("Edit the text (or double-click it)", "Corriger le texte (ou double-clic dessus)")) {
                edition.toggle()
            }
            bouton(copie ? "checkmark" : "doc.on.doc", L("Copy the text", "Copier le texte")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(document, forType: .string)
                copie = true
                Task { try? await Task.sleep(for: .seconds(1.2)); copie = false }
            }
            .disabled(document.isEmpty)
            bouton("square.and.arrow.down", L("Save as…", "Enregistrer sous…")) { enregistrerSous() }
                .disabled(document.isEmpty)
            bouton("arrow.up.forward.app", L("Show the file in the Finder", "Afficher le fichier dans le Finder")) {
                if let f = transcriptions.fichier(id), FileManager.default.fileExists(atPath: f.path) {
                    NSWorkspace.shared.activateFileViewerSelecting([f])
                }
            }
            .disabled(transcriptions.fichier(id).map { !FileManager.default.fileExists(atPath: $0.path) } ?? true)
        }
        // 18 points libres à droite : la poignée de taille, posée dans le
        // coin du bloc, ne recouvre plus le dernier bouton (et l'inverse).
        .padding(.trailing, 18)
    }

    private var mots: Int { document.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count }

    private func bouton(_ symbole: String, _ aide: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbole)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 24, height: 20)
                .contentShape(Rectangle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.borderless)
        .help(aide)
        .accessibilityLabel(aide)
    }

    private func enregistrerSous() {
        let p = NSSavePanel()
        p.allowedContentTypes = [.plainText]
        p.canCreateDirectories = true
        p.nameFieldStringValue = transcriptions.fichier(id)?.lastPathComponent ?? "Transcription.txt"
        if let dossier = transcriptions.fichier(id)?.deletingLastPathComponent() { p.directoryURL = dossier }
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            try (document + "\n").write(to: u, atomically: true, encoding: .utf8)
            Journal.shared.log("Transcription enregistrée sous \(u.path)")
        } catch {
            Journal.shared.log("ERREUR : transcription non enregistrée sous \(u.path), \(error.localizedDescription)")
        }
    }
}
