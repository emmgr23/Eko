//
//  EnkiPilote.c
//  Pilote audio d'Eko : des cartes son virtuelles dont l'entrée
//  renvoie ce que les apps jouent sur leur sortie.
//
//  Écrit pour l'interface AudioServerPlugIn d'Apple (CoreAudio/AudioServerPlugIn.h).
//  Le pilote tourne dans coreaudiod : pas d'allocation ni d'appel bloquant
//  long sur le fil d'entrée sortie.
//
//  Volume et sourdine côté sortie (25/10) : sans eux, macOS ignorait les
//  touches de volume quand la sortie du Mac était Eko. Le pilote ne
//  touche pas au son : il garde la valeur, Eko la lit et l'applique à ses
//  blocs Sortie (pas aux enregistreurs).
//
//  Plusieurs cartes (14/11) : en plus de « Eko » (jusqu'à 12 canaux),
//  16 emplacements pour des cartes ajoutées depuis Eko, chacune avec son nom
//  (renommable à chaud) et 2 ou 8 canaux. Aucune par défaut : la liste des
//  cartes du Mac ne grossit pas sans qu'on le demande. L'identifiant (UID)
//  d'une carte suit son emplacement, pas son nom : OBS et Discord la gardent
//  choisie quand on la renomme.
//  Les numéros d'objets de « Eko » restent 2 à 6, comme avant.
//

#include <CoreAudio/AudioServerPlugIn.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stddef.h>

#pragma mark Constantes

// Numéros d'objets : carte c, de 2 + 8c à 2 + 8c + 4 (périphérique, flux
// d'entrée, flux de sortie, volume, sourdine). Carte 0 : 2 à 6, comme avant.
enum {
    kObjetPlugIn  = kAudioObjectPlugInObject,   // 1
    kDecalPeriph  = 0,
    kDecalEntree  = 1,
    kDecalSortie  = 2,
    kDecalVolume  = 3,
    kDecalMuet    = 4,
    kPasObjets    = 8
};
#define OBJET(c, d) ((AudioObjectID)(2 + (c) * kPasObjets + (d)))

// -60 dB au plus bas, réglage linéaire en dB : chacun des 16 crans des
// touches de volume vaut 3,75 dB. À zéro, Eko coupe le son.
#define kVolumeMinDB        (-60.0f)
#define kFabricant          "emmgr"

// Jusqu'à 12 canaux (7.1.4), selon la disposition choisie dans Eko (27/10) :
// un lecteur de film (IINA, VLC) envoie alors chaque canal à part, mixé pour
// la disposition annoncée. Les apps en stéréo jouent sur les canaux 1 et 2.
#define kCanauxMax          12
// 16 384 images de mémoire circulaire : 0,37 s à 44,1 kHz, assez pour encaisser
// l'écart entre l'écriture des apps et la lecture d'Eko.
#define kTailleAnneau       16384
// Au-delà d'une demi-mémoire sans écriture (8 192 images, 0,17 s à 48 kHz),
// l'entrée rend du silence au lieu de répéter un son ancien.
#define kSilenceApres       (kTailleAnneau / 2)

static const Float64 kFrequences[] = { 44100.0, 48000.0, 88200.0, 96000.0 };
#define kNombreFrequences   (sizeof(kFrequences) / sizeof(kFrequences[0]))

// Carte 0 : « Eko », toujours là. Cartes 1 à 16 : ajoutées depuis Eko.
// 16 : de quoi séparer stream, appel, casque et pistes, sans réserver trop
// d'objets dans coreaudiod.
#define kNombreCartes       17
// Une carte ajoutée : 8 canaux au plus (4 paires stéréo pour les pistes d'OBS).
#define kCanauxMaxAjoutee   8
// Nom en UTF-8 : Eko limite à 60 caractères, 4 octets au plus chacun.
#define kTailleNom          256
// Changement du nombre de canaux d'une carte ajoutée : 2000 + canaux.
#define kActionCanaux       2000

static UInt32 canauxMax(UInt32 c) { return c == 0 ? kCanauxMax : kCanauxMaxAjoutee; }

// Propriétés propres au pilote, sur la carte principale : la disposition en
// texte (« 5.1 ») et les cartes ajoutées, une ligne chacune :
// « emplacement<tab>canaux<tab>nom », par exemple « 1\t2\tEko Stream ».
#define kProprieteDisposition 'Edsp'
#define kProprieteCartes      'Ecrt'
// Clé du réglage gardé par macOS entre deux lancements de coreaudiod.
#define kCleCartes            CFSTR("cartes")

// Les dispositions proposées, dans l'ordre des canaux des fichiers.
// Ls et Rs (LeftSurround) : surround, ou arrière en 7.1 ; Lsd et Rsd
// (LeftSurroundDirect) : côtés du 7.1 ; Cs : arrière centre du 6.1 ; en 7.1.4,
// 4 enceintes en hauteur, 2 à l'avant (VerticalHeight) et 2 à l'arrière (TopBack).
#define L_  kAudioChannelLabel_Left
#define R_  kAudioChannelLabel_Right
#define C_  kAudioChannelLabel_Center
#define LFE kAudioChannelLabel_LFEScreen
#define LS  kAudioChannelLabel_LeftSurround
#define RS  kAudioChannelLabel_RightSurround
#define LSD kAudioChannelLabel_LeftSurroundDirect
#define RSD kAudioChannelLabel_RightSurroundDirect
#define CS  kAudioChannelLabel_CenterSurround
#define VHL kAudioChannelLabel_VerticalHeightLeft
#define VHR kAudioChannelLabel_VerticalHeightRight
#define TBL kAudioChannelLabel_TopBackLeft
#define TBR kAudioChannelLabel_TopBackRight
typedef struct { const char* nom; UInt32 canaux; AudioChannelLabel etiquettes[kCanauxMax]; } Disposition;
static const Disposition kDispositions[] = {
    { "2.0", 2, { L_, R_ } },
    { "2.1", 3, { L_, R_, LFE } },
    { "3.0", 3, { L_, R_, C_ } },
    { "3.1", 4, { L_, R_, C_, LFE } },
    { "4.0", 4, { L_, R_, LS, RS } },
    { "4.1", 5, { L_, R_, LFE, LS, RS } },
    { "5.0", 5, { L_, R_, C_, LS, RS } },
    { "5.1", 6, { L_, R_, C_, LFE, LS, RS } },
    { "6.1", 7, { L_, R_, C_, LFE, LS, RS, CS } },
    { "7.1", 8, { L_, R_, C_, LFE, LS, RS, LSD, RSD } },
    { "7.1.4", 12, { L_, R_, C_, LFE, LS, RS, LSD, RSD, VHL, VHR, TBL, TBR } },
};
#define kNombreDispositions (sizeof(kDispositions) / sizeof(kDispositions[0]))
// 7.1 au chargement ; Eko remet la disposition choisie à son lancement.
#define kDispositionDefaut  9
// Changement de disposition demandé à macOS : 1000 + numéro, distinct des
// fréquences (44 100 Hz et plus) dans EP_PerformDeviceConfigurationChange.
#define kActionDisposition  1000

#pragma mark État

typedef struct {
    Float64  frequence;
    Float64  ticksParImage;
    UInt64   clientsES;
    UInt64   ancrage;
    UInt64   horodatages;
    bool     fluxEntreeActif;
    bool     fluxSortieActif;
    UInt32   disposition;
    UInt32   canaux;
    _Atomic Float32 volume;      // 0 à 1, comme le curseur de macOS
    _Atomic UInt32  muet;
    _Atomic Float64 derniereEcriture;
    pthread_mutex_t verrouES;
    Float32* anneau;             // kTailleAnneau × canauxMax(c), NULL tant que la carte n'a jamais servi
    char     nom[kTailleNom];    // cartes ajoutées ; lu sous gVerrouEtat
} Etat;

