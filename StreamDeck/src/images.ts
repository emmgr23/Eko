/**
 * Images dessinées en direct sur les touches (SVG en data URL : nettes à
 * toutes les tailles de Stream Deck, sans fichier).
 */

/** 144 px : la taille d'une touche en @2x ; Stream Deck réduit pour les autres. */
const T = 144;
/** -60 dBFS en bas de l'échelle : en dessous, le son ne s'entend plus dans un mix. */
export const PLANCHER_DB = -60;

export const COULEURS = {
	fond: "#141416",
	trace: "#2C2C30",
	texte: "#F2F2F7",
	discret: "#8E8E93",
	vert: "#30D158",
	jaune: "#FFD60A",
	rouge: "#FF453A",
};

export function urlSVG(svg: string): string {
	return `data:image/svg+xml;charset=utf8,${encodeURIComponent(svg)}`;
}

/** Hauteur de 0 à 1 pour un niveau en dBFS. */
export function hauteur(db: number): number {
	return Math.max(0, Math.min(1, (db - PLANCHER_DB) / -PLANCHER_DB));
}

/**
 * Vumètre gauche et droite, en segments comme un vrai crête-mètre :
 * vert jusqu'à -18 dB, jaune jusqu'à -6 dB, rouge au-delà.
 */
export function vumetre(gauche: number, droite: number, texte: string, alerte = false): string {
	const segments = 15;
	const pas = 6;
	const haut = 20, bas = T - 28;
	const h = (bas - haut - (segments - 1) * pas / 3) / segments;
	const barre = (x: number, db: number) => {
		const allumes = Math.round(hauteur(db) * segments);
		let s = "";
		for (let i = 0; i < segments; i++) {
			const y = bas - (i + 1) * h - i * pas / 3;
			const seuil = PLANCHER_DB + ((i + 1) / segments) * -PLANCHER_DB;
			const couleur = seuil > -6 ? COULEURS.rouge : seuil > -18 ? COULEURS.jaune : COULEURS.vert;
			s += `<rect x="${x}" y="${y.toFixed(1)}" width="40" height="${h.toFixed(1)}" rx="2" fill="${i < allumes ? couleur : COULEURS.trace}"/>`;
		}
		return s;
	};
	return urlSVG(`<svg xmlns="http://www.w3.org/2000/svg" width="${T}" height="${T}" viewBox="0 0 ${T} ${T}">
<rect width="${T}" height="${T}" fill="${COULEURS.fond}"/>
${barre(24, gauche)}${barre(80, droite)}
<text x="${T / 2}" y="${T - 8}" font-family="-apple-system, Helvetica" font-size="17" font-weight="600" fill="${alerte ? COULEURS.rouge : COULEURS.discret}" text-anchor="middle">${texte}</text>
</svg>`);
}
