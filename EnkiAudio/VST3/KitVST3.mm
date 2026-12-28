//
//  KitVST3.mm
//  Enki Audio
//
//  Les sources du kit VST3 de Steinberg dont l'hôte a besoin, compilées
//  ici en un seul fichier (le dossier Tiers/vst3sdk n'est pas dans le
//  projet Xcode). Licence MIT : Tiers/vst3sdk/LICENSE.txt.
//

// Le kit de Steinberg a des commentaires de documentation que clang
// conteste (-Wdocumentation, 7 avertissements le 15/11) : tus ici,
// sans toucher au kit.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdocumentation"
#include "pluginterfaces/base/coreiids.cpp"
#include "pluginterfaces/base/funknown.cpp"
#include "pluginterfaces/base/ustring.cpp"
#include "public.sdk/source/vst/hosting/hostclasses.cpp"
#include "public.sdk/source/vst/hosting/pluginterfacesupport.cpp"
#include "public.sdk/source/vst/hosting/processdata.cpp"
#include "public.sdk/source/vst/hosting/parameterchanges.cpp"
#include "public.sdk/source/vst/hosting/eventlist.cpp"
#include "public.sdk/source/vst/hosting/connectionproxy.cpp"
#include "public.sdk/source/vst/hosting/module.cpp"
#include "public.sdk/source/vst/utility/stringconvert.cpp"
#include "public.sdk/source/common/commonstringconvert.cpp"
#include "public.sdk/source/vst/vstinitiids.cpp"
#include "public.sdk/source/common/threadchecker_mac.mm"
#include "public.sdk/source/vst/hosting/module_mac.mm"
#pragma clang diagnostic pop
