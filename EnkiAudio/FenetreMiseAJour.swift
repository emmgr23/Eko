//
//  FenetreMiseAJour.swift
//  Eko
//
//  LA PETITE FENÊTRE DE MISE À JOUR (29/12), comme celle de Vigyl : « Mise à
//  jour disponible », la version, le choix Annuler ou Mettre à jour, puis la
//  barre du téléchargement et « Installation ». Tous les chemins y mènent :
//  le clic droit sur l'icône de la barre des menus, la carte du panneau, les
//  Réglages.
//
//  Et LE MENU DU CLIC DROIT sur l'icône de la barre des menus : emm, 29/12,
//  « clic droit et là on aurait la possibilité de cliquer sur le bouton
//  Update ». La ligne de mise à jour est toujours là : prête, elle installe ;
//  sinon elle cherche.
//

import AppKit
import SwiftUI

@MainActor final class FenetreMiseAJour {
    static let shared = FenetreMiseAJour()
    private var panneau: NSPanel?

    func ouvrir() {
        let p = panneau ?? creer()
        panneau = p
        if !p.isVisible {
            // Au tiers haut de l'écran où est la souris (22 % sous le haut) :
            // là où macOS pose ses propres questions.
            let e = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
            if let z = e?.visibleFrame { p.setFrameTopLeftPoint(NSPoint(x: z.midX - p.frame.width / 2, y: z.maxY - z.height * 0.22)) }
        }
        NSApp.activate()
        p.makeKeyAndOrderFront(nil)
    }
    func fermer() { panneau?.orderOut(nil) }

    private func creer() -> NSPanel {
        let c = NSHostingController(rootView: VueMiseAJour(fermer: { FenetreMiseAJour.shared.fermer() }))
        c.sizingOptions = .preferredContentSize
        // Sans quoi macOS ajoute la hauteur de la barre de titre, invisible ici.
        c.safeAreaRegions = []
        let p = NSPanel(contentViewController: c)
        p.styleMask = [.titled, .fullSizeContentView]
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.layoutIfNeeded()
        return p
    }

    static func titre(_ e: MisesAJour.Etape) -> String {
        switch e {
        case .telechargement: L("Downloading the new version", "Téléchargement de la nouvelle version")
        case .verification: L("Checking the signature", "Vérification de la signature")
        case .installation: L("Installing", "Installation")
        }
    }
    static func detail(_ e: MisesAJour.Etape) -> String {
        switch e {
        case .telechargement, .verification: L("Eko keeps playing.", "Eko continue de jouer.")
        case .installation: L("Eko will close and reopen. The sound stops for a moment.", "Eko va se fermer et se rouvrir. Le son s'arrête un instant.")
        }
    }
    /// En mégaoctets, dans la langue d'Eko (ByteCountFormatter suit celle
    /// du Mac : « 31,5 MB » sortait dans la fenêtre en français, 29/12).
    static func taille(_ octets: Int) -> String {
        let mo = Double(octets) / 1_000_000
        let texte = String(format: mo < 100 ? "%.1f" : "%.0f", mo)
        return L("\(texte) MB", "\(texte.replacingOccurrences(of: ".", with: ",")) Mo")
    }
}