static AudioServerPlugInHostRef gHote = NULL;
static UInt32                   gReferences = 1;
static pthread_mutex_t          gVerrouEtat = PTHREAD_MUTEX_INITIALIZER;
static Etat                     gEtats[kNombreCartes];
// Bit c : carte c présentée à macOS. La carte principale l'est toujours.
// 17 cartes : tient dans 32 bits.
static _Atomic UInt32           gActives = 1;

static Float32 borner(Float32 x, Float32 a, Float32 b) { return x < a ? a : (x > b ? b : x); }
static Float32 dBDepuisScalaire(Float32 s) { return kVolumeMinDB * (1.0f - borner(s, 0, 1)); }
static Float32 scalaireDepuisDB(Float32 db) { return 1.0f - borner(db, kVolumeMinDB, 0) / kVolumeMinDB; }

/// Carte et rôle d'un numéro d'objet ; faux si le numéro n'est pas à nous.
static bool decoder(AudioObjectID o, UInt32* c, UInt32* d) {
    if (o < 2) return false;
    UInt32 x = o - 2;
    *c = x / kPasObjets; *d = x % kPasObjets;
    return *c < kNombreCartes && *d <= kDecalMuet;
}

static UInt32 tailleDisposition(const Etat* e) {
    return (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) + e->canaux * sizeof(AudioChannelDescription));
}

/// Étiquette du canal k : selon la disposition sur la carte principale,
/// gauche et droite en stéréo, canaux séparés (Discrete) pour Multipiste.
static AudioChannelLabel etiquette(UInt32 c, const Etat* e, UInt32 k) {
    if (c == 0) return kDispositions[e->disposition].etiquettes[k];
    if (e->canaux == 2) return k == 0 ? L_ : R_;
    return kAudioChannelLabel_Discrete_0 + k;
}

static CFStringRef chaine(const char* s) { return CFStringCreateWithCString(NULL, s, kCFStringEncodingUTF8); }

/// Identifiant d'une carte : « EnkiAudio_UID » pour la principale, sinon
/// lié à l'emplacement (« EnkiAudio_Carte3_UID »), jamais au nom.
static CFStringRef uidCarte(UInt32 c) {
    if (c == 0) return chaine("EnkiAudio_UID");
    return CFStringCreateWithFormat(NULL, NULL, CFSTR("EnkiAudio_Carte%u_UID"), (unsigned)c);
}
static CFStringRef modeleCarte(UInt32 c) {
    if (c == 0) return chaine("EnkiAudio_ModelUID");
    return CFStringCreateWithFormat(NULL, NULL, CFSTR("EnkiAudio_Carte%u_ModelUID"), (unsigned)c);
}

/// Une carte ajoutée, lue dans le texte d'Eko.
typedef struct { UInt32 canaux; char nom[kTailleNom]; } Voulue;

/// Lit le texte des cartes (« 1\t2\tEko Stream », une ligne par carte) :
/// renvoie les bits des emplacements, et le nom et les canaux de chacun.
/// Lignes fausses ignorées : emplacement hors de 1 à 16, canaux autres que 2
/// ou 8, nom vide.
static UInt32 lireCartes(CFStringRef texte, Voulue voulues[kNombreCartes]) {
    UInt32 r = 1;
    if (texte == NULL || CFGetTypeID(texte) != CFStringGetTypeID()) return r;
    // 16 lignes de 264 octets au plus ; hors du fil audio, l'allocation est permise.
    size_t taille = kNombreCartes * (kTailleNom + 8);
    char* tampon = malloc(taille);
    if (tampon == NULL) return r;
    if (!CFStringGetCString(texte, tampon, (CFIndex)taille, kCFStringEncodingUTF8)) { free(tampon); return r; }
    char* reste = tampon;
    char* ligne;
    while ((ligne = strsep(&reste, "\n")) != NULL) {
        char* champs = ligne;
        char* emplacement = strsep(&champs, "\t");
        char* canaux = strsep(&champs, "\t");
        char* nom = champs;
        if (emplacement == NULL || canaux == NULL || nom == NULL || nom[0] == 0) continue;
        long c = strtol(emplacement, NULL, 10), n = strtol(canaux, NULL, 10);
        if (c < 1 || c >= (long)kNombreCartes || (n != 2 && n != kCanauxMaxAjoutee)) continue;
        r |= 1u << c;
        voulues[c].canaux = (UInt32)n;
        strlcpy(voulues[c].nom, nom, kTailleNom);
    }
    free(tampon);
    return r;
}

/// Le texte des cartes ajoutées, à rendre à Eko et à garder dans macOS.
static CFStringRef texteCartes(UInt32 actives) {
    CFMutableStringRef t = CFStringCreateMutable(NULL, 0);
    pthread_mutex_lock(&gVerrouEtat);
    for (UInt32 c = 1; c < kNombreCartes; c++) {
        if (!(actives & (1u << c))) continue;
        CFStringRef nom = chaine(gEtats[c].nom);
        CFStringAppendFormat(t, NULL, CFSTR("%s%u\t%u\t%@"), CFStringGetLength(t) ? "\n" : "", (unsigned)c, (unsigned)gEtats[c].canaux, nom);
        CFRelease(nom);
    }
    pthread_mutex_unlock(&gVerrouEtat);
    return t;
}

#pragma mark Prototypes

static HRESULT  EP_QueryInterface(void*, REFIID, LPVOID*);
static ULONG    EP_AddRef(void*);
static ULONG    EP_Release(void*);
static OSStatus EP_Initialize(AudioServerPlugInDriverRef, AudioServerPlugInHostRef);
static OSStatus EP_CreateDevice(AudioServerPlugInDriverRef, CFDictionaryRef, const AudioServerPlugInClientInfo*, AudioObjectID*);
static OSStatus EP_DestroyDevice(AudioServerPlugInDriverRef, AudioObjectID);
static OSStatus EP_AddDeviceClient(AudioServerPlugInDriverRef, AudioObjectID, const AudioServerPlugInClientInfo*);
static OSStatus EP_RemoveDeviceClient(AudioServerPlugInDriverRef, AudioObjectID, const AudioServerPlugInClientInfo*);
static OSStatus EP_PerformDeviceConfigurationChange(AudioServerPlugInDriverRef, AudioObjectID, UInt64, void*);
static OSStatus EP_AbortDeviceConfigurationChange(AudioServerPlugInDriverRef, AudioObjectID, UInt64, void*);
static Boolean  EP_HasProperty(AudioServerPlugInDriverRef, AudioObjectID, pid_t, const AudioObjectPropertyAddress*);
static OSStatus EP_IsPropertySettable(AudioServerPlugInDriverRef, AudioObjectID, pid_t, const AudioObjectPropertyAddress*, Boolean*);
static OSStatus EP_GetPropertyDataSize(AudioServerPlugInDriverRef, AudioObjectID, pid_t, const AudioObjectPropertyAddress*, UInt32, const void*, UInt32*);
static OSStatus EP_GetPropertyData(AudioServerPlugInDriverRef, AudioObjectID, pid_t, const AudioObjectPropertyAddress*, UInt32, const void*, UInt32, UInt32*, void*);
static OSStatus EP_SetPropertyData(AudioServerPlugInDriverRef, AudioObjectID, pid_t, const AudioObjectPropertyAddress*, UInt32, const void*, UInt32, const void*);
static OSStatus EP_StartIO(AudioServerPlugInDriverRef, AudioObjectID, UInt32);
static OSStatus EP_StopIO(AudioServerPlugInDriverRef, AudioObjectID, UInt32);
static OSStatus EP_GetZeroTimeStamp(AudioServerPlugInDriverRef, AudioObjectID, UInt32, Float64*, UInt64*, UInt64*);
static OSStatus EP_WillDoIOOperation(AudioServerPlugInDriverRef, AudioObjectID, UInt32, UInt32, Boolean*, Boolean*);
static OSStatus EP_BeginIOOperation(AudioServerPlugInDriverRef, AudioObjectID, UInt32, UInt32, UInt32, const AudioServerPlugInIOCycleInfo*);
static OSStatus EP_DoIOOperation(AudioServerPlugInDriverRef, AudioObjectID, AudioObjectID, UInt32, UInt32, UInt32, const AudioServerPlugInIOCycleInfo*, void*, void*);
static OSStatus EP_EndIOOperation(AudioServerPlugInDriverRef, AudioObjectID, UInt32, UInt32, UInt32, const AudioServerPlugInIOCycleInfo*);

