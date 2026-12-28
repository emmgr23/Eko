// OutilUUID.c
// Affiche l'identifiant de type des pilotes audio (kAudioServerPlugInTypeUUID)
// tel que défini par le SDK, pour l'écrire dans l'Info.plist du pilote sans
// le recopier à la main.
#include <CoreAudio/AudioServerPlugIn.h>
#include <stdio.h>

int main(void) {
    CFStringRef s = CFUUIDCreateString(NULL, kAudioServerPlugInTypeUUID);
    char tampon[64];
    if (!s || !CFStringGetCString(s, tampon, sizeof tampon, kCFStringEncodingUTF8)) return 1;
    printf("%s\n", tampon);
    CFRelease(s);
    return 0;
}