struct VueMiseAJour: View {
    let fermer: () -> Void
    private let maj = MisesAJour.shared

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 60, height: 60).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) { contenu }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 20)
        .frame(width: 440)
        .onExitCommand { if case .enCours = maj.installation { return }; fermer() }
    }

    @ViewBuilder private var contenu: some View {
        if maj.recherche {
            titre(L("Looking for a new version", "Recherche d'une nouvelle version"))
            ProgressView().progressViewStyle(.linear).padding(.top, 16)
            boutons { Button(L("Cancel", "Annuler")) { fermer() }.keyboardShortcut(.cancelAction) }
        } else {
            switch maj.installation {
            case .enCours(let e): progres(e)
            case .echec(let t):
                titre(L("Update stopped", "Mise à jour arrêtée"))
                texte(L("Nothing changed: \(t).", "Rien n'a changé : \(t)."))
                boutons {
                    Button(L("Close", "Fermer")) { fermer() }.keyboardShortcut(.cancelAction)
                    Button(L("Retry", "Réessayer")) { maj.installer() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            case .aucune:
                if maj.prete, let v = maj.publiee { disponible(v) } else { reponse }
            }
        }
    }

    // MARK: Les trois temps

    @ViewBuilder private func disponible(_ v: InstallationMiseAJour.Publiee) -> some View {
        titre(L("Update available", "Mise à jour disponible"))
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: "Eko \(v.numero), \(FenetreMiseAJour.taille(v.octets))").font(.system(size: 13, weight: .medium))
            Text(L("You have version \(maj.versionInstallee).", "Tu as la version \(maj.versionInstallee).")).font(.system(size: 12.5)).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
        if !v.notes.isEmpty {
            // Le texte de GitHub, tel quel : ni lien ni mise en forme, il vient d'ailleurs.
            ScrollView {
                Text(verbatim: v.notes).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .frame(height: 120)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10, style: .continuous))
            .padding(.top, 14)
        }
        if Session.shared.enregistreEnCours {
            texte(L("A recording is in progress: Eko will ask before closing.", "Un enregistrement est en cours : Eko demandera avant de se fermer."))
        }
        boutons {
            Button(L("Cancel", "Annuler")) { fermer() }.keyboardShortcut(.cancelAction)
            Button(L("Update", "Mettre à jour")) { maj.installer() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private func progres(_ e: MisesAJour.Etape) -> some View {
        HStack(alignment: .firstTextBaseline) {
            titre(FenetreMiseAJour.titre(e))
            Spacer(minLength: 12)
            Text(verbatim: "\(Int(maj.avancement * 100)) %").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
        }
        ProgressView(value: maj.avancement)
            .progressViewStyle(.linear)
            .animation(.linear(duration: 0.12), value: maj.avancement)
            .padding(.top, 14)
            .accessibilityLabel(FenetreMiseAJour.titre(e))
        texte(FenetreMiseAJour.detail(e))
        boutons {
            // Plus possible une fois l'échange commencé : il tient en un instant.
            Button(L("Cancel", "Annuler")) { maj.annuler(); fermer() }.keyboardShortcut(.cancelAction)
                .disabled(e == .installation)
        }
    }

    @ViewBuilder private var reponse: some View {
        switch maj.etat {
        case .aJour, .disponible:
            titre(L("Eko \(maj.versionInstallee) is the latest version.", "Eko \(maj.versionInstallee) est la dernière version."))
        case .aucunePublication:
            titre(L("No version of Eko is published on GitHub yet.", "Aucune version d'Eko n'est publiée sur GitHub pour l'instant."))
        case .erreur(let e):
            titre(L("GitHub could not be reached", "GitHub n'a pas pu être joint"))
            texte(e)
        case .inconnu, .verification:
            titre(L("No answer yet, try again in a moment.", "Pas de réponse, réessaie dans un moment."))
        }
        boutons { Button("OK") { fermer() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction) }
    }

    // MARK: Les pièces

    private func titre(_ t: String) -> some View {
        Text(t).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
    }
    private func texte(_ t: String) -> some View {
        Text(t).font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
    }
    private func boutons<B: View>(@ViewBuilder _ b: () -> B) -> some View {
        HStack(spacing: 10) { Spacer(); b() }.padding(.top, 20)
    }
}

// MARK: - Le menu du clic droit

/// LE CLIC DROIT SUR L'ICÔNE DE LA BARRE DES MENUS. L'icône est à SwiftUI
/// (`MenuBarExtra`), qui n'a pas de clic droit : une écoute d'Eko sur ses
/// propres fenêtres le voit passer, comme dans Vigyl (la fenêtre de l'icône
/// est une « NSStatusBarWindow »).
@MainActor final class MenuBarre: NSObject {
    static let shared = MenuBarre()
    private var ecoute: Any?

    func ecouter() {
        guard ecoute == nil else { return }
        ecoute = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { e in
            MenuBarre.shared.clicDroit(e) ? nil : e
        }
    }

    private func clicDroit(_ e: NSEvent) -> Bool {
        guard let f = e.window, f.className.contains("StatusBar"), let vue = f.contentView else { return false }
        Journal.shared.log("Barre des menus : clic droit sur l'icône")
        montrer(sous: vue)
        return true
    }

    func menu() -> NSMenu {
        let menu = NSMenu()
        func ajouter(_ titre: String, _ symbole: String, _ geste: Selector) {
            let i = NSMenuItem(title: titre, action: geste, keyEquivalent: "")
            i.target = self
            i.image = NSImage(systemSymbolName: symbole, accessibilityDescription: nil)
            menu.addItem(i)
        }
        ajouter(L("Open Eko", "Ouvrir Eko"), "macwindow", #selector(ouvrir))
        menu.addItem(.separator())
        let maj = MisesAJour.shared
        switch maj.installation {
        case .enCours: ajouter(L("Update in progress…", "Mise à jour en cours…"), "arrow.down.circle.dotted", #selector(voir))
        case .echec: ajouter(L("Retry the update", "Réessayer la mise à jour"), "arrow.clockwise.circle", #selector(voir))
        case .aucune:
            if maj.prete, let v = maj.publiee {
                ajouter(L("Update to Eko \(v.numero)…", "Mettre à jour vers Eko \(v.numero)…"), "arrow.down.circle.fill", #selector(voir))
            } else {
                ajouter(L("Check for Updates…", "Chercher une mise à jour…"), "arrow.down.circle", #selector(chercher))
            }
        }
        menu.addItem(.separator())
        ajouter(L("Quit Eko", "Quitter Eko"), "power", #selector(quitter))
        return menu
    }

    func montrer(sous vue: NSView) {
        // 4 points sous l'icône, comme les menus de la barre.
        menu().popUp(positioning: nil, at: NSPoint(x: 0, y: vue.isFlipped ? vue.bounds.maxY + 4 : vue.bounds.minY - 4), in: vue)
    }

    @objc private func ouvrir() { Ouvreur.ouvrirFenetre() }
    @objc private func voir() { FenetreMiseAJour.shared.ouvrir() }
    @objc private func chercher() { MisesAJour.shared.chercherMaintenant(); FenetreMiseAJour.shared.ouvrir() }
    @objc private func quitter() { NSApp.terminate(nil) }
}