static AudioServerPlugInDriverInterface gInterface = {
    NULL,
    EP_QueryInterface, EP_AddRef, EP_Release,
    EP_Initialize, EP_CreateDevice, EP_DestroyDevice,
    EP_AddDeviceClient, EP_RemoveDeviceClient,
    EP_PerformDeviceConfigurationChange, EP_AbortDeviceConfigurationChange,
    EP_HasProperty, EP_IsPropertySettable, EP_GetPropertyDataSize, EP_GetPropertyData, EP_SetPropertyData,
    EP_StartIO, EP_StopIO, EP_GetZeroTimeStamp,
    EP_WillDoIOOperation, EP_BeginIOOperation, EP_DoIOOperation, EP_EndIOOperation
};
static AudioServerPlugInDriverInterface* gInterfacePtr = &gInterface;
static AudioServerPlugInDriverRef        gPilote = &gInterfacePtr;

#pragma mark Fabrique

__attribute__((visibility("default")))
void* EnkiPilote_Create(CFAllocatorRef allocateur, CFUUIDRef typeDemande) {
    (void)allocateur;
    if (CFEqual(typeDemande, kAudioServerPlugInTypeUUID)) return gPilote;
    return NULL;
}

#pragma mark Interface IUnknown

static HRESULT EP_QueryInterface(void* pilote, REFIID uuid, LPVOID* sortie) {
    if (pilote != gPilote || sortie == NULL) return kAudioHardwareBadObjectError;
    CFUUIDRef demande = CFUUIDCreateFromUUIDBytes(NULL, uuid);
    HRESULT r = E_NOINTERFACE;
    if (CFEqual(demande, IUnknownUUID) || CFEqual(demande, kAudioServerPlugInDriverInterfaceUUID)) {
        pthread_mutex_lock(&gVerrouEtat);
        gReferences++;
        pthread_mutex_unlock(&gVerrouEtat);
        *sortie = gPilote;
        r = 0;
    }
    CFRelease(demande);
    return r;
}

static ULONG EP_AddRef(void* pilote) {
    if (pilote != gPilote) return 0;
    pthread_mutex_lock(&gVerrouEtat);
    ULONG r = ++gReferences;
    pthread_mutex_unlock(&gVerrouEtat);
    return r;
}

static ULONG EP_Release(void* pilote) {
    if (pilote != gPilote) return 0;
    pthread_mutex_lock(&gVerrouEtat);
    if (gReferences > 0) gReferences--;
    ULONG r = gReferences;
    pthread_mutex_unlock(&gVerrouEtat);
    return r;
}

#pragma mark Cycle de vie

static void calculerTicks(Etat* e) {
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    Float64 ticksParSeconde = 1e9 * (Float64)base.denom / (Float64)base.numer;
    e->ticksParImage = ticksParSeconde / e->frequence;
}

static OSStatus appliquerCartes(CFStringRef texte, bool annoncer);

static OSStatus EP_Initialize(AudioServerPlugInDriverRef pilote, AudioServerPlugInHostRef hote) {
    if (pilote != gPilote) return kAudioHardwareBadObjectError;
    gHote = hote;
    for (UInt32 c = 0; c < kNombreCartes; c++) {
        Etat* e = &gEtats[c];
        e->frequence = 48000.0;
        calculerTicks(e);
        e->fluxEntreeActif = e->fluxSortieActif = true;
        e->disposition = kDispositionDefaut;
        e->canaux = c == 0 ? kDispositions[kDispositionDefaut].canaux : 2;
        atomic_store(&e->volume, 1.0f);
        atomic_store(&e->muet, 0);
        atomic_store(&e->derniereEcriture, -1e12);
        pthread_mutex_init(&e->verrouES, NULL);
        snprintf(e->nom, kTailleNom, "Eko Carte %u", (unsigned)c);
    }
    // Mémoire circulaire de la principale, à zéro : 768 Ko (12 canaux). Celles
    // des cartes ajoutées (512 Ko, 8 canaux) le sont à leur premier allumage.
    gEtats[0].anneau = calloc((size_t)kTailleAnneau * kCanauxMax, sizeof(Float32));
    if (gEtats[0].anneau == NULL) return kAudioHardwareUnspecifiedError;
    // Les cartes allumées la dernière fois, gardées par macOS.
    CFPropertyListRef garde = NULL;
    if (gHote->CopyFromStorage(gHote, kCleCartes, &garde) == 0 && garde != NULL) {
        appliquerCartes((CFStringRef)garde, false);
        CFRelease(garde);
    }
    return 0;
}

static OSStatus EP_CreateDevice(AudioServerPlugInDriverRef p, CFDictionaryRef d, const AudioServerPlugInClientInfo* c, AudioObjectID* o) {
    (void)p; (void)d; (void)c; (void)o;
    return kAudioHardwareUnsupportedOperationError;
}
static OSStatus EP_DestroyDevice(AudioServerPlugInDriverRef p, AudioObjectID o) {
    (void)p; (void)o;
    return kAudioHardwareUnsupportedOperationError;
}

/// Vrai si o est le périphérique d'une de nos cartes ; c reçoit son numéro.
static bool periph(AudioServerPlugInDriverRef p, AudioObjectID o, UInt32* c) {
    UInt32 d;
    return p == gPilote && decoder(o, c, &d) && d == kDecalPeriph;
}

static OSStatus EP_AddDeviceClient(AudioServerPlugInDriverRef p, AudioObjectID o, const AudioServerPlugInClientInfo* ci) {
    (void)ci; UInt32 c;
    return periph(p, o, &c) ? 0 : kAudioHardwareBadObjectError;
}
static OSStatus EP_RemoveDeviceClient(AudioServerPlugInDriverRef p, AudioObjectID o, const AudioServerPlugInClientInfo* ci) {
    (void)ci; UInt32 c;
    return periph(p, o, &c) ? 0 : kAudioHardwareBadObjectError;
}

/// Changement de fréquence ou de disposition demandé par SetPropertyData :
/// macOS arrête les entrées sorties, appelle cette fonction, puis les relance.
static OSStatus EP_PerformDeviceConfigurationChange(AudioServerPlugInDriverRef p, AudioObjectID o, UInt64 action, void* info) {
    (void)info; UInt32 c;
    if (!periph(p, o, &c)) return kAudioHardwareBadObjectError;
    Etat* e = &gEtats[c];
    if (c > 0 && action >= kActionCanaux && action <= kActionCanaux + kCanauxMaxAjoutee) {
        pthread_mutex_lock(&gVerrouEtat);
        e->canaux = (UInt32)(action - kActionCanaux);
        if (e->anneau) memset(e->anneau, 0, (size_t)kTailleAnneau * kCanauxMaxAjoutee * sizeof(Float32));
        pthread_mutex_unlock(&gVerrouEtat);
        return 0;
    }
    if (c == 0 && action >= kActionDisposition && action < kActionDisposition + kNombreDispositions) {
        pthread_mutex_lock(&gVerrouEtat);
        e->disposition = (UInt32)(action - kActionDisposition);
        e->canaux = kDispositions[e->disposition].canaux;
        memset(e->anneau, 0, (size_t)kTailleAnneau * kCanauxMax * sizeof(Float32));
        pthread_mutex_unlock(&gVerrouEtat);
        return 0;
    }
    bool connue = false;
    for (UInt32 i = 0; i < kNombreFrequences; i++) if ((UInt64)kFrequences[i] == action) connue = true;
    if (!connue) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gVerrouEtat);
    e->frequence = (Float64)action;
    calculerTicks(e);
    pthread_mutex_unlock(&gVerrouEtat);
    return 0;
}
static OSStatus EP_AbortDeviceConfigurationChange(AudioServerPlugInDriverRef p, AudioObjectID o, UInt64 a, void* i) {
    (void)p; (void)o; (void)a; (void)i;
    return 0;
}

