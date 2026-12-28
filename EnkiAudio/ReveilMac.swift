//
//  ReveilMac.swift
//  Eko
//
//  Réveil du Mac pour les créneaux de la Programmation, comme le
//  « Scheduler » d'Audio Hijack. Un petit service système, installé une fois
//  avec le mot de passe administrateur, relit toutes les heures (et à chaque
//  changement) la liste des réveils qu'Eko écrit, et les confie à pmset.
//  Il ne fait rien d'autre : chaque ligne est vérifiée (une date, rien de
//  plus) avant d'aller à pmset.
//

import Foundation

enum ReveilMac {
    static let etiquette = "com.emm.EnkiAudio.reveil"
    static let dossierSysteme = "/Library/Application Support/EnkiAudio"
    static var script: String { dossierSysteme + "/reveil.sh" }
    static var plist: String { "/Library/LaunchDaemons/\(etiquette).plist" }
    static var installe: Bool { FileManager.default.fileExists(atPath: plist) }

    /// La liste lue par le service, dans le dossier d'Eko de l'utilisateur.
    static var fichierListe: URL {
        NomApp.support.appending(path: "reveils.txt")
    }

    /// Format de pmset : « 10/28/2026 19:59:00 ».
    static func formatPmset() -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM/dd/yyyy HH:mm:ss"
        return f
    }

    /// Réveils des 8 prochains jours : 1 minute avant chaque début de
    /// créneau, le temps que le Mac et ses cartes son se réveillent.
    static func prochains(_ creneaux: [Creneau], depuis: Date = .now, calendrier: Calendar = .current) -> [Date] {
        var dates = Set<Date>()
        for c in creneaux where c.actif && c.dureeMinutes > 0 {
            for jour in 0..<8 {
                guard let j = calendrier.date(byAdding: .day, value: jour, to: calendrier.startOfDay(for: depuis)),
                      c.jours.contains(calendrier.component(.weekday, from: j)),
                      let debut = calendrier.date(bySettingHour: c.heure, minute: c.minute, second: 0, of: j) else { continue }
                let reveil = debut.addingTimeInterval(-60)
                if reveil > depuis { dates.insert(reveil) }
            }
        }
        return dates.sorted()
    }

    /// Écrit la liste ; le service la relit tout de suite (il surveille le
    /// fichier). Sans service installé, la liste est prête pour plus tard.
    static func ecrireListe() {
        let session = Session.shared
        let tous = session.profils.flatMap { session.automatismes(de: $0).creneaux }
        let f = formatPmset()
        let texte = prochains(tous).map { f.string(from: $0) }.joined(separator: "\n") + "\n"
        try? FileManager.default.createDirectory(at: fichierListe.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? texte.write(to: fichierListe, atomically: true, encoding: .utf8)
    }

    /// Le script du service. Il retient les réveils qu'il a confiés à pmset
    /// pour retirer ceux qui ne sont plus demandés, sans toucher aux autres.
    static func texteScript(liste: String) -> String {
        """
        #!/bin/bash
        # Réveils du Mac demandés par Eko (créneaux de la Programmation).
        LISTE='\(liste.replacingOccurrences(of: "'", with: ""))'
        FAITS="${ENKI_FAITS:-\(dossierSysteme)/faits.txt}"
        PMSET="${ENKI_PMSET:-/usr/bin/pmset}"
        touch "$FAITS"
        DATE='^[0-9]{2}/[0-9]{2}/[0-9]{4} [0-9]{2}:[0-9]{2}:[0-9]{2}$'
        VOULUS=""
        if [ -f "$LISTE" ]; then
          while IFS= read -r l; do
            [[ "$l" =~ $DATE ]] && VOULUS="$VOULUS$l"$'\\n'
          done < "$LISTE"
        fi
        # Retirés de la liste : on annule chez pmset.
        while IFS= read -r l; do
          [[ "$l" =~ $DATE ]] || continue
          printf '%s' "$VOULUS" | grep -qxF "$l" || "$PMSET" schedule cancel wake "$l" EnkiAudio 2>/dev/null
        done < "$FAITS"
        # Nouveaux : confiés à pmset une seule fois.
        NOUVEAUX=""
        while IFS= read -r l; do
          [ -z "$l" ] && continue
          grep -qxF "$l" "$FAITS" || "$PMSET" schedule wake "$l" EnkiAudio 2>/dev/null
          NOUVEAUX="$NOUVEAUX$l"$'\\n'
        done <<< "$VOULUS"
        printf '%s' "$NOUVEAUX" > "$FAITS"
        exit 0
        """
    }

    static func textePlist(liste: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key><string>\(etiquette)</string>
            <key>ProgramArguments</key><array><string>/bin/bash</string><string>\(script)</string></array>
            <key>RunAtLoad</key><true/>
            <key>StartInterval</key><integer>3600</integer>
            <key>WatchPaths</key><array><string>\(liste)</string></array>
        </dict>
        </plist>
        """
    }

    /// Installe le service (mot de passe administrateur). « OK » ou l'erreur.
    static func installer() -> String {
        ecrireListe()
        let tmp = FileManager.default.temporaryDirectory.appending(path: "enki-reveil-\(UUID().uuidString.prefix(6))", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let s = tmp.appending(path: "reveil.sh"), p = tmp.appending(path: "reveil.plist")
        do {
            try texteScript(liste: fichierListe.path).write(to: s, atomically: true, encoding: .utf8)
            try textePlist(liste: fichierListe.path).write(to: p, atomically: true, encoding: .utf8)
        } catch { return error.localizedDescription }
        let r = Pilote.executerEnAdministrateur("""
            mkdir -p '\(dossierSysteme)' && cp '\(s.path)' '\(script)' && chown root:wheel '\(script)' && chmod 755 '\(script)' \
            && cp '\(p.path)' '\(plist)' && chown root:wheel '\(plist)' && chmod 644 '\(plist)' \
            && (launchctl bootout system/\(etiquette) 2>/dev/null; launchctl bootstrap system '\(plist)')
            """)
        Journal.shared.log("Réveil du Mac : installation → \(r)")
        return r
    }

    /// Retire le service et annule les réveils qu'il avait demandés.
    static func desinstaller() -> String {
        let r = Pilote.executerEnAdministrateur("""
            launchctl bootout system/\(etiquette) 2>/dev/null; \
            if [ -f '\(dossierSysteme)/faits.txt' ]; then while IFS= read -r l; do [ -n "$l" ] && /usr/bin/pmset schedule cancel wake "$l" EnkiAudio; done < '\(dossierSysteme)/faits.txt'; fi; \
            rm -f '\(plist)'; rm -rf '\(dossierSysteme)'
            """)
        Journal.shared.log("Réveil du Mac : désinstallation → \(r)")
        return r
    }
}
