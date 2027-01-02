<p align="center">
  <img src="docs/images/icon.png" width="96" alt="Icône d'Eko">
</p>

<h1 align="center">Eko</h1>

<p align="center">
  Une app audio gratuite et open source pour macOS.<br>
  Capte le son de n'importe quelle app ou carte son, traite-le, et envoie-le vers n'importe quelle enceinte, carte virtuelle ou enregistrement.
</p>

<p align="center">
  <img alt="macOS 27" src="docs/images/badges/macos.svg">
  <img alt="Swift et SwiftUI" src="docs/images/badges/swift.svg">
  <img alt="Licence GPL v3" src="docs/images/badges/license.svg">
</p>

<p align="center">
  <a href="https://github.com/emmgr23/Eko/releases/latest/download/Eko-1.0.dmg"><b>Télécharger</b></a> ·
  <a href="#installer">Installer</a> ·
  <a href="#vie-privée">Vie privée</a> ·
  <a href="#le-construire-soi-même">Le construire</a> ·
  <a href="README.md">English</a>
</p>

## Tout ce que fait Eko

<table>
  <tr>
    <td width="33%" valign="top"><a href="#le-canevas"><b>Canevas</b></a><br>Sources, effets et sorties, reliés par des câbles. Chaque bloc montre son son en direct.</td>
    <td width="33%" valign="top"><a href="#40-modules"><b>40 modules</b></a><br>Égaliseur, compresseur, limiteur, porte, dé-esseur, mixeur, ducking, vumètres…</td>
    <td width="33%" valign="top"><a href="#capter-nimporte-quelle-app"><b>Capter une app</b></a><br>Une app, plusieurs, ou tout le Mac. Sans carte virtuelle.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#cartes-son-virtuelles"><b>Cartes virtuelles</b></a><br>Son propre pilote, et jusqu'à 16 cartes que tu nommes. Sans BlackHole.</td>
    <td width="33%" valign="top"><a href="#effets-par-app"><b>Effets par app</b></a><br>Volume, égaliseur 10 bandes et boost pour chaque app, depuis la barre des menus.</td>
    <td width="33%" valign="top"><a href="#plusieurs-sorties"><b>Plusieurs sorties</b></a><br>Deux enceintes en même temps, leurs retards alignés.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#surround-et-3d"><b>Surround et 3D</b></a><br>De 2.1 à 7.1.4, stéréo vers surround, 3D au casque.</td>
    <td width="33%" valign="top"><a href="#une-voix-propre"><b>Une voix propre</b></a><br>Voix nette, bruit appris, porte, dé-esseur, écho et larsen.</td>
    <td width="33%" valign="top"><a href="#plugins"><b>Plugins</b></a><br>Audio Units et VST3. Glisse une Audio Unit pour l'installer.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#enregistrer"><b>Enregistrer</b></a><br>Six formats, nouveau fichier toutes les N minutes, silences retirés, tes noms de fichiers.</td>
    <td width="33%" valign="top"><a href="#éditeur"><b>Éditeur</b></a><br>Couper, fondus, normaliser, appliquer un effet, marqueurs et chapitres YouTube.</td>
    <td width="33%" valign="top"><a href="#transcription"><b>Transcription</b></a><br>En direct, sur le Mac, avec Whisper ou Apple. Sous-titres en .srt.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#time-shift"><b>Time Shift</b></a><br>Mettre en pause et reculer le son en direct, jusqu'à 5 minutes.</td>
    <td width="33%" valign="top"><a href="#diffusion"><b>Diffusion</b></a><br>Envoyer le mix vers un serveur de radio Icecast.</td>
    <td width="33%" valign="top"><a href="#profils"><b>Profils</b></a><br>Plusieurs à la fois. L'un s'ouvre tout seul quand tu branches une carte.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#programmation-et-actions"><b>Programmation</b></a><br>Démarrer un profil aux jours et heures choisis, Mac réveillé s'il le faut.</td>
    <td width="33%" valign="top"><a href="#programmation-et-actions"><b>Actions</b></a><br>Après un enregistrement : copie MP3, ajout à Musique, un Raccourci ou un script.</td>
    <td width="33%" valign="top"><a href="#pilotage"><b>Pilotage</b></a><br>Stream Deck, apps faites pour OBS, MIDI, raccourcis, AppleScript.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><a href="#protection-des-haut-parleurs"><b>Protection</b></a><br>Une boucle s'arrête avant d'atteindre tes enceintes.</td>
    <td width="33%" valign="top"><a href="#barre-des-menus"><b>Barre des menus</b></a><br>Profils, cartes du Mac et leurs volumes, à un clic.</td>
    <td width="33%" valign="top"><a href="#demandes"><b>Demandes</b></a><br>Propose une fonction et vote, directement dans l'app.</td>
  </tr>
