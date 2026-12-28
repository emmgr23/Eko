# Interface de pilotage d'Eko

Version 1 du protocole (29/10). Sert à la Stream Deck, aux plugins et à n'importe quel outil.

## Connexion

- WebSocket sur `ws://127.0.0.1:4470`, sur le Mac lui-même seulement.
- Réglages › Avancé › Pilotage : interrupteur, adresse, nombre de clients.
- Messages texte, un objet JSON par message, 1 Mo au plus.

## Messages

À la connexion, Eko envoie :

```json
{"op":"hello","api":"enki","version":1,"app":"1.0","commands":17}
```

Requête du client (`id` libre, nombre ou texte, rendu tel quel) :

```json
{"op":"request","id":7,"command":"session.start","params":{"profile":"Film"}}
```

Réponse :

```json
{"op":"response","id":7,"ok":true,"result":{"profile":"Film","running":true,"starting":false,"background":[]}}
{"op":"response","id":7,"ok":false,"error":{"code":"not_found","message":"Profile “Flim” not found."}}
```

Événement, après `events.subscribe` :

```json
{"op":"event","event":"session.state","data":{"profile":"Film","running":true,"starting":false,"background":[]}}
```

Codes d'erreur : `bad_request`, `unknown_command`, `missing_param`, `not_found`, `invalid_value`, `internal`.

## Évolution sans casse

- Les champs inconnus sont ignorés des deux côtés ; une sorte de message inconnue (`op`) est ignorée.
- Ajouter une commande, un événement ou un champ ne change pas `version`. Elle ne monte que si un changement casse un client existant.
- Chaque commande dit dans `api.describe` depuis quelle version elle existe (`since`).
- Les sortes de câbles (`media`) sont des noms ouverts : `sound`, `image`, `data` aujourd'hui, d'autres demain. Un client doit accepter un nom qu'il ne connaît pas.
- Les plugins ajouteront leurs commandes sous `plugin.<identifiant>.<nom>`.

## Commandes (version 1)

`api.describe` donne la liste à jour, avec les paramètres.

| Commande | Paramètres | Rend |
|---|---|---|
| `api.describe` | | commandes, événements, sortes de câbles |
| `api.echo` | n'importe lesquels | les mêmes |
| `events.subscribe` | `events` : liste de noms ou motifs (`session.*`, `*`) | les abonnements ; envoie aussitôt l'état actuel |
| `events.unsubscribe` | `events` (facultatif) | les abonnements restants |
| `session.state` | | profil de la fenêtre, en marche, démarrage, arrière-plan |
| `session.start` | `profile` (facultatif) | l'état |
| `session.stop` | `profile` (facultatif) | l'état |
| `session.toggle` | | l'état |
| `profiles.list` | | `name`, `window`, `running` |
| `profiles.open` | `name` | l'état |
| `blocks.list` | | `id`, `name`, `type`, `inputs`, `output` |
| `blocks.settings` | `block` (id ou nom) | tous les réglages |
| `blocks.set` | `block`, `key`, `value` | la nouvelle valeur |
| `blocks.level` | `block` (facultatif) | `left`, `right` en dBFS (-120 : silence) |
| `recorders.split` | | nombre d'enregistreurs coupés |
| `recorders.pause` | `paused` (facultatif) | nombre d'enregistreurs |
| `recorders.state` | | `active`, `paused` |
| `scene.layers` | `block` | chaque calque : `layer` (1 au fond), `source`, `x`, `y`, `width`, `height`, `visible`, `opacity` |
| `scene.layer.set` | `block`, `layer`, puis `x`, `y`, `width`, `height`, `visible`, `opacity` (facultatifs) | le calque |
| `scene.layer.toggle` | `block`, `layer` | le calque |
| `scenes.list` | `block` (Sélecteur de scènes) | les 6 scènes : numéro, nom du bloc relié, reliée, à l'antenne |
| `scenes.select` | `block`, `scene` (1 à 6) ou `name` | la scène mise à l'antenne, avec la transition du bloc |
| `scenes.next` | `block` | la scène reliée suivante mise à l'antenne (après la dernière, la première) |
| `scenes.thumbnail` | `block`, `scene` | image de touche 144 × 144 en JPEG (adresse data:), cadre rouge à l'antenne |
| `capture.take` | `block` (facultatif) | prend une image avec un module Capture d'image, ou avec tous ; session en marche |
| `quick.screenshot` | `target` (`screen`, `area`, `app`), `app` | capture rapide sans profil, dans Images › Eko et le presse-papiers |
| `quick.record` | `target`, `app` | démarre une vidéo rapide, ou arrête celle en cours ; dans Films › Eko |
| `modules.types` | | chaque type de module : famille, onglet, entrées, sortie |

## Événements (version 1)

| Événement | Quand |
|---|---|
| `session.state` | à l'abonnement, puis à chaque changement |
| `profiles.changed` | à l'abonnement, puis quand la liste change |
| `levels` | 10 fois par seconde pendant que le profil de la fenêtre tourne |
| `blocks.changed` | quand des réglages de blocs changent (dans Eko, par un script, par un autre client) ; chaque bloc avec ses réglages |
| `recorders.state` | à l'abonnement, puis à chaque changement (pause, reprise, démarrage) |

## Essai rapide

Dans le Terminal, avec `websocat` :

```
websocat ws://127.0.0.1:4470
{"op":"request","id":1,"command":"session.state"}
```
