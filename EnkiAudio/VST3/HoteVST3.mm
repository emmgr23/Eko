//
//  HoteVST3.mm
//  Enki Audio
//
//  Hôte VST3 : ouverture d'un module, création du composant et de son
//  contrôleur, réglage en stéréo 32 bits flottants, traitement. Les
//  réglages venus du fil principal passent au fil audio par une petite
//  file sans verrou (64 places), lue au début de chaque tampon.
//

#include "HoteVST3.h"
// Le kit de Steinberg a des commentaires de documentation que clang
// conteste (-Wdocumentation, 7 avertissements le 15/11) : tus ici,
// sans toucher au kit.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdocumentation"
#include "public.sdk/source/vst/hosting/module.h"
#include "public.sdk/source/vst/hosting/hostclasses.h"
#include "public.sdk/source/vst/hosting/processdata.h"
#include "public.sdk/source/vst/hosting/parameterchanges.h"
#include "public.sdk/source/vst/utility/stringconvert.h"
#include "pluginterfaces/vst/ivstaudioprocessor.h"
#include "pluginterfaces/vst/ivsteditcontroller.h"
#include "pluginterfaces/vst/ivstmessage.h"
#include "pluginterfaces/base/funknownimpl.h"
#pragma clang diagnostic pop
#include <atomic>
#include <string>
#include <vector>
#include <cstring>

using namespace Steinberg;
using namespace Steinberg::Vst;

namespace {
    // Une seule application hôte pour tout Enki.
    Vst::HostApplication &hote() {
        static Vst::HostApplication *h = new Vst::HostApplication();
        return *h;
    }
    void copier(const std::string &s, char *dest, int taille) {
        if (!dest || taille <= 0) return;
        std::strncpy(dest, s.c_str(), size_t(taille - 1));
        dest[taille - 1] = 0;
    }
    std::vector<VST3::Hosting::ClassInfo> effets(const VST3::Hosting::Module::Ptr &m) {
        std::vector<VST3::Hosting::ClassInfo> r;
        for (auto &c : m->getFactory().classInfos())
            if (c.category() == kVstAudioEffectClass) r.push_back(c);
        return r;
    }
}

struct EnkiVST3 {
    VST3::Hosting::Module::Ptr module;
    IPtr<IComponent> composant;
    IPtr<IAudioProcessor> processeur;
    IPtr<IEditController> controleur;
    bool controleurSepare = false;
    HostProcessData donnees;
    ParameterChanges changements {64};
    std::vector<ParamID> ids;
    // File des réglages : index et valeur, écrits par le fil principal.
    static constexpr int places = 64;
    std::atomic<int> ecrit {0}, lu {0};
    int fileIndex[places];
    double fileValeur[places];
    int maxImages = 0;
    bool actif = false;
};

int enki_vst3_lister(const char *chemin, char *sortie, int taille, char *erreur, int tailleErreur) {
    std::string err;
    auto m = VST3::Hosting::Module::create(chemin, err);
    if (!m) { copier(err.empty() ? "module illisible" : err, erreur, tailleErreur); return -1; }
    std::string lignes;
    int i = 0;
    for (auto &c : effets(m)) {
        lignes += std::to_string(i++) + "\t" + c.name() + "\t" + c.vendor() + "\t" + c.subCategoriesString() + "\n";
    }
    copier(lignes, sortie, taille);
    return i;
}

static EnkiVST3 *preparer(EnkiVST3 *p, double fe, int maxImages, char *erreur, int tailleErreur);