</table>

<p align="center">
  <img src="docs/images/overview.png" width="900" alt="Fenêtre d'Eko : la bibliothèque de modules, une chaîne de podcast sur le canevas, et les réglages du compresseur">
</p>

## Ce qui change

Sur Mac, aiguiller le son demande d'habitude plusieurs apps : une pour capter et traiter (comme Audio Hijack), une pour les cartes virtuelles (comme Loopback ou BlackHole), une pour le volume de chaque app (comme SoundSource). Eko fait les trois dans une seule fenêtre, et enregistre, édite et transcrit en plus.

- **Tout se voit.** Chaque bloc montre ce qui le traverse : forme d'onde, niveau, réduction de gain, courbe de l'égaliseur.
- **Il protège tes enceintes.** Une boucle ou un son bloqué au maximum arrête le profil, et le bloc fautif passe en rouge.
- **Tout reste sur ton Mac.** Pas de compte, pas de serveur. La transcription tourne sur le Mac.
- **Gratuit et open source**, sous licence GPL v3.

---

# En détail

## Le canevas

Glisse un module de la bibliothèque sur le canevas, puis tire un câble de son rond droit vers un autre module. Lâche un câble dans le vide et une recherche s'ouvre avec les modules qui vont à cet endroit, les plus utilisés d'abord.

<p align="center">
  <img src="docs/images/canvas-search.png" width="340" alt="Recherche ouverte par un câble lâché dans le vide">
  &nbsp;
  <img src="docs/images/library-search.png" width="340" alt="Recherche dans la bibliothèque">
</p>

- Zoom sans limite, sélection de plusieurs blocs, duplication avec ⌥.
- Un bloc s'agrandit pour mieux voir son vumètre ou sa courbe.
- L'onglet Infos montre le chemin du son, de la source jusqu'à chaque sortie.

## 40 modules

<p align="center">
  <img src="docs/images/modules.png" width="760" alt="Tous les modules d'Eko, chacun avec son visuel en direct">
</p>

| Famille | Modules |
|---|---|
| **Sources** | Entrée audio, Application, Tout le Mac, Tonalité, Table de sons (8 sons en un clic) |
| **Effets** | Volume, Balance, Canaux, Panoramique, Largeur stéréo, Boost, Graves et aigus, Égaliseur 10 bandes, Égaliseur paramétrique, Filtre, Compresseur, Limiteur, Porte de bruit, Dé-esseur, Réduction de bruit, Voix nette, Anti-clics, Anti-ronflement, Délai, Filtre FIR, Time Shift |
| **Surround** | Surround (2.1 à 7.1.4), Vers surround, 3D au casque |
| **Mesure** | Vumètre, VU-mètre, Loudness (LUFS), Transcription |
| **Aiguillage** | Mixeur (5 entrées), Sélecteur d'entrée, Ducking |
| **Plugins** | Audio Unit, VST3 |
| **Sorties** | Sortie audio, Enregistreur, Diffusion |

Chaque module a ses réglages dans l'inspecteur, ses préréglages, et se pilote depuis une Stream Deck, un contrôleur MIDI ou un script.

## Capter n'importe quelle app

- **Application** : le son d'une seule app, Musique, Safari, Zoom ou une autre. Son son direct peut être coupé pour qu'elle ne joue plus que par Eko.
- **Tout le Mac** : tout ce que joue le Mac, sauf les apps que tu écartes.

Eko utilise la capture audio de macOS : pas de carte virtuelle, pas de changement de sortie. macOS affiche son rond violet pendant la capture.

## Cartes son virtuelles

<p align="center">
  <img src="docs/images/virtual-devices.png" width="480" alt="Réglages des cartes virtuelles d'Eko">
</p>

