#!/usr/bin/env python3
"""
LE SCHEMA CLOUDKIT DES DEMANDES D'ENKI AUDIO, POSE EN UNE COMMANDE (30/10/2026).

Repris de scripts/cloudkit_schema.py de Nemek (lui meme venu de NabuKey).
A lancer sur le Mac, depuis le dossier du projet:

    python3 scripts/cloudkit_schema.py

Trois temps, et rien n'est envoye sans ton accord:
  1. EXPORTE le schema actuel de l'environnement Development du conteneur
     iCloud.com.emm.EnkiAudio. Copie gardee dans
     build/cloudkit/development-avant.ckdb.
  2. AJOUTE les types des demandes qui y manquent (TYPES ci-dessous). Un type
     deja present n'est jamais touche. Resultat:
     build/cloudkit/development-apres.ckdb.
  3. MONTRE la difference, demande « oui », puis IMPORTE en Development.
     La Production ne change qu'au bouton Deploy Schema Changes de la console.

Le jeton de gestion est le tien: `xcrun cktool save-token --type management`,
une fois, si cktool le reclame. Ce script ne le lit ni ne l'ecrit.
"""
import difflib
import re
import subprocess
import sys
from pathlib import Path

EQUIPE = "4YP5DUU8MU"
CONTENEUR = "iCloud.com.emm.EnkiAudio"   # DemandesCloud.conteneur
RACINE = Path(__file__).resolve().parent.parent
DOSSIER = RACINE / "build" / "cloudkit"
AVANT = DOSSIER / "development-avant.ckdb"
APRES = DOSSIER / "development-apres.ckdb"

# LES DEMANDES (DEMANDES.md). Base publique, lues en entier (d'ou
# l'identifiant QUERYABLE). Ce qui vient d'emm (decisions) est SIGNE avec sa
# cle: une fiche d'un autre compte n'a pas de signature valable et l'app
# l'ignore. Aucun role a poser dans la console. Seul l'auteur d'une fiche la
# modifie ou la supprime.
TYPES = {
    "EnkiDemande": '''
    RECORD TYPE EnkiDemande (
        "___createTime" TIMESTAMP,
        "___recordID"   REFERENCE QUERYABLE,
        auteur          STRING,
        detail          STRING,
        titre           STRING,
        GRANT WRITE TO "_creator",
        GRANT CREATE TO "_icloud",
        GRANT READ TO "_world"
    );
''',
    "EnkiVoix": '''
    RECORD TYPE EnkiVoix (
        "___createTime" TIMESTAMP,
        "___recordID"   REFERENCE QUERYABLE,
        demande         STRING QUERYABLE,
        GRANT WRITE TO "_creator",
        GRANT CREATE TO "_icloud",
        GRANT READ TO "_world"
    );
''',
    "EnkiCommentaire": '''
    RECORD TYPE EnkiCommentaire (
        "___createTime" TIMESTAMP,
        "___recordID"   REFERENCE QUERYABLE,
        auteur          STRING,
        demande         STRING QUERYABLE,
        texte           STRING,
        GRANT WRITE TO "_creator",
        GRANT CREATE TO "_icloud",
        GRANT READ TO "_world"
    );
''',
    "EnkiDecision": '''
    RECORD TYPE EnkiDecision (
        "___createTime" TIMESTAMP,
        "___recordID"   REFERENCE QUERYABLE,
        cible           STRING QUERYABLE,
        doc             BYTES,
        sig             BYTES,
        GRANT WRITE TO "_creator",
        GRANT CREATE TO "_icloud",
        GRANT READ TO "_world"
    );
''',
    "EnkiSignalement": '''
    RECORD TYPE EnkiSignalement (
        "___createTime" TIMESTAMP,
        "___recordID"   REFERENCE QUERYABLE,
        cible           STRING QUERYABLE,
        raison          STRING,
        GRANT WRITE TO "_creator",
        GRANT CREATE TO "_icloud",
        GRANT READ TO "_world"
    );
''',
}


def fusionner(schema: str) -> tuple[str, list[str]]:
    """Le schema exporte, plus les types qui y manquent. Echoue plutot que deviner."""
    if not schema.lstrip().startswith("DEFINE SCHEMA"):
        raise SystemExit("L'export ne commence pas par DEFINE SCHEMA: rien n'est fait.")
    neufs = []
    ajout = "\n    // Enki Audio (scripts/cloudkit_schema.py): types ajoutes.\n"
    for nom, bloc in TYPES.items():
        if re.search(rf"RECORD TYPE {nom}\s*\(", schema):
            print(f"   {nom}: deja dans Development, garde tel quel")
            continue
        neufs.append(nom)
        ajout += bloc
    if not neufs:
        return schema, []
    entete = schema.index("DEFINE SCHEMA") + len("DEFINE SCHEMA")
    return schema[:entete] + "\n" + ajout + schema[entete:], neufs


def cktool(*arguments: str) -> None:
    commande = ["xcrun", "cktool", *arguments, "--team-id", EQUIPE, "--container-id", CONTENEUR]
    print("->", " ".join(commande))
    fini = subprocess.run(commande, capture_output=True, text=True)
    sys.stdout.write(fini.stdout)
    if fini.returncode == 0:
        return
    sys.stderr.write(fini.stderr)
    if "token" in fini.stderr.lower():
        raise SystemExit(
            "\nPas de jeton de gestion CloudKit valable sur ce Mac. Enregistre le toi meme:\n"
            "    xcrun cktool save-token --type management\n"
            "puis relance ce script. Rien n'a ete modifie.")
    raise SystemExit(f"\ncktool a echoue (code {fini.returncode}). Rien n'a ete importe.")


def main() -> None:
    if "--essai" in sys.argv:
        # Fusion seule, sur un fichier donne, sans cktool: pour la verifier.
        source = Path(sys.argv[sys.argv.index("--essai") + 1])
        print(fusionner(source.read_text())[0])
        return

    DOSSIER.mkdir(parents=True, exist_ok=True)
    print("1. Export du schema Development actuel...")
    cktool("export-schema", "--environment", "development", "--output-file", str(AVANT))
    avant = AVANT.read_text()

    print("2. Ajout des types d'Enki Audio qui manquent...")
    apres, neufs = fusionner(avant)
    if not neufs:
        print("\nRien a ajouter: tous les types sont deja dans Development.")
        print("Prochaine etape: la console CloudKit, Deploy Schema Changes.")
        return
    APRES.write_text(apres)

    print(f"3. Ce qui va changer ({', '.join(neufs)}):\n")
    sys.stdout.writelines(difflib.unified_diff(
        avant.splitlines(keepends=True), apres.splitlines(keepends=True),
        fromfile=AVANT.name, tofile=APRES.name))
    reponse = input("\nImporter ce schema dans Development ? Tape oui : ").strip().lower()
    if reponse != "oui":
        print(f"Rien n'a ete importe. Les deux fichiers restent dans {DOSSIER}.")
        return
    cktool("import-schema", "--environment", "development", "--file", str(APRES))
    print("\nFait. Prochaine etape: la console CloudKit, Deploy Schema Changes.")


if __name__ == "__main__":
    main()