EnkiVST3 *enki_vst3_ouvrir(const char *chemin, int index, double fe, int maxImages, char *erreur, int tailleErreur) {
    std::string err;
    auto m = VST3::Hosting::Module::create(chemin, err);
    if (!m) { copier(err.empty() ? "module illisible" : err, erreur, tailleErreur); return nullptr; }
    auto liste = effets(m);
    if (index < 0 || index >= int(liste.size())) { copier("aucun effet à cet index", erreur, tailleErreur); return nullptr; }
    auto &infos = liste[size_t(index)];
    m->getFactory().setHostContext(&hote());
    auto composant = m->getFactory().createInstance<IComponent>(infos.ID());
    if (!composant) { copier("composant refusé", erreur, tailleErreur); return nullptr; }
    if (composant->initialize(&hote()) != kResultOk) { copier("initialisation refusée", erreur, tailleErreur); return nullptr; }
    auto p = new EnkiVST3();
    p->module = m;
    p->composant = composant;
    p->processeur = U::cast<IAudioProcessor>(composant);
    if (!p->processeur) { copier("pas de traitement audio", erreur, tailleErreur); composant->terminate(); delete p; return nullptr; }
    // Contrôleur : dans le composant lui-même, ou à part (le cas courant).
    p->controleur = U::cast<IEditController>(composant);
    if (!p->controleur) {
        TUID cid;
        if (composant->getControllerClassId(cid) == kResultOk) {
            p->controleur = m->getFactory().createInstance<IEditController>(VST3::UID::fromTUID(cid));
            if (p->controleur && p->controleur->initialize(&hote()) == kResultOk) {
                p->controleurSepare = true;
                auto a = U::cast<IConnectionPoint>(composant), b = U::cast<IConnectionPoint>(p->controleur);
                if (a && b) { a->connect(b); b->connect(a); }
            } else {
                p->controleur = nullptr;
            }
        }
    }
    return preparer(p, fe, maxImages, erreur, tailleErreur);
}

/// Réglage commun : stéréo, traitement 32 bits, paramètres, activation.
static EnkiVST3 *preparer(EnkiVST3 *p, double fe, int maxImages, char *erreur, int tailleErreur) {
    auto composant = p->composant;
    // Stéréo en entrée et en sortie, bus principaux allumés.
    SpeakerArrangement stereo = SpeakerArr::kStereo;
    p->processeur->setBusArrangements(&stereo, 1, &stereo, 1);
    composant->activateBus(kAudio, kInput, 0, true);
    composant->activateBus(kAudio, kOutput, 0, true);
    ProcessSetup reglage {kRealtime, kSample32, maxImages, fe};
    if (p->processeur->setupProcessing(reglage) != kResultOk) { copier("réglage du traitement refusé", erreur, tailleErreur); enki_vst3_fermer(p); return nullptr; }
    p->maxImages = maxImages;
    p->donnees.prepare(*composant, 0, kSample32);
    p->donnees.inputParameterChanges = &p->changements;
    if (p->controleur) {
        for (int32 i = 0; i < p->controleur->getParameterCount(); ++i) {
            ParameterInfo pi {};
            if (p->controleur->getParameterInfo(i, pi) == kResultOk) p->ids.push_back(pi.id);
        }
    }
    if (composant->setActive(true) != kResultOk) { copier("activation refusée", erreur, tailleErreur); enki_vst3_fermer(p); return nullptr; }
    p->processeur->setProcessing(true);
    p->actif = true;
    return p;
}

void enki_vst3_traiter(EnkiVST3 *p, float *g, float *d, int n) {
    if (!p || !p->actif || n <= 0 || n > p->maxImages) return;
    // Réglages en attente, posés au début du tampon.
    p->changements.clearQueue();
    int lu = p->lu.load(std::memory_order_relaxed), ecrit = p->ecrit.load(std::memory_order_acquire);
    while (lu != ecrit) {
        int k = lu % EnkiVST3::places;
        int index = p->fileIndex[k];
        if (index >= 0 && index < int(p->ids.size())) {
            int32 q = 0;
            if (auto file = p->changements.addParameterData(p->ids[size_t(index)], q)) {
                int32 point = 0;
                file->addPoint(0, p->fileValeur[k], point);
            }
        }
        ++lu;
    }
    p->lu.store(lu, std::memory_order_release);
    // Traitement en place : mêmes tampons en entrée et en sortie.
    float *canaux[2] = {g, d};
    p->donnees.setChannelBuffers(kInput, 0, canaux, 2);
    p->donnees.setChannelBuffers(kOutput, 0, canaux, 2);
    p->donnees.numSamples = n;
    p->processeur->process(p->donnees);
}

