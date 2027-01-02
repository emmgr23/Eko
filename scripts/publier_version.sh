#!/bin/zsh
# Fabrique une version d'Eko pour GitHub : app signée Developer ID, pilote
# audio dedans, validée par Apple (notarisation) et agrafée, puis :
#   - Eko-<version>.dmg : pour les gens, Eko et Applications côte à côte ;
#   - Eko-<version>.zip : pour la mise à jour depuis l'app, qui ne lit que lui.
#
#   scripts/publier_version.sh 1.0
#
# Aucun mot de passe : le certificat est dans le trousseau, et le profil de
# notarisation « vigyl » (identifiant Apple et équipe, valable pour toutes
# les apps de l'équipe) aussi. Un autre profil : PROFIL_NOTAIRE=nom.
set -euo pipefail
export LANG=en_US.UTF-8

VERSION=${1:?"Donne le numéro de version, par exemple : scripts/publier_version.sh 1.0"}
RACINE=${0:A:h:h}
SORTIE="$RACINE/_publication/$VERSION"
PROFIL_NOTAIRE=${PROFIL_NOTAIRE:-vigyl}
EQUIPE=4YP5DUU8MU

# Le certificat par son empreinte, pas par son nom : le 02/01, deux certificats
# « Developer ID Application: emmanuel grand » du même nom étaient dans le
# trousseau et codesign refusait de choisir (« ambiguous »). D'abord celui
# que Vigyl utilise, dont les versions passent la validation d'Apple.
VIGYL=52F1C2F236F5B789F4DC8301A94445AF281F63EB
CERTS=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ && /'$EQUIPE'/ {print $2}')
if print -r -- "$CERTS" | grep -qx "$VIGYL"; then ID=$VIGYL; else ID=$(print -r -- "$CERTS" | head -1); fi
[[ -n "$ID" ]] || { echo "Aucun certificat « Developer ID Application » de l'équipe $EQUIPE dans le trousseau."; exit 1; }
echo "Certificats Developer ID trouvés : $(print -r -- "$CERTS" | wc -l | tr -d ' ')"
xcrun notarytool history --keychain-profile "$PROFIL_NOTAIRE" > /dev/null 2>&1 \
  || { echo "Le profil de notarisation « $PROFIL_NOTAIRE » est introuvable dans le trousseau."; exit 1; }
echo "Signature : $ID ; notarisation : profil $PROFIL_NOTAIRE"
rm -rf "$SORTIE"; mkdir -p "$SORTIE"

# Trois lignes quand tout va bien. Sinon les vraies erreurs : le 02/01, « tail -3 »
# n'en montrait aucune, seulement la liste des fichiers compilés.
xcode() {
  local journal="$SORTIE/xcodebuild-$1.log"; shift
  if xcodebuild "$@" > "$journal" 2>&1; then tail -3 "$journal"; return 0; fi
  echo "Échec. Les erreurs :"
  grep -E "(error|erreur) ?:" "$journal" | sort -u | head -30 || tail -40 "$journal" | cut -c1-400
  echo "Journal complet : $journal"
  return 1
}

echo "=== 1. Le pilote audio, signé Developer ID avec le runtime renforcé ==="
make -C "$RACINE/Pilote" signer
PILOTE="$RACINE/Pilote/build/EnkiAudio.driver"
codesign --force --options runtime --timestamp --sign "$ID" "$PILOTE"

echo "=== 2. L'app, en Release, au numéro $VERSION ==="
# -allowProvisioningUpdates : Eko utilise iCloud (les Demandes), une version
# Developer ID a donc besoin d'un profil que Xcode crée avec le compte connecté.
xcode archive -project "$RACINE/EnkiAudio.xcodeproj" -scheme EnkiAudio -configuration Release \
  -archivePath "$SORTIE/Eko.xcarchive" MARKETING_VERSION="$VERSION" -allowProvisioningUpdates archive
