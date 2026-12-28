//
//  Notifications.swift
//  Eko
//
//  Notifications de macOS (14/11) : un larsen évité doit se voir même
//  quand la fenêtre d'Eko est cachée derrière le logiciel de stream.
//

import UserNotifications

enum Notifications {
    /// Envoie tout de suite ; l'autorisation est demandée au premier envoi.
    static func envoyer(titre: String, texte: String) {
        let centre = UNUserNotificationCenter.current()
        Task {
            let accord = (try? await centre.requestAuthorization(options: [.alert, .sound])) ?? false
            guard accord else { return }
            let contenu = UNMutableNotificationContent()
            contenu.title = titre
            contenu.body = texte
            try? await centre.add(UNNotificationRequest(identifier: UUID().uuidString, content: contenu, trigger: nil))
        }
    }
}
