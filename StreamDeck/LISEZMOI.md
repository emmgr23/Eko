# Plugin Stream Deck d'Enki

Il pilote Enki par son interface de pilotage (`ws://127.0.0.1:4470`, voir PILOTAGE.md à la racine du projet).

## Installer

Double-cliquer `dist/com.emm.enki.streamDeckPlugin`. Le logiciel Stream Deck (7.1 ou plus) l'installe, et la catégorie « Enki » apparaît dans la liste des actions. Il faut aussi que Réglages › Avancé › Pilotage soit activé dans Enki (c'est le réglage par défaut).

## Actions

| Action | Touche ou molette | Ce qu'elle fait |
|---|---|---|
| Démarrer / Arrêter | touche | Profil de la fenêtre ou profil choisi ; rouge pendant qu'il tourne |
| Ouvrir un profil | touche | L'ouvre dans la fenêtre ; allumée tant qu'il y est |
| Vumètre | touche | Niveau gauche et droite en direct ; un appui démarre ou arrête |
| Réglage d'un bloc | touche | Bascule un interrupteur (sourdine…) ou pose une valeur (gain…) |
| Nouveau fichier | touche | Les enregistreurs commencent un nouveau fichier |
| Pause de l'enregistrement | touche | Pause ou reprise des enregistreurs |
| Commande Enki | touche | N'importe quelle commande d'Enki, avec ses paramètres JSON, y compris celles des futurs plugins |
| Scène | touche | Met à l'antenne une scène d'un Sélecteur de scènes ; la touche montre son aperçu en direct (une image par seconde), encadré de rouge à l'antenne |
| Molette d'un bloc | Stream Deck + | Tourner : un réglage numérique (gain du Volume par défaut) ; appui ou toucher : un interrupteur (sourdine par défaut) |

Enki fermé : les touches affichent « Enki ? » ; le plugin le retrouve seul dès qu'il est rouvert (toutes les 2 s).

## Fabriquer

Avec Node.js 24 ou plus :

```
npm install
npm run build        # compile src/ dans com.emm.enki.sdPlugin/bin/plugin.js
npm test             # essai de bout en bout, faux Enki et fausse Stream Deck
npx streamdeck pack com.emm.enki.sdPlugin --output dist
```

Les icônes sont dessinées par `outils/icones.cjs` (SVG rendus en PNG 1x et 2x).
