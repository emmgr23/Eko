# Makefile du pilote Eko (carte son virtuelle).
# Appelé par la cible externe EnkiPilote d'Xcode : « make » construit,
# « make clean » nettoie.

SDK      := $(shell xcrun --sdk macosx --show-sdk-path)
CC       := xcrun --sdk macosx clang
BUILD    := build
BUNDLE   := $(BUILD)/EnkiAudio.driver
BINAIRE  := $(BUNDLE)/Contents/MacOS/EnkiPilote
# arm64 seulement : le Mac d'emm est un Apple silicon, et coreaudiod y tourne en natif.
# macOS 14 minimum : comme le reste d'Eko côté moteur.
CFLAGS   := -isysroot $(SDK) -arch arm64 -mmacosx-version-min=14.0 -O2 -Wall -Wextra -Werror -fvisibility=hidden
LIBS     := -framework CoreAudio -framework CoreFoundation

# Copie de travail hors du Bureau : le Bureau est protégé par macOS, et la
# commande d'installation (même en administrateur) n'a pas le droit d'y lire
# (« Operation not permitted », 25/10).
DEPOT    := $(HOME)/Library/Application Support/Eko

all: $(BINAIRE) $(BUNDLE)/Contents/Info.plist signer deposer

$(BINAIRE): EnkiPilote.c
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -bundle -o $@ $< $(LIBS)

$(BUILD)/OutilUUID: OutilUUID.c
	@mkdir -p $(BUILD)
	$(CC) -isysroot $(SDK) -arch arm64 -o $@ $< $(LIBS)

$(BUNDLE)/Contents/Info.plist: Info.plist.in $(BUILD)/OutilUUID
	@mkdir -p $(dir $@)
	sed "s/@TYPE_UUID@/$$($(BUILD)/OutilUUID)/" Info.plist.in > $@
	@echo "Type de pilote lu dans le SDK : $$($(BUILD)/OutilUUID)"

# Signature avec un certificat Apple Development, toujours le même : la liste
# est triée, car son ordre changeait d'un build à l'autre (25/10 : 4F709E… puis
# 448E81…). À défaut de certificat, signature locale (ad hoc).
signer: $(BINAIRE) $(BUNDLE)/Contents/Info.plist
	@ID=$$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $$2}' | sort | head -1); \
	if [ -z "$$ID" ]; then ID=-; fi; \
	echo "Signature avec : $$ID"; \
	codesign --force --sign "$$ID" --timestamp=none $(BUNDLE)
	codesign --verify --verbose=1 $(BUNDLE)

deposer: signer
	@mkdir -p "$(DEPOT)"
	rm -rf "$(DEPOT)/EnkiAudio.driver"
	cp -R $(BUNDLE) "$(DEPOT)/"
	@echo "Pilote déposé dans : $(DEPOT)/EnkiAudio.driver"

clean:
	rm -rf $(BUILD)

.PHONY: all signer deposer clean