#pragma mark Formats

static AudioStreamBasicDescription formatCourant(const Etat* e) {
    AudioStreamBasicDescription f;
    memset(&f, 0, sizeof f);
    f.mSampleRate = e->frequence;
    f.mFormatID = kAudioFormatLinearPCM;
    f.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagsNativeEndian | kAudioFormatFlagIsPacked;
    f.mBytesPerPacket = 4 * e->canaux;
    f.mFramesPerPacket = 1;
    f.mBytesPerFrame = 4 * e->canaux;
    f.mChannelsPerFrame = e->canaux;
    f.mBitsPerChannel = 32;
    return f;
}

static UInt32 nombreActives(UInt32 actives) {
    UInt32 n = 0;
    for (UInt32 c = 0; c < kNombreCartes; c++) if (actives & (1u << c)) n++;
    return n;
}

#pragma mark Propriétés

static Boolean EP_HasProperty(AudioServerPlugInDriverRef p, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress* a) {
    UInt32 taille = 0;
    (void)pid;
    if (p != gPilote || a == NULL) return false;
    return EP_GetPropertyDataSize(p, o, 0, a, 0, NULL, &taille) == 0;
}

static OSStatus EP_IsPropertySettable(AudioServerPlugInDriverRef p, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress* a, Boolean* reglable) {
    (void)pid;
    if (p != gPilote || a == NULL || reglable == NULL) return kAudioHardwareIllegalOperationError;
    if (!EP_HasProperty(p, o, 0, a)) return kAudioHardwareUnknownPropertyError;
    *reglable = false;
    UInt32 c, d;
    if (!decoder(o, &c, &d)) return 0;
    UInt32 s = a->mSelector;
    if (d == kDecalPeriph && (s == kAudioDevicePropertyNominalSampleRate || s == kProprieteDisposition || s == kProprieteCartes)) *reglable = true;
    if ((d == kDecalEntree || d == kDecalSortie) && (s == kAudioStreamPropertyIsActive ||
        s == kAudioStreamPropertyVirtualFormat || s == kAudioStreamPropertyPhysicalFormat)) *reglable = true;
    if (d == kDecalVolume && (s == kAudioLevelControlPropertyScalarValue || s == kAudioLevelControlPropertyDecibelValue)) *reglable = true;
    if (d == kDecalMuet && s == kAudioBooleanControlPropertyValue) *reglable = true;
    return 0;
}

static OSStatus EP_GetPropertyDataSize(AudioServerPlugInDriverRef p, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress* a,
                                       UInt32 qt, const void* q, UInt32* taille) {
    (void)pid; (void)qt; (void)q;
    if (p != gPilote || a == NULL || taille == NULL) return kAudioHardwareIllegalOperationError;
    if (o == kObjetPlugIn) {
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:              *taille = sizeof(AudioClassID); return 0;
        case kAudioObjectPropertyOwner:              *taille = sizeof(AudioObjectID); return 0;
        case kAudioObjectPropertyManufacturer:       *taille = sizeof(CFStringRef); return 0;
        case kAudioObjectPropertyOwnedObjects:
        case kAudioPlugInPropertyDeviceList:         *taille = nombreActives(atomic_load(&gActives)) * sizeof(AudioObjectID); return 0;
        case kAudioPlugInPropertyTranslateUIDToDevice: *taille = sizeof(AudioObjectID); return 0;
        case kAudioPlugInPropertyResourceBundle:     *taille = sizeof(CFStringRef); return 0;
        }
        return kAudioHardwareUnknownPropertyError;
    }
    UInt32 c, d;
    if (!decoder(o, &c, &d)) return kAudioHardwareBadObjectError;
    const Etat* e = &gEtats[c];
    bool principale = c == 0;
    switch (d) {
    case kDecalPeriph:
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:              *taille = sizeof(AudioClassID); return 0;
        case kAudioObjectPropertyOwner:              *taille = sizeof(AudioObjectID); return 0;
        case kAudioObjectPropertyName:
        case kAudioObjectPropertyManufacturer:
        case kAudioDevicePropertyDeviceUID:
        case kAudioDevicePropertyModelUID:           *taille = sizeof(CFStringRef); return 0;
        case kAudioObjectPropertyOwnedObjects: {
            // Global : 2 flux et 2 réglages ; entrée : 1 flux ; sortie : 1 flux et 2 réglages.
            UInt32 n = 0;
            if (a->mScope == kAudioObjectPropertyScopeGlobal) n = 4;
            else if (a->mScope == kAudioObjectPropertyScopeInput) n = 1;
            else if (a->mScope == kAudioObjectPropertyScopeOutput) n = 3;
            *taille = n * sizeof(AudioObjectID);
            return 0;
        }
        case kAudioDevicePropertyStreams: {
            UInt32 n = 0;
            if (a->mScope == kAudioObjectPropertyScopeGlobal) n = 2;
            else if (a->mScope == kAudioObjectPropertyScopeInput || a->mScope == kAudioObjectPropertyScopeOutput) n = 1;
            *taille = n * sizeof(AudioObjectID);
            return 0;
        }
        case kAudioObjectPropertyControlList:        *taille = 2 * sizeof(AudioObjectID); return 0;
        case kAudioDevicePropertyTransportType:
        case kAudioDevicePropertyClockDomain:
        case kAudioDevicePropertyDeviceIsAlive:
        case kAudioDevicePropertyDeviceIsRunning:
        case kAudioDevicePropertyDeviceCanBeDefaultDevice:
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
        case kAudioDevicePropertyLatency:
        case kAudioDevicePropertySafetyOffset:
        case kAudioDevicePropertyIsHidden:
        case kAudioDevicePropertyZeroTimeStampPeriod:
        case kAudioDevicePropertyClockIsStable:      *taille = sizeof(UInt32); return 0;
        case kAudioDevicePropertyRelatedDevices:     *taille = sizeof(AudioObjectID); return 0;
        case kAudioDevicePropertyNominalSampleRate:  *taille = sizeof(Float64); return 0;
        case kAudioDevicePropertyAvailableNominalSampleRates: *taille = kNombreFrequences * sizeof(AudioValueRange); return 0;
        case kAudioDevicePropertyPreferredChannelsForStereo:  *taille = 2 * sizeof(UInt32); return 0;
        case kAudioDevicePropertyPreferredChannelLayout:      *taille = tailleDisposition(e); return 0;
        case kAudioObjectPropertyCustomPropertyInfoList:
            *taille = (principale ? 2 : 0) * sizeof(AudioServerPlugInCustomPropertyInfo); return 0;
        case kProprieteDisposition:
        case kProprieteCartes:
            if (!principale) break;
            *taille = sizeof(CFStringRef); return 0;
        }
        break;
    case kDecalEntree:
    case kDecalSortie:
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:              *taille = sizeof(AudioClassID); return 0;
        case kAudioObjectPropertyOwner:              *taille = sizeof(AudioObjectID); return 0;
        case kAudioObjectPropertyOwnedObjects:       *taille = 0; return 0;
        case kAudioStreamPropertyIsActive:
        case kAudioStreamPropertyDirection:
        case kAudioStreamPropertyTerminalType:
        case kAudioStreamPropertyStartingChannel:
        case kAudioStreamPropertyLatency:            *taille = sizeof(UInt32); return 0;
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyPhysicalFormat:     *taille = sizeof(AudioStreamBasicDescription); return 0;
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats: *taille = kNombreFrequences * sizeof(AudioStreamRangedDescription); return 0;
        }
        break;
    case kDecalVolume:
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:              *taille = sizeof(AudioClassID); return 0;
        case kAudioObjectPropertyOwner:              *taille = sizeof(AudioObjectID); return 0;
        case kAudioObjectPropertyOwnedObjects:       *taille = 0; return 0;
        case kAudioControlPropertyScope:             *taille = sizeof(AudioObjectPropertyScope); return 0;
        case kAudioControlPropertyElement:           *taille = sizeof(AudioObjectPropertyElement); return 0;
        case kAudioLevelControlPropertyScalarValue:
        case kAudioLevelControlPropertyDecibelValue:
        case kAudioLevelControlPropertyConvertScalarToDecibels:
        case kAudioLevelControlPropertyConvertDecibelsToScalar: *taille = sizeof(Float32); return 0;
        case kAudioLevelControlPropertyDecibelRange: *taille = sizeof(AudioValueRange); return 0;
        }
        break;
    case kDecalMuet:
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:
        case kAudioObjectPropertyClass:              *taille = sizeof(AudioClassID); return 0;
        case kAudioObjectPropertyOwner:              *taille = sizeof(AudioObjectID); return 0;
        case kAudioObjectPropertyOwnedObjects:       *taille = 0; return 0;
        case kAudioControlPropertyScope:             *taille = sizeof(AudioObjectPropertyScope); return 0;
        case kAudioControlPropertyElement:           *taille = sizeof(AudioObjectPropertyElement); return 0;
        case kAudioBooleanControlPropertyValue:      *taille = sizeof(UInt32); return 0;
        }
        break;
    }
    return kAudioHardwareUnknownPropertyError;
}