cat > "$SORTIE/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$EQUIPE</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
xcode export -exportArchive -archivePath "$SORTIE/Eko.xcarchive" -exportPath "$SORTIE" -exportOptionsPlist "$SORTIE/export.plist" -allowProvisioningUpdates
APP="$SORTIE/Eko.app"

echo "=== 3. Le pilote dans l'app, puis l'app scellée de nouveau ==="
# Pilote.source le cherche dans les ressources.
rm -rf "$APP/Contents/Resources/EnkiAudio.driver"
cp -R "$PILOTE" "$APP/Contents/Resources/"
codesign --force --options runtime --timestamp --preserve-metadata=entitlements,requirements,flags --sign "$ID" "$APP"
codesign --verify --deep --strict --verbose=1 "$APP"

echo "=== 4. Validation par Apple, puis le ticket agrafé dans l'app ==="
ditto -c -k --keepParent "$APP" "$SORTIE/Eko-notarisation.zip"
xcrun notarytool submit "$SORTIE/Eko-notarisation.zip" --keychain-profile "$PROFIL_NOTAIRE" --wait 2>&1 | grep -E "status|id:" | tail -2
rm -f "$SORTIE/Eko-notarisation.zip"
xcrun stapler staple "$APP" | tail -1
spctl --assess --type execute --verbose "$APP"

echo "=== 5. Le zip de la mise à jour depuis l'app ==="
ditto -c -k --keepParent "$APP" "$SORTIE/Eko-$VERSION.zip"

echo "=== 6. Le DMG, comme celui de Vigyl ==="
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
/usr/bin/python3 -m pip install -q --disable-pip-version-check --target "$T/py" "dmgbuild==1.6.5" 2>&1 | grep -v WARNING || true
ditto "$APP" "$T/Eko.app"
ICONE="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIconFile' "$APP/Contents/Info.plist" 2>/dev/null || echo AppIcon)"
cat > "$T/r.py" <<P
import os
files = ["$T/Eko.app"]
symlinks = {"Applications": "/Applications"}
icon = "$APP/Contents/Resources/${ICONE%.icns}.icns"
if not os.path.exists(icon): icon = None
# LZMA, lu depuis macOS 10.15 : le plus petit.
format = "ULMO"
filesystem = "HFS+"
# 560 sur 340 : deux icônes de 128 points et l'air autour, sans image de
# fond : le Finder garde sa couleur, claire ou sombre.
window_rect = ((200, 200), (560, 340))
icon_size = 128
text_size = 13
icon_locations = {"Eko.app": (150, 140), "Applications": (410, 140)}
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
default_view = "icon-view"
P
PYTHONPATH="$T/py" /usr/bin/python3 -m dmgbuild -s "$T/r.py" "Eko $VERSION" "$T/e.dmg"
codesign --force --timestamp --sign "$ID" "$T/e.dmg"
xcrun notarytool submit "$T/e.dmg" --keychain-profile "$PROFIL_NOTAIRE" --wait 2>&1 | grep -E "status|id:" | tail -2
xcrun stapler staple "$T/e.dmg" | tail -1
spctl -a -t open --context context:primary-signature -vv "$T/e.dmg" 2>&1 | head -2

echo "=== 7. Ce qu'il y a dans le DMG ==="
M="$T/m"; mkdir "$M"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$M" "$T/e.dmg"
ls -A "$M"
codesign --verify --deep --strict "$M/Eko.app" && echo "signature de l'app : bonne"
/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$M/Eko.app/Contents/Info.plist"
hdiutil detach -quiet "$M"
cat "$T/e.dmg" > "$SORTIE/Eko-$VERSION.dmg"

echo
echo "Prêt, à joindre à la version v$VERSION sur GitHub :"
ls -lh "$SORTIE/Eko-$VERSION.dmg" "$SORTIE/Eko-$VERSION.zip" | awk '{print "  " $5 "  " $9}'
shasum -a 256 "$SORTIE/Eko-$VERSION.dmg" "$SORTIE/Eko-$VERSION.zip"