Eko installe sa propre carte virtuelle, **Eko**. Envoie-y le son d'une app, ou choisis-la comme micro dans OBS, Discord ou Zoom.

- **Jusqu'à 16 cartes en plus**, stéréo ou 8 canaux, avec le nom que tu veux : « Stream », « Discord », « Casque ». Une carte renommée reste choisie dans les apps qui l'utilisent.
- **Disposition des canaux** de la carte Eko, de la stéréo au 7.1.4.
- **Les touches de volume du Mac marchent** quand sa sortie est la carte Eko.

Installer le pilote demande ton mot de passe administrateur, dans une fenêtre de macOS. Eko ne le voit jamais.

## Effets par app

<p align="center">
  <img src="docs/images/app-effects.png" width="340" alt="Égaliseur et boost pour l'app Musique">
</p>

Depuis la barre des menus, chaque app qui joue du son a son volume, un égaliseur 10 bandes avec préréglages, et un boost qui remonte les passages faibles sans dépasser le plafond. Aucune chaîne à construire.

## Plusieurs sorties

<p align="center">
  <img src="docs/images/speakers.png" width="290" alt="Haut-parleurs d'une sortie">
  &nbsp;
  <img src="docs/images/output-delay.png" width="300" alt="Décalage d'une sortie">
</p>

Le même son sur un projecteur et sur ton Mac, ou sur deux enceintes dans deux pièces. Chaque sortie a ses haut-parleurs (stéréo, inversé, gauche seul, droite seul, mono, chaque côté avec son volume) et son décalage : Eko mesure le retard de chaque carte et les aligne, et tu peux ajuster à la main.

## Surround et 3D

<p align="center">
  <img src="docs/images/surround.png" width="560" alt="Bloc Surround en 7.1">
  &nbsp;
  <img src="docs/images/surround-714.png" width="290" alt="Disposition 7.1.4">
</p>

- **Surround** : quels canaux d'un film vont où, de 2.1 à 7.1.4 (lits Dolby Atmos).
- **Vers surround** : fabrique centre, caisson, côtés et arrière à partir d'un son stéréo.
- **3D au casque** : place chaque canal autour de ta tête.

## Une voix propre

<p align="center">
  <img src="docs/images/denoise.png" width="300" alt="Réduction de bruit automatique, ou apprise sur 3 secondes">
</p>

- **Voix nette** utilise le modèle appris de macOS : il garde la voix et retire ventilateur, clavier et rue.
- **Réduction de bruit** suit le bruit toute seule, ou l'apprend sur 3 secondes de silence et retire exactement celui-là.
- **Porte de bruit**, **Dé-esseur**, **Anti-clics**, **Anti-ronflement** (50 ou 60 Hz et harmoniques), **Compresseur**, **Limiteur**, et un vumètre **Loudness** avec sa cible (-14 LUFS pour YouTube et Spotify, -16 pour Apple Podcasts).
- **Annulation d'écho** (expérimentale) sur une entrée audio, avec le traitement de voix de macOS, quand on utilise les haut-parleurs et le micro du Mac.
- **Détection du larsen** sur les haut-parleurs du Mac : un sifflement est repéré dès qu'il naît, et un filtre étroit se pose dessus.

## Plugins

Chaque effet Audio Unit installé sur le Mac apparaît dans la bibliothèque, avec sa propre fenêtre. Les plugins VST3 marchent aussi. Dépose une Audio Unit (.component, installeur ou app de plugin) sur les réglages Plugins pour l'installer. Chaque plugin d'un autre développeur est vérifié avant d'entrer dans une session.

## Enregistrer

<p align="center">
  <img src="docs/images/recorder-settings.png" width="290" alt="Réglages de l'enregistreur">
  &nbsp;
  <img src="docs/images/file-naming.png" width="300" alt="Nom de fichier fait du profil, du bloc et de la date">
</p>

- **WAV, AIFF, Apple Lossless, FLAC, AAC, MP3**, 16 bits, 24 bits ou 32 bits flottants, avec tramage.
- **Nouveau fichier** toutes les N minutes ou tous les N Mo, **arrêt** après une durée ou une taille.
- **Silence** : gardé, retiré, nouveau fichier, ou arrêt de l'enregistrement.
- **Noms de fichiers** d'après un modèle : profil, bloc, source, date, heure.
- **Pause** et **nouveau fichier** pendant l'enregistrement, depuis le bloc, une touche de Stream Deck ou un script.
- **Étiquettes** écrites dans le fichier : titre, artiste, album, commentaire.
- Tous tes enregistrements dans une liste : écouter, montrer dans le Finder, ouvrir dans l'éditeur, ou glisser dans une autre app.

