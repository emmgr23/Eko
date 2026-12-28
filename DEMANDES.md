# Les demandes de fonctions

Décidé avec emm le 30 octobre 2026 : « que les gens, s'ils veulent quelque
chose, aient juste besoin de le marquer, et moi je l'implémente ». Repris des
Requests de Nemek (21 octobre), venus du tableau Feature de NabuKey et de Silim.

## Ce que voit quelqu'un qui utilise Eko

- **Une fenêtre Demandes** : bouton ampoule dans la barre d'outils de la
  fenêtre principale, ou « Demandes » en bas du panneau de la barre des menus.
- La liste à gauche, la demande ouverte à côté (rien ne passe par dessus).
  Tris : Top, Nouvelles, Prévues, Livrées, Les miennes. Recherche ; Retour
  sur une recherche sans résultat en fait une demande.
- **Une voix par personne** (comptée par compte iCloud), bleue quand c'est la
  sienne. Statuts : À l'étude, Prévue, En cours, Livrée dans 1.2, Pas prévue.
- **Nouvelle demande** : titre, détails, doublons proposés pendant qu'on tape
  (« Déjà demandé ? Vote plutôt »), pseudo choisi au hasard et modifiable.
- Discussion sous chaque demande, Signaler, Masquer pour moi, Supprimer sa
  demande tant que personne d'autre n'a voté et qu'emm n'a pas répondu.
- Trois demandes et vingt commentaires par jour ; liens et insultes refusés
  avant l'envoi.

## Ce que fait emm, sur son Mac seulement

Partie **Développeur** sous une demande ouverte : Statut, Livrée dans (la
version en cours), Répondre (signé « Eko »), Fusionner (les voix
passent, chacun compté une fois), Retirer. Clic droit sur un commentaire :
Retirer pour tout le monde. Les demandes signalées portent un drapeau rouge.

## Comment c'est fait

- Base **publique** iCloud du conteneur `iCloud.com.emm.EnkiAudio`. Types :
  `EnkiDemande`, `EnkiVoix`, `EnkiCommentaire`, `EnkiDecision`,
  `EnkiSignalement`, déclarés dans `scripts/cloudkit_schema.py`.
- **Les décisions d'emm sont signées** (Ed25519). La clé privée est dans le
  trousseau de son Mac (« Eko, clé des demandes »), créée le 30/10 par
  la version de développement ; la clé publique est gravée dans
  `CleDeveloppeur.publiqueGravee`. Une décision écrite par un autre compte
  n'a pas de signature valable : l'app l'ignore. Pas de rôle Admin à poser.
- Est officiel le compte iCloud qui a écrit une décision bien signée, pas le
  nom écrit : un pseudo « Eko » est d'ailleurs refusé.
- Code : `EnkiAudio/Demandes/` (modèles et règles pures, iCloud, clé,
  réserve, fenêtre). Banc : 9 cas « Demandes » dans Banc.swift.
- Stream Deck : pas de commande. Écrire une demande demande un clavier, et
  voter se fait en lisant ; une touche n'apporterait rien.

## À faire une fois (emm)

Le conteneur existe chez Apple : le 30/10 à 10:00:18, l'app y a lu le compte
iCloud d'emm. La lecture dit ensuite « pas encore prêtes » : les types ne sont
pas encore dans le schéma.


1. `python3 scripts/cloudkit_schema.py` : ajoute les cinq types en
   Development (il faut le jeton de gestion : `xcrun cktool save-token
   --type management`).
2. Avant de distribuer : console CloudKit › `iCloud.com.emm.EnkiAudio` ›
   **Deploy Schema Changes** vers Production.
