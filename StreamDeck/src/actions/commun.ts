/**
 * Ce que les actions partagent : la réponse aux listes demandées par
 * l'inspecteur (profils, blocs, réglages, commandes) et le rafraîchissement
 * de toutes les touches quand l'état d'Enki change.
 */
import streamDeck, { type SendToPluginEvent, type SingletonAction } from "@elgato/streamdeck";
import { enki, type Bloc, type JSONObject, type JSONValue, type Profil } from "../enki";

export type Element = { value: string; label: string };

/** Listes pour les menus de l'inspecteur, lues dans Enki au moment de l'ouvrir. */
export async function repondreSource(ev: SendToPluginEvent<JSONValue, JSONObject>): Promise<void> {
	const p = ev.payload as JSONObject | null;
	if (!p || p.event !== "datasource") return;
	const source = String(p.source ?? "");
	let items: Element[] = [];
	if (enki.connecte) {
		try {
			switch (source) {
				case "profiles":
					items = (await enki.demander<Profil[]>("profiles.list")).map((x) => ({ value: x.name, label: x.name }));
					break;
				case "blocks":
					items = (await enki.demander<Bloc[]>("blocks.list")).map((b) => ({ value: b.name, label: b.name }));
					break;
				case "keys": {
					// Réglages d'un bloc : seulement nombres et booléens, ceux qu'une touche ou une molette peut changer.
					const r = await enki.demander<JSONObject>("blocks.settings", { block: String(p.block ?? "") });
					items = Object.entries(r)
						.filter(([, v]) => typeof v === "number" || typeof v === "boolean")
						.sort(([a], [b]) => a.localeCompare(b))
						.map(([k, v]) => ({ value: k, label: `${k} (${typeof v === "boolean" ? "on/off" : v})` }));
					break;
				}
				case "switchers":
					// Seulement les Sélecteurs de scènes.
					items = (await enki.demander<Bloc[]>("blocks.list")).filter((b) => b.type === "selecteurScenes").map((b) => ({ value: b.name, label: b.name }));
					break;
				case "scenes":
					items = (await enki.demander<JSONObject[]>("scenes.list", { block: String(p.block ?? "") }))
						.map((x) => ({ value: String(x.scene), label: `${x.scene} · ${x.name ?? "—"}` }));
					break;
				case "commands": {
					const d = await enki.demander<JSONObject>("api.describe");
					items = ((d.commands ?? []) as JSONObject[])
						.map((c) => String(c.name))
						.filter((n) => !n.startsWith("api.") && !n.startsWith("events."))
						.map((n) => ({ value: n, label: n }));
					break;
				}
			}
		} catch {
			// Enki a refusé (bloc introuvable…) : liste vide, l'inspecteur le dit.
		}
	}
	await streamDeck.ui.sendToPropertyInspector({ event: "datasource", source, online: enki.connecte, items });
}

/** Rafraîchit toutes les touches visibles d'une action. */
export function suivre(action: SingletonAction<any> & { rafraichir(): Promise<void> }, evenements: string[]): void {
	const r = () => { action.rafraichir().catch((e) => streamDeck.logger.warn(`rafraîchir : ${e}`)); };
	for (const e of ["connecte", "deconnecte", ...evenements]) enki.on(e, r);
}

/** Valeur tapée dans l'inspecteur : nombre, booléen ou texte. */
export function valeurTapee(t: string): JSONValue {
	const s = t.trim();
	if (/^(true|vrai|on|oui|yes)$/i.test(s)) return true;
	if (/^(false|faux|off|non|no)$/i.test(s)) return false;
	const n = Number(s.replace(",", "."));
	return s !== "" && Number.isFinite(n) ? n : s;
}

/** Nom court pour une touche : 10 caractères tiennent sur une ligne de 72 px. */
export function court(nom: string): string {
	return nom.length > 10 ? `${nom.slice(0, 9)}…` : nom;
}
