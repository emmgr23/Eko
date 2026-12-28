//
//  EnkiMP3.c
//  Enki Audio
//
//  L'interface d'Enki Audio vers LAME (voir LAME.h).
//

#include "LAME.h"
#include "lame/lame.h"
#include <stdlib.h>

struct EnkiMP3 {
    lame_global_flags *gf;
};

EnkiMP3 *enki_mp3_ouvrir(int frequenceEntree, int frequenceSortie, int vbr, int valeur) {
    lame_global_flags *gf = lame_init();
    if (!gf) return NULL;
    lame_set_in_samplerate(gf, frequenceEntree);
    lame_set_out_samplerate(gf, frequenceSortie);
    lame_set_num_channels(gf, 2);
    lame_set_mode(gf, JOINT_STEREO);
    if (vbr) {
        lame_set_VBR(gf, vbr_default);
        lame_set_VBR_quality(gf, (float)valeur);
    } else {
        lame_set_VBR(gf, vbr_off);
        lame_set_brate(gf, valeur);
    }
    // Qualité de l'algorithme : 2, « presque la meilleure », celle que
    // conseille la documentation de LAME (0 est bien plus lent pour un gain
    // inaudible).
    lame_set_quality(gf, 2);
    lame_set_bWriteVbrTag(gf, 1);
    if (lame_init_params(gf) < 0) {
        lame_close(gf);
        return NULL;
    }
    EnkiMP3 *e = malloc(sizeof(EnkiMP3));
    if (!e) { lame_close(gf); return NULL; }
    e->gf = gf;
    return e;
}

int enki_mp3_encoder(EnkiMP3 *e, const float *g, const float *d, int images, unsigned char *sortie, int taille) {
    return lame_encode_buffer_ieee_float(e->gf, g, d, images, sortie, taille);
}

int enki_mp3_finir(EnkiMP3 *e, unsigned char *sortie, int taille) {
    return lame_encode_flush(e->gf, sortie, taille);
}

int enki_mp3_entete(EnkiMP3 *e, unsigned char *sortie, int taille) {
    return (int)lame_get_lametag_frame(e->gf, sortie, (size_t)taille);
}

void enki_mp3_fermer(EnkiMP3 *e) {
    lame_close(e->gf);
    free(e);
}

const char *enki_mp3_version(void) {
    return get_lame_version();
}
