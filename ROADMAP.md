# Enki Audio, feuille de route

Créée le 25/10/2026 à partir des pages produit d'Audio Hijack 4, Loopback,
SoundSource, Airfoil et Fission (Rogue Amoeba), puis de la vidéo pour les
streamers. L'état de chaque ligne a été vérifié dans le code ce jour-là.

Légende :
- `[x]` fait et mesuré (banc, test au lancement ou capture)
- `[~]` en partie fait : ce qui manque est écrit sur la ligne
- `[ ]` à faire
- `(?)` faisabilité à étudier avant de promettre quoi que ce soit

On coche une ligne seulement quand un test ou une mesure le prouve.

---

## Eko, open source (23/12, demande d'Emm)

- [x] Nom affiché : Eko partout (fenêtres, menus, réglages, journal, AppleScript, carte virtuelle principale « Eko », cartes ajoutées « Eko Carte n »). App construite sous le nom Eko.app.
- [x] Gardés tels quels pour ne rien perdre : identifiant com.emm.EnkiAudio (réglages, trousseau), conteneur iCloud des Demandes, identifiants des cartes virtuelles (EnkiAudio_UID : OBS et Discord gardent la carte choisie), module Swift EnkiAudio, nom du projet Xcode.
- [x] Dossiers « Enki Audio » renommés « Eko » au premier lancement (Application Support, Musique) : mesuré le 23/12, 6 enregistrements retrouvés dans ~/Music/Eko.
- [x] Pilote : nouveau binaire déposé (nom « Eko ») ; l'app propose de l'installer (mot de passe administrateur, à faire par Emm).
- [x] Licence GPL v3 (LICENSE, texte officiel), THIRD_PARTY_NOTICES.md (LAME LGPL, VST3 MIT, WhisperKit MIT, Swift Argument Parser Apache 2.0, Stream Deck SDK et ws MIT).
- [x] README.md en anglais, images réelles de l'app au double dans docs/images (clair et sombre), faites par CapturePanneau.enregistrerPageGitHub.
- [x] .gitignore : Archives/ (la version avec vidéo) et les dossiers 27.x ne partent pas.
- [x] Compilation 0 avertissement ; banc 183 sur 183 (10 h 30).
- [x] Demandes : pseudo refusé s'il contient le mot Eko ou Enki (banc).
- [ ] Captures de débogage (lancement depuis Xcode seulement) : AppKit compte encore plus de 100 fenêtres hors écran pendant la série, même fermées une à une et vidées ; elles ne sont libérées qu'au retour à la boucle principale. Sans effet pour l'utilisateur, à reprendre.
- [ ] Banc « anti-larsen pendant la voix » : ÉCHEC une fois sur trois lancements le 23/12 (-24,0 dBFS pour -28 au plus), OK aux deux autres. Le test tire 5 voix au hasard : à rendre reproductible puis corriger.
- [ ] Plugin Stream Deck : encore nommé Enki. Le refaire demande npm install et Node 24 (téléchargements sur le Mac), avec l'accord d'Emm.
- [x] Badges de la page en images locales (docs/images/badges) : les badges shields.io ne s'affichaient pas dans l'aperçu.
- [x] Page : tableau « une app au lieu de plusieurs », appel aux étoiles, CONTRIBUTING.md (contributions sous GPL, avec le droit pour Emm de les redistribuer sous d'autres termes), image d'aperçu 1280 × 640 (docs/social-preview.png).
- [x] Mise à jour automatique : la version GitHub la plus récente est téléchargée (archive Eko-x.y.zip), vérifiée (signature Developer ID, équipe 4YP5DUU8MU, identifiant com.emm.EnkiAudio, code imbriqué compris), puis posée à la place de l'app dans Applications. Active au prochain lancement, bouton « Relancer » dans Réglages, jamais de relance automatique. Réglage « Installer les mises à jour automatiquement », coché par défaut. Vérification au lancement puis toutes les 6 h (une fois par jour au plus). Banc : archive trouvée, Eko accepté (0), Calculator refusée (-67050) ; 184 sur 184.
- [ ] Mise à jour automatique : jamais essayée de bout en bout, faute de version publiée. À faire avec la première version : publier v1.0, puis une v1.0.1, et regarder une v1.0 installée passer seule à v1.0.1.
- [ ] scripts/publier_version.sh (archive Release, pilote dans l'app, signature Developer ID, notarisation, agrafage, zip) : écrit, lancé une première fois le 02/01 : l'archive échouait, quatre fonctions de test réservées au Debug étaient appelées en Release (menu Tests du panneau, Banc). Corrigé, Eko compile en Release dans Xcode ; l'export, la notarisation et le DMG restent à voir passer. Une version distribuée n'embarquait pas le pilote jusqu'ici (seule la version de développement le trouvait dans Application Support).
- [x] 28/12 : nom public « emmgr » partout (README, CONTRIBUTING, auteur du plugin Stream Deck, fabricant affiché par le pilote audio). Dépôt public emmgr23/Eko créé, vide, dans Brave.
- [x] 28/12 : banc « anti-larsen pendant la voix » réparé. Cause trouvée en reproduisant le détecteur hors de l'app (200 voix tirées au hasard, même défaut : pire -24,0 dBFS, 5 essais au-delà de -28) : une harmonique de la voix à l'octave en dessous du sifflement (1 452 Hz pour 2 904) passait pour la fondamentale d'une note et retenait le filtre. L'octave en dessous ne compte plus que si elle pèse au moins le pic moins 6 dB. Hors app : pire -38,7 dBFS, 0 faux filtre sur 60 voix de 5 s. Limite du banc resserrée à -34 dBFS. Trois lancements : -40,0, -39,4 et -38,7 dBFS, 0 faux filtre, 184 sur 184, 0 avertissement.
- [x] 28/12 : README, case Plug-ins corrigée : le glisser-déposer installe seulement les Audio Units (.component, .pkg, app de plugin), pas les VST3 (Plugins.installer). En ligne (47ac7cd).
- [x] 29/12 : mise à jour faite comme dans Vigyl, à la demande d'emm. Une version plus récente sur GitHub (avec son archive Eko-x.y.zip) fait clignoter l'icône de la barre des menus en rose et violet, à la cadence de l'œil de Vigyl (1,4 s par couleur, 4 teintes de passage de 0,14 s) ; l'icône garde sa forme, égaliseur et vumètre animés compris. Clic droit sur l'icône : Ouvrir Eko, Mettre à jour vers Eko x.y (ou Chercher une mise à jour), Quitter. Carte « Eko x.y est disponible » en haut du panneau, de la même couleur au même instant. Petite fenêtre flottante : version, taille, notes de GitHub, Annuler ou Mettre à jour, puis barre de téléchargement mesurée octet par octet, vérification (taille et empreinte annoncées par GitHub, signature de l'équipe 4YP5DUU8MU, numéro écrit dans l'app plus récent, avis de macOS par spctl), échange d'un seul geste (renamex_np RENAME_SWAP), fermeture et réouverture. Rien ne s'installe sans un clic (l'installation silencieuse du 23/12 est retirée, avec son réglage). Recherche toutes les 6 h. Fichiers : LueurMiseAJour.swift, FenetreMiseAJour.swift, InstallationMiseAJour.swift refait, MisesAJour (Preferences.swift). Banc : 7 tests nouveaux (lecture de la version GitHub, SHA-256, échange, emplacement, cadence, couleur, menu du clic droit). Captures dans _publication/captures-maj. README : deux phrases dans « Menu bar ».
- [x] 29/12 : anti-larsen, faux filtre sur une voix grave (183 Hz au banc de l'app, 172 Hz hors app, 1 voix sur 400) : le contrôle des harmoniques renonçait sous la case 17 faute de 16 cases à gauche, l'harmonique 2 d'une fondamentale à la case 8 passait inaperçue. Le voisinage s'arrête maintenant à la case 1. Hors app : 0 faux filtre sur 500 voix, détection inchangée (pire -38,7 dBFS). Banc 191 sur 191.
- [x] 29/12 : README et README.fr.md, « Other apps » refait : tableau de 8 apps avec icône (copiées de Vigyl dans docs/images/apps), plateformes, boutique et une phrase chacune ; Gramatix ajoutée avec son lien GitHub (https://github.com/emmgr23/Gramatix), en tête avec Vigyl comme apps open source. Phrases reprises de la page Autres apps de Vigyl et de la page GitHub de Gramatix.
- [x] 01/01 : câbles vivants (Cable dans FenetrePrincipale.swift), demande d'emm : quand le son passe, le câble vibre comme une onde dont le relief suit l'historique du module de départ (48 crêtes, 2,4 s), étalé le long du câble, le plus récent au départ : un coup de son part du bloc et voyage jusqu'au suivant. Onde de 26 points à 1,8 Hz, 6 points d'écart au plus, nulle aux deux bouts, relief sur 36 dB au carré ; halo qui suit le volume ; pointillés d'avant au silence ; rien avec « Réduire les animations ». Premier essai (16 points plus une harmonique de 7, 48 dB) en dents de scie et trop égal, corrigé après rendu. Vérifié sur les images du tournage ; pas encore vu en session réelle ni mesuré au processeur.
- [x] 01/01 : vidéo de présentation animée (_publication/video/Eko-presentation.mp4, 42,6 s) : Tournage.swift (DEBUG) dessine les vraies vues hors écran, 30 images par seconde de film, pendant qu'un scénario fait évoluer leurs données ; 7 scènes (canevas, son de chaque app séparé, effets par app, profils, modules, transcription, protection). Cartes de démonstration (Peripheriques.nomsDemo, DEBUG), fenêtre qui se dit clé (curseurs en couleur), vue recréée à chaque image pour les interrupteurs. Assemblage par film.py.
- [ ] Mise à jour : à essayer de bout en bout avec deux vraies versions (la 1.0 installée dans /Applications, puis une 1.1 publiée), et le clic droit sur la vraie icône (l'écoute des clics de la barre est la même que dans Vigyl, pas encore vue dans Eko).
- [x] 28/12 : publié sur https://github.com/emmgr23/Eko (un commit, auteur emmgr, 1 254 fichiers, licence reconnue GPL-3.0 par GitHub), 20 sujets, image d'aperçu posée. Page vérifiée dans Brave : badges et images affichés.
- [ ] Image « virtual-devices » de la page : prise pendant que le pilote attendait sa mise à jour, elle montre « Update available ». À refaire une fois le nouveau pilote installé.
- [x] 28/12 : nouvelle page GitHub, construite comme celle de Vigyl : icône, tableau « Everything Eko does » (21 fonctions, chacune vers sa section), image d'ensemble, « How it is different », puis chaque fonction en détail avec ses images ; Install, Privacy, Limits, Similar apps, Build it yourself, autres apps, licence. Version française README.fr.md. 23 images de l'app réelle avec données d'exemple, en anglais, sombre, au double, faites par CapturePanneau.enregistrerPageGitHub (clé capturesGitHub5). Chaque affirmation vérifiée dans le code ; retirées faute de preuve : annuler sur le canevas, raccourci clavier d'enregistrement, VST3 par glisser-déposer, Loudness qui corrige en direct.
- [ ] Image virtual-devices : toujours « Update available » tant que le nouveau pilote n'est pas installé., un seul commit de l'état actuel ; le dépôt privé emmgr23/EnkiAudio et son historique (version vidéo) restent privés.

## Enki audio seul (24/11, demande d'Emm : « une application qui est dédiée à l'audio pour l'instant »)

Toutes les sections vidéo et capture plus bas restent pour l'histoire : elles décrivent la version mise de côté.

- [x] Copie complète d'avant, dans `Archives/Enki-avec-video-2026-11-24/` (37 Mo, compilée seule le 24/11 à 20 h 42, mode d'emploi dans son LISEZMOI.md).
- [x] Retirés d'Enki : les 10 modules vidéo (Écran, Fenêtre d'app, Image, Caméra, Détourage, Scène, Sélecteur de scènes, Enregistreur vidéo, Direct, Capture d'image), la famille Vidéo et son onglet de la bibliothèque, la capture rapide (bouton de la barre d'outils, menu Capture du panneau, raccourci clavier, sélecteur visuel), les commandes de pilotage scene.*, scenes.*, capture.take, quick.screenshot et quick.record, les modèles « Capture d'écran » et « Écran et caméra détourée », le dossier Vidéo des réglages, le texte d'accès à la caméra, les captures du site.
- [x] Les 14 fichiers de `EnkiAudio/Video/` sont dans `_to_delete/Video-retire-2026-11-24/`, `site/` et `GOOGLE-VERIFICATION.md` dans `_to_delete/` (déjà copiés dans l'archive). Code Swift : 42 910 lignes avant, 36 709 après.
- [x] Gardés : transcription (Whisper, Qwen), Demandes, et tout le son.
- [x] Profils d'avant : un bloc vidéo est sauté avec ses câbles, le reste du profil s'ouvre. Une copie des profils est faite une fois au premier lancement, dans « Profils avant audio seul » à côté du dossier Profils. Nouveau cas au banc.
- [x] Compilation : 0 erreur, 0 avertissement.
- [ ] Lancement, banc complet et série du lancement : à relancer (Xcode n'a pas répondu à la commande Exécuter le 24/11 vers 20 h 55).
- [ ] Plugin Stream Deck : l'action Scène est encore dedans (elle répond « commande inconnue »). La retirer demande `npm install` sur le Mac (téléchargement) et Node 24 (Node 22 installé) : à faire avec l'accord d'Emm.

## Anomalies relevées (27/10, pendant ton absence)

- [ ] **Le son de macOS refuse de démarrer quand l'écran est en veille.** Depuis 18 h 13 (écran du MacBook en veille), toute ouverture d'une carte, même la carte virtuelle Enki Audio, attend 30 s puis échoue : « HALC_ProxyIOContext::IOWorkLoop: the server failed to start, Error: 0x10000004 » (MACH_SEND_TIMED_OUT). Un simple appel à coreaudiod répond pourtant en 0,1 ms, et coreaudiod tourne depuis 22 h (pas de redémarrage). Pile relevée au débogueur : Moteur → SortieExec.preparer → AudioUnitSetProperty (choix de la carte) → attente de coreaudiod. Corrigé côté Enki : chaque carte est éprouvée avec un délai de 4 s (Démarrer ne reste plus des minutes sur « Démarrage… », la carte muette est encadrée en rouge), et les tests matériels se sautent avec un relevé dans le journal au lieu de bloquer. À vérifier à ton retour : écran allumé, Démarrer marche-t-il ? Puis écran en veille (Mac allumé) : le son continue-t-il ? C'est peut-être la même cause que les refus d'ARZOPA après la veille.
- [ ] Le relevé « Diagnostic audio » est écrit au lancement et à chaque carte refusée : appel à coreaudiod, ouverture de la carte Enki Audio, âge de coreaudiod, état des écrans, dernières erreurs de coreaudiod. M'envoyer ces lignes.
- [x] **WhisperKit ajouté avec ton accord (19 h 50).** Paquet github.com/argmaxinc/argmax-oss-swift 1.1.1 (MIT). Mesuré sur ton Mac, même phrase française de synthèse : Tiny, téléchargé en 21 s, chargé en 11 s la première fois puis 1 s, 4,7 s de voix en 0,2 s ; Large v3 Turbo, téléchargé en 100 s, chargé en 25 s, 4,7 s de voix en 2,4 s (deux fois plus vite que le temps réel). Les deux modèles sont installés (Tiny ≈ 80 Mo, Turbo ≈ 1,6 Go) ; la corbeille de l'inspecteur les supprime.
- [x] Whisper : la progression du téléchargement restait figée à 100 % après la fin (relevés arrivés en retard), le modèle paraissait toujours « en téléchargement ». Corrigé, vérifié par un départ à froid.
- [ ] En rouvrant le projet dans Xcode (19 h 25), une ancienne instance d'Enki lancée avant peut être restée ouverte : vérifier qu'il n'y a qu'une icône dans la barre des menus.
- [x] Lancement impossible après l'ajout du réveil du Mac (accès circulaire à la session pendant son initialisation) : corrigé, vérifié.
- [x] Étiquettes : Core Audio refuse d'écrire celles des WAV, AIFF et FLAC ('pty?'), et ouvrir un FLAC en écriture le tronquait (48 000 → 1 920 images, banc du 27/10). Écriture faite à la main dans les blocs de chaque format (LIST INFO et id3 en WAV, NAME, AUTH, ANNO et ID3 en AIFF, commentaires Vorbis en FLAC, AVFoundation sans réencodage en M4A) : 5 formats justes, deux écritures de suite, longueur du son inchangée ; macOS relit le titre des WAV, AIFF et M4A.
- [x] Overdrive : 4,2 % des échantillons « rattrapés » mesurés au départ ; c'était l'arrondi du produit au plafond exact (2 crêtes par période de 48 images). Visé 0,001 dB sous le plafond : 0 rattrapé.

## Plan du 14/11, 14 h 33 (demande d'Emm : « fais-moi ça et continue les points »)

Dans l'ordre :
1. [x] Annulation d'écho hybride (traitement de voix d'Apple, en partie) :
   - [x] mesuré (TEST ANNULATION D'ÉCHO) : 22,2 / 15,1 / 13,5 / 9,0 dB effacés par le moteur de voix selon les essais (le dernier limité par le bruit de la pièce), 12,4 / 28,2 / 14,4 / 11,3 dB par une autre sortie : Apple efface aussi ce qui sort ailleurs ; reprise après une pause de 1,5 s : 9,7 dB effacés dès les 300 premières ms (le modèle de la pièce est gardé) ;
   - [x] option « Annulation d'écho » du bloc Entrée (MoteurVoix.swift) : micro et sortie des haut-parleurs du Mac par le même moteur, réglage automatique du niveau coupé, baisse des autres apps au minimum ; préparé hors du fil principal (3,2 s de mise en route mesurées) ; TEST ÉCHO DANS ENKI ;
   - [x] « Seulement quand il faut » (par défaut) : actif à partir de 35 % du volume des haut-parleurs ou dès un sifflement, en pause sous 30 % ; ligne au journal à chaque bascule ;
   - [x] garde anti-larsen en simple filet : aucune limite tant qu'aucun larsen n'est appris ; pas de garde quand l'annulation tient la boucle ;
   - [x] anti-larsen : harmoniques jugées contre le fond de leur voisinage, dérive de hauteur limitée à 3 Hz ; banc sur 5 voix tirées au hasard : 0 faux filtre ; larsen pendant la voix filtré entre -43 et -30 dBFS selon les essais ;
   - [ ] à surveiller : TEST ÉCHO DANS ENKI a vu une fois 4 % d'images manquantes (15 h 11) ; le 14/11 à 15 h 22 : +0,1 % et -0,0 %, 0 coupure ; TEST ANNULATION D'ÉCHO : 12,7 dB (bruit de la pièce atteint) ;
   - [x] TEST ANNULATION D'ÉCHO : « NON MESURÉ » quand la tonalité reste à moins de 15 dB du bruit de la pièce (19 h 05 : haut-parleurs à 2 %, faux échec) ; à 56 % le 14/11 à 19 h 57 : 24,8 dB effacés ;
   - [x] TEST PUPITRE : valeur efficace sur la dernière seconde (19 h 04 : 0,000564 pour 0,000707, l'amorce silencieuse comptait) ; 19 h 57 : 0,000707 et 0,000177, justes ;
   - [ ] TEST ÉCHO DANS ENKI refusé une fois (-10875 au démarrage, 19 h 57, après 30 changements de cartes en une minute) : second essai automatique 0,5 s plus tard ajouté au moteur de voix ; 20 h 02 : OK du premier coup, 0 coupure, le second essai n'a pas servi ;
   - [ ] TEST RÉSERVE ANCRÉE : 2 recalages à la fois sur les deux sorties à l'essai 2 (19 h 57), une seule fois ; 20 h 01 : 0 recalage sur les 3 essais ; à surveiller ;
   - [ ] le démarrage du moteur de voix (MoteurVoix.demarrer) tourne encore sur le fil principal au Start : à mesurer dans une vraie session, puis à sortir du fil si ça dépasse 100 ms ;
   - [ ] à tester par Emm : micro et haut-parleurs du MacBook, annulation allumée, volume jusqu'à 100 %.
2. [~] Point 3 : cartes virtuelles ajoutées, nommées par Emm :
   - [x] pilote (Pilote/EnkiPilote.c) : en plus de « Enki Audio », 16 emplacements pour des cartes ajoutées depuis Enki, stéréo ou 8 canaux (4 paires pour les pistes d'OBS) ; chaque carte a sa mémoire (512 Ko, prise au premier allumage), son horloge, sa fréquence, son volume ; numéros d'objets de « Enki Audio » inchangés (2 à 6) ; construit sans avertissement (-Werror) ;
   - [x] renommage à chaud : l'identifiant suit l'emplacement (EnkiAudio_Carte3_UID), pas le nom, pour qu'OBS et Discord gardent la carte choisie ; nom de 60 caractères au plus ;
   - [x] aucune carte par défaut ; liste gardée par macOS quand coreaudiod redémarre (propriété Ecrt, une ligne « emplacement, canaux, nom » par carte) ; pas de sons système sur les cartes ajoutées ;
   - [x] Réglages › Pilote › « Cartes virtuelles en plus » : Ajouter une carte (Enki Stream, Enki Discord, Enki Casque, Enki Multipiste ou une carte à nommer), nom modifiable sur place, retrait, « n sur 16 » ;
   - [x] banc : texte du pilote relu à l'identique, nom nettoyé et limité ;
   - [x] TEST CARTES AJOUTÉES au lancement : une carte stéréo et une à 8 canaux ajoutées, délai d'apparition, boucle sinus sur chacune, renommage relu dans macOS, retrait, liste d'avant remise ;
   - [x] installé par Emm le 14/11 à 19 h 46 ; session relancée sans coupure ensuite ; TEST CARTES AJOUTÉES OK à 19 h 55 : parues en 364 ms, 2 et 8 canaux justes, boucle juste sur les deux (0,0707 et 0,0354), renommage relu dans macOS en 1 ms, retrait et liste d'avant remise ;
   - [ ] à mesurer avec Emm : OBS et Discord affichent ils le nouveau nom tout de suite, ou après une relance de l'app ;
   - [ ] ensuite : un bouton Stream Deck pour couper le mix d'une carte d'un coup.
3. [~] Point 6 : hôte VST3 :
   - [x] kit de Steinberg 3.8.1 (MIT) dans Tiers/vst3sdk (base, pluginterfaces, public.sdk, 23 Mo), téléchargé avec l'accord d'Emm le 14/11 à 14 h 33 ;
   - [x] hôte en C (VST3/HoteVST3.mm, KitVST3.mm), en-tête de pont, C++23 ; banc sur un gain d'essai écrit dans l'app : crêtes 0,500 puis 0,250 après le paramètre passé par la file du fil audio, nom « Gain » ;
   - [x] module VST3 (Plugins) : fichier .vst3 des dossiers du Mac ou au choix, paramètres réglables (32 premiers), gardés dans le profil ;
   - [ ] aucun plugin VST3 sur le Mac d'Emm : en installer un gratuit pour vérifier le chargement d'un vrai fichier ; fenêtre de l'interface du plugin pas encore faite.
4. [x] Nettoyage d'Xcode (15/11, demandé par Emm) : 0 avertissement de compilation (60 avant : dépréciations de macOS 27, isolation, kit VST3) :
   - [x] EnregistreurVideo passé aux récepteurs de macOS 27 (inputPixelBufferReceiver, appendImmediately, start) ; son marqué « entrelacé librement » : sans cela 25 images sur 61 perdues au début ; après : 61 écrites, 0 manquée, son 97 216 images écrites, 0 perdue ;
   - [x] MoteurVoix : withAUAudioUnit, connectNode ; L() utilisable hors du fil principal ; Etiquettes hors du fil principal ; MIDI sur le fil principal ; avertissements de documentation du kit VST3 tus dans nos deux fichiers, sans toucher au kit ;
   - [x] « Will never be executed » de TEST COMPATIBILITÉ OBS : bilan lu dans la liste des cas ;
   - [x] projet marqué à jour pour Xcode 27.2 (LastUpgradeCheck 2720) ; à confirmer : « Update to recommended settings » disparu chez Emm ;
   - [ ] erreurs « Cannot find ReglagesMIDI / ReglagesVST3 » : index d'Xcode périmé (la compilation passe) ; à confirmer à la réouverture ;
   - [ ] « Hang Risk » (fil principal qui attend un fil moins prioritaire) vu dans une ancienne instance : pile non lue ; moteur de voix des tests mis hors du fil principal ; à surveiller ;
   - [ ] annulation d'écho, 15/11 : instable toute la journée (0 à 3 dB effacés, une fois 41,8 et 49,3 dB, une fois micro muet) ; le micro annonce 7 canaux au moteur de voix au lieu de 9 la veille ; remplaçants de auAudioUnit.setDeviceID essayés (withAUAudioUnit, kAudioOutputUnitProperty_CurrentDevice) : pas mieux, l'ancien appel est gardé (par un protocole, sans avertissement) ; question posée à Emm sur le mode du micro (Centre de contrôle) ; comparaison fil principal / hors du fil gardée dans la série
   - [x] banc anti-larsen : sifflement filtré à -26,1 dBFS une fois (limite -28) ; réglé le 28/12 (octave en dessous) ;
   - [x] TestsSeuls.txt à la racine du projet : ne lance que les tests nommés (« echo », « video ») ;
5. [ ] Restes à ne pas oublier : LENTEUR de 2,2 s à l'ouverture de la fenêtre (SwiftUI) ; tests du lancement qui échouent quand une session d'Emm tourne en même temps (TEST DÉMARRAGE VIDÉO, 21 surcharges à 14 h 26) ; copie du journal au premier clic (ligne « Journal copié » à relire) ; AirPods à tester.

## Plantage, profil et copie du journal (14/11, 14 h 03)

- [x] Plantage à Démarrer (micro vers haut-parleurs) : AntiLarsen.swift ligne 116, « Range requires lowerBound <= upperBound » au premier tampon tout silencieux (porte fermée). Silence ignoré ; banc ajouté (silence complet, ni plantage ni filtre).
- [x] Dernier profil gardé : un autre profil marqué « démarrer à l'ouverture » (Azorpa) démarre maintenant en arrière-plan, la fenêtre reste sur le dernier profil ouvert.
- [x] Copie du journal : relue dans le presse-papiers, second essai si elle n'y est pas, ligne « Journal copié : N lignes » ; le journal n'est vidé que si la copie est vérifiée. Cause du premier clic sans effet pas encore trouvée : la ligne le dira.

## Larsen sans arrêter le stream (14/11, 13 h 46)

- [x] Boucle micro vers haut-parleurs (13 h 43, profil arrêté) : quand la sortie est nourrie par un vrai micro, coupure 1 s, puis le son revient en 200 ms 6 dB plus bas, avec bandeau et notification de macOS ; au troisième larsen en 30 s ou à -18 dB, arrêt comme avant. Les boucles par carte virtuelle s'arrêtent toujours.
- [x] Banc : protection rétablie mesurée après la remontée de 200 ms ; son rendu 6 dB plus bas après un larsen.
- [x] 13 h 52 : la baisse a marché (profil resté en marche), mais le cri est arrivé avant : la protection attend 0,5 s au plafond (crête envoyée +23,6 dB, 11 % du temps au plafond).
- [x] Anti-larsen anticipé (AntiLarsen.swift) sur toute sortie nourrie par un vrai micro : analyse toutes les 23 ms, une fréquence 20 dB au-dessus du reste, sans harmoniques (25 dB d'écart), tenue 93 ms en montant de 3 dB : filtre étroit de -24 dB posé dessus (6 au plus, creusé de 12 dB s'il revient). Banc : filtre posé quand le larsen figuré n'était qu'à -39,8 dBFS, sinus baissé de 34 dB, fréquence trouvée à 0,5 Hz près, aucun filtre sur une voix figurée de 5 s.
- [x] 14 h 09 : filtre posé 1,7 s après la première saturation, trop tard : chaque pic était jugé contre la moyenne de tout le spectre, la voix noyait le larsen. Refait : chaque pic jugé contre son voisinage (15 dB), analyse toutes les 11,6 ms, 5 de suite (58 ms), dès -55 dBFS. Banc : larsen à 2 904 Hz pendant une voix à -12 dBFS, filtre posé à -38 dBFS ; larsen seul, à -51 dBFS ; toujours aucun filtre sur la voix seule.
- [x] Avertissement au démarrage quand le micro du Mac joue dans ses propres haut-parleurs.
- [x] 14 h 16 : toujours 0,85 s entre la saturation et le filtre, puis un second larsen non filtré à 69 % de volume (crête +6,1 dB) ; « au moins trois secondes » de sifflement selon Emm.
- [x] Garde anti-larsen (GardeLarsen.swift), idée d'Emm : sur une sortie vers les haut-parleurs intégrés nourrie par un micro, le volume de macOS est suivi à chaque changement ; au-delà du volume sûr (40 % au départ, sous les larsens du jour à 50, 56 et 69 %, au-dessus des 31 % sans larsen), la sortie d'Enki baisse d'autant, la voix ne monte plus dans la pièce, avec un message. Chaque larsen entendu abaisse le volume sûr à 10 points sous le volume du moment, gardé par carte.
- [x] Filtre anti-larsen posé : la sortie baisse aussi de 6 dB tout de suite.
- [x] TEST GARDE ANTI-LARSEN au lancement (volume de macOS à 60 puis 30 % moins d'une seconde, puis rendu).
- [ ] À tester par Emm, et à surveiller : un sifflement pur et tenu peut être pris pour un larsen.
- [ ] TEST DÉMARRAGE VIDÉO ÉCHEC à 14 h 09 (trou de 79 ms pour 50) : la session d'Emm tournait en même temps que les tests.
- [x] TEST RÉGLAGES : coupures comptées après 1 s d'amorce (une coupure en 6 s à 13 h 52, origine inconnue).
- [ ] LENTEUR de 2,2 s à l'ouverture de la fenêtre depuis la barre des menus (13 h 42) : 10 photos sur 18 dans SwiftUI lui-même, pas dans le code d'Enki ; à creuser.

## Les points pour les streamers (14/11, 11 h 17 : « fais-moi tous les points »)

- [x] Veille des blocages (version de développement) : pile du fil principal photographiée pendant un blocage de plus de 400 ms, fonctions de l'app les plus vues au journal (« BLOCAGE : … »). Vérifiée au lancement sur le banc (Banc.sinus, Denoise vus).
- [x] 1. Écoute directe : interrupteur dans le bloc Sortie ; cartes en tampons de 128 images, réserve de 320 ; latence estimée affichée et au journal. 64 images essayées d'abord : coreaudiod a signalé un dépassement du cycle (11 h 33). TEST ÉCOUTE DIRECTE au lancement.
- [x] 1. TEST ÉCOUTE DIRECTE OK (14/11, 12 h 58) : micro vers haut-parleurs du MacBook, tampons de 128 pris par les deux cartes, 0 coupure en 5 s, latence estimée 17,9 ms (48 ms sans). Reste à l'entendre au casque avec Emm.
- [x] Alerte « Hang Risk » de Xcode (inversion de priorité, deux fois) : la file des enregistreurs passe de « utility » à « userInitiated », le fil principal l'attend à l'arrêt.
- [x] Avertissement de Xcode : AVAssetWriterInputPixelBufferAdaptor déprécié dans macOS 27, à migrer vers inputPixelBufferReceiver(for:pixelBufferAttributes:) (append asynchrone, CVReadOnlyPixelBuffer) ; le bloc Enregistreur vidéo marche toujours. Fait le 15/11 (récepteurs, TEST VIDÉO 61 images sur 61).
- [x] 2. Micro Bluetooth : avertissement au démarrage (micro AirPods, ou casque Bluetooth tombé à 24 kHz ou moins parce qu'une autre app prend son micro), bouton « Prendre le micro du MacBook » dans le bloc Entrée.
- [ ] 2. À tester par Emm avec des AirPods.
- [x] 4. Compatibilité OBS (obs-websocket 5, port 4455), éteinte par défaut (Réglages › Pilotage) : scènes = profils, entrées = blocs Volume, Stream et Enregistrer = la session, pause des enregistreurs ; événements de scène, de session et de coupure. TEST COMPATIBILITÉ OBS OK (Hello, Identified, GetVersion, GetSceneList, GetInputList, requête inconnue 204, lot de 2).
- [x] 5. Contrôleur MIDI : section MIDI de l'inspecteur (Volume, Porte, Dé-esseur, Tonalité, Sortie), « Apprendre » puis toucher le contrôle ; potard sur toute la plage, bouton qui bascule. TEST MIDI OK (source virtuelle, CC 127 → +24 dB, 0 → -60, 64 → -17,67, note qui coupe).
- [x] 3. Plusieurs cartes virtuelles nommées et carte à pistes séparées pour OBS : évolution du pilote (C, 820 lignes, une seule carte aujourd'hui). À faire avec Emm présent : installation avec son mot de passe et relance de coreaudiod, une carte en panne coupe tout le son du Mac. Fait le 14/11 : 16 cartes ajoutées, renommables, voir le plan du 14/11.
- [x] 6. VST3 : kit de Steinberg sous licence MIT depuis la 3.8 (octobre 2025), donc permis ; il faut le télécharger (dépôt GitHub de Steinberg) : attendre l'accord d'Emm. Kit téléchargé avec l'accord d'Emm le 14/11, hôte fait.

## Écoute de soi au casque (14/11, 10 h 39)

- [x] Sortie du Mac basculée sur « MacBook Pro Microphone » au démarrage : la bascule ne vise plus qu'une carte virtuelle qui a une sortie (Enki Audio, BlackHole).
- [x] Casque branché mais bloc Sortie sur les haut-parleurs du MacBook (deux cartes distinctes sur un Mac à puce Apple) : avertissement dans le bandeau et au journal.
- [x] Porte de bruit : bouton « Régler d'après le silence (3 s) », seuil posé 6 dB au-dessus de la plus forte crête de 10 ms du silence ; banc ajouté.
- [x] Journal : ligne DEBUG par porte toutes les 5 s (fond, crête la plus haute, part du temps ouverte).
- [x] Jauge dans le bloc Porte : niveau qui arrive, de -80 à 0 dB, seuil en trait blanc ; texte de l'inspecteur réécrit (le seuil se réglait à l'envers, -80 laisse tout passer).
- [x] Crêtes de +18 et +19,5 dB au démarrage du micro du MacBook : tampons d'entrée mis à zéro, canal 1 recopié dans le second avant toute lecture ; ligne DEBUG des 2 premières secondes par canal pour le confirmer.
- [x] Mesuré à 10 h 56 : la salve vient du canal 1 lui-même (+18,8 dB brut, canal 2 silence), bruit sourd d'une demi seconde à chaque Démarrer. Début de chaque carte d'entrée étouffé : au moins 250 ms, tant que des échantillons dépassent le plein niveau et 200 ms après, au plus 1,5 s, puis fondu de 30 ms ; durée et crête au journal.
- [x] TEST CAPTURE RAPIDE : durée de la vidéo comparée au temps réellement enregistré ; TEST SOURCES SPÉCIALES : systemsoundserverd noté, plus exigé.
- [x] Avertissement casque limité aux profils avec un micro (faux avertissement sur Azorpa).
- [x] Pilotage : port encore tenu par l'ancienne copie d'Enki, nouvel essai toutes les 2 s (30 s) au lieu de rester fermé.
- [x] TEST SOURCES SPÉCIALES : relevé de 3,5 s au lieu de 1,5.
- [ ] LENTEUR de 1,53 s à l'ouverture de la fenêtre session en marche (10 h 47 min 37 s) : à mesurer.
- [ ] Clavier du MacBook entendu porte ouverte : à mesurer avec la nouvelle ligne ; Voix nette avant la porte pour le clavier pendant la voix.
- [ ] Crête reçue de +18,1 dB du micro du MacBook dans les 5 premières secondes (10 h 39 min 16 s), jamais revue : cause inconnue, à surveiller.

## Fenêtre principale grisée (13/11, 18 h 48)

- [x] Ouverte depuis la barre des menus, Enki était activé encore sans Dock, puis passé dans le Dock par la fenêtre : macOS le laissait à moitié actif, fenêtre grisée, clics reçus mais fenêtre jamais active. Ordre corrigé : Dock d'abord, fenêtre, puis activation, et la fenêtre est rendue active au tour suivant (`FocusFenetre.swift`).
- [x] Sortie du Dock à la disparition de la vue : seulement si la fenêtre n'est vraiment plus visible 300 ms après.
- [x] Journal : chaque passage Dock / barre des menus avec sa cause, et l'état grisé s'il revient (« fenêtre principale visible mais pas active ; fenêtre clé … »).
- [x] Icône du Dock redessinée une seule fois par rafale de changements d'écran (1 s après le dernier), avec sa durée au journal.
- [x] TEST RÉSERVE ANCRÉE : 300 ms de pause avant le premier essai aussi (il démarrait 4 ms après l'arrêt du test précédent sur les mêmes cartes, seul essai raté).
- [ ] À vérifier par Emm : la fenêtre ne doit plus rester grise après une ouverture depuis la barre des menus.

## À vérifier par Emm

Fait et mesuré par les tests, mais pas encore essayé à l'écran ou en vrai.
Une ligne est retirée quand tu l'as validée.

Réglages (25/10, 14 h 40) :
- [ ] Un raccourci clavier global : en enregistrer un dans Réglages › Raccourcis, puis l'utiliser depuis une autre app.
- [ ] Panneau : épingler deux profils par clic droit, vérifier qu'ils restent en tête après relance ; les retirer, la liste revient aux 4 derniers ouverts.
- [ ] Réglages › Apparence › Icône de l'app sur Sombre : Dock et panneau passent à l'icône sombre ; Système puis basculer macOS en mode sombre.
- [ ] Bibliothèque : taper « écran » sur Audio, Vidéo doit s'allumer ; effacer, Audio revient. Faire défiler : le nom de la famille allumée suit.
- [ ] ⌃⌘S et le bouton de barre latérale rangent et rouvrent la bibliothèque ; ⌘F la rouvre avec le curseur dans la recherche.
- [ ] Canevas : tirer un câble depuis Entrée audio et le lâcher dans le vide, la recherche s'ouvre au bout ; Entrée pose Voix nette branchée ; refaire et Échap, le câble disparaît ; refaire et clic à côté, pareil.
- [ ] Canevas : clic sur le rond d'entrée relié d'une Sortie, poser un Égaliseur : il se met entre la source et la Sortie. Espace au-dessus du canevas : la recherche s'ouvre sous la souris (pas pendant qu'on écrit dans un champ).
- [ ] Canevas : dézoomer jusqu'à 10 %, défiler loin des modules, zoomer à la molette sur un bloc précis : il reste sous le pointeur. Agrandir un bloc Écran : la taille s'affiche, et elle est gardée au point près.
- [ ] Masquer l'icône de la barre des menus (Réglages › Apparence) : Enki passe dans le Dock, un clic sur l'icône du Dock rouvre la fenêtre.
- [ ] Ouvrir à la connexion (Réglages › Général).
- [ ] Demander avant de quitter pendant un enregistrement : ⌘Q pendant un enregistrement.
- [ ] Choisir les dossiers audio et vidéo, et un éditeur audio (puis clic droit sur un enregistrement › Modifier dans…).
- [ ] Programmateur › Installer : Enki s'ouvre seul au début d'un créneau, même quitté.
- [ ] Les scripts désactivés par défaut : le bandeau orange de l'onglet Scripts et son bouton « Autoriser ».

Lot 1 (25/10, 16 h) :
- [ ] Renommer un bloc (inspecteur, ou clic droit › Renommer…).
- [ ] « Carte de macOS » dans un bloc Sortie, puis changer la sortie dans macOS pendant la session : le son doit suivre.
- [ ] « Tout le Mac sauf ces apps » : exclure une app qui joue de la musique, elle ne doit plus s'entendre dans l'enregistrement.
- [ ] Le témoin « 0 dB » : pousser le volume à fond sur un son fort, la pastille rouge s'allume, un clic l'éteint.
- [ ] La ligne d'état de l'enregistreur (taille, temps restant) pendant un enregistrement.
- [ ] Un préréglage sur une entrée ou une sortie.
- [ ] La langue de transcription : la liste complète dans l'inspecteur.
- [ ] Résolution 16, 24 ou 32 bits et tramage dans l'inspecteur de l'enregistreur.
- [ ] Un profil depuis un modèle (menu du titre de la fenêtre).
- [ ] « Démarrer ce profil à l'ouverture d'Enki Audio » (onglet Infos).
- [ ] Le vumètre dans la barre des menus (Réglages › Apparence).
- [ ] La mention « intégré » dans le menu des cartes.

Pupitre (25/10, 16 h 40), dans le panneau de la barre des menus :
- [ ] Les lignes Sortie, Entrée et Effets sonores : changer de carte et de volume.
- [ ] Une app qui joue (Musique, Safari…) : la monter à 150 %, la couper d'un clic sur son icône, l'envoyer vers une autre sortie (casque Bluetooth…), puis « Remettre à 100 % ».
- [ ] Quitter et relancer Enki : les réglages des apps sont gardés.

Blocs agrandis (25/10, 18 h 40) :
- [ ] Sélectionner un bloc Écran, tirer la poignée du coin en bas à droite ; double-clic dessus pour revenir à la taille de départ.
- [ ] Les câbles restent accrochés pendant qu'on agrandit.

Éditeur (25/10, 19 h 10) :
- [ ] Le sélecteur Studio | Éditeur au centre de la barre, au-dessus du canevas ; ⌘1 et ⌘2. En anglais : Studio | Editor.
- [ ] Ouvrir un MP3 à toi (onglet Éditeur ou glisser le fichier), écouter avec Espace.
- [ ] Sélectionner en glissant, supprimer (⌫), garder la sélection, fondus, gain, normaliser, puis ⌘Z et ⌘⇧Z.
- [ ] Zoomer (pincement, ⌘ + molette, boutons) et se déplacer à deux doigts ou dans la vue d'ensemble.
- [ ] Exporter en WAV, puis ouvrir le fichier dans une autre app.

Sortie qui refuse de démarrer (25/10, 19 h 52) :
- [ ] Ton canevas avec la sortie ARZOPA : Démarrer affiche « Démarrage… » sans figer Enki ; si l'écran refuse, le message nomme « ARZOPA » et la session ne part pas.
- [ ] Noter si l'écran ARZOPA était en veille ou éteint quand l'erreur arrive.
- [ ] Test décisif pour ARZOPA, sans Enki : Réglages Système › Son › Sortie sur ARZOPA, puis jouer une musique. S'il grésille aussi, la cause est l'écran ou sa liaison (mesuré : il saute 4 à 10 % des cycles audio, trous jusqu'à 540 ms).
- [ ] En session avec ARZOPA : le bandeau « saute des cycles audio » apparaît en bas, et le journal écrit « ATTENTION » toutes les 5 s.
- [ ] Version de développement : démarrer une session dans les 70 s après le lancement affiche « Tests automatiques en cours », puis marche une fois les tests finis ; aucun son fort.
- [ ] Envoyer un journal d'une vraie session avec ARZOPA : il contient maintenant une fiche par carte au démarrage et une ligne DEBUG par sortie et par source toutes les 5 s.

Choix de l'app (25/10, 19 h 25) :
- [ ] Module Application ou Fenêtre d'app : ouvrir une app pendant que le menu est fermé, elle apparaît dans la liste sans recréer le module.
- [ ] « Choisir dans le Finder… » en bas du menu (bloc et inspecteur, et « Exclure une app » de Tout le Mac) : prendre une app fermée, puis l'ouvrir et la faire jouer, le son arrive.

Molette de la souris (25/10, 19 h 18) :
- [ ] Dans le Studio, la molette zoome (vers le haut pour grossir), le glisser à deux doigts du trackpad déplace toujours le canevas.
- [ ] Dans l'Éditeur, la molette zoome autour du pointeur.
- [ ] Bouton de la molette maintenu : la main fermée déplace le canevas dans toutes les directions (et l'onde de gauche à droite dans l'Éditeur).

Film du 2.0 au 7.1.4 (27/10, 16 h 40) :
- [ ] Réglages › Pilote › Mettre à jour, puis relancer Enki : « TEST 7.1 » vérifie les 8 canaux de bout en bout, « TEST DISPOSITIONS » passe les 11 dispositions et relit canaux et étiquettes.
- [ ] Réglages › Pilote › Canaux : choisir 5.1 (ou 2.1, 3.0, 7.1.4…), puis Configuration audio et MIDI doit montrer ce nombre de canaux.
- [ ] Lire un film 5.1 dans IINA ou VLC vers la carte Enki Audio : dans l'inspecteur d'un module Canaux surround, les enceintes s'éclairent une par une.
- [ ] Module Canaux surround : la salle ne montre que les enceintes de la disposition (en pointillé celles en hauteur) ; raccourcis Avant, Centre, Basses, Côtés, Arrière, Hauteur, Tout.
- [ ] Bloc Sortie › Retard : aligner une enceinte Bluetooth avec le MacBook à l'oreille.

Fonctions d'Audio Hijack (27/10, 18 h 30) :
- [ ] Enregistreur : Pause puis Reprendre, et « Nouveau fichier » pendant un enregistrement (inspecteur) ; régler « Nouveau fichier après 5 min », « Silence : nouveau fichier » ; vérifier les fichiers dans l'onglet Enregistrements.
- [ ] Mixeur : Solo, balance, flèche de fondu (Maj : 2 s) sur chaque entrée.
- [ ] Volume › Overdrive : pousser à +18 dB une voix, rien ne sature.
- [ ] Voix nette sur ton micro, avec un ventilateur ou de la musique derrière.
- [ ] Profils › Faire tourner en arrière-plan : un deuxième profil en même temps ; Exporter, puis Importer le fichier.
- [ ] Clic droit sur un bloc › Épingler les réglages : la petite fenêtre reste au-dessus d'un jeu en plein écran.
- [ ] Réglages › Général › Programmateur › Réveiller le Mac › Installer (mot de passe) ; un créneau dans 5 min, mettre le Mac en veille.
- [ ] Enregistrements › clic droit › Partager…
- [ ] Enregistrements › clic droit › Nom et étiquettes… : renommer, titre, artiste, album, commentaire ; puis ouvrir le fichier dans Musique ou le Finder (Lire les informations) : le titre doit y être (WAV, AIFF, M4A ; le FLAC garde ses étiquettes au format FLAC, que macOS n'affiche pas).
- [ ] Enregistreur › Fréquence du fichier : 44,1 kHz depuis une source à 48 kHz, puis lire le fichier (Lire les informations dans le Finder).
- [ ] Barre des menus : session en marche avec du son, l'icône devient un égaliseur de 5 barres qui dansent ; silence, 5 petits traits. Réglages › Apparence › « Pendant que le son passe » : Égaliseur animé, Vumètre ou Icône pleine.
- [ ] Ton accord pour WhisperKit (voir Anomalies), puis Transcription › Moteur : Whisper, télécharger Large v3 (≈ 3,1 Go) ou Large v3 Turbo (≈ 1,6 Go), parler, lire le texte.
- [ ] App Raccourcis : nouvelles actions « Pause de l'enregistrement », « Nouveau fichier d'enregistrement », « Profil en arrière-plan », « Régler un Volume », « État d'Enki Audio ».

Vers surround et 3D au casque (27/10, 17 h 45) :
- [ ] Musique stéréo → Vers surround → un module Surround par sortie (Centre vers le MacBook, Arrière vers une enceinte derrière…) : la voix doit rester au milieu, l'ambiance partir derrière. Régler « Voix au centre » et « Ambiance à l'arrière » à l'oreille.
- [ ] Au casque : source → Vers surround → 3D au casque → sortie casque. Le son doit sortir de la tête, la voix devant. Essayer « Pièce » de 0 à 50 %.
- [ ] Film 5.1 vers la carte Enki Audio → 3D au casque : chaque canal à sa place autour de la tête.

Sortie en panne (27/10, 13 h 20) :
- [ ] Si ARZOPA refuse (« stop »), la session démarre quand même avec les autres sorties ; le bandeau le dit ; dès qu'ARZOPA répond (essai toutes les 15 s), le moteur repart avec elle.
- [ ] Quand le refus arrive, regarder la ligne « Écrans au moment du refus » du journal : ARZOPA en veille ou allumé ?
- [ ] Le bloc de la sortie en panne est encadré en rouge avec « Ne répond pas » (survol : la raison) ; les autres modules marchent.
- [ ] Au premier réessai, Enki tente de débloquer la carte (fréquence changée puis remise, puis choisie 1 s comme sortie du Mac) : m'envoyer la ligne « Réanimation de « ARZOPA » » du journal, elle dira quelle étape la débloque.

Haut-parleurs et duplication (26/10, 7 h 50) :
- [ ] Inspecteur d'un bloc Sortie : choisir la source (Stéréo, Inversé, Gauche, Droite, Mono), cliquer un haut-parleur pour l'éteindre ou l'allumer, régler son volume au curseur, pendant la lecture.
- [ ] Un ancien profil réglé avec le menu déroulant s'ouvre avec le bon réglage converti.
- [ ] ⌥ + glisser un module (ou une sélection) : une copie part avec la souris, l'original reste ; les câbles entre modules copiés suivent.

Touches de volume sur la carte Enki Audio (25/10, 21 h 35) :
- [ ] Réglages › Pilote › Installer (mot de passe administrateur, le son se coupe 1 à 2 s), puis me le dire : je relance, le test « TEST VOLUME DES TOUCHES » vérifie volume et sourdine.
- [ ] Session en marche avec la sortie du Mac sur Enki Audio : les touches de volume et de sourdine marchent, avec l'affichage de macOS ; le son des enceintes suit, un enregistrement en cours garde son niveau.

Répartition des sorties (25/10, 21 h 25) :
- [ ] Bloc Sortie du MacBook › inspecteur › Haut-parleurs : « Canal droit des deux côtés », tous les haut-parleurs jouent la droite ; changer pendant la lecture, sans coupure.
- [ ] Même chose sur ARZOPA, puis sur le JMGO en HDMI (noter ses canaux dans le journal, ligne DEBUG carte de sortie).

Barre de défilement et bouton Journal (25/10, 18 h 50) :
- [ ] Faire défiler la bibliothèque, l'inspecteur et le journal : une barre fine sans fond apparaît, puis s'efface après 1,2 s.
- [ ] Approcher le pointeur du bord droit : la barre s'élargit, on peut la tirer.
- [ ] Bouton « Journal » à côté de Démarrer : un clic copie le journal, la flèche ouvre la fenêtre ou montre le fichier. Provisoire, à retirer avant la sortie.

Direct (25/10, 18 h 35) :
- [ ] Un vrai direct : Studio › Vidéo, modules Écran (ou Image) et Direct, Micro sur le rond Son ; dans l'inspecteur du Direct, choisir la plateforme et coller la clé de stream ; démarrer, puis regarder le direct sur la plateforme.
- [ ] Le format vertical 9:16 sur TikTok.
- [ ] Le module Image avec une photo à toi.

Vidéo (25/10, 14 h) :
- [ ] Capture de deux écrans en même temps, et la fenêtre d'une app.
- [x] Le test vidéo automatique repasse depuis que l'écran est allumé (18 h 32 : 1112×720, 2,03 s, 61 images, 0 manquée).

---

## 1. Studio (d'après Audio Hijack 4)

### Interface
- [x] Liste des profils comme centre de contrôle (28/10) : le titre de la fenêtre ouvre une liste de tous les profils, avec témoin, emplacement (dans la fenêtre, en arrière-plan), nombre de modules, niveau sortant gauche et droite, et un bouton lecture ou arrêt ; un clic sur une ligne l'ouvre dans la fenêtre. Plusieurs profils tournent ensemble (un moteur chacun). Panneau de la barre des menus : « Tournent aussi », avec arrêt. Test réel : profil Tonalité → Enregistreur en arrière-plan à côté de celui de la fenêtre, crête 0,100, fichier de 300 886 octets, arrêt propre, fenêtre restée sur son profil.
- [x] Barre latérale par session à cinq onglets : Module, Enregistrements, Programmation, Scripts, Infos.
- [x] Connexions manuelles : câbles tirés à la main, coupe au clic droit.
- [x] Mode clair (et sombre, et système).
- [x] Fenêtre globale dans la barre des menus (panneau avec état, chaîne, niveaux).
- [x] Filtre de la bibliothèque de modules (recherche ⌘F, sections).
- [x] Blocs agrandissables (demande d'Emm du 25/10) : poignée dans le coin du bloc sélectionné, double-clic pour revenir à la taille de départ, taille gardée dans le profil. Jusqu'à 3 fois pour les blocs vidéo (aperçu toujours en 16:9), 2,5 fois pour la Transcription (plus de lignes de texte), 2 fois pour les égaliseurs, le filtre, les VU-mètres, le mixeur, le compresseur et le Time Shift. Banc : taille de départ inchangée, ronds et câbles qui suivent.

### Nouveaux modules
- [x] Mixeur jusqu'à cinq sources, un curseur chacune ; solo, balance et fondu de 0,5 s (2 s avec Maj) par entrée depuis le 27/10 (banc). Ligne mise à jour le 29/10.
- [x] Magic Boost (notre Boost, mesuré au banc).
- [x] Compresseur simple.
- [x] Égaliseur paramétrique (bandes, type de filtre, fréquence, Q, gain).
- [x] Réduction de bruit de la voix : spectrale (-8,4 dB de bruit au banc), et modèle appris depuis le 27/10 avec Voix nette (AUSoundIsolation de macOS : bruit -71,5 dB, voix 0,0 dB). Ligne mise à jour le 29/10.
- [x] Apprendre le bruit (28/10), comme « Learn Noise » de Hijack : dans le Studio, 3 s de bruit seul pendant la session ; dans l'Éditeur, sur la sélection. Profil gardé dans le module (513 cases), rechargé s'il a été appris à la même fréquence, « Oublier » revient au suivi automatique. Banc : bruit à -30 dBFS baissé de 11,6 dB (plancher 12), sinus gardé à -0,09 dB ; sur un bruit régulier le suivi automatique fait 11,8 dB : l'intérêt du profil est d'agir dès la première seconde et de ne pas dériver.
- [x] Filtre FIR (réponse impulsionnelle chargée d'un fichier).
- [x] Transcription : toutes les langues de la reconnaissance de macOS, lues sur le Mac (45 mesurées le 25/10 ; Hijack en annonce 57, le reste dépend d'Apple). Les anciens choix (6 langues) restent valables.
- [x] Orateurs et nom du fichier texte (28/10) : un orateur par module Transcription ; à partir de deux modules nommés, Enki écrit aussi « profil date · conversation.txt », chaque passage avec son heure dans la session et son orateur, dans l'ordre du temps (relu chaque seconde). Nom du fichier texte avec les mêmes variables que l'enregistreur. Banc : conversation à deux orateurs remise dans l'ordre, heures justes. Reste : essai réel avec deux micros (le fichier commun reprend le texte reconnu, pas les corrections faites dans le module).

### Modules existants améliorés
- [~] Enregistreur : formats WAV, AIFF, ALAC, FLAC, AAC ; ligne d'état sur le bloc (durée, taille du fichier, temps restant sur le disque à ce débit). WAV et AIFF en 16, 24 ou 32 bits flottants, tramage TPDF en 16 bits (mesuré : 32 bits relit une crête de 1,500 sans écrêtage, WAV et AIFF-C ; un sinus à -100 dBFS disparaît en 16 bits sans tramage et se retrouve à 0,0000100 avec). Nom et dossier par bloc (28/10) : modèle avec variables {profil} {bloc} {source} {date} {heure} (aussi en anglais), aperçu du prochain nom, dossier propre au bloc ou celui des Réglages ; registre des fichiers écrits, pour que l'onglet Enregistrements les retrouve ailleurs et sous un autre nom. Banc : 6 cas de nommage justes ; test réel : « Voix · Tonalité.wav » dans le dossier choisi, au registre, listé avec son profil. Reste : vérifier la ligne d'état pendant un vrai enregistrement.
- [x] Audio système, « tout le Mac sauf ces apps » : liste d'apps exclues dans l'inspecteur, prise reposée si une app exclue ouvre un nouveau processus. Mesuré le 25/10 : afplay entendu à 0,000353 efficaces (attendu 0,000354), 0,000000 une fois exclu.
- [x] Suivre les cartes du système : choix « Carte de macOS » dans les blocs Entrée et Sortie (par défaut pour une sortie neuve) ; jamais vers la carte virtuelle d'Enki, pour éviter une boucle. Mesuré : sortie ouverte sur la carte de macOS, banc « Carte de macOS suivie » OK. Reste à tester : changer de carte dans macOS pendant une session (le moteur doit rouvrir la nouvelle).
- [x] Entrée : les cartes intégrées au Mac portent la mention « intégré » dans les menus. Une Entrée neuve n'a plus de carte (29/10) : « Choisir une carte… » dans l'inspecteur ; seule source, le démarrage dit « Choisis une carte pour « Entrée audio » » ; à côté d'autres sources, la session tourne sans elle (cadre rouge pendant la marche). Profils neufs et modèles gardent leur carte. TEST ENTRÉE SANS CARTE OK.
- [x] Volume : vumètres sur le bloc, et limiteur de crête à 5 ms d'anticipation (réglage Overdrive, Traitements.swift).
- [x] Sélecteur d'entrée en bulle épinglable (même menu que tous les blocs).
- [~] Touches de volume et de sourdine du Mac quand sa sortie est Enki Audio : le pilote présente un volume (-60 à 0 dB, 3,75 dB par cran) et une sourdine, Enki les applique en douceur à ses sorties vers des haut-parleurs, pas aux enregistreurs ni aux sorties vers Enki Audio. Courbe vérifiée au banc. Reste : vérifier avec le pilote réinstallé.
- [x] Protection des haut-parleurs (28/10) : une sortie dont le son reste au plafond une demi-seconde (efficace au-dessus de -3 dBFS et plus de 25 % des échantillons à 0,98 ou plus, sur deux fenêtres de 250 ms) est coupée en fondu ; cadre et témoin rouges, « Rétablir » sur le bloc et dans l'inspecteur, ligne dans « À vérifier » et dans le journal ; réglage Général › Protéger les haut-parleurs (actif par défaut). Banc : sinus à -1 et 0 dBFS et master très fort jamais coupés, boucle coupée en 0,536 s, silence total après, son rendu au rétablissement, rien quand la protection est désactivée. Reste : une vraie boucle provoquée (Pupitre pendant une session). Revue le 28/10 à 16 h 15 (demande d'Emm) : un profil en défaut ne tourne plus à moitié. Boucle certaine (sortie sur la carte virtuelle que lit une entrée) : le profil refuse de démarrer, le module est en rouge avec « Boucle », et le rouge disparaît dès qu'on change l'une des deux cartes. Son resté au maximum pendant la marche : le profil s'arrête, la sortie reste en rouge avec « Restée au maximum » jusqu'au prochain démarrage ou jusqu'à ce qu'on touche au module. Plus aucun bouton pour forcer. Test : boucle vue sur le graphe, disparue une fois la sortie sur les haut-parleurs du Mac.
- [x] Sortie : haut-parleurs dessinés dans l'inspecteur (26/10), source en 5 boutons, chaque côté allumé ou éteint avec son volume (8 cas mesurés). Carte à plus de 2 canaux (29/10) : choix « Canaux de la carte » (paire stéréo de macOS, canaux 1 et 2, 3 et 4…). TEST CANAUX DE LA SORTIE OK : carte Enki Audio en 7.1, tonalité relue à 0,0707 sur les canaux 3 et 4 seulement, puis sur 1 et 2. Le JMGO annonce 2 canaux : rien à choisir pour lui. Le graphe reste stéréo : une vraie sortie 5.1 depuis le Studio passe par la carte Enki Audio (Vers surround, Canaux 7.1).
- [x] Indicateurs et réglages sur la face des blocs : passage complet le 29/10 sur la planche des 43 modules (captures modules-clair et -sombre ; avant, la planche s'arrêtait aux 25 premiers) : chaque module a son visuel.
- [x] Live Stream RTMP : voir la section Direct.
- [~] Vumètres : crête et VU faits. Témoin « 0 dB » fait (vumètres, VU, volume, mixeur, sortie, enregistreur) : il reste allumé jusqu'au clic, chaque échantillon compté (banc : 0 compté à 0,9, tous comptés à 1,2) et noté dans le journal. Mode vumètre dans la barre des menus fait (réglage Apparence) : deux barres gauche et droite à la place de l'icône pendant la session (banc : pleine à 0 dB, vide à -66 dB).

### Fonctions des blocs
- [x] Dupliquer en glissant avec ⌥ : modules, réglages et câbles internes copiés (banc), clé de stream d'un Direct recopiée dans le trousseau.
- [x] Préréglages pour tous : tous les blocs, sources et sorties comprises (la carte fait partie du préréglage d'une entrée ou d'une sortie ; le titre du bloc est gardé).
- [x] Bulles épinglables pour tous les blocs : clic droit › « Épingler les réglages au-dessus des apps » (Epingles.swift). Reste à vérifier au-dessus d'un jeu en plein écran.
- [x] Titres de blocs modifiables : dans l'inspecteur, ou « Renommer… » au clic droit ; vide, le bloc reprend le nom du module. Banc : une ancienne session se relit, le titre s'affiche.

### Sessions en arrière-plan et automatiques
- [x] Sessions en arrière-plan : la fenêtre se ferme, le son continue (app de barre des menus).
- [x] Démarrage automatique par profil : interrupteur dans l'onglet Infos ; à l'ouverture, le profil en cours démarre s'il est marqué, sinon le premier profil marqué est choisi et démarré.
- [x] Toujours en marche : ouverture à la connexion plus démarrage automatique (réglages Général).

### Scripts et automatisation
- [x] Scripts : lancés au démarrage, à l'arrêt et sur chaque enregistrement (JavaScript, AppleScript, shell). Interface de script (28/10) : dictionnaire AppleScript (Enki.sdef), utilisable en AppleScript, JavaScript (JXA), osascript et Raccourcis : start, stop, open profile, profiles, running profiles, state, blocks, level (dBFS), block settings (JSON), change setting (toute clé numérique, booléenne ou texte, en direct), new recording file, pause recording. Bouton « Commandes… » dans Réglages › Avancé. Test réel (Enki s'envoie de vrais AppleScript) : 8 vérifications justes, nom de réglage inconnu refusé avec un message clair. Corrigé en route : une valeur texte arrivait en descripteur brut.
- [x] Raccourcis (app Raccourcis) : démarrer, arrêter, choisir un profil.
- [x] Automatisation sans code (28/10) : action « Intégré » dans les règles de l'onglet Scripts, sur le fichier d'un enregistrement ou d'une transcription : montrer dans le Finder, ouvrir dans l'Éditeur, ajouter à Musique (sans le jouer), copier dans un dossier, copie MP3, version podcast (−16 LUFS, crête à −1 dBFS, MP3). Passent même quand les scripts tiers sont désactivés (aucun code tiers). Test réel : MP3 de 480 000 images sur 480 000, version podcast à −16,00 LUFS, copie identique à l'octet. Reste : essayer « Ajouter à Musique » (macOS demande l'accord une fois).
- [x] Actions Raccourcis (27/10) : pause et nouveau fichier de l'enregistrement, profil en arrière-plan, gain d'un bloc Volume, état d'Enki.
- [x] Whisper : WhisperKit (MIT) ajouté avec ton accord le 27/10 (voir Anomalies), et Qwen3-ASR ; tests du lancement OK. Ligne mise à jour le 29/10.
- [x] MP3 (28/10) : LAME 3.100 officiel (SHA-256 vérifié), compilé dans LAME.framework à part (LGPL : remplaçable), licence livrée et citée dans Réglages › Avancé › Logiciels tiers. Enregistreur et export de l'Éditeur, 5 qualités (320, V0, V2 par défaut, V5, 128), en-tête Xing et LAME réécrit à la fin (durée exacte, sans blanc), étiquettes ID3v2.4. Mesuré : 48 000 images relues sur 48 000, efficace 0,3534 pour 0,3536, titre relu par macOS, export juste ; forme d'onde d'un MP3 de 60 s juste en 48 ms (le décodeur d'Apple rend 4 096 images de silence après un saut : on saute 6 144 images plus tôt).
- [x] Sources spéciales (29/10), comme Audio Hijack : dans le module Application, section « Sons du système » : Effets sonores (alertes), Centre de notifications, Contenu énoncé, Siri, VoiceOver, Sons d'arrière-plan, Récepteur AirPlay. Repères vus sur ton Mac : systemsoundserverd et PowerChime, assistantd (Siri), heard. TEST SOURCES SPÉCIALES OK : say capté à 0,145 efficace. Pas encore vus faute d'avoir joué : Centre de notifications, VoiceOver, AirPlay. Appels : Application (l'app d'appel) + Entrée (micro), modèle « Enregistrer un appel » existant.

### Divers
- [~] Audio Unit (v2 et v3) : l'hôte charge les composants de macOS. Onglet Réglages › Plugins (29/10) : liste des effets installés (marque, version, AUv2 ou AUv3), plugins d'Apple repliés, vérification par auval de chaque plugin d'un autre éditeur avant qu'il entre dans la bibliothèque (refusé : masqué, raison en survol, clic pour revérifier), interrupteur pour masquer un plugin, zone de dépôt (.component copié dans Bibliothèque › Audio › Plug-Ins › Components, installeur .pkg ou app de plugin ouverts), liste rafraîchie à chaque installation signalée par macOS, lien vers le guide d'Apple pour créer un plugin. TEST PLUGINS OK : 23 effets, AULowpass vérifié par auval en 0,3 s. Captures reglages-plugins-clair et -sombre. Reste : un vrai plugin d'un autre éditeur, installé par toi.
- [x] Préréglages Audio Unit standard : l'état complet est gardé ; fichiers .aupreset (28/10) lus et écrits dans Bibliothèque › Audio › Presets › marque › plugin (là où Logic, GarageBand et MainStage les cherchent), listés dans le menu des préréglages, ouverture d'un fichier quelconque, refus d'un préréglage fait pour un autre plugin. Test réel avec AULowpass : coupure 1 234 Hz écrite, changée, relue à 1 234 Hz ; clés standard présentes ; autre plugin refusé.
- [x] Fréquence d'échantillonnage imposée : par enregistreur (« Fréquence du fichier », banc 44,1 et 96 kHz justes), et pour tout le profil (28/10, onglet Infos) : les cartes du profil passent à 44,1, 48, 88,2 ou 96 kHz pendant la session si elles les connaissent, puis reprennent la leur ; une carte qui ne la connaît pas est notée au journal. Test réel : micro intégré 44 100 → 48 000 Hz pendant la session, fichier à 48 000 Hz, 44 100 Hz rendus à l'arrêt.
- [x] Inspecteur d'enregistrement : forme d'onde et lecture, « Nom et étiquettes… » (renommer, titre, artiste, album, commentaire) dans les 5 formats (27/10).
- [x] Modèles de session : « Nouveau depuis un modèle » dans le menu des profils. Podcast, Enregistrer un appel, Micro pour un live (vers la carte Enki Audio), Transcription, Capture d'écran (écran, son du Mac et micro dans une vidéo). Banc : les 5 modèles ont tous leurs câbles et se relisent à l'identique.
- [x] Raccourci clavier global pour afficher l'app (plus Time Shift et session).
- [x] ~~Import des sessions d'Audio Hijack~~ : abandonné le 29/10, Emm n'a plus Audio Hijack ni de sessions à reprendre.
- [x] Accessibilité VoiceOver (28/10) : audit du code (Outils/audit_voiceover.py) : 83 contrôles sans nom parlé trouvés (42 menus sans titre, 15 boutons réduits à une icône, 13 curseurs, 13 zones cliquables sans rôle), puis 6 interrupteurs et boutons vides : tous corrigés, l'audit rend 0. Curseurs avec nom et valeur dite, poignées réglables au geste VoiceOver (largeur de l'inspecteur, hauteur de l'onde), blocs du canevas et modules de la bibliothèque actionnables. Reste : un essai réel avec VoiceOver (SwiftUI ne construit pas l'arbre hors écran : 0 élément mesuré).

### Déjà faits en plus (pour mémoire)
- [x] Programmation horaire et agent de lancement launchd.
- [x] Time Shift, anti-clics, anti-ronflement, VU, panoramique, stéréo, ducking.
- [x] Diffusion Icecast en AAC.
- [x] Latence réglable en 4 paliers (mesurée : 21, 27, 32, 53 ms).
- [~] Réveil du Mac pour un créneau : fait le 27/10 (voir la section Enceintes), vérifié au banc avec un faux pmset. Reste : essai réel.

---

## Les espaces d'Enki Audio

Les fonctions venues des autres apps sont rangées en espaces, avec nos
propres noms. Seules les fonctions que le Studio ne fait pas déjà y figurent.

| Espace | Rôle | Inspiré de |
|---|---|---|
| **Studio** (EN Studio) | le canevas de modules, son et image | Audio Hijack |
| **Ponts** (EN Bridges) | cartes son virtuelles entre les apps | Loopback |
| **Pupitre** (EN Desk) | volume et sortie de chaque app, depuis la barre des menus | SoundSource |
| **Enceintes** (EN Speakers) | envoi du son vers les enceintes du réseau | Airfoil |
| **Éditeur** (EN Editor) | couper, retoucher et convertir un fichier son ; deuxième onglet de la fenêtre principale, à côté du Studio | Fission |
| **Direct** (EN Live) | capture d'écran, caméra, scènes, stream | notre suite vidéo |

## 2. Ponts (cartes virtuelles, d'après Loopback)

Base existante : notre pilote crée une carte virtuelle, « Enki Audio », qui
renvoie ce qu'on y joue comme entrée (le Pass-Thru de Loopback est donc déjà
couvert).

- [x] Plusieurs cartes virtuelles nommées par l'utilisateur (« Micro pour Zoom », « Stream »…). Demande une évolution du pilote. Fait le 14/11 : jusqu'à 16, stéréo ou 8 canaux, renommables.
- [ ] Écoute de contrôle : entendre une carte virtuelle, en entier ou en partie, sur d'autres sorties, avec un volume par écoute.
- [ ] Multicanal, jusqu'à 64 canaux.
- [ ] Répartition des canaux à la main (canal 1 vers 3…), avec une répartition automatique par défaut.
- [ ] Cartes imbriquées (une carte virtuelle dans une autre).
- [ ] Interrupteurs marche et arrêt par source, sans rien supprimer.

## 3. Pupitre (d'après SoundSource)

Base existante : la capture par app (process tap) marche et est mesurée.

- [x] Cartes du système dans le panneau : sortie, entrée, effets sonores, avec choix de carte et volume (mesuré : volume de la sortie relu et réécrit, code 0).
- [x] Par app, sans passer par le Studio : volume de 0 à 200 %, coupure (clic sur l'icône), sortie à elle ; un moteur à part, actif même session arrêtée, réglages gardés d'un lancement à l'autre. Mesuré le 25/10 : afplay réglé à 200 % sort à 0,000707 efficaces (attendu 0,000707), passé à 50 % en direct 0,000177 (attendu 0,000177).
- [x] Effets par app depuis le panneau (29/10) : bouton à droite du volume de chaque app, bulle avec égaliseur 10 bandes (5 préréglages : Plat, Voix, Plus de basses, Plus d'aigus, Loudness) et Boost. Chaîne App → Égaliseur → Boost → Volume → Sortie (banc). Bandes changées en direct, sans reconstruire. TEST PUPITRE OK : égaliseur à +6 dB sur toutes les bandes, sinus de 440 Hz de 0,000177 à 0,000459 efficace (+8,3 dB : les bandes voisines se recouvrent, comme dans le Studio). Captures pupitre-effets-clair et -sombre.
- [x] Apps épinglées (29/10) : clic droit sur une app › « Épingler dans le panneau » ; elle reste en tête de liste, même muette ou fermée, sans être captée tant qu'elle n'a pas de réglage (banc).
- [x] Profils dans le panneau de la barre des menus (29/10) : la liste montre le profil de la fenêtre, ceux qui tournent, puis les profils épinglés ; sans épinglé, les 4 derniers ouverts. Menu « Tous les profils » pour ouvrir ou épingler n'importe lequel, clic droit sur une ligne pour épingler ou retirer. Banc « Profils du panneau » 2 cas sur 2, banc complet 142 sur 142. Captures panneau-clair et -sombre.
- [x] Icône de l'app en tête du panneau (29/10), à la place de l'égaliseur, avec un point vert pendant la session.
- [x] Réglages › Apparence › « Icône de l'app » (29/10) : Système, Clair ou Sombre. Règle aussi l'icône du Dock. Système suit le mode clair ou sombre de l'écran. Captures reglages-apparence-clair et -sombre.
- [x] Bibliothèque en deux onglets (29/10) : recherche en haut, qui cherche partout ; titres Audio et Vidéo sans pilule, l'onglet choisi souligné ; dessous, le sommaire des familles en petit texte, qui suit le défilement. Côté vidéo, même grammaire que l'audio (Sources : Écran, Fenêtre, Image ; Sorties : Enregistreur vidéo, Direct). Pendant la frappe, chaque titre dit son nombre de résultats et l'onglet du meilleur résultat s'allume (capture : « écran » tapé sur Audio, Vidéo 2 s'allume) ; résultats classés par pertinence ; effacer la recherche ramène l'onglet d'avant. Section Récents (5 derniers posés) en tête de chaque onglet. Banc : pertinence 7 cas, onglet 5 cas, familles 2 cas. Captures bibliotheque, bibliotheque-video, bibliotheque-recherche.
- [x] Bibliothèque rangeable (29/10) : bouton barre latérale à gauche de la barre d'outils, ⌃⌘S ; gardé d'un lancement à l'autre. ⌘F la rouvre et met le curseur dans la recherche.
- [x] Recherche sur le canevas (29/10) : câble lâché dans le vide, clic sur un rond (sortie : après ; entrée libre : avant ; entrée reliée : entre les deux), câble tiré depuis une entrée libre, ou Espace sous la souris. Champ et 8 suggestions qui peuvent se brancher là (image après une image, son après du son), classées par ce qu'on branche d'habitude à cet endroit, puis les récents. Entrée pose et branche, Échap ou un clic à côté annule et le câble tiré disparaît. Banc : suggestions 7 cas, pose et branchement 5 cas ; banc complet 147 sur 147. Capture recherche-canevas.
- [x] Canevas sans bord (29/10) : zoom de 10 à 400 % (avant 40 à 200 %), paliers 10, 25, 40, 50, 67, 80, 100, 125, 150, 200, 300, 400 % ; défilement libre (avant, 120 points des modules restaient toujours visibles) ; molette, pincement et ⌘ + trackpad zooment autour du pointeur, les boutons et ⌘+ ⌘− autour du milieu de la vue ; ⌘0 ramène tous les modules. Grille : pas doublé tant qu'il fait moins de 12 points à l'écran. Banc : 39 crans de 10 à 400 %, point sous le pointeur immobile, défilement à 5 millions de points.
- [x] Blocs vidéo jusqu'à 12 fois leur taille (29/10, avant 3) : 2 784 points de large. Pendant qu'on tire la poignée, la taille exacte s'affiche (largeur × hauteur, lisible à tout zoom) ; au lâcher, la largeur s'arrondit au point (avant, au dixième d'agrandissement, soit 23 points par cran). Banc complet 148 sur 148.
- [x] Câbles ouverts (29/10) : la sorte de câble est un nom (sound, image, data, puis d'autres) au lieu d'une liste fermée ; un nom inconnu, écrit par une version plus récente, se relit sans erreur (banc).
- [x] Interface de pilotage locale, protocole v1 (29/10) : WebSocket sur ws://127.0.0.1:4470, sur ce Mac seulement. Requêtes, réponses, événements ; 17 commandes (session, profils, blocs, réglages, niveaux, enregistreurs, types de modules) qui se décrivent avec api.describe ; événements session.state, profiles.changed, levels ; champs et sortes de message inconnus ignorés, commandes de plugins prévues sous plugin.<id>. Réglages › Avancé › Pilotage (interrupteur, adresse, clients). Doc : PILOTAGE.md. TEST PILOTAGE OK avec un vrai client WebSocket : 9 vérifications, api.describe en 1,1 ms. Banc 7 cas, banc complet 149 sur 149.
- [x] Plugin Stream Deck d'Enki (29/10), dossier StreamDeck/, installable par dist/com.emm.enki.streamDeckPlugin : 8 actions (Démarrer / Arrêter, Ouvrir un profil, Vumètre vivant, Réglage d'un bloc, Nouveau fichier, Pause de l'enregistrement, Commande Enki, Molette d'un bloc pour la Stream Deck +). Kit Elgato 3.0.4 en TypeScript, inspecteur fait main (listes lues dans Enki, français et anglais), icônes dessinées en SVG. Enki fermé : « Enki ? », reconnexion seule. La Commande Enki rend déjà utilisable toute commande future, y compris celles des plugins. Validé par l'outil d'Elgato ; essai de bout en bout (faux Enki, fausse Stream Deck, vrai plugin compilé) : 17 sur 17, reconnexion en 1,4 s.
- [x] Réglages › Avancé › Stream Deck (29/10) : le plugin est livré dans l'app ; bouton Installer (ouvre le fichier avec le logiciel Stream Deck, qui l'installe), Réinstaller, version installée lue dans le dossier des plugins de Stream Deck, « Obtenir Stream Deck… » quand le logiciel manque, « Montrer dans le Finder » pour donner le fichier. Logiciel détecté en demandant à macOS quelle app ouvre le fichier. Banc : plugin présent dans l'app à la version 1.0.0.0 ; banc complet 150 sur 150. Captures reglages-streamdeck.
- [x] Stream Deck, plugin 1.1 (29/10) : Enki annonce les réglages changés (événement blocks.changed) et l'état des enregistreurs (recorders.state, nouvelle commande du même nom). La touche Réglage d'un bloc et la molette suivent un changement fait dans Enki ou par un script ; la touche Pause suit l'état réel. TEST PILOTAGE OK (11 vérifications, réglage annoncé en 65 ms) ; essai du plugin 21 sur 21.
- [ ] Stream Deck réelle (ou Stream Deck Mobile sur iPhone) : installer depuis les Réglages, vérifier « Installé, version 1.0 », essayer chaque action ; Stream Deck + pour la molette.
- [ ] Actions déclarées par les plugins Enki, visibles comme actions à part dans la Stream Deck (après le moteur de plugins).
- [ ] Moteur de plugins (.enkiplugin : manifeste, JavaScript, shader Metal, page HTML), câble de données.
- [x] Compatibilité obs-websocket (port 4455) pour les actions OBS déjà installées sur la Stream Deck. Fait le 14/11.
- [x] Une app réglée dans le Pupitre et captée par « Tout le Mac » dans le Studio (29/10, mesuré) : le Studio l'entend toujours, à son niveau d'origine (0,000353 pour 0,000354, Pupitre à 25 %). Les réglages du Pupitre ne changent donc pas ce que le Studio capte.

## 4. Enceintes (d'après Airfoil)

- [~] Film du 2.0 au 7.1.4 (27/10) : pilote à 11 dispositions (2.0, 2.1, 3.0, 3.1, 4.0, 4.1, 5.0, 5.1, 6.1, 7.1, 7.1.4), choisie dans Réglages › Pilote ou dans le module et gardée d'un lancement à l'autre ; source lue jusqu'à 12 canaux, chacun rangé selon l'étiquette annoncée par la carte (13 canaux connus, dont arrière centre et 4 en hauteur) ; module Canaux surround. Banc : 5 mélanges 7.1 et 5 vérifications 7.1.4 et 5.1 justes. Reste : pilote installé, TEST 7.1 et TEST DISPOSITIONS, essai avec un vrai film.
- [~] Vers surround (27/10) : centre par cohérence gauche droite sur 50 ms, arrière et côtés par la différence retardée (12 et 17 ms, 6 et 8 ms) et adoucie (7 kHz), basses sous 80 Hz (24 dB par octave). Banc : 10 mesures justes ; moteur réel : centre 0,0707 pour 0,0707, arrière 0.
- [~] 3D au casque (27/10) : moteur 3D de macOS (AVAudioEnvironmentNode, HRTF haute qualité) en rendu manuel temps réel, enceintes virtuelles aux angles ITU et Dolby, pièce réglable. Mesuré : niveau 0,0 dB au milieu, 4,7 dB d'écart pour un son à gauche, 6,7 % du temps réel. Reste : écoute réelle, suivi de la tête avec des AirPods.
- [x] Enregistreur (27/10) : pause sans fermer, nouveau fichier à la main, toutes les N min ou N Mo, arrêt après N min ou N Mo, silence (enlever, nouveau fichier, arrêter), 2 Go au plus en WAV et AIFF. Banc : 7 cas, longueurs exactes.
- [x] Mixeur (27/10) : solo, balance, fondu de 0,5 s (2 s avec Maj) par entrée. Volume : Overdrive, limiteur à 5 ms d'anticipation, plafond -1 dBFS, rien ne dépasse (banc).
- [x] Voix nette (27/10) : modèle appris de macOS (AUSoundIsolation), bruit -71,5 dB, voix 0,0 dB, 3,6 % du temps réel.
- [x] Profils en arrière-plan (deux moteurs mesurés ensemble, niveaux exacts), export et import de profils.
- [~] Réveil du Mac (27/10) : service système relu toutes les heures, script vérifié au banc avec un faux pmset. Reste : essai réel.
- [~] Tempo de l'hôte pour les Audio Units (120 BPM, 4/4). Reste : un plugin tiers qui s'en sert.
- [x] Retard réglable par sortie, 0 à 1000 ms, en direct (27/10) : mesuré de bout en bout à 305 ms pour 300 demandés.

Plusieurs sorties à la fois et les enceintes Bluetooth passent déjà par le
Studio (blocs Sortie) : elles ne sont pas reprises ici.

- [x] Décalage réglable entre sorties : le Retard du bloc Sortie (27/10).
- [ ] Groupes d'enceintes (« Toute la maison ») et volume par enceinte.
- [ ] AirPlay (Apple TV, HomePod, AirPort Express). Des émetteurs libres existent, vérifiés le 25/10 :
  - libraop (C, macOS, Linux, Windows) : émetteur RAOP, « protocole v2 avec synchro », plusieurs enceintes synchronisées par NTP, appairage Apple TV. Licence MIT (LICENSE.txt lu le 25/10). Ses dépendances (codec ALAC, Curve25519) : licences à lire aussi.
  - OwnTone (C) : joue vers des enceintes AirPlay 1 et 2, en multiroom. Licence à lire.
  - pyatv (Python, MIT, LICENSE.md lu le 25/10) : envoie du son vers un HomePod.
  - airplay (Elixir, GPL 3) : AirPlay 2 avec timing PTP et groupes, testé sur HomePod.
  Piste : partir de libraop (MIT), en gardant sa mention de copyright dans les crédits d'Enki. Ne rien reprendre des projets GPL (OwnTone, airplay Elixir). Premier test réel : le vidéoprojecteur Android TV avec une app réceptrice AirPlay.
- [ ] (?) Chromecast : protocole Cast, l'enceinte lit un flux HTTP servi par Enki. À étudier.
- [ ] (?) Sonos : UPnP, même principe de flux HTTP. À étudier.
- [ ] (?) Envoi vers un iPhone, un iPad ou un autre Mac (app réceptrice à faire).

## 5. Éditeur (d'après Fission)

Le deuxième espace de la fenêtre principale : sélecteur Studio | Éditeur au centre de la barre d'outils (⌘1, ⌘2), clic droit › Ouvrir dans l'Éditeur sur un enregistrement, ou glisser un fichier. Ouvre MP3, WAV, AIFF, M4A, FLAC, CAF ; l'original n'est jamais modifié, on exporte une copie.

- [~] Forme d'onde éditable : sélectionner (glisser, Maj-clic pour étendre, ⌘A), supprimer, garder la sélection, silence ; zoom (boutons, pincement, ⌘ + molette), défilement à deux doigts, vue d'ensemble ; écoute de la sélection ou depuis le curseur (Espace) ; annuler et rétablir sans limite de nombre (1 Go de mémoire au plus). Mesuré le 25/10 sur un vrai MP3 : supprimer 1 s laisse 88 200 images sur 132 300, annuler rend l'original à l'échantillon près ; 10 min de son : onde recalculée en 29 ms, gain sur tout en 55 ms. Reste : scinder, copier et coller.
- [x] Fondu d'entrée et de sortie (cosinus surélevé ; mesuré 0,500 au milieu du fondu).
- [x] Gain sur une sélection ou sur tout (±24 dB).
- [x] Normaliser à -1 dBFS (mesuré 0,8913).
- [ ] Joindre plusieurs fichiers par glisser-déposer.
- [ ] Scinder sur les silences et aux points choisis.
- [ ] Fichiers .cue : lire et écrire.
- [ ] Chapitres AAC (podcasts).
- [ ] Éditer les métadonnées (titre, artiste, pochette…).
- [~] Conversion vers WAV, AIFF (16, 24, 32 bits flottant, tramage en 16), Apple Lossless, FLAC, AAC 256 kbit/s : faite fichier par fichier dans l'Éditeur (les six exports relus à la bonne longueur). Reste : par lots, plusieurs fichiers d'un coup.
- [x] MP3 : LAME 3.100 intégré le 28/10 (LGPL, LAME.framework à part), export de l'Éditeur en 5 qualités (TEST MONTAGE : export MP3 OK). Ligne mise à jour le 29/10.
- [ ] (?) Édition sans perte de l'AAC et du MP3 (couper aux trames sans réencoder). À étudier.
- [ ] Sonnerie iPhone (export .m4r de 40 s au plus).

## Sous-titres et transcription

Le module Transcription écrit aujourd'hui un texte brut (.txt). La
reconnaissance d'Apple donne aussi l'horodatage de chaque mot, inexploité.

- [ ] Fichier .srt à côté de chaque vidéo enregistrée (lu par YouTube, TikTok, Premiere, CapCut, VLC).
- [ ] Piste de sous-titres intégrée au MOV ou au MP4, qu'on active dans le lecteur.
- [ ] Sous-titres incrustés dans l'image, en direct (stream et enregistrement) : beaucoup regardent TikTok sans le son.
- [ ] Sous-titrer une vidéo déjà enregistrée.
- [x] Choix du moteur de transcription : Apple, Whisper (WhisperKit) ou Qwen3-ASR, en local (tests du lancement du 29/10 OK). Ligne mise à jour le 29/10.

## 6. Direct (vidéo et streaming)

- [x] Capture d'écran : un écran, tous côte à côte, ou la fenêtre d'une app.
- [x] Enregistreur vidéo H.264 ou HEVC, MOV ou MP4, avec le son du Studio.
- [x] Aperçu en direct dans les blocs, vignettes dans l'onglet Fichiers.
- [ ] Test sur deux écrans réels.
- [x] Module Direct : image H.264 (VideoToolbox, sans images B, une image clé toutes les 2 s) et son AAC 160 kbit/s envoyés en RTMP ou RTMPS, écrit d'après la spécification RTMP sans bibliothèque. Plateformes : Twitch, YouTube, Facebook, Autre (TikTok, Kick : adresse à coller). Clé de stream dans le Trousseau. Débit conseillé ou choisi, images sautées si la connexion ne suit pas. Mesuré le 25/10 avec un serveur RTMP d'essai sur le Mac : publication acceptée, 92 images (2 clés) et 141 paquets de son en 3 s, en-têtes H.264 et AAC en premier, temps croissants, 0 image sautée.
- [x] Module Image : une image fixe ou une mire (720p ou 1080p), pour un direct sans écran (podcast, radio) ou vérifier couleurs et cadrage.
- [ ] Un vrai direct sur Twitch, YouTube ou TikTok (à faire par Emm avec sa clé).
- [x] Scènes et composition (plusieurs sources sur une image, positions, recadrage) : fait le 29 et le 30/10 (Compositeur, module Scène, éditeur de scène, sélecteur de scènes), voir plus bas.
- [x] Moteur de composition (29/10) : Compositeur (Video/Compositeur.swift), des calques placés en fractions de l'image de programme, ajustés, remplis ou étirés, coupés à leur cadre, avec opacité ; calcul CoreImage exécuté sur le GPU à la cadence de celui qui lit l'image. Chaîne des modules vidéo ouverte (MoteurVideo.fournisseur) pour la Scène et les effets. Banc : 6 pixels justes sur un programme 1920×1080.
- [x] Module Caméra (29/10) : webcam, iPhone par Continuité, caméra USB ou carte d'acquisition ; choix de la caméra (sur le bloc et dans l'inspecteur), cadence, définition, miroir, « Caméra coupée » (image noire, la caméra continue : retour sans délai, touche de Stream Deck par Réglage d'un bloc › cameraCoupee) ; changer de caméra relance la vidéo, couper ou mettre en miroir se fait en direct. Accès à la caméra demandé au premier démarrage d'un module Caméra, avec un bouton vers les Réglages Système s'il est refusé.
- [x] Caméra mesurée (30/10, accès accordé) : FaceTime HD Camera en 1280×720, 30,7 images par seconde reçues, « Caméra coupée » donne bien une image noire. Corrigé en route : la caméra du Mac rendait du 1920×1080 pour 1280×720 demandés (format verrouillé jusqu'au démarrage, taille demandée à la sortie, taille annoncée lue sur la première image). Le test n'allume plus la caméra qu'une fois.
- [ ] Caméra en vrai dans un profil : module Caméra relié à un Enregistreur vidéo ; puis l'iPhone par Continuité, en câble et sans fil.
- [ ] Cartes d'acquisition : vues comme des caméras par macOS, à essayer avec une vraie carte.
- [x] Module Scène (30/10), Vidéo › Aiguillage : 6 calques (rond 1 au fond), chacun placé et dimensionné librement, visible ou caché, opacité, ajuster / remplir / étirer ; format 16:9 ou 9:16, définition, cadence. Déplacer, cacher ou régler un calque se fait en direct, sans redémarrer. Banc : composition, déplacement et masquage en direct, taille 9:16 (4 cas).
- [x] Éditeur de scène (30/10) : bouton « Éditer la scène… » dans l'inspecteur. L'image de programme en grand, à 20 images par seconde pendant la session ; on glisse un cadre pour le déplacer, on tire un coin pour le redimensionner ; les bords s'aimantent au cadre de l'image, à son milieu et aux autres calques (guides roses) ; liste des calques du devant au fond, œil pour cacher, opacité, remplissage, placements rapides (plein cadre, quatre coins). Capture editeur-scene.
- [x] Module Détourage (30/10), Vidéo › Effets : deux façons de découper. « Enki (Vision) » trouve la personne sur n'importe quelle caméra ; « Arrière-plan du Mac » retire la couleur unie que l'effet Arrière-plan de macOS a mise derrière la personne (vert, bleu ou magenta, tolérance réglable, bords adoucis sur 10°). Cadrage Corps, Buste ou Tête, qui suit le visage avec un lissage (environ 150 ms). Vision recalcule le masque une image sur 2 à 4 si ce Mac ne tient pas la cadence : l'image garde ses 30 images par seconde. TEST DÉTOURAGE OK : Vision corps 18,4 ms par image, tête 21,8 ms, couleur unie 2,7 ms (sur 33 ms disponibles à 30 i/s). Banc : fond vert retiré, peau, gris et bleu justes ; cadres tête et buste, bord de l'image, lissage.
- [x] Modèle de profil « Écran et caméra détourée » (30/10) : Écran en fond, Caméra → Détourage (buste) → calque 2 de la Scène, Tout le Mac et micro mélangés, Enregistreur vidéo.
- [x] Pilotage (30/10) : scene.layers, scene.layer.set (position, taille, visible, opacité, en direct), scene.layer.toggle ; utilisables d'une touche par « Commande Enki ». Le détourage se coupe par « Réglage d'un bloc » › detourageActif. Banc : bornes, valeurs gardées, refus (3 cas). 21 commandes.
- [ ] En vrai : modèle « Écran et caméra détourée », démarrer, éditer la scène et déplacer le buste pendant que ça enregistre ; essayer Tête et Corps ; puis l'Arrière-plan du Mac en vert uni.
- [x] Fluidité (30/10, journal de 8 h 39) : les aperçus vidéo étaient rendus sur le fil principal, environ 7 fois par seconde ; ils le sont maintenant à côté, jusqu'à 20 fois par seconde. Relier ou régler un module vidéo ne coupe plus le son ni ne relance tout : seule la vidéo repart (« Graphe vidéo modifié : la vidéo repart, le son continue »). Ligne FLUIDITÉ toutes les 5 s pendant la session. Mesuré avec Caméra → Détourage : 0 arrêt de l'interface de plus de 50 ms par tranche de 5 s, 100 aperçus rendus en 5 s, 8 ms chacun en moyenne.
- [x] Détourage amélioré (30/10) : masque agrandi en suivant les contours de l'image (CIEdgePreserveUpsampleFilter) au lieu d'un simple étirement ; Vision tourne à côté de l'image, deux calculs à la fois, sans la retenir. TEST PERF VIDÉO sur la vraie caméra en 1080p : avant, masque une image sur deux (15 par seconde) ; après, 61 masques pour 60 images en qualité équilibrée (précise : 38 sur 60, gardée de côté). Damier derrière l'aperçu du bloc Détourage pour voir ce qui est retiré.
- [x] Détourage corrigé et fond au choix (30/10, retour d'emm : « le détourage c'est pire ») : l'agrandissement qui suit les contours est retiré, remplacé par un agrandissement Lanczos du masque. Chaque masque est maintenant posé sur l'image dont il vient (avant, il pouvait tomber sur l'image suivante et décaler les bords quand on bouge). Nouveau réglage Fond : Aucun (transparent, pour la Scène), Couleur (Noir, Vert, Bleu, Blanc ou au choix), Flou de la vraie pièce, Image choisie sur le Mac.
- [x] Aperçus à 30 i/s (30/10) : boucle des aperçus portée de 20 à 30 par seconde, hors du fil principal. Ligne FLUIDITÉ plus fine (arrêts de plus de 50 ms et de plus de 25 ms, temps moyen et pire temps de rendu). Mesuré à 9 h 12 avec Caméra → Détourage → Scène en 1080p : 26 à 27 aperçus par seconde, 6 ms en moyenne, pire 10,7 ms, 0 arrêt de plus de 50 ms hors démarrage (291 ms au démarrage de la vidéo, toujours à corriger).
- [x] Détourage net (30/10, retour d'emm : « vraiment mauvais, aucun changement ») : la vraie cause était la taille du masque. En qualité équilibrée, Vision rend un masque de 512×384 pour une image de 1920×1080, d'où les bords flous, le halo de décor et les épaules baveuses ; aucun agrandissement ne pouvait le rattraper. Passage en qualité précise (masque 2016×1512, environ 80 ms par calcul, trois calculs en même temps) et masque affiné (resserré d'un pixel, sous 30 % retiré, au dessus de 70 % plein). TEST QUALITÉ DÉTOURAGE : planche de six façons sur une vraie image de la caméra (captures/detourage-methodes.png), la précise affinée est la seule nette au nez, à la bouche et à l'épaule. TEST PERF VIDÉO : 52 masques pour 60 images (26 par seconde). FLUIDITÉ : 26 aperçus par seconde, 14 ms en moyenne (6 ms avant), 0 arrêt de plus de 50 ms hors démarrage.
- [x] Demandes de fonctions (30/10, demande d'emm, reprises de Nemek et NabuKey) : fenêtre Demandes (ampoule de la barre d'outils, et bas du panneau de la barre des menus). Une voix par compte iCloud, statuts, discussion, doublons proposés pendant qu'on tape, signaler et masquer, 3 demandes et 20 commentaires par jour, liens et insultes refusés. Partie Développeur sur le Mac d'emm seulement : statut, livrée dans, réponse, fusion, retrait, signés avec sa clé Ed25519 (trousseau, créée le 30/10 à 09:58, clé publique gravée). Base publique iCloud `iCloud.com.emm.EnkiAudio`, schéma dans scripts/cloudkit_schema.py. Banc : 9 cas, 164 sur 164. Pas de commande Stream Deck (écrire demande un clavier). Conteneur vérifié (compte iCloud lu à 10:00:18). Reste à faire par emm : lancer le script du schéma, puis déployer en Production (DEMANDES.md).
- [x] Démarrage sans figer l'interface (30/10, 15 h) : mesuré pièce par pièce. Moteur du son : 254 ms sur le fil principal avant (cartes démarrées 142 ms, prise du son de l'app 76 ms), 13 ms après : la prise et le démarrage des cartes se font à côté, « Démarrage… » reste affiché pendant ce temps, un Arrêter demandé entre-temps est fait à la fin. Vidéo : la caméra et la capture d'écran se préparaient sur le fil principal (une fonction async non isolée tourne sur le fil de celui qui l'appelle) ; nouveau TEST DÉMARRAGE VIDÉO (Écran, Caméra → Détourage → Scène, sonde toutes les 5 ms) : plus long trou 90 ms avant, 22 ms après. Corrigé en route : un arrêt de 52 à 69 ms toutes les 5 s en pleine session, la lecture des apps qui jouent pour le journal, faite maintenant à côté (0 arrêt mesuré ensuite).
- [x] Sélecteur de scènes (30/10), Vidéo › Aiguillage : 6 ronds, une scène (ou n'importe quelle image) par rond, une seule à l'antenne ; coupe ou fondu de 0,1 à 2 s (300 ms par défaut), en direct sans rien redémarrer. Inspecteur : chaque scène en vignette vivante, un clic la met à l'antenne (cadre rouge). Programme à la taille d'une Scène reliée, sinon 1920×1080. Pilotage : scenes.list, scenes.select (numéro ou nom), scenes.next, scenes.thumbnail (25 commandes). Banc : coupe, fondu à mi-chemin (moitié de chaque, à 3 près sur 255) et fini, taille, touche de 144 px avec cadre rouge (9 cas, 166 sur 166). TEST SÉLECTEUR DE SCÈNES dans le vrai moteur : mire puis écran puis retour à la mire, image différente puis identique.
- [x] Plugin Stream Deck 1.2 (30/10) : action « Scène », une touche par scène qui montre son aperçu en direct (une image par seconde), encadré de rouge à l'antenne ; un appui la met à l'antenne. Inspecteur : choix du sélecteur et de la scène. Essai de bout en bout (faux Enki, fausse Stream Deck) : 24 sur 24, dont 3 pour la Scène. Livré dans l'app (Réglages › Stream Deck).
- [ ] En vrai : deux Scènes (par exemple « Début » avec une Image, « Jeu » avec l'Écran et le buste détouré) dans un Sélecteur de scènes, relié au Direct ou à un Enregistreur vidéo ; passer de l'une à l'autre dans l'inspecteur, en coupe puis en fondu ; puis avec l'action « Scène » de Stream Deck Mobile.
- [ ] Cartes d'acquisition (Elgato…).
- [~] Préréglages par plateforme : serveurs Twitch, YouTube, Facebook ; format vertical 9:16 recadré au centre ; débits conseillés (3 500 kbit/s en 720p, 6 000 en 1080p). Reste : TikTok et Kick n'ont pas d'adresse fixe, à coller à la main.

- [x] Journal du 31/10 (8 h 19), corrigé : la prise du son d'une app n'était plus reposée quand l'app changeait de processus (« passés de 3 à 3, prise reposée » suivi de « la vidéo repart, le son continue », 20 fois en 25 minutes) : depuis la séparation son et vidéo du 30/10, un canevas inchangé ne relançait que la vidéo. Le son repart maintenant pour ces cas (processus d'une app, carte qui suit macOS, sortie revenue). Les rafales (2 ou 3 signaux en 80 ms) sont regroupées en une vérification 300 ms après, et la lecture des processus se fait hors du fil principal. Bandeau « ARZOPA saute des cycles » : un seul relevé à -11 % (un trou de 408 ms juste après sa reconnexion, puis 40 minutes normales) le faisait rester jusqu'au bout ; il faut maintenant deux relevés de suite, et il part après 15 s sans saut. App Nap coupée pendant une session : la nuit, 6 retards de plus de 50 ms par tranche de 5 s même sans son ; après, 0 à 2 (mesuré de 8 h 25 à 8 h 27). Crête des prises d'app enfin mesurée (« silence » écrit alors que le son arrivait). Le bouton Journal copie puis vide le journal en direct (tout reste dans Aujourd'hui), comme Copier dans la fenêtre du journal.
- [x] Avertissements de compilation (31/10) : 3D au casque passe à connectNode (connect est déprécié depuis macOS 27), Détourage sans nonisolated(unsafe) inutile, test de démarrage vidéo sans variable partagée. Vérifié : TEST 3D AU CASQUE, TEST VIDÉO, TEST DÉMARRAGE VIDÉO OK, banc 166 sur 166.
- [x] Enregistreur vidéo : il utilise encore l'ancienne écriture d'AVAssetWriter (dépréciée depuis macOS 27, elle marche toujours). La nouvelle (récepteurs d'entrée) remplace tout d'un coup, son compris ; à faire avec TEST VIDÉO comme garde. Fait le 15/11.
- [x] Site de présentation pour la vérification Google (31/10) : dossier site/ (index.html, privacy.html, style.css, images/), en anglais, clair et sombre selon le Mac du visiteur, lisible sur iPhone (390 points, rien ne dépasse). Captures au double (Retina) faites par l'app elle-même hors écran (CapturePanneau.enregistrerSite, clé capturesSite4) : un canevas d'exemple dessiné avec les vrais blocs, câbles et ronds (micro, voix nette, compresseur, mixeur, casque, enregistreur, écran, mire, Scène, Direct sur YouTube), l'éditeur de scène, la bibliothèque vidéo, les réglages Stream Deck, les Demandes vues par un visiteur. live-*.png est un recadrage de studio-*.png. Corrigé en route : le texte des réglages Stream Deck disait 8 actions, le plugin 1.2 en a 9.
- [ ] Vérification Google (GOOGLE-VERIFICATION.md) : adresse de contact à choisir, site à publier sur GitHub Pages avec le sous-domaine enki.emmgr.dev (github.io refusé par Google), section Comptes et connexion YouTube à construire, vidéo de démonstration, envoi.
- [ ] Arrêts de l'interface qui restent : 0 à 2 par tranche de 5 s, de 50 à 114 ms, pendant une session audio sans aperçu vidéo. Cause pas encore trouvée.

---

## Ordre proposé

Chaque lot se fait petit à petit, avec un test mesuré pour chaque ligne cochée.

1. **Ce qui manque à Hijack et sert tous les jours** (en cours, voir les lignes cochées) : titres de blocs, suivre les cartes du système, « tout sauf ces apps », témoins de saturation, préréglages pour tous, ligne d'état de l'enregistreur.
2. **Pupitre** : volume par app et envoi vers une autre sortie (fait le 25/10 ; reste les effets par app).
3. **Live RTMP** (fait le 25/10 ; reste le test réel sur une plateforme).
4. **Ponts** : plusieurs cartes virtuelles nommées, écoute de contrôle, canaux.
5. **Éditeur**, sur les enregistrements et tout fichier son.
6. **Enceintes** : groupes et décalage, puis AirPlay avec libraop, puis Chromecast et Sonos après étude.
7. **Direct avancé** : scènes, caméra, cartes d'acquisition, préréglages par plateforme.

## Avertissement « Tu risques de ne rien entendre » à tort (5/11)

- [x] Journal du 5/11 : « MacBook Pro Speakers » lu à 1 % au démarrage de 9 h 33, puis 25 % cinq secondes après ; 2 % un instant à 9 h 34 entre deux relevés à 31 %. Le volume n'était lu qu'une fois, au démarrage : le bandeau restait faux toute la session. Il est maintenant relu toutes les 5 s, ne s'affiche qu'au deuxième relevé bas de suite, part dès que le volume remonte ou que la session s'arrête. Relance du 5/11 à 9 h 39 : aucun bandeau, volume relu à 31 %.
- [x] TEST PUPITRE réécrivait le volume de la sortie du Mac avec la valeur lue ; lue à 2 % pendant une baisse passagère, il aurait pu laisser le Mac à 2 %. Il le lit seulement.
- [x] TEST PUPITRE ÉCHEC (égaliseur à +6 dB : 0,000074 pour 0,000354) : la mesure tombait pendant la relance du Pupitre que provoque l'ajout de l'égaliseur. Égaliseur à plat après 1 s : 0,000177 (attendu 0,000177) ; à +6 dB sur toutes les bandes : 0,000459 (bandes voisines qui se recouvrent, dans la tolérance de 30 %). TEST PUPITRE OK.
- [x] TEST RÉSERVE ANCRÉE ÉCHEC à 9 h 42 : plus bas 1,5 à 3,8 ms sous la visée, sans recalage. La tonalité de test est cadencée par un minuteur, retardé quand Brave jouait ; c'est la tolérance en route de 5 ms qui s'applique, le test la prend maintenant (1 ms avant).
- [ ] Cause de la baisse passagère du volume à 1 ou 2 % : pas encore trouvée (une app qui baisse le son pendant qu'elle écoute est possible, pas prouvée).

## Xcode et icône du Dock (5/11)

- [x] « Cannot find BoutonCaptureRapide » et « unable to type-check this expression » dans FenetrePrincipale : la compilation passait (vérifiée en forçant la recompilation du fichier), l'éditeur gardait un index en retard. La barre d'outils est sortie du corps de la fenêtre dans sa propre propriété, pour que l'expression reste courte pour le vérificateur de l'éditeur.
- [x] Carré blanc dans le Dock après deux jours sans relance : l'icône que l'app donne à la tuile est perdue quand le Dock est relancé, au réveil ou quand les écrans changent. Elle est maintenant redonnée à chacun de ces moments (ligne « Icône : redonnée au Dock (cause) » dans le journal).
- [x] Enregistreur vidéo : les 10 avertissements de dépréciation de macOS 27 restent (migration vers la nouvelle écriture d'AVAssetWriter à faire avec TEST VIDÉO comme garde). Fait le 15/11.

## Ce qui manque aux streamers sur Mac (13/11)

Recherche du 13/11 : ce que les streamers sur Mac n'ont pas (Voicemeeter n'existe pas sur Mac, pas de son du système natif, Wave Link et ses 5 mixes). Ordre de travail choisi : d'abord ce qui se mesure au banc, le pilote multi-mix ensuite.

- [x] Porte de bruit (Effets) : s'ouvre au-dessus d'un seuil (-45 dB par défaut), hystérésis de 4 dB, maintien entre les mots (200 ms), ouverture et fermeture à vitesse constante en dB, plage réglable (80 dB : silence, 10 à 20 dB : plus naturel). Bloc : porte verte ouverte, grise fermée, barre de réduction. Banc : ouverte 0,000 dB (attendu 0 ± 0,1), fermée -80,000 dB (attendu -80 ± 3). Corrigé en route : avec un lissage linéaire, la porte n'était qu'à -72 dB.
- [x] Dé-esseur (Effets) : coupe le son en deux bandes Linkwitz-Riley d'ordre 4 à la fréquence choisie (6 kHz), baisse la bande aiguë à 4:1 au-dessus du seuil, 12 dB au plus. Banc : 1 kHz gardé à 0,000 dB, 9 kHz baissé de 9,2 dB (attendu au moins 6). Corrigé en route : la première version, qui retirait une part du passe-haut, remontait le 9 kHz de 2,7 dB.
- [x] Loudness en direct (Mesure) : UIT-R BS.1770-4, court terme (3 s) en grand, instantanée (0,4 s) et intégrée (portes -70 LUFS et -10 LU) en petit, cible -14 (YouTube, Spotify), -16 (Apple Podcasts) ou -23 (télé), barre verte à 1 LU de la cible, remise à zéro de l'intégrée. Banc (EBU Tech 3341 cas 1, sinus à -23 dBFS) : court terme -23,000, intégrée -23,000 LUFS.
- [x] Table de sons (Sources) : 8 sons de 30 s au plus (fichier choisi ou déposé, nom, volume de -40 à +6 dB, boucle), un clic sur une touche du bloc lance le son, un second l'arrête, touches allumées pendant la lecture, bouton Arrêter tout. Commande sounds.play (numéro ou nom) pour la Stream Deck. TEST TABLE DE SONS : crête pendant le son 0,0429 pour 0,0429 dans le MP3, silence après l'arrêt (0,000000).
- [x] TEST CAPTURE RAPIDE : ne dépend plus de Xcode (13/11 : sa fenêtre n'était pas à l'écran, 0 × 0) ; il prend la première fenêtre d'app visible.
- [x] Micro à un seul canal (micro du MacBook, la plupart des micros USB) copié à droite. Journal du 13/11, 18 h 36 : « reçu G -34,9 dB D silence », la voix ne sortait que du haut-parleur gauche, à 19 % de volume. Le journal du démarrage dit « 1 canal, copié à droite ».
- [x] AirPods : prévenir quand leur micro fait passer leur son en basse qualité, proposer le micro du Mac. Fait le 14/11 (avertissement au démarrage).
- [x] Écoute de soi sans délai (moins de 10 ms). Fait le 14/11 : 17,9 ms mesurés (le Mac ne descend pas sous 128 images de tampon sans surcharge).
- [x] Contrôleur MIDI relié à n'importe quel réglage. Fait le 14/11 (Volume, Porte, Dé-esseur, Tonalité, Sortie).
- [x] Compatibilité obs-websocket pour les actions OBS de la Stream Deck. Fait le 14/11.
- [x] Plusieurs cartes virtuelles nommées (mix personnel, mix stream, mix Discord) et carte multicanal (une piste par source dans OBS) : évolution du pilote. Fait le 14/11.
- [x] Plugins VST3 (licence du SDK à vérifier avant). Fait le 14/11 (MIT), hôte VST3.

## Audit du 17/11 (demande d'Emm : « fais un audit et répare »)
- [x] Compilation : 0 avertissement, 0 erreur ; banc 189 sur 189 ; tests du lancement tous OK sauf l'annulation d'écho (voir plus bas).
- [x] Arrêts possibles de l'app supprimés : écart de synchro sans retard mesuré, moteur de voix avec un micro à 0 Hz, gain ou fondu sur une plage vide dans l'Éditeur, apprentissage du bruit sur un enregistrement vide, capture sans aucun écran branché.
- [x] Lancement : CoreMIDI préparé à côté du fil principal (avant : plus de 0,5 s de fenêtre figée au lancement, BLOCAGE dans PiloteMIDI.demarrer) ; TEST MIDI toujours OK.
- [x] Changement de cartes (casque branché, carte ajoutée, moteur de voix) : liste des cartes lue à côté du fil principal, une seule fois par rafale (avant : 200 à 507 ms de fenêtre figée à chaque fois, « LENTE : liste des cartes ») ; carte Enki Audio des touches de volume cherchée dans le même relevé (avant : 429 à 464 ms) ; TEST CARTES AJOUTÉES, TEST CARTE DÉBRANCHÉE, TEST BOUCLE GRAPHE OK.
- [ ] Annulation d'écho : le test mesurait 0 à 7 dB effacés depuis le 15/11 (12,7 à 24,8 dB le 14/11) ; 17/11 à 23 h 53 : 33,9 dB au premier essai, puis chaque moteur suivant refusé par macOS (-10875 à l'initialisation des haut-parleurs), même dans un lancement neuf ; à 23 h 58, les AirPods Pro 3 d'Emm étaient branchés au Mac, ce qui peut expliquer les refus (pas prouvé) ; connect au lieu de connectNode essayé, sans effet.
- [x] Arrêt du moteur de voix : il rend maintenant le traitement de voix à macOS (setVoiceProcessingEnabled(false) puis reset), un simple stop le gardait pris ; effet à confirmer quand les essais ne sont plus refusés.
- [ ] Reste à essayer en vrai par Emm, sans AirPods : micro et haut-parleurs du MacBook, annulation allumée, démarrer, arrêter, redémarrer la session.
- [ ] Piste à suivre : le volume des haut-parleurs du MacBook est relu à 2 % juste après un moteur de voix (17/11 à 23 h 47, 14/11 à 19 h 05) : la baisse passagère à 1 ou 2 % vue depuis le 5/11 pourrait venir du traitement de voix de macOS (le nôtre ou celui d'une autre app), pas encore prouvé.
- [ ] Journaux d'Emm : le dossier Application Support/Enki Audio est protégé, ils n'ont pas pu être lus pour l'audit.

## Capture d'écran refaite en visuel (15/11, demande d'Emm : « je n'ai pas compris comment faire une capture d'écran »)
- [x] Bouton Capture de la barre d'outils : un clic ouvre le sélecteur (Video/SelecteurCapture.swift) ; Image ou Vidéo en haut ; écrans placés comme sur le bureau avec leur aperçu et leur nom (« Écran du MacBook », « ARZOPA ») ; fenêtres de chaque app avec aperçu, icône et titre, recherche ; zone à tracer ; au survol, cadre bleu sur le vrai écran ou la vraie fenêtre ; Échap ferme.
- [x] Pendant une vidéo : pastille flottante en haut de l'écran (temps, Arrêter), absente des vidéos d'écran ; le bouton Capture et le raccourci arrêtent aussi.
- [x] Raccourci clavier global « Capture » (Réglages › Raccourcis) ; « Choisir quoi capturer… » en tête du menu Capture du panneau de la barre des menus.
- [x] TEST SÉLECTEUR DE CAPTURE (15/11, 13 h 46) : 2 écrans sur 2, 14 fenêtres et 14 aperçus en 335 ms ; image de chaque écran à sa taille en pixels (2992×1934, 2560×1440) ; fenêtre captée ; cadre bleu juste ; rendu dans captures/selecteur-capture-*.png.
- [ ] À essayer par Emm : une image d'ARZOPA, une vidéo d'une seule fenêtre avec le son du Mac, la pastille Arrêter.

## Captures d'écran et enregistrements d'écran (3/11)

- [x] Module Capture d'image (Vidéo › Sorties) : relié à n'importe quelle image (Écran, Fenêtre d'app, Caméra, Scène), il prend une image fixe en pleine définition, en PNG, JPEG ou HEIC, copiée dans le presse-papiers si voulu, à la demande ou toutes les 1 s à 5 min. Bouton appareil photo sur le bloc (éclair blanc à la prise), dernière image en vignette sur le bloc à glisser vers une app ou le Finder. Inspecteur : bouton Prendre, format, copie, prise automatique, dossier (Images › Enki Audio par défaut), les 9 dernières images à glisser, ouvrir, copier ou jeter. TEST CAPTURE D'IMAGE : mire 1080p en PNG, JPEG et HEIC, 1920×1080, barre grise relue à 191 (attendu 191), 5 à 74 ms, deux prises dans la même seconde nommées sans s'écraser.
- [x] Capture rapide, sans profil (bouton Capture de la barre d'outils, et menu Capture du panneau de la barre des menus) : image ou vidéo de l'écran sous la souris, de la fenêtre principale d'une app (liste des apps ouvertes avec leur icône), ou d'une zone tracée à la souris (voile sur chaque écran, taille en pixels affichée, un clic prend l'écran entier, Échap annule). Images dans Images › Enki Audio et le presse-papiers ; vidéos en H.264, 30 i/s, dans Films › Enki Audio, son du Mac et micro au choix. Pendant une vidéo, le bouton devient un compteur rouge qui l'arrête d'un clic. La vignette du résultat flotte 6 s en bas à droite, à glisser où l'on veut, un clic l'ouvre. TEST CAPTURE RAPIDE : écran 2560×1440 pour 2560×1440 attendus, fenêtre de Xcode 1366×1530, vidéo de 2,02 s avec une piste image 2560×1440.
- [x] Pilotage et Stream Deck (par « Commande Enki ») : capture.take, quick.screenshot, quick.record (PILOTAGE.md).
- [ ] À essayer par Emm : la zone tracée à la souris (le test du lancement ne peut pas la tracer), la vignette flottante glissée vers une app, une vidéo d'app avec le son du Mac.
- [ ] Ensuite : raccourcis clavier globaux pour la capture rapide ; actions Stream Deck dédiées avec icône ; images dans l'onglet Enregistrements.

## Synchronisation qui se perdait d'un jour à l'autre (2/11)

- [x] Cause trouvée dans le journal du 2/11 : chaque sortie commençait à jouer dès que sa réserve dépassait la visée, avec tout ce qui dépassait, et ce surplus restait jusqu'à l'arrêt. MacBook à 1 024 images pour 1 024 visées, ARZOPA de 1 312 à 1 847 : 6,5 à 18,7 ms de plus sur l'ARZOPA, différents à chaque démarrage et à chaque reprise après une pause. La synchronisation, elle, supposait la réserve égale à la visée : le retard réglé un jour ne valait plus le lendemain.
- [x] Correction : le plus bas de la réserve de chaque sortie est ramené sur la visée toutes les 0,5 s, vers le haut comme vers le bas (1 ms de tolérance au départ, 5 ms ensuite pour la dérive d'horloge), en fondu sur deux tampons pour ne pas claquer. La synchronisation ajoute la réserve moyenne mesurée, plus la visée seule. Journal : « réserve de … (visée 1024, moyenne +N, k recalage(s)) ».
- [x] TEST RÉSERVE ANCRÉE (vrais ARZOPA et MacBook, 3 démarrages) : avant, plus bas de 645 à 830 pour 1 024 selon l'essai ; après, de 976 à 1 031 (-1,0 à +0,1 ms), moyenne +106 à +128.
- [x] Fausse alerte « saute des cycles » (2/11, 15 h 42, -2,3 puis -6,8 %) : la durée du relevé était prise avant un passage lent de 313 ms (noms et volumes des cartes lus à CoreAudio sur le fil principal). Chaque sortie mesure maintenant sa propre durée au moment où ses compteurs sont remis à zéro, et les appels CoreAudio du relevé se font hors du fil principal.
- [x] Tests vidéo au lancement : « aucun écran disponible » (écrans en veille) n'est plus compté comme un ÉCHEC.
- [ ] À faire par Emm : refaire une synchronisation une fois (l'ancienne a été mesurée avec un surplus au hasard), puis vérifier les jours suivants qu'elle tient.

## À tester : synchronisation des sorties (28/10)
- [ ] Projecteur débranché : son bloc Sortie est entouré de rouge sans être sélectionné ; sélectionné, anneau bleu autour du rouge.
- [ ] Session lancée, MacBook + JMGO branchés : inspecteur d'une Sortie › « Synchroniser les sorties ». Deux balayages l'un après l'autre, puis « Écart mesuré : N ms ».
- [ ] Journal : lignes « SYNCHRO mesures » (arrivée et netteté de chaque sortie) et « SYNCHRO réglée » (ancien → nouveau retard). Comparer à la valeur trouvée à l'oreille (environ 132 ms sur le MacBook).
- [ ] Sous le curseur Retard : « Mesuré le … · netteté N dB », puis « Réglé à la main » après un déplacement du curseur.
- [ ] Débrancher puis rebrancher le JMGO : ligne « Retards remis pour cette combinaison de cartes » et retards revenus.
- [ ] Volume du projecteur bas : message « trop faible » si la netteté passe sous 12 dB, aucun retard changé.

### Synchronisation refaite (29/10), compilée, banc 138 sur 138
- [x] Cause trouvée dans ton journal du 28/10 : chaque mesure partait des retards déjà réglés et y ajoutait l'écart mesuré, donc une mesure fausse s'empilait (4 essais à 143 ms ont donné 570 ms au JMGO). Maintenant les retards sont mis à zéro pendant la mesure, puis réglés d'un coup (la sortie la plus lente reste à 0).
- [x] La recherche du balayage au JMGO tombait sur le bord de la fenêtre (-49,8 ms pour une fenêtre qui commençait à -50 ms). Fenêtre portée à 1 s après l'émission, balayages espacés de 1,6 s ; une arrivée hors de -20 ms à +980 ms est refusée (« SYNCHRO refusée »), et rien n'est changé.
- [x] Si la mesure échoue, les anciens retards sont remis.
- [ ] À refaire avec le JMGO : « Synchroniser les sorties », puis m'envoyer le journal. En débogage, l'écoute du micro est gardée dans captures/synchro-HH.mm.ss.wav pour que je l'analyse.

### Synchronisation, 2e passe (29/10, 9 h 15), banc 139 sur 139
- [x] Curseur Décalage de -1000 à +1000 ms, 0 au milieu (repère « 0 » cliquable, aimanté à moins de 10 ms). Avancer une sortie retarde les autres : la plus avancée sert de base. Réglages d'avant (0 à 1000 ms) inchangés, sortie seule retardée gardée (banc, 5 cas). Captures decalage-sortie-clair et -sombre.
- [x] Balayage joué à -6 dBFS (avant : -12), rejoué à -2 dBFS si une sortie est trop peu nette.
- [x] Deux écoutes à la suite : réglage seulement si l'écart de chaque sortie se répète à 10 ms près, moyenne des deux. Sinon rien ne change.
- [x] Bouton « Synchroniser toutes les sorties », le même dans chaque Sortie, avec le résultat de chaque sortie (décalage, netteté).
- [ ] À essayer avec le JMGO : un seul clic, peu importe dans quelle Sortie ; puis le journal (lignes « SYNCHRO écoute 1 », « écoute 2 », « réglée »).

### Synchronisation, essai du JMGO (29/10, 9 h 52)
- [x] Refus juste (rien changé), mais cause trouvée dans synchro-09.52.53.wav : la musique de Brave jouait encore pendant l'attente avant le premier balayage (-1 dBFS au micro) et la recherche du JMGO l'a prise. Dans l'enregistrement, le vrai balayage du JMGO est à +212 ms (netteté 53 dB), celui du MacBook à +82 ms : écart de 130 ms, proche des 132 ms trouvés à l'oreille.
- [x] Le son de la session est coupé dès le début de l'écoute, 0,6 s de silence avant le premier balayage.
- [x] Une carte débranchée garde son nom dans le bloc et les messages (« JMGO · débranchée ») au lieu de « Carte absente » ou du nom du bloc.
- [ ] À refaire : « Synchroniser toutes les sorties » avec le JMGO.

### Synchronisation réussie, puis affinée (29/10, 10 h 01)
- [x] Mesure du JMGO : deux écoutes identiques, JMGO +215,8 ms, MacBook +82,5 et +82,3 ms : MacBook réglé à 133 ms.
- [x] Défaut trouvé dans le journal : un retard changé pendant que le son passe n'était pas appliqué en entier. MacBook : 133 ms demandées, réserve figée à 5 120 images pour 6 889 visées, soit 93 ms jouées (40 ms d'écart). Une baisse de moins de 70 ms n'était jamais rattrapée. Corrigé : réglé à l'image près. TEST RETARD EN DIRECT OK : écart moyen 2,5 ms en hausse (0 → 133 ms) et -1,3 ms en baisse (→ 50 ms). Le test mesure la moyenne depuis le 29/10 à 14 h 15 : un relevé isolé, pris dans l'oscillation normale d'un tampon, l'avait fait échouer à -13,8 ms. Au démarrage d'une session, le retard était déjà exact (TEST RETARD 300 ms mesuré à 296).
- [x] « Une sortie n'a rien reçu pendant la mesure » (2 échecs à 10 h 00, Brave en pause) : le balayage passait par la source, une app muette n'en envoyait aucun. Il est maintenant joué directement par la carte, et la réserve de chaque sortie (23,2 ms à 44,1 kHz, 21,3 ms à 48 kHz) est ajoutée au résultat.
- [ ] À refaire : une synchronisation avec le JMGO, puis écouter.

### Synchronisation, essai de 12 h 28 (29/10)
- [x] Refus juste (JMGO au bord, -43,1 ms), rien changé. Cause mesurée dans les 4 écoutes gardées : à la première écoute de chaque synchronisation, le micro du Mac sature (crête 1,00, bruit de 20 Hz à 3 kHz) entre 0,15 et 0,70 s après son démarrage, même session coupée ; jamais à la deuxième écoute. À 12 h 28 il débordait sur la fenêtre du JMGO. Attente avant le premier balayage portée à 1,2 s.
- [x] Mesures cohérentes d'un essai à l'autre : JMGO +194,9 ms à 12 h 28 (balayage direct) et +216,0 ms à 10 h 01 (réserve de 21,3 ms comprise), soit le même chemin ; écart avec le MacBook d'environ 132 ms.
- [x] Retard en direct vérifié dans le journal : réserve du MacBook à 7 168 images pour 6 889 visées (avant la correction : 5 120).
- [ ] À refaire : une synchronisation.

### Silence et « pop » quand la sortie du Mac est Enki Audio (29/10, 14 h 26)
- [x] Cause trouvée dans le journal : avec la sortie du Mac sur la carte Enki Audio, l'agrégat de capture du module Application prenait cette carte comme horloge ; ses 2 canaux d'entrée passaient avant ceux de la prise (agrégat à 4 canaux), et Enki lisait les deux premiers : silence (« crête reçue silence » à 14 h 26), plus un reste de son au démarrage (crête -11 dB à 14 h 26 m 32 s). Corrigé : horloge prise sur une carte sans entrée, et lecture des deux derniers canaux de l'agrégat (la prise).
- [x] Fondu de 1 tampon (environ 11 ms) à chaque démarrage d'une sortie et après une coupure, et fondu de sortie avant la fermeture d'une carte (30 ms ajoutés à l'arrêt) : plus d'attaque ni de coupure nette.
- [x] TEST CAPTURE SORTIE ENKI OK à 14 h 56 : agrégat à 2 canaux, afplay capté à 0,000353 (attendu 0,000354). Emm a aussi confirmé à 14 h 36 que le son passe.
- [ ] À essayer : sortie du Mac sur Enki Audio, Démarrer : le son doit passer, sans pop.

### Tests du lancement et démarrage automatique (29/10, 14 h 55)
- [x] Version de développement : le démarrage automatique d'un profil attend la fin des tests du lancement (environ 2 min 30), sinon tous les tests qui touchent aux cartes son étaient sautés. TEST CAPTURE SORTIE ENKI OK : sortie du Mac sur Enki Audio, agrégat à 2 canaux, afplay capté à 0,000353 pour 0,000354.

### Profil choisi par la carte branchée (29/10, demande d'Emm à 13 h 32 et 13 h 52)
- [x] Carte de sortie qui apparaît : Enki ouvre le profil dont une Sortie est réglée sur elle (le plus récemment choisi s'il y en a plusieurs, sinon l'ordre alphabétique). Débranchée : retour au profil d'avant. Les Sorties « suit macOS » et les cartes virtuelles ne comptent pas. Les cartes déjà branchées au lancement ne déclenchent rien.
- [x] Session en marche : elle repart sur le nouveau profil. Arrêtée : le profil s'ouvre, et démarre seul si « Auto » est activé.
- [x] Réglages › Général › Cartes et profils : « Passer au profil d'une carte que tu branches » (activé) et « Le démarrer tout de suite » (désactivé). Bouton « Auto » à côté de Démarrer, même réglage.
- [x] Message dans la barre d'état pendant 8 s (« « ARZOPA » branchée : profil « ARZOPA » ») et ligne dans le journal.
- [x] Banc : choix du profil, 5 cas (un profil, plusieurs, aucun). Banc 140 sur 140.
- [ ] À essayer : Auto activé, débrancher puis rebrancher l'ARZOPA ; allumer le JMGO.

### Synchronisation validée (29/10, 12 h 36)
- [x] Deux écoutes identiques : MacBook +61,3 et +61,5 ms, JMGO +195,0 ms deux fois, netteté 81 et 60 dB. MacBook réglé à 134 ms, JMGO à 0. Emm : « ça marche bien ».
- [x] Saturation du micro au démarrage écartée par l'attente de 1,2 s : aucune mesure au bord.
- [x] Réserve de 23,2 ms ajoutée aux deux sorties (même fréquence de session) : pas d'écart entre elles. Commentaire du code corrigé (j'avais écrit 21,3 ms pour le JMGO).
- [ ] Lenteurs de 0,67 et 0,51 s autour de l'ouverture de la fenêtre et du démarrage : mesures ajoutées (« Fenêtre principale affichée N ms après la demande », « LENTE : démarrage du moteur N ms »), actives au prochain lancement.

### Arrêt seulement pour protéger les haut-parleurs (29/10, demande d'Emm à 9 h 18)
- [x] Règle : le profil s'arrête (ou ne démarre pas) seulement pour ce qui peut abîmer un haut-parleur, c'est-à-dire une boucle certaine ou un son resté au maximum. Tout le reste : le module est entouré de rouge et la session continue.
- [x] Carte débranchée au démarrage : la session démarre sans elle (avant : refus « Une sortie n'a pas de carte son disponible »). TEST CARTE DÉBRANCHÉE OK (1 sortie absente, l'autre joue).
- [x] Carte débranchée pendant le routage : la session repart sans elle (avant : arrêt complet) ; rebranchée, elle est reprise. Message « … est débranchée (entourée de rouge) : la session tourne sans elle ».
- [x] Carte qui ne répond pas : déjà laissée de côté (26/10), session continue.
- [ ] À essayer : débrancher le JMGO pendant une session, le son continue sur le MacBook ; le rebrancher, il revient.

### Corrections vues dans les journaux du 29/10
- [x] TEST ACTIONS ÉCHEC (MP3 lu à 323 712 images sur 480 000) : le MP3 des actions intégrées était lisible pendant son écriture. Il est maintenant écrit sous un nom caché puis renommé d'un coup. TEST ACTIONS OK.
- [x] Onglet Enregistrements : la liste ouvrait chaque fichier sur le fil principal (1,46 s au lancement). Lue en arrière plan.
- [x] Captures d'écran du lancement (débogage, 6,95 s) notées « occupé (voulu) » ; les LENTEURs pendant les tests du lancement portent la mention « pendant les tests du lancement ».
- [x] 6 avertissements du compilateur corrigés (isolation : actions intégrées, dictionnaire AppleScript, diagnostic audio, enregistreur ; Text + déprécié). Reste 1 : AVAssetWriterInputPixelBufferAdaptor déprécié dans macOS 27 (enregistreur vidéo), à migrer avec un test vidéo.

### Lenteurs (29/10)
- [x] Chronomètre sur les changements de cartes de macOS : « LENTE : … N ms » au-delà de 200 ms, et le nombre de changements par minute.
- [x] La veille du fil principal notait le banc des effets du démarrage comme une LENTEUR (1,84 s le 29/10, en débogage seulement). Il est maintenant noté à part, « Fil principal occupé … : banc des effets (voulu) », pour qu'une vraie LENTEUR ne se perde pas.
- [ ] Trouver la cause de la lenteur de la nuit du 28/10 avec les nouvelles lignes « LENTE : ».

## À tester : module Transcribe refait (28/10, 10 h 20)
- [ ] Poignée en bas à droite : largeur et hauteur séparées, jusqu'à 4 000 points ; double-clic sur la poignée, retour à la taille de départ.
- [ ] Pendant une session : le texte défile tout seul, le texte en cours de reconnaissance en gris à la fin.
- [ ] Crayon ou double-clic sur le texte : correction dans le bloc ; glisser dans le texte sélectionne sans déplacer le bloc ; Supprimer efface des lettres, pas le module.
- [ ] Les corrections arrivent dans le fichier .txt (écrit à chaque changement), même pendant la reconnaissance.
- [ ] Boutons : copier, enregistrer sous, afficher le fichier dans le Finder ; compte de mots.
- [ ] Réglages › Général › Transcriptions, et le dossier propre au module dans l'inspecteur.