#define ECRIRE(type, valeur) do { \
    if (tailleDispo < sizeof(type)) return kAudioHardwareBadPropertySizeError; \
    *((type*)donnees) = (valeur); *tailleEcrite = sizeof(type); return 0; } while (0)

static OSStatus EP_GetPropertyData(AudioServerPlugInDriverRef p, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress* a,
                                   UInt32 qt, const void* q, UInt32 tailleDispo, UInt32* tailleEcrite, void* donnees) {
    (void)pid;
    if (p != gPilote || a == NULL || tailleEcrite == NULL || donnees == NULL) return kAudioHardwareIllegalOperationError;
    if (o == kObjetPlugIn) {
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:          ECRIRE(AudioClassID, kAudioObjectClassID);
        case kAudioObjectPropertyClass:              ECRIRE(AudioClassID, kAudioPlugInClassID);
        case kAudioObjectPropertyOwner:              ECRIRE(AudioObjectID, kAudioObjectUnknown);
        case kAudioObjectPropertyManufacturer:       ECRIRE(CFStringRef, CFSTR(kFabricant));
        case kAudioObjectPropertyOwnedObjects:
        case kAudioPlugInPropertyDeviceList: {
            UInt32 actives = atomic_load(&gActives), n = 0, max = tailleDispo / sizeof(AudioObjectID);
            AudioObjectID* liste = (AudioObjectID*)donnees;
            for (UInt32 c = 0; c < kNombreCartes && n < max; c++) if (actives & (1u << c)) liste[n++] = OBJET(c, kDecalPeriph);
            *tailleEcrite = n * sizeof(AudioObjectID);
            return 0;
        }
        case kAudioPlugInPropertyTranslateUIDToDevice: {
            if (qt != sizeof(CFStringRef) || q == NULL) return kAudioHardwareBadPropertySizeError;
            CFStringRef uid = *((const CFStringRef*)q);
            AudioObjectID trouve = kAudioObjectUnknown;
            UInt32 actives = atomic_load(&gActives);
            for (UInt32 c = 0; uid != NULL && c < kNombreCartes; c++) {
                if (!(actives & (1u << c))) continue;
                CFStringRef u = uidCarte(c);
                if (CFStringCompare(uid, u, 0) == kCFCompareEqualTo) trouve = OBJET(c, kDecalPeriph);
                CFRelease(u);
            }
            ECRIRE(AudioObjectID, trouve);
        }
        case kAudioPlugInPropertyResourceBundle:     ECRIRE(CFStringRef, CFSTR(""));
        }
        return kAudioHardwareUnknownPropertyError;
    }

    UInt32 c, d;
    if (!decoder(o, &c, &d)) return kAudioHardwareBadObjectError;
    Etat* e = &gEtats[c];
    bool principale = c == 0;
    AudioObjectID moi = OBJET(c, kDecalPeriph);

    switch (d) {
    case kDecalPeriph:
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:          ECRIRE(AudioClassID, kAudioObjectClassID);
        case kAudioObjectPropertyClass:              ECRIRE(AudioClassID, kAudioDeviceClassID);
        case kAudioObjectPropertyOwner:              ECRIRE(AudioObjectID, kObjetPlugIn);
        // Chaînes neuves : macOS les libère une fois lues.
        case kAudioObjectPropertyName: {
            if (principale) ECRIRE(CFStringRef, chaine("Eko"));
            pthread_mutex_lock(&gVerrouEtat);
            CFStringRef nom = chaine(e->nom);
            pthread_mutex_unlock(&gVerrouEtat);
            ECRIRE(CFStringRef, nom);
        }
        case kAudioObjectPropertyManufacturer:       ECRIRE(CFStringRef, CFSTR(kFabricant));
        case kAudioDevicePropertyDeviceUID:          ECRIRE(CFStringRef, uidCarte(c));
        case kAudioDevicePropertyModelUID:           ECRIRE(CFStringRef, modeleCarte(c));
        case kAudioObjectPropertyOwnedObjects:
        case kAudioDevicePropertyStreams: {
            AudioObjectID liste[4];
            UInt32 n = 0;
            bool objets = a->mSelector == kAudioObjectPropertyOwnedObjects;
            if (a->mScope == kAudioObjectPropertyScopeGlobal || a->mScope == kAudioObjectPropertyScopeInput) liste[n++] = OBJET(c, kDecalEntree);
            if (a->mScope == kAudioObjectPropertyScopeGlobal || a->mScope == kAudioObjectPropertyScopeOutput) {
                liste[n++] = OBJET(c, kDecalSortie);
                if (objets) { liste[n++] = OBJET(c, kDecalVolume); liste[n++] = OBJET(c, kDecalMuet); }
            }
            UInt32 max = tailleDispo / sizeof(AudioObjectID);
            if (n > max) n = max;
            memcpy(donnees, liste, n * sizeof(AudioObjectID));
            *tailleEcrite = n * sizeof(AudioObjectID);
            return 0;
        }
        case kAudioObjectPropertyControlList: {
            AudioObjectID liste[2] = { OBJET(c, kDecalVolume), OBJET(c, kDecalMuet) };
            UInt32 n = tailleDispo / sizeof(AudioObjectID);
            if (n > 2) n = 2;
            memcpy(donnees, liste, n * sizeof(AudioObjectID));
            *tailleEcrite = n * sizeof(AudioObjectID);
            return 0;
        }
        case kAudioDevicePropertyTransportType:      ECRIRE(UInt32, kAudioDeviceTransportTypeVirtual);
        case kAudioDevicePropertyRelatedDevices:     ECRIRE(AudioObjectID, moi);
        case kAudioDevicePropertyClockDomain:        ECRIRE(UInt32, 0);
        case kAudioDevicePropertyDeviceIsAlive:      ECRIRE(UInt32, 1);
        case kAudioDevicePropertyDeviceIsRunning: {
            pthread_mutex_lock(&e->verrouES);
            UInt32 r = e->clientsES > 0;
            pthread_mutex_unlock(&e->verrouES);
            ECRIRE(UInt32, r);
        }
        case kAudioDevicePropertyDeviceCanBeDefaultDevice:       ECRIRE(UInt32, 1);
        // Les sons du système (alertes) restent hors des cartes nommées.
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice: ECRIRE(UInt32, principale ? 1 : 0);
        case kAudioDevicePropertyLatency:            ECRIRE(UInt32, 0);
        case kAudioDevicePropertySafetyOffset:       ECRIRE(UInt32, 0);
        case kAudioDevicePropertyIsHidden:           ECRIRE(UInt32, 0);
        case kAudioDevicePropertyZeroTimeStampPeriod: ECRIRE(UInt32, kTailleAnneau);
        case kAudioDevicePropertyClockIsStable:      ECRIRE(UInt32, 1);
        case kAudioDevicePropertyNominalSampleRate: {
            pthread_mutex_lock(&gVerrouEtat);
            Float64 f = e->frequence;
            pthread_mutex_unlock(&gVerrouEtat);
            ECRIRE(Float64, f);
        }
        case kAudioDevicePropertyAvailableNominalSampleRates: {
            UInt32 n = tailleDispo / sizeof(AudioValueRange);
            if (n > kNombreFrequences) n = kNombreFrequences;
            AudioValueRange* plages = (AudioValueRange*)donnees;
            for (UInt32 i = 0; i < n; i++) { plages[i].mMinimum = kFrequences[i]; plages[i].mMaximum = kFrequences[i]; }
            *tailleEcrite = n * sizeof(AudioValueRange);
            return 0;
        }
        case kAudioDevicePropertyPreferredChannelsForStereo: {
            if (tailleDispo < 2 * sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            ((UInt32*)donnees)[0] = 1; ((UInt32*)donnees)[1] = 2;
            *tailleEcrite = 2 * sizeof(UInt32);
            return 0;
        }
        case kAudioObjectPropertyCustomPropertyInfoList: {
            UInt32 n = principale ? tailleDispo / sizeof(AudioServerPlugInCustomPropertyInfo) : 0;
            if (n > 2) n = 2;
            AudioServerPlugInCustomPropertyInfo* i = (AudioServerPlugInCustomPropertyInfo*)donnees;
            AudioObjectPropertySelector proprietes[2] = { kProprieteDisposition, kProprieteCartes };
            for (UInt32 k = 0; k < n; k++) {
                i[k].mSelector = proprietes[k];
                i[k].mPropertyDataType = kAudioServerPlugInCustomPropertyDataTypeCFString;
                i[k].mQualifierDataType = kAudioServerPlugInCustomPropertyDataTypeNone;
            }
            *tailleEcrite = n * sizeof(AudioServerPlugInCustomPropertyInfo);
            return 0;
        }
        case kProprieteDisposition: {
            if (!principale) break;
            pthread_mutex_lock(&gVerrouEtat);
            const char* nom = kDispositions[e->disposition].nom;
            pthread_mutex_unlock(&gVerrouEtat);
            ECRIRE(CFStringRef, chaine(nom));
        }
        case kProprieteCartes:
            if (!principale) break;
            ECRIRE(CFStringRef, texteCartes(atomic_load(&gActives)));
        case kAudioDevicePropertyPreferredChannelLayout: {
            pthread_mutex_lock(&gVerrouEtat);
            UInt32 t = tailleDisposition(e);
            if (tailleDispo < t) { pthread_mutex_unlock(&gVerrouEtat); return kAudioHardwareBadPropertySizeError; }
            AudioChannelLayout* l = (AudioChannelLayout*)donnees;
            memset(l, 0, t);
            l->mChannelLayoutTag = kAudioChannelLayoutTag_UseChannelDescriptions;
            l->mNumberChannelDescriptions = e->canaux;
            for (UInt32 k = 0; k < e->canaux; k++) l->mChannelDescriptions[k].mChannelLabel = etiquette(c, e, k);
            pthread_mutex_unlock(&gVerrouEtat);
            *tailleEcrite = t;
            return 0;
        }
        }
        break;

    case kDecalEntree:
    case kDecalSortie: {
        bool entree = d == kDecalEntree;
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:          ECRIRE(AudioClassID, kAudioObjectClassID);
        case kAudioObjectPropertyClass:              ECRIRE(AudioClassID, kAudioStreamClassID);
        case kAudioObjectPropertyOwner:              ECRIRE(AudioObjectID, moi);
        case kAudioObjectPropertyOwnedObjects:       *tailleEcrite = 0; return 0;
        case kAudioStreamPropertyIsActive: {
            pthread_mutex_lock(&gVerrouEtat);
            UInt32 r = entree ? e->fluxEntreeActif : e->fluxSortieActif;
            pthread_mutex_unlock(&gVerrouEtat);
            ECRIRE(UInt32, r);
        }
        case kAudioStreamPropertyDirection:          ECRIRE(UInt32, entree ? 1 : 0);
        case kAudioStreamPropertyTerminalType:       ECRIRE(UInt32, entree ? kAudioStreamTerminalTypeMicrophone : kAudioStreamTerminalTypeSpeaker);
        case kAudioStreamPropertyStartingChannel:    ECRIRE(UInt32, 1);
        case kAudioStreamPropertyLatency:            ECRIRE(UInt32, 0);
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyPhysicalFormat: {
            pthread_mutex_lock(&gVerrouEtat);
            AudioStreamBasicDescription f = formatCourant(e);
            pthread_mutex_unlock(&gVerrouEtat);
            ECRIRE(AudioStreamBasicDescription, f);
        }
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats: {
            UInt32 n = tailleDispo / sizeof(AudioStreamRangedDescription);
            if (n > kNombreFrequences) n = kNombreFrequences;
            AudioStreamRangedDescription* liste = (AudioStreamRangedDescription*)donnees;
            pthread_mutex_lock(&gVerrouEtat);
            for (UInt32 i = 0; i < n; i++) {
                liste[i].mFormat = formatCourant(e);
                liste[i].mFormat.mSampleRate = kFrequences[i];
                liste[i].mSampleRateRange.mMinimum = kFrequences[i];
                liste[i].mSampleRateRange.mMaximum = kFrequences[i];
            }
            pthread_mutex_unlock(&gVerrouEtat);
            *tailleEcrite = n * sizeof(AudioStreamRangedDescription);
            return 0;
        }
        }
        break;
    }
    case kDecalVolume:
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:          ECRIRE(AudioClassID, kAudioLevelControlClassID);
        case kAudioObjectPropertyClass:              ECRIRE(AudioClassID, kAudioVolumeControlClassID);
        case kAudioObjectPropertyOwner:              ECRIRE(AudioObjectID, moi);
        case kAudioObjectPropertyOwnedObjects:       *tailleEcrite = 0; return 0;
        case kAudioControlPropertyScope:             ECRIRE(AudioObjectPropertyScope, kAudioObjectPropertyScopeOutput);
        case kAudioControlPropertyElement:           ECRIRE(AudioObjectPropertyElement, kAudioObjectPropertyElementMain);
        case kAudioLevelControlPropertyScalarValue:  ECRIRE(Float32, atomic_load(&e->volume));
        case kAudioLevelControlPropertyDecibelValue: ECRIRE(Float32, dBDepuisScalaire(atomic_load(&e->volume)));
        case kAudioLevelControlPropertyDecibelRange: {
            AudioValueRange r = { kVolumeMinDB, 0 };
            ECRIRE(AudioValueRange, r);
        }
        // Conversions : la valeur à convertir arrive dans le tampon même.
        case kAudioLevelControlPropertyConvertScalarToDecibels:
            if (tailleDispo < sizeof(Float32)) return kAudioHardwareBadPropertySizeError;
            ECRIRE(Float32, dBDepuisScalaire(*((Float32*)donnees)));
        case kAudioLevelControlPropertyConvertDecibelsToScalar:
            if (tailleDispo < sizeof(Float32)) return kAudioHardwareBadPropertySizeError;
            ECRIRE(Float32, scalaireDepuisDB(*((Float32*)donnees)));
        }
        break;
    case kDecalMuet:
        switch (a->mSelector) {
        case kAudioObjectPropertyBaseClass:          ECRIRE(AudioClassID, kAudioBooleanControlClassID);
        case kAudioObjectPropertyClass:              ECRIRE(AudioClassID, kAudioMuteControlClassID);
        case kAudioObjectPropertyOwner:              ECRIRE(AudioObjectID, moi);
        case kAudioObjectPropertyOwnedObjects:       *tailleEcrite = 0; return 0;
        case kAudioControlPropertyScope:             ECRIRE(AudioObjectPropertyScope, kAudioObjectPropertyScopeOutput);
        case kAudioControlPropertyElement:           ECRIRE(AudioObjectPropertyElement, kAudioObjectPropertyElementMain);
        case kAudioBooleanControlPropertyValue:      ECRIRE(UInt32, atomic_load(&e->muet));
        }
        break;
    }
    return kAudioHardwareUnknownPropertyError;
}

