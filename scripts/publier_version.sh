#!/bin/zsh
# Fabrique l'archive d'une version d'Eko pour GitHub : app signée Developer ID,
# pilote audio dedans, notarisée par Apple, agrafée, puis zippée sous le nom
# Eko-<version>.zip que la mise à jour automatique d'Eko va chercher.
#
#   scripts/publier_version.sh 1.0
#
# Une seule fois avant : enregistrer l'accès au service de notarisation dans
# le trousseau (on tape soi-même son identifiant et son mot de passe d'app) :
#   xcrun notarytool store-credentials eko-notaire --team-id 4YP5DUU8MU
set -euo pipefail

VERSION=${1:?"Donne le numéro de version, par exemple : scripts/publier_version.sh 1.0"}
RACINE=${0:A:h:h}
SORTIE="$RACINE/_publication/$VERSION"
PROFIL_NOTAIRE=${PROFIL_NOTAIRE:-eko-notaire}
EQUIPE=4YP5DUU8MU

ID=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ && /'$EQUIPE'/ {print $2; exit}')
[[ -n "$ID" ]] || { echo "Aucun certificat « Developer ID Application » de l'équipe $EQUIPE dans le trousseau."; exit 1; }
echo "Signature : $ID"
mkdir -p "$SORTIE"

# 1. Le pilote audio, signé Developer ID avec le runtime renforcé.
make -C "$RACINE/Pilote" signer
PILOTE="$RACINE/Pilote/build/EnkiAudio.driver"
codesign --force --options runtime --timestamp --sign "$ID" "$PILOTE"

# 2. L'app, en Release, au numéro de version demandé.
xcodebuild -project "$RACINE/EnkiAudio.xcodeproj" -scheme EnkiAudio -configuration Release \
  -archivePath "$SORTIE/Eko.xcarchive" MARKETING_VERSION="$VERSION" archive
cat > "$SORTIE/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$EQUIPE</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$SORTIE/Eko.xcarchive" -exportPath "$SORTIE" -exportOptionsPlist "$SORTIE/export.plist"
APP="$SORTIE/Eko.app"

# 3. Le pilote dans l'app (Pilote.source le cherche dans les ressources),
#    puis l'app signée de nouveau pour sceller ce qu'on vient d'ajouter.
rm -rf "$APP/Contents/Resources/EnkiAudio.driver"
cp -R "$PILOTE" "$APP/Contents/Resources/"
codesign --force --options runtime --timestamp --preserve-metadata=entitlements,requirements,flags --sign "$ID" "$APP"
codesign --verify --deep --strict --verbose=1 "$APP"

# 4. Notarisation par Apple, puis le ticket agrafé dans l'app.
ditto -c -k --keepParent "$APP" "$SORTIE/Eko-notarisation.zip"
xcrun notarytool submit "$SORTIE/Eko-notarisation.zip" --keychain-profile "$PROFIL_NOTAIRE" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"

# 5. L'archive à joindre à la version GitHub « v$VERSION ».
ditto -c -k --keepParent "$APP" "$SORTIE/Eko-$VERSION.zip"
echo "Prêt : $SORTIE/Eko-$VERSION.zip (à joindre à la version v$VERSION sur GitHub)"
