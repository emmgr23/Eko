// Icônes du plugin Stream Deck d'Enki : SVG dessinés ici, rendus en PNG 1x et 2x.
const sharp = require("sharp");
const fs = require("fs");
const path = require("path");
const RACINE = path.join(__dirname, "../com.emm.enki.sdPlugin/imgs");

const LOGO = `<g fill="currentColor"><polygon points="0 197 167.3 197 112.1 275.7 90.7 537.1 77 537.1 55.6 275.7"/><polygon points="420.3 337 572.2 337 522.2 408 503.3 615.4 489.7 615.4 472.6 408"/><polygon points="568.3 249 721.6 249 672.1 320 652.7 556.8 639 556.8 620 320"/><polygon points="294 134 453 134 401.4 212.7 378.6 511.9 364.9 511.9 344.5 209.3"/><polygon points="146 0 326.6 0 270.1 82.9 243.5 615.4 229.8 615.4 201.6 78.7"/></g>`;
const C = { fond: "#141416", trace: "#3A3A3F", blanc: "#F2F2F7", gris: "#8E8E93", vert: "#30D158", rouge: "#FF453A", bleu: "#0A84FF", ambre: "#FF9F0A" };

// Glyphes sur une grille de 24, trait de 2 : le style des symboles du système.
const G = {
  play: `<path d="M8 5.5v13l10.5-6.5z" fill="currentColor"/>`,
  stop: `<rect x="6.5" y="6.5" width="11" height="11" rx="2" fill="currentColor"/>`,
  profil: `<rect x="4" y="8" width="16" height="11" rx="2.5" fill="none" stroke="currentColor" stroke-width="2"/><path d="M7 5h10" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`,
  fichier: `<path d="M7 3.5h6.5L18 8v12.5H7z" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/><path d="M12.5 11v6M9.5 14h6" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`,
  pause: `<rect x="6.5" y="5.5" width="3.5" height="13" rx="1.2" fill="currentColor"/><rect x="14" y="5.5" width="3.5" height="13" rx="1.2" fill="currentColor"/>`,
  enreg: `<circle cx="12" cy="12" r="6" fill="currentColor"/>`,
  vumetre: `<rect x="5" y="9" width="3.5" height="10" rx="1" fill="currentColor"/><rect x="10.25" y="5" width="3.5" height="14" rx="1" fill="currentColor"/><rect x="15.5" y="11" width="3.5" height="8" rx="1" fill="currentColor"/>`,
  interrupteur: `<rect x="3" y="7.5" width="18" height="9" rx="4.5" fill="none" stroke="currentColor" stroke-width="2"/><circle cx="8" cy="12" r="2.6" fill="currentColor"/>`,
  interrupteurOn: `<rect x="3" y="7.5" width="18" height="9" rx="4.5" fill="currentColor"/><circle cx="16" cy="12" r="2.6" fill="#141416"/>`,
  commande: `<path d="M5 7l5 5-5 5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/><path d="M12.5 17h6.5" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`,
  scene: `<rect x="3" y="6" width="18" height="12" rx="2.5" fill="none" stroke="currentColor" stroke-width="2"/><path d="M7 3.5h10" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`,
  molette: `<circle cx="12" cy="12" r="7.5" fill="none" stroke="currentColor" stroke-width="2"/><path d="M12 12V6.5" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>`,
};

const glyphe = (g, couleur, taille, x, y) =>
  `<svg x="${x}" y="${y}" width="${taille}" height="${taille}" viewBox="0 0 24 24" color="${couleur}">${g}</svg>`;

/** Icône de liste (20 px) : glyphe blanc sur fond transparent. */
const icone = (g) => `<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 20 20">${glyphe(g, C.blanc, 20, 0, 0)}</svg>`;

/** Touche (72 px) : fond plein, glyphe au-dessus du titre (placé en bas). */
const touche = (g, couleurGlyphe, fond, sansTitre = false) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="72" height="72" viewBox="0 0 72 72"><rect width="72" height="72" fill="${fond}"/>${glyphe(g, couleurGlyphe, 30, 21, sansTitre ? 21 : 14)}</svg>`;

const logo = (taille, couleur) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${taille}" height="${taille}" viewBox="-40 -90 802 802" color="${couleur}">${LOGO}</svg>`;

async function rendre(svg, fichier, l) {
  fs.mkdirSync(path.dirname(fichier), { recursive: true });
  await sharp(Buffer.from(svg), { density: 72 * 4 }).resize(l, l).png().toFile(`${fichier}.png`);
  await sharp(Buffer.from(svg), { density: 72 * 8 }).resize(l * 2, l * 2).png().toFile(`${fichier}@2x.png`);
}

(async () => {
  await rendre(logo(28, C.blanc), `${RACINE}/plugin/category-icon`, 28);
  const app = path.join(__dirname, "../../Enki Audio Icon/Enki Audio Icon Exports/Enki Audio Icon-iOS-Dark-1024@1x.png");
  await sharp(app).resize(256, 256).png().toFile(`${RACINE}/plugin/marketplace.png`);
  await sharp(app).resize(512, 512).png().toFile(`${RACINE}/plugin/marketplace@2x.png`);

  const actions = {
    toggle: { icon: G.play, etats: [touche(G.play, C.blanc, C.fond), touche(G.stop, C.blanc, C.rouge)] },
    profile: { icon: G.profil, etats: [touche(G.profil, C.gris, C.fond), touche(G.profil, C.blanc, C.bleu)] },
    "record-split": { icon: G.fichier, etats: [touche(G.fichier, C.blanc, C.fond, true)] },
    "record-pause": { icon: G.pause, etats: [touche(G.pause, C.blanc, C.fond, true), touche(G.enreg, C.blanc, C.ambre, true)] },
    meter: { icon: G.vumetre, etats: [touche(G.vumetre, C.trace, C.fond, true)] },
    setting: { icon: G.interrupteur, etats: [touche(G.interrupteur, C.gris, C.fond), touche(G.interrupteurOn, C.blanc, C.vert)] },
    command: { icon: G.commande, etats: [touche(G.commande, C.blanc, C.fond, true)] },
    dial: { icon: G.molette, etats: [touche(G.molette, C.blanc, C.fond, true)] },
    scene: { icon: G.scene, etats: [touche(G.scene, C.blanc, C.fond)] },
  };
  for (const [nom, a] of Object.entries(actions)) {
    await rendre(icone(a.icon), `${RACINE}/actions/${nom}/icon`, 20);
    for (let i = 0; i < a.etats.length; i++) await rendre(a.etats[i], `${RACINE}/actions/${nom}/key${i}`, 72);
  }
  // Molette : icône de l'écran tactile (48 px, layout $B1).
  await rendre(`<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48">${glyphe(G.molette, C.blanc, 40, 4, 4)}</svg>`, `${RACINE}/actions/dial/encoder`, 48);
  console.log("icônes faites");
})();