/// Applique le texte des cartes : ajoute, retire, renomme, change les canaux.
/// annoncer faux au chargement : macOS lira la liste de lui même. Sinon,
/// macOS relit la liste des cartes du pilote et l'annonce aux apps.
static OSStatus appliquerCartes(CFStringRef texte, bool annoncer) {
    Voulue* voulues = calloc(kNombreCartes, sizeof(Voulue));
    if (voulues == NULL) return kAudioHardwareUnspecifiedError;
    UInt32 nouvelles = lireCartes(texte, voulues);
    UInt32 anciennes = atomic_load(&gActives);
    bool renommees[kNombreCartes] = { false };
    UInt32 canauxChanges[kNombreCartes] = { 0 };
    for (UInt32 c = 1; c < kNombreCartes; c++) {
        if (!(nouvelles & (1u << c))) continue;
        Etat* e = &gEtats[c];
        // Mémoire allouée au premier allumage, jamais rendue : le fil audio
        // peut encore la lire juste après un retrait.
        if (e->anneau == NULL) {
            e->anneau = calloc((size_t)kTailleAnneau * kCanauxMaxAjoutee, sizeof(Float32));
            if (e->anneau == NULL) { nouvelles &= ~(1u << c); continue; }
        }
        pthread_mutex_lock(&gVerrouEtat);
        renommees[c] = strcmp(e->nom, voulues[c].nom) != 0;
        if (renommees[c]) strlcpy(e->nom, voulues[c].nom, kTailleNom);
        bool dejaLa = anciennes & (1u << c);
        if (voulues[c].canaux != e->canaux) {
            // Carte déjà présentée : macOS arrête ses entrées sorties avant le
            // changement (EP_PerformDeviceConfigurationChange). Sinon, direct.
            if (dejaLa) canauxChanges[c] = voulues[c].canaux;
            else e->canaux = voulues[c].canaux;
        }
        pthread_mutex_unlock(&gVerrouEtat);
    }
    free(voulues);
    atomic_store(&gActives, nouvelles);
    if (!annoncer || gHote == NULL) return 0;

    CFStringRef garde = texteCartes(nouvelles);
    gHote->WriteToStorage(gHote, kCleCartes, garde);
    CFRelease(garde);
    for (UInt32 c = 1; c < kNombreCartes; c++) {
        bool dejaLa = anciennes & (1u << c), reste = nouvelles & (1u << c);
        if (dejaLa && reste && renommees[c]) {
            AudioObjectPropertyAddress nom = { kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
            gHote->PropertiesChanged(gHote, OBJET(c, kDecalPeriph), 1, &nom);
        }
        if (dejaLa && reste && canauxChanges[c])
            gHote->RequestDeviceConfigurationChange(gHote, OBJET(c, kDecalPeriph), kActionCanaux + canauxChanges[c], NULL);
    }
    if (nouvelles != anciennes) {
        AudioObjectPropertyAddress changes[2] = {
            { kAudioPlugInPropertyDeviceList, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain },
            { kAudioObjectPropertyOwnedObjects, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain }
        };
        gHote->PropertiesChanged(gHote, kObjetPlugIn, 2, changes);
    }
    AudioObjectPropertyAddress propre = { kProprieteCartes, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    gHote->PropertiesChanged(gHote, OBJET(0, kDecalPeriph), 1, &propre);
    return 0;
}

static OSStatus EP_SetPropertyData(AudioServerPlugInDriverRef p, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress* a,
                                   UInt32 qt, const void* q, UInt32 taille, const void* donnees) {
    (void)pid; (void)qt; (void)q;
    if (p != gPilote || a == NULL || donnees == NULL) return kAudioHardwareIllegalOperationError;
    UInt32 c, d;
    if (!decoder(o, &c, &d)) return kAudioHardwareBadObjectError;
    Etat* e = &gEtats[c];
    bool principale = c == 0;
    AudioObjectID moi = OBJET(c, kDecalPeriph);

    if (d == kDecalVolume && (a->mSelector == kAudioLevelControlPropertyScalarValue || a->mSelector == kAudioLevelControlPropertyDecibelValue)) {
        if (taille != sizeof(Float32)) return kAudioHardwareBadPropertySizeError;
        Float32 v = *((const Float32*)donnees);
        Float32 s = a->mSelector == kAudioLevelControlPropertyScalarValue ? borner(v, 0, 1) : scalaireDepuisDB(v);
        if (s != atomic_load(&e->volume)) {
            atomic_store(&e->volume, s);
            if (gHote != NULL) {
                AudioObjectPropertyAddress changes[2] = {
                    { kAudioLevelControlPropertyScalarValue, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain },
                    { kAudioLevelControlPropertyDecibelValue, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain }
                };
                gHote->PropertiesChanged(gHote, o, 2, changes);
            }
        }
        return 0;
    }
    if (d == kDecalMuet && a->mSelector == kAudioBooleanControlPropertyValue) {
        if (taille != sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
        UInt32 m = *((const UInt32*)donnees) != 0;
        if (m != atomic_load(&e->muet)) {
            atomic_store(&e->muet, m);
            if (gHote != NULL) {
                AudioObjectPropertyAddress change = { kAudioBooleanControlPropertyValue, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
                gHote->PropertiesChanged(gHote, o, 1, &change);
            }
        }
        return 0;
    }

    if (d == kDecalPeriph && principale && a->mSelector == kProprieteCartes) {
        if (taille != sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
        return appliquerCartes(*((const CFStringRef*)donnees), true);
    }

    if (d == kDecalPeriph && principale && a->mSelector == kProprieteDisposition) {
        if (taille != sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError;
        CFStringRef nom = *((const CFStringRef*)donnees);
        if (nom == NULL) return kAudioHardwareIllegalOperationError;
        for (UInt32 i = 0; i < kNombreDispositions; i++) {
            CFStringRef n = chaine(kDispositions[i].nom);
            bool egal = CFStringCompare(nom, n, 0) == kCFCompareEqualTo;
            CFRelease(n);
            if (!egal) continue;
            pthread_mutex_lock(&gVerrouEtat);
            UInt32 actuelle = e->disposition;
            pthread_mutex_unlock(&gVerrouEtat);
            // macOS arrête les entrées sorties, appelle
            // EP_PerformDeviceConfigurationChange, puis relit les formats.
            if (i != actuelle && gHote != NULL)
                gHote->RequestDeviceConfigurationChange(gHote, moi, kActionDisposition + i, NULL);
            return 0;
        }
        return kAudioHardwareIllegalOperationError;
    }

    bool flux = d == kDecalEntree || d == kDecalSortie;
    Float64 nouvelle = 0;
    if (d == kDecalPeriph && a->mSelector == kAudioDevicePropertyNominalSampleRate) {
        if (taille != sizeof(Float64)) return kAudioHardwareBadPropertySizeError;
        nouvelle = *((const Float64*)donnees);
    } else if (flux && (a->mSelector == kAudioStreamPropertyVirtualFormat || a->mSelector == kAudioStreamPropertyPhysicalFormat)) {
        if (taille != sizeof(AudioStreamBasicDescription)) return kAudioHardwareBadPropertySizeError;
        const AudioStreamBasicDescription* f = donnees;
        if (f->mFormatID != kAudioFormatLinearPCM || f->mChannelsPerFrame != e->canaux || f->mBitsPerChannel != 32)
            return kAudioDeviceUnsupportedFormatError;
        nouvelle = f->mSampleRate;
    } else if (flux && a->mSelector == kAudioStreamPropertyIsActive) {
        if (taille != sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
        pthread_mutex_lock(&gVerrouEtat);
        if (d == kDecalEntree) e->fluxEntreeActif = *((const UInt32*)donnees) != 0;
        else e->fluxSortieActif = *((const UInt32*)donnees) != 0;
        pthread_mutex_unlock(&gVerrouEtat);
        return 0;
    } else {
        return kAudioHardwareUnknownPropertyError;
    }

    bool connue = false;
    for (UInt32 i = 0; i < kNombreFrequences; i++) if (kFrequences[i] == nouvelle) connue = true;
    if (!connue) return kAudioHardwareIllegalOperationError;
    pthread_mutex_lock(&gVerrouEtat);
    Float64 actuelle = e->frequence;
    pthread_mutex_unlock(&gVerrouEtat);
    if (nouvelle != actuelle && gHote != NULL) {
        // macOS rappellera EP_PerformDeviceConfigurationChange au bon moment.
        gHote->RequestDeviceConfigurationChange(gHote, moi, (UInt64)nouvelle, NULL);
    }
    return 0;
}

#pragma mark Entrées sorties

static OSStatus EP_StartIO(AudioServerPlugInDriverRef p, AudioObjectID o, UInt32 client) {
    (void)client; UInt32 c;
    if (!periph(p, o, &c)) return kAudioHardwareBadObjectError;
    Etat* e = &gEtats[c];
    pthread_mutex_lock(&e->verrouES);
    if (e->clientsES == 0) {
        e->horodatages = 0;
        e->ancrage = mach_absolute_time();
        if (e->anneau) memset(e->anneau, 0, (size_t)kTailleAnneau * canauxMax(c) * sizeof(Float32));
        atomic_store(&e->derniereEcriture, -1e12);
    }
    e->clientsES++;
    pthread_mutex_unlock(&e->verrouES);
    return 0;
}

static OSStatus EP_StopIO(AudioServerPlugInDriverRef p, AudioObjectID o, UInt32 client) {
    (void)client; UInt32 c;
    if (!periph(p, o, &c)) return kAudioHardwareBadObjectError;
    Etat* e = &gEtats[c];
    pthread_mutex_lock(&e->verrouES);
    if (e->clientsES > 0) e->clientsES--;
    pthread_mutex_unlock(&e->verrouES);
    return 0;
}

/// Horloge de chaque carte : un tour de mémoire circulaire (16 384 images)
/// tous les 16 384 / fréquence secondes, mesuré sur l'horloge de l'ordinateur.
static OSStatus EP_GetZeroTimeStamp(AudioServerPlugInDriverRef p, AudioObjectID o, UInt32 client,
                                    Float64* tempsEchantillon, UInt64* tempsHote, UInt64* graine) {
    (void)client; UInt32 c;
    if (!periph(p, o, &c)) return kAudioHardwareBadObjectError;
    Etat* e = &gEtats[c];
    pthread_mutex_lock(&e->verrouES);
    UInt64 maintenant = mach_absolute_time();
    Float64 ticksParTour = e->ticksParImage * kTailleAnneau;
    UInt64 prochain = e->ancrage + (UInt64)((Float64)(e->horodatages + 1) * ticksParTour);
    if (prochain <= maintenant) e->horodatages++;
    *tempsEchantillon = (Float64)(e->horodatages * kTailleAnneau);
    *tempsHote = e->ancrage + (UInt64)((Float64)e->horodatages * ticksParTour);
    *graine = 1;
    pthread_mutex_unlock(&e->verrouES);
    return 0;
}

static OSStatus EP_WillDoIOOperation(AudioServerPlugInDriverRef p, AudioObjectID o, UInt32 client, UInt32 operation,
                                     Boolean* fera, Boolean* enPlace) {
    (void)client; UInt32 c;
    if (!periph(p, o, &c)) return kAudioHardwareBadObjectError;
    bool oui = operation == kAudioServerPlugInIOOperationReadInput || operation == kAudioServerPlugInIOOperationWriteMix;
    if (fera) *fera = oui;
    if (enPlace) *enPlace = true;
    return 0;
}

static OSStatus EP_BeginIOOperation(AudioServerPlugInDriverRef p, AudioObjectID o, UInt32 cl, UInt32 op, UInt32 n, const AudioServerPlugInIOCycleInfo* i) {
    (void)cl; (void)op; (void)n; (void)i; UInt32 c;
    return periph(p, o, &c) ? 0 : kAudioHardwareBadObjectError;
}

static OSStatus EP_DoIOOperation(AudioServerPlugInDriverRef p, AudioObjectID o, AudioObjectID flux, UInt32 client, UInt32 operation,
                                 UInt32 nombre, const AudioServerPlugInIOCycleInfo* cycle, void* principal, void* secondaire) {
    (void)client; (void)flux; (void)secondaire; UInt32 c;
    if (!periph(p, o, &c) || cycle == NULL || principal == NULL) return kAudioHardwareBadObjectError;
    Etat* e = &gEtats[c];
    Float32* tampon = (Float32*)principal;
    UInt32 pas = canauxMax(c), canaux = e->canaux;
    if (e->anneau == NULL) {
        if (operation == kAudioServerPlugInIOOperationReadInput) memset(tampon, 0, nombre * canaux * sizeof(Float32));
        return 0;
    }

    if (operation == kAudioServerPlugInIOOperationWriteMix) {
        // Ce que les apps jouent : écrit dans la mémoire circulaire.
        if (cycle->mOutputTime.mSampleTime < 0) return 0;
        UInt64 debut = (UInt64)cycle->mOutputTime.mSampleTime;
        for (UInt32 k = 0; k < nombre; k++) {
            UInt64 pos = (debut + k) % kTailleAnneau;
            memcpy(&e->anneau[pos * pas], &tampon[k * canaux], canaux * sizeof(Float32));
        }
        atomic_store(&e->derniereEcriture, cycle->mOutputTime.mSampleTime + nombre);
    } else if (operation == kAudioServerPlugInIOOperationReadInput) {
        // Rendu à l'entrée, ou silence si plus rien n'est écrit depuis 8 192 images.
        Float64 derniere = atomic_load(&e->derniereEcriture);
        // Temps négatif (tout début de lecture) ou plus rien d'écrit : silence.
        if (cycle->mInputTime.mSampleTime < 0 || cycle->mInputTime.mSampleTime - derniere > kSilenceApres) {
            memset(tampon, 0, nombre * canaux * sizeof(Float32));
            return 0;
        }
        UInt64 debut = (UInt64)cycle->mInputTime.mSampleTime;
        for (UInt32 k = 0; k < nombre; k++) {
            UInt64 pos = (debut + k) % kTailleAnneau;
            memcpy(&tampon[k * canaux], &e->anneau[pos * pas], canaux * sizeof(Float32));
        }
    }
    return 0;
}

static OSStatus EP_EndIOOperation(AudioServerPlugInDriverRef p, AudioObjectID o, UInt32 cl, UInt32 op, UInt32 n, const AudioServerPlugInIOCycleInfo* i) {
    (void)cl; (void)op; (void)n; (void)i; UInt32 c;
    return periph(p, o, &c) ? 0 : kAudioHardwareBadObjectError;
}