## Éditeur

<p align="center">
  <img src="docs/images/editor.png" width="820" alt="Éditeur d'Eko : une forme d'onde, une sélection, les outils et Voix nette prête à appliquer">
</p>

Ouvre n'importe quel fichier son, ou un enregistrement en un clic.

- **Supprimer, garder, silence, fondu d'entrée et de sortie, gain, normaliser**, avec annulation.
- **Tous les effets du canevas**, appliqués à la sélection ou à tout le fichier, avec écoute avant.
- **Analyse** : crête, loudness en LUFS, silences trouvés.
- **Transcription** du fichier, et **sous-titres** exportés en .srt.
- **Marqueurs**, copiés en chapitres YouTube, exportés en fiche cue, ou pour découper le fichier.

<p align="center">
  <img src="docs/images/editor-markers.png" width="820" alt="Onglet Marqueurs de l'éditeur">
</p>

## Transcription

<p align="center">
  <img src="docs/images/transcription.png" width="500" alt="Bloc Transcription qui écrit le texte">
</p>

Le bloc Transcription écrit ce qui est dit, au fur et à mesure, sur le Mac, sans réseau. Au choix, le moteur d'Apple ou un modèle Whisper local, de Tiny à Large v3 Turbo (téléchargé une fois). Donne à chaque bloc Transcription le nom d'un orateur, et Eko écrit aussi toute la conversation dans un seul fichier, chaque passage avec son heure et son orateur.

## Time Shift

Mets le son en direct en pause et reprends plus tard, recule ou avance de 10 secondes, reviens au direct. Jusqu'à 5 minutes gardées. Depuis le bloc, des raccourcis globaux ou une Stream Deck.

## Diffusion

Envoie le mix vers un serveur Icecast, en AAC, au débit choisi. Le bloc montre l'état de la connexion et le débit réel. Le mot de passe reste dans le trousseau de macOS.

## Profils

<p align="center">
  <img src="docs/images/profiles.png" width="300" alt="Profils : Movie dans la fenêtre, Podcast en arrière-plan">
</p>

Chaque profil est un canevas : Film, Podcast, Réunion. Plusieurs tournent en même temps, dans la fenêtre ou en arrière-plan. Un profil peut démarrer à l'ouverture d'Eko, ou s'ouvrir tout seul quand tu branches la carte sur laquelle il joue, et laisser la place au précédent quand tu la débranches.

## Programmation et actions

<p align="center">
  <img src="docs/images/automation.png" width="420" alt="Deux minuteurs et une règle qui fait une copie MP3 après chaque enregistrement">
</p>

- **Minuteurs** : un profil démarre aux jours et à l'heure choisis, puis s'arrête. Eko peut réveiller le Mac pour ça.
- **Actions** au démarrage ou à l'arrêt d'une session, à la fin d'un enregistrement ou quand une transcription est écrite : copie MP3, ajout à Musique, ouverture dans l'éditeur, un de tes Raccourcis, ou un script.

## Pilotage

<p align="center">
  <img src="docs/images/settings-control.png" width="480" alt="Réglages de pilotage">
</p>

- **Stream Deck** : un plugin est fourni. Démarrer et arrêter des profils, vumètres en direct sur les touches, réglages des blocs, enregistrement, molettes de la Stream Deck +.
- **Compatible OBS** : les apps et les touches de Stream Deck faites pour OBS pilotent Eko par obs-websocket. Les scènes sont tes profils, les entrées sont tes blocs Volume.
- **MIDI** : relie les boutons et potentiomètres d'un contrôleur aux réglages des blocs.
- **Raccourcis clavier** globaux, même avec Eko en arrière-plan.
- **AppleScript et JavaScript** : `tell application "Eko" to start`.
- **Une interface WebSocket locale** pour tes propres outils (`api.describe` liste toutes les commandes). Elle n'écoute que sur ce Mac.

## Protection des haut-parleurs

<p align="center">
  <img src="docs/images/speaker-protection.png" width="520" alt="Une sortie en rouge avec le message Boucle">
