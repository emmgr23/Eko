//
//  HoteVST3.h
//  Enki Audio
//
//  Hôte VST3 (14/11, point 6), en C pour Swift. Kit de Steinberg 3.8.1,
//  licence MIT (Tiers/vst3sdk/LICENSE.txt). Un plugin d'effet stéréo :
//  ouvert, réglé, traité sur le fil audio sans allocation.
//

#ifndef HoteVST3_h
#define HoteVST3_h

#ifdef __cplusplus
extern "C" {
#endif

typedef struct EnkiVST3 EnkiVST3;

/// Effets d'un fichier .vst3, une ligne par effet : « index<TAB>nom<TAB>éditeur<TAB>catégories ».
/// Renvoie le nombre d'effets, ou -1 si le fichier ne s'ouvre pas (message dans `erreur`).
int enki_vst3_lister(const char *chemin, char *sortie, int taille, char *erreur, int tailleErreur);

/// Ouvre l'effet n° `index` (selon enki_vst3_lister), prêt à traiter `maxImages` à `fe` Hz.
EnkiVST3 *enki_vst3_ouvrir(const char *chemin, int index, double fe, int maxImages, char *erreur, int tailleErreur);

/// Traite en place un tampon stéréo (fil audio, sans allocation).
void enki_vst3_traiter(EnkiVST3 *p, float *g, float *d, int n);

/// Paramètres : nombre, nom, valeur normalisée (0 à 1), texte affiché.
int enki_vst3_parametres(EnkiVST3 *p);
int enki_vst3_parametre_nom(EnkiVST3 *p, int index, char *nom, int taille);
double enki_vst3_parametre(EnkiVST3 *p, int index);
/// Pose une valeur normalisée : appliquée au prochain tampon traité.
void enki_vst3_regler(EnkiVST3 *p, int index, double valeur);
/// Latence annoncée par l'effet, en images.
int enki_vst3_latence(EnkiVST3 *p);

void enki_vst3_fermer(EnkiVST3 *p);

#if DEBUG
/// Plugin de gain d'essai, dans l'app (version de développement) : vérifie l'hôte.
EnkiVST3 *enki_vst3_ouvrir_essai(double fe, int maxImages, char *erreur, int tailleErreur);
#endif

#ifdef __cplusplus
}
#endif

#endif
