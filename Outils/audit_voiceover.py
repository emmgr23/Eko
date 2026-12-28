# Audit VoiceOver du code SwiftUI d'Enki : contrôles sans nom parlé.
import re, sys, os, glob
racine = sys.argv[1]
defauts = []
def fenetre(lignes, i, n=8):
    return "\n".join(lignes[i:i+n])
for f in sorted(glob.glob(racine + "/**/*.swift", recursive=True)):
    if "/Test" in f or f.endswith("Banc.swift") or "CapturePanneau" in f or "AuditAccessibilite" in f: continue
    lignes = open(f, encoding="utf-8").read().split("\n")
    for i, l in enumerate(lignes):
        court = os.path.relpath(f, racine) + ":" + str(i+1)
        suite = fenetre(lignes, i, 10)
        # Picker, Slider, TextField, Stepper sans titre
        if re.search(r'\b(Picker|TextField|Stepper|DatePicker|ColorPicker)\(""', l) and "accessibilityLabel" not in suite:
            defauts.append((court, "titre vide", l.strip()[:90]))
        if re.search(r'\bSlider\(value:', l) and "accessibilityLabel" not in suite and "label:" not in l and not re.search(r'\bSlider\(value:[^)]*\)\s*\{\s*Text', suite):
            defauts.append((court, "curseur sans nom", l.strip()[:90]))
        # Interrupteur ou bouton sans texte (et pas caché à VoiceOver)
        if re.search(r'\b(Toggle|Button)\(""', l) and "accessibilityHidden" not in suite and "accessibilityLabel" not in suite:
            defauts.append((court, "titre vide", l.strip()[:90]))
        # Bouton ou menu dont l'étiquette n'est qu'une image
        m = re.search(r'\b(Button|Menu)\b.*label:\s*\{\s*$', l) or re.search(r'\b(Button|Menu)\b.*label:\s*\{\s*Image\(', l)
        if m:
            # étiquette : jusqu'à la fermeture de label
            bloc = l[l.index("label:"):] + "\n" + "\n".join(lignes[i+1:i+12])
            prof, corps = 0, ""
            for c in bloc[bloc.index("{"):]:
                corps += c
                if c == "{": prof += 1
                elif c == "}":
                    prof -= 1
                    if prof == 0: break
            if "Image(" in corps and not re.search(r'\b(Text|Label)\(', corps):
                apres = fenetre(lignes, i, 25)
                if "accessibilityLabel" not in apres:
                    defauts.append((court, "icône seule", l.strip()[:90]))
        # Image(systemName:) en bouton direct : Button(action:) { Image }
        if re.search(r'Button\(action:', l) and "Image(" in suite and not re.search(r'\b(Text|Label)\(', suite) and "accessibilityLabel" not in fenetre(lignes, i, 25):
            defauts.append((court, "icône seule", l.strip()[:90]))
        # Zone cliquable maison
        if ".onTapGesture" in l and "accessibilityAddTraits" not in fenetre(lignes, max(0, i-15), 30) and "accessibilityAction" not in fenetre(lignes, max(0, i-15), 30) and "accessibilityAdjustableAction" not in fenetre(lignes, max(0, i-15), 30):
            defauts.append((court, "clic sans rôle", l.strip()[:90]))
print(len(defauts), "défauts")
par = {}
for c, t, l in defauts: par[t] = par.get(t, 0) + 1
print(par)
for c, t, l in defauts: print(f"{t:18} {c:45} {l}")