</p>

Si une sortie joue dans la carte que lit une entrée, le son reviendrait et monterait jusqu'à saturer. Eko voit la boucle avant qu'elle commence et refuse de démarrer le profil. Une sortie qui reste au maximum une demi-seconde est coupée. Le bloc fautif est entouré de rouge, avec la raison. Une carte débranchée est entourée aussi, sans rien arrêter.

## Barre des menus

Eko vit dans la barre des menus, son icône bouge avec le son. Un clic montre tes profils avec un bouton de démarrage chacun, la source, les effets et la sortie du profil de la fenêtre, et les cartes du Mac avec leurs volumes.

Quand une nouvelle version est publiée sur GitHub, l'icône clignote en rose et violet. Clic droit dessus, puis Mettre à jour : Eko télécharge la nouvelle version, vérifie qu'elle est signée par son développeur, prend sa place et se rouvre. Rien ne s'installe sans ton clic.

## Demandes

<p align="center">
  <img src="docs/images/requests.png" width="820" alt="Fenêtre Demandes : des idées avec leurs votes et leur statut">
</p>

Propose une fonction, vote pour celles que tu veux, suis leur statut (prévue, en cours, livrée) et discutes-en. Tout passe par iCloud d'Apple.

## Réglages

<p align="center">
  <img src="docs/images/settings-general.png" width="480" alt="Réglages généraux">
</p>

Anglais ou français, ouverture à la connexion, profil qui suit la carte branchée, dossiers des enregistrements, ton éditeur audio, raccourcis clavier, apparence de la fenêtre et de l'icône de la barre des menus.

---

## Installer

**Il faut** macOS 27 ou plus récent, sur un Mac avec puce Apple.

