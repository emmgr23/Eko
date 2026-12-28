/**
 * Une scène du Sélecteur de scènes (30/10) : la touche montre l'aperçu en
 * direct de la scène, encadré de rouge quand elle est à l'antenne ; un
 * appui la met à l'antenne, avec la transition réglée dans Enki.
 */
import { action, type DidReceiveSettingsEvent, type KeyDownEvent, type SendToPluginEvent, SingletonAction,
	type WillAppearEvent, type WillDisappearEvent } from "@elgato/streamdeck";
import { enki, type JSONObject, type JSONValue } from "../enki";
import { court, repondreSource, suivre } from "./commun";

type Reglages = { switcher?: string; scene?: string };

/** Une image par seconde : l'aperçu reste vivant sans charger Enki (environ 8 Ko par touche). */
const RAFRAICHISSEMENT_MS = 1000;

@action({ UUID: "com.emm.enki.scene" })
export class Scene extends SingletonAction<Reglages> {
	private minuteur?: NodeJS.Timeout;

	constructor() { super(); suivre(this, ["session.state", "blocks.changed"]); }

	override async onWillAppear(_: WillAppearEvent<Reglages>) {
		if (!this.minuteur) this.minuteur = setInterval(() => { this.rafraichir().catch(() => {}); }, RAFRAICHISSEMENT_MS);
		await this.rafraichir();
	}

	override async onWillDisappear(_: WillDisappearEvent<Reglages>) {
		// La dernière touche partie : plus rien à rafraîchir.
		if ([...this.actions].length <= 1 && this.minuteur) { clearInterval(this.minuteur); this.minuteur = undefined; }
	}

	override async onDidReceiveSettings(_: DidReceiveSettingsEvent<Reglages>) { await this.rafraichir(); }
	override async onSendToPlugin(ev: SendToPluginEvent<JSONValue, Reglages>) { await repondreSource(ev as never); }

	override async onKeyDown(ev: KeyDownEvent<Reglages>) {
		const s = ev.payload.settings;
		if (!s.switcher || !s.scene) return void (await ev.action.showAlert());
		try {
			await enki.demander("scenes.select", { block: s.switcher, scene: Number(s.scene) });
			await this.rafraichir();
		} catch { await ev.action.showAlert(); }
	}

	async rafraichir() {
		for (const a of this.actions) {
			if (!a.isKey()) continue;
			const s = await a.getSettings();
			if (!enki.connecte) { await a.setImage(undefined); await a.setTitle("Enki ?"); continue; }
			if (!s.switcher || !s.scene) { await a.setImage(undefined); await a.setTitle(""); continue; }
			try {
				const t = await enki.demander<JSONObject>("scenes.thumbnail", { block: s.switcher, scene: Number(s.scene) });
				await a.setImage(String(t.image ?? "") || undefined);
				const liste = await enki.demander<JSONObject[]>("scenes.list", { block: s.switcher });
				const nom = liste.find((x) => x.scene === Number(s.scene))?.name;
				await a.setTitle(court(typeof nom === "string" ? nom : `${s.scene}`));
			} catch {
				await a.setImage(undefined);
				await a.setTitle("?");
			}
		}
	}
}
