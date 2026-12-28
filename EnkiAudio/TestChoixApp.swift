//
//  TestChoixApp.swift
//  Eko
//
//  La liste des apps suit l'ouverture et la fermeture d'une app : Échecs
//  est lancée masquée, sans prendre la main, puis quittée. On vérifie aussi
//  la lecture de l'identifiant d'une app choisie dans le Finder, et qu'une
//  app fermée peut être captée (la prise attend qu'elle joue).
//

#if DEBUG
import AppKit

extension TestAudio {
    func testerChoixApp() async {
        let journal = Journal.shared
        let liste = ListeApps.shared
        let bundle = "com.apple.Chess"
        let url = URL(fileURLWithPath: "/System/Applications/Chess.app")
        var bilan: [String] = []
        var ok = true
        func verifier(_ nom: String, _ c: Bool, _ d: String) { ok = ok && c; bilan.append("\(nom) \(c ? "OK" : "ÉCHEC") (\(d))") }

        let lu = Bundle(url: url)?.bundleIdentifier
        verifier("Identifiant lu depuis le .app", lu == bundle, lu ?? "rien")

        guard !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == bundle }) else {
            journal.log("TEST CHOIX D'APP : Échecs déjà ouvert, test de la liste sauté")
            return
        }
        // App fermée : la prise doit se poser sans erreur, avec 0 processus.
        do {
            let c = try CaptureProcessus(bundle: bundle, couper: false)
            verifier("Capture d'une app fermée", c.objets.isEmpty, "\(c.objets.count) processus, prise posée")
        } catch {
            verifier("Capture d'une app fermée", false, "\(error)")
        }

        let avant = liste.contient(bundle)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.hides = true
        let app = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
        var t = 0
        while !liste.contient(bundle) && t < 50 { try? await Task.sleep(for: .milliseconds(100)); t += 1 }
        let apparue = liste.contient(bundle)
        verifier("Liste après ouverture", !avant && apparue, "absente avant, \(apparue ? "présente" : "ABSENTE") après \(t * 100) ms")
        app?.terminate()
        t = 0
        while liste.contient(bundle) && t < 50 { try? await Task.sleep(for: .milliseconds(100)); t += 1 }
        verifier("Liste après fermeture", !liste.contient(bundle), "retirée après \(t * 100) ms")
        journal.log("TEST CHOIX D'APP \(ok ? "OK" : "ÉCHEC") : " + bilan.joined(separator: " ; "))
    }
}
#endif