int enki_vst3_parametres(EnkiVST3 *p) { return p ? int(p->ids.size()) : 0; }

int enki_vst3_parametre_nom(EnkiVST3 *p, int index, char *nom, int taille) {
    if (!p || !p->controleur || index < 0 || index >= int(p->ids.size())) return 0;
    ParameterInfo pi {};
    if (p->controleur->getParameterInfo(index, pi) != kResultOk) return 0;
    copier(Steinberg::Vst::StringConvert::convert(pi.title), nom, taille);
    return 1;
}

double enki_vst3_parametre(EnkiVST3 *p, int index) {
    if (!p || !p->controleur || index < 0 || index >= int(p->ids.size())) return 0;
    return p->controleur->getParamNormalized(p->ids[size_t(index)]);
}

void enki_vst3_regler(EnkiVST3 *p, int index, double valeur) {
    if (!p || index < 0 || index >= int(p->ids.size())) return;
    if (p->controleur) p->controleur->setParamNormalized(p->ids[size_t(index)], valeur);
    int e = p->ecrit.load(std::memory_order_relaxed);
    if (e - p->lu.load(std::memory_order_acquire) >= EnkiVST3::places) return; // file pleine : ignoré
    int k = e % EnkiVST3::places;
    p->fileIndex[k] = index; p->fileValeur[k] = valeur;
    p->ecrit.store(e + 1, std::memory_order_release);
}

int enki_vst3_latence(EnkiVST3 *p) { return p && p->processeur ? int(p->processeur->getLatencySamples()) : 0; }

void enki_vst3_fermer(EnkiVST3 *p) {
    if (!p) return;
    if (p->actif) { p->processeur->setProcessing(false); p->composant->setActive(false); }
    p->donnees.unprepare();
    if (p->controleurSepare && p->controleur) {
        auto a = U::cast<IConnectionPoint>(p->composant), b = U::cast<IConnectionPoint>(p->controleur);
        if (a && b) { a->disconnect(b); b->disconnect(a); }
        p->controleur->terminate();
    }
    p->controleur = nullptr;
    if (p->composant) p->composant->terminate();
    p->processeur = nullptr; p->composant = nullptr;
    delete p;
}

#if DEBUG
// MARK: Plugin d'essai (version de développement)
//
// Aucun plugin VST3 n'est installé sur le Mac d'Emm (14/11) : un gain
// d'essai, écrit à la main sur les interfaces VST3, vérifie l'hôte (bus,
// traitement en place, paramètre passé par la file du fil audio).
// Paramètre 0 « Gain » : valeur normalisée × 2 (0,5 = gain 1).