**[Télécharger Eko 1.0](https://github.com/emmgr23/Eko/releases/latest/download/Eko-1.0.dmg)** (DMG, 5 Mo), ouvre-le et glisse Eko dans Applications. Il est signé avec un Developer ID et validé par Apple. Toutes les versions sont sur la page [Releases](../../releases).

Quand une nouvelle version est publiée, l'icône de la barre des menus clignote en rose et violet : clic droit dessus, puis Mettre à jour. Eko n'installe qu'une version signée par son développeur, et jamais sans ton clic.

Eko est en anglais et en français. **C'est une première version.** Si quelque chose ne va pas, ouvre une [Demande](#demandes) depuis l'app, ou [une issue](../../issues).

## Vie privée

- **Pas de compte, pas de télémétrie, pas de serveur.** Profils, enregistrements et transcriptions restent sur ton Mac.
- **Eko utilise internet pour ces seules choses :**
  - une fois par jour, demander à GitHub le numéro de la dernière version (désactivable) ;
  - quand tu choisis un modèle Whisper, le télécharger une fois ;
  - la fenêtre Demandes, par iCloud d'Apple, seulement quand tu l'ouvres ;
  - le bloc Diffusion, seulement vers le serveur que tu règles.
- **Le micro et la capture des apps** passent par les autorisations de macOS, qui te demande d'abord et affiche son rond pendant la capture.
- **L'interface WebSocket locale** n'écoute que sur ce Mac, jamais sur le réseau. Elle se coupe dans les Réglages.

## Limites

- Eko demande macOS 27 : il utilise des API audio récentes de macOS.
- L'annulation d'écho est expérimentale.
- Le plugin Stream Deck a été testé avec une Stream Deck simulée, pas encore sur du vrai matériel, et porte encore son premier nom, Enki, dans le logiciel Stream Deck.

## Apps semblables

Si tu utilises ou cherches l'une de ces apps, Eko couvre une partie de ce qu'elles font, dans une seule app : Audio Hijack, Loopback et SoundSource de Rogue Amoeba, [BlackHole](https://github.com/ExistentialAudio/BlackHole), [eqMac](https://github.com/bitgapp/eqMac). Chacune va plus loin dans son domaine. Eko n'est lié à aucune d'elles.

## Le construire soi-même

Swift, SwiftUI, Xcode 27.

1. Ouvre `EnkiAudio.xcodeproj` (le projet a gardé son premier nom).
2. Construis une fois le schéma `EnkiPilote` : il fabrique le pilote audio virtuel.
3. Lance le schéma `EnkiAudio`, puis dans Réglages › Pilote audio, clique sur Installer.

Les paquets Swift (WhisperKit) sont récupérés par Xcode. Voir [CONTRIBUTING.md](CONTRIBUTING.md). Le code et ses commentaires sont en français.

## Autres apps du même développeur

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="https://github.com/emmgr23/vigyl"><img src="docs/images/apps/vigyl.png" width="56" height="56" align="left" alt="Vigyl"></a>
      <a href="https://github.com/emmgr23/vigyl"><b>Vigyl</b></a><br>
      <sub>Mac · gratuite et open source · GitHub</sub><br>
      Un moniteur de sécurité et d'activité. Il surveille ce qui se passe sur ton Mac, et te l'explique avec des mots simples.
    </td>
    <td width="50%" valign="top">
      <a href="https://github.com/emmgr23/Gramatix"><img src="docs/images/apps/gramatix.png" width="56" height="56" align="left" alt="Gramatix"></a>
      <a href="https://github.com/emmgr23/Gramatix"><b>Gramatix</b></a><br>
      <sub>Mac · gratuite et open source · GitHub</sub><br>
      Corrige, explique et traduit le texte que tu sélectionnes, dans n'importe quelle app. Règles de grammaire, reformulation, synonymes, conjugaison, ton et prononciation, avec le fournisseur d'IA et la clé de ton choix.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6825457720"><img src="docs/images/apps/remote-desktop.png" width="56" height="56" align="left" alt="Remote Desktop"></a>
      <a href="https://apps.apple.com/app/id6825457720"><b>Remote Desktop</b></a><br>
      <sub>iPhone, iPad, Mac · App Store</sub><br>
      Contrôler un ordinateur à distance, par VNC ou par un boîtier KVM.
    </td>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6807318805"><img src="docs/images/apps/nabukey.png" width="56" height="56" align="left" alt="NabuKey"></a>
      <a href="https://apps.apple.com/app/id6807318805"><b>NabuKey</b></a><br>
      <sub>iPhone, iPad · App Store</sub><br>
      Un clavier avec dictée, correction et traduction, et des thèmes à composer.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6804481963"><img src="docs/images/apps/silim.png" width="56" height="56" align="left" alt="Silim"></a>
      <a href="https://apps.apple.com/app/id6804481963"><b>Silim</b></a><br>
      <sub>iPhone, iPad · App Store</sub><br>
      Un lecteur RSS et un navigateur qui bloque les publicités et les traqueurs.
    </td>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6807157622"><img src="docs/images/apps/plasma-ball.png" width="56" height="56" align="left" alt="Plasma Ball"></a>
      <a href="https://apps.apple.com/app/id6807157622"><b>Plasma Ball</b></a><br>
      <sub>Mac · App Store</sub><br>
      Une boule de plasma en 3D, animée, en fond d'écran.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="https://apps.apple.com/app/id6832501235"><img src="docs/images/apps/calib.png" width="56" height="56" align="left" alt="Calib"></a>
      <a href="https://apps.apple.com/app/id6832501235"><b>Calib</b></a><br>
      <sub>Mac · App Store</sub><br>
      Des mires en plein écran pour régler un projecteur, une télé ou un moniteur.
    </td>
    <td width="50%" valign="top">
      <a href="https://chromewebstore.google.com/detail/synapsdex/dlbcdaecibhalkjebnjoaklfmakjfoml"><img src="docs/images/apps/synapsdex.png" width="56" height="56" align="left" alt="Synapsdex"></a>
      <a href="https://chromewebstore.google.com/detail/synapsdex/dlbcdaecibhalkjebnjoaklfmakjfoml"><b>Synapsdex</b></a><br>
      <sub>Chrome · Chrome Web Store</sub><br>
      Un panneau dans X pour préparer tes réponses et tes posts.
    </td>
  </tr>
</table>

Toutes sur [emmgr.dev](https://emmgr.dev/apps).

## Licence

[GPL-3.0](LICENSE). Le code d'autres auteurs est listé dans [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Le nom Eko et son icône ne sont pas couverts par la licence.

Si Eko t'est utile, une étoile aide d'autres utilisateurs de Mac à le trouver.

<sub>Les captures montrent la vraie app avec des données d'exemple. © 2026 emmgr.</sub>
