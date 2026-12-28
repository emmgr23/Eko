//
//  LAME.h
//  Enki Audio
//
//  Encodeur MP3 d'Enki Audio : LAME 3.100 (licence LGPL 2, voir
//  COPYING-LAME.txt), compilé dans ce cadre dynamique à part, qu'on peut
//  remplacer par une autre version de LAME sans toucher à l'app. Seules ces
//  six fonctions sont visibles depuis Swift.
//

#ifndef ENKI_LAME_H
#define ENKI_LAME_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct EnkiMP3 EnkiMP3;

/// Prépare un encodeur stéréo. `vbr` : 1 pour un débit variable de
/// qualité `valeur` (0 la meilleure, 9 la plus légère), 0 pour un débit
/// constant de `valeur` kbit/s. NULL si LAME refuse les réglages.
EnkiMP3 *_Nullable enki_mp3_ouvrir(int frequenceEntree, int frequenceSortie, int vbr, int valeur);

/// Encode `images` échantillons par côté (de -1 à 1). Rend le nombre
/// d'octets MP3 écrits dans `sortie`, ou un nombre négatif en cas d'erreur.
/// Taille sûre de `sortie` : 1,25 × images + 7200 octets.
int enki_mp3_encoder(EnkiMP3 *_Nonnull e, const float *_Nonnull g, const float *_Nonnull d, int images,
                     unsigned char *_Nonnull sortie, int taille);

/// Vide l'encodeur à la fin du fichier (au plus 7200 octets).
int enki_mp3_finir(EnkiMP3 *_Nonnull e, unsigned char *_Nonnull sortie, int taille);

/// Première trame du fichier réécrite à la fin (en-tête Xing et LAME) :
/// durée exacte, saut rapide et lecture sans blanc. Rend sa taille.
int enki_mp3_entete(EnkiMP3 *_Nonnull e, unsigned char *_Nonnull sortie, int taille);

void enki_mp3_fermer(EnkiMP3 *_Nonnull e);

/// « 3.100 », pour les crédits et le journal.
const char *_Nonnull enki_mp3_version(void);

#ifdef __cplusplus
}
#endif

#endif