namespace {
class ComposantEssai : public U::Implements<U::Directly<IComponent, IAudioProcessor>, U::Indirectly<IPluginBase>> {
public:
    double gain = 1;
    tresult PLUGIN_API initialize (FUnknown*) override { return kResultOk; }
    tresult PLUGIN_API terminate () override { return kResultOk; }
    tresult PLUGIN_API getControllerClassId (TUID) override { return kNotImplemented; }
    tresult PLUGIN_API setIoMode (IoMode) override { return kResultOk; }
    int32 PLUGIN_API getBusCount (MediaType t, BusDirection) override { return t == kAudio ? 1 : 0; }
    tresult PLUGIN_API getBusInfo (MediaType t, BusDirection d, int32 i, BusInfo& b) override {
        if (t != kAudio || i != 0) return kInvalidArgument;
        b.mediaType = kAudio; b.direction = d; b.channelCount = 2; b.busType = kMain; b.flags = BusInfo::kDefaultActive;
        return kResultOk;
    }
    tresult PLUGIN_API getRoutingInfo (RoutingInfo&, RoutingInfo&) override { return kNotImplemented; }
    tresult PLUGIN_API activateBus (MediaType, BusDirection, int32, TBool) override { return kResultOk; }
    tresult PLUGIN_API setActive (TBool) override { return kResultOk; }
    tresult PLUGIN_API setState (IBStream*) override { return kResultOk; }
    tresult PLUGIN_API getState (IBStream*) override { return kResultOk; }
    tresult PLUGIN_API setBusArrangements (SpeakerArrangement*, int32, SpeakerArrangement*, int32) override { return kResultOk; }
    tresult PLUGIN_API getBusArrangement (BusDirection, int32, SpeakerArrangement& a) override { a = SpeakerArr::kStereo; return kResultOk; }
    tresult PLUGIN_API canProcessSampleSize (int32 s) override { return s == kSample32 ? kResultOk : kResultFalse; }
    uint32 PLUGIN_API getLatencySamples () override { return 0; }
    tresult PLUGIN_API setupProcessing (ProcessSetup&) override { return kResultOk; }
    tresult PLUGIN_API setProcessing (TBool) override { return kResultOk; }
    tresult PLUGIN_API process (ProcessData& d) override {
        if (auto c = d.inputParameterChanges) {
            for (int32 i = 0; i < c->getParameterCount(); ++i) {
                auto q = c->getParameterData(i);
                ParamValue v; int32 off;
                if (q && q->getParameterId() == 0 && q->getPointCount() > 0 && q->getPoint(q->getPointCount() - 1, off, v) == kResultOk) gain = v * 2;
            }
        }
        if (d.numInputs < 1 || d.numOutputs < 1) return kResultOk;
        for (int32 c = 0; c < 2; ++c) {
            float *e = d.inputs[0].channelBuffers32[c], *s = d.outputs[0].channelBuffers32[c];
            for (int32 i = 0; i < d.numSamples; ++i) s[i] = float(e[i] * gain);
        }
        return kResultOk;
    }
    uint32 PLUGIN_API getTailSamples () override { return 0; }
};

class ControleurEssai : public U::Implements<U::Directly<IEditController>, U::Indirectly<IPluginBase>> {
public:
    double valeur = 0.5;
    tresult PLUGIN_API initialize (FUnknown*) override { return kResultOk; }
    tresult PLUGIN_API terminate () override { return kResultOk; }
    tresult PLUGIN_API setComponentState (IBStream*) override { return kResultOk; }
    tresult PLUGIN_API setState (IBStream*) override { return kResultOk; }
    tresult PLUGIN_API getState (IBStream*) override { return kResultOk; }
    int32 PLUGIN_API getParameterCount () override { return 1; }
    tresult PLUGIN_API getParameterInfo (int32 i, ParameterInfo& pi) override {
        if (i != 0) return kInvalidArgument;
        pi = {}; pi.id = 0; pi.defaultNormalizedValue = 0.5; pi.flags = ParameterInfo::kCanAutomate;
        const char16_t nom[] = u"Gain";
        for (int k = 0; k < 5; ++k) pi.title[k] = nom[k];
        return kResultOk;
    }
    tresult PLUGIN_API getParamStringByValue (ParamID, ParamValue, String128) override { return kNotImplemented; }
    tresult PLUGIN_API getParamValueByString (ParamID, TChar*, ParamValue&) override { return kNotImplemented; }
    ParamValue PLUGIN_API normalizedParamToPlain (ParamID, ParamValue v) override { return v * 2; }
    ParamValue PLUGIN_API plainParamToNormalized (ParamID, ParamValue v) override { return v / 2; }
    ParamValue PLUGIN_API getParamNormalized (ParamID) override { return valeur; }
    tresult PLUGIN_API setParamNormalized (ParamID, ParamValue v) override { valeur = v; return kResultOk; }
    tresult PLUGIN_API setComponentHandler (IComponentHandler*) override { return kResultOk; }
    IPlugView* PLUGIN_API createView (FIDString) override { return nullptr; }
};
}

extern "C" EnkiVST3 *enki_vst3_ouvrir_essai(double fe, int maxImages, char *erreur, int tailleErreur) {
    auto p = new EnkiVST3();
    p->composant = owned(new ComposantEssai());
    p->processeur = U::cast<IAudioProcessor>(p->composant);
    p->controleur = owned(new ControleurEssai());
    p->controleurSepare = false;
    return preparer(p, fe, maxImages, erreur, tailleErreur);
}
#endif
