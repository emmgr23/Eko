/**
 * Molette de la Stream Deck + : un réglage numérique d'un bloc (le gain
 * d'un Volume par défaut), et un appui pour basculer un interrupteur (sa
 * sourdine par défaut). L'écran tactile montre le nom, la valeur et une jauge.
 */
import { action, type DialDownEvent, type DialRotateEvent, type DidReceiveSettingsEvent, type SendToPluginEvent, SingletonAction,
	type TouchTapEvent, type WillAppearEvent } from "@elgato/streamdeck";
import { enki, type BlocChange, type JSONObject, type JSONValue } from "../enki";
import { repondreSource, suivre } from "./commun";

type Reglages = { block?: string; key?: string; step?: string; min?: string; max?: string; pushKey?: string };

/** Par défaut : le gain d'un bloc Volume, de -60 à +12 dB, 1 dB par cran, comme le module. */
const DEFAUT = { block: "Volume", key: "gainDB", step: 1, min: -60, max: 12, pushKey: "muet" };

function lire(s: Reglages) {
	const n = (t: string | undefined, d: number) => { const v = Number(String(t ?? "").replace(",", ".")); return t?.trim() && Number.isFinite(v) ? v : d; };
	return {
		block: s.block?.trim() || DEFAUT.block,
		key: s.key?.trim() || DEFAUT.key,
		step: n(s.step, DEFAUT.step),
		min: n(s.min, DEFAUT.min),
		max: n(s.max, DEFAUT.max),
		pushKey: s.pushKey?.trim() ?? DEFAUT.pushKey,
	};
}

@action({ UUID: "com.emm.enki.dial" })
export class Molette extends SingletonAction<Reglages> {
	/** Valeur connue par molette, pour enchaîner les crans sans relire Enki à chacun. */
	private valeurs = new Map<string, { v: number; coupe: boolean }>();

	constructor() {
		super();
		suivre(this, ["profiles.changed"]);
		// Gain ou sourdine changés dans Enki : l'écran de la molette suit.
		enki.on("blocks.changed", (d: { blocks?: BlocChange[] }) => { this.suivreChangements(d.blocks ?? []).catch(() => undefined); });
	}

	private async suivreChangements(blocs: BlocChange[]) {
		for (const a of this.actions) {
			if (!a.isDial()) continue;
			const r = lire(await a.getSettings());
			const b = blocs.find((x) => x.id === r.block || x.name.toLowerCase() === r.block.toLowerCase());
			if (!b) continue;
			const c = { v: Number(b.settings[r.key] ?? 0), coupe: r.pushKey ? b.settings[r.pushKey] === true : false };
			this.valeurs.set(a.id, c);
			await this.afficher(a, r, c);
		}
	}

	override async onWillAppear(_: WillAppearEvent<Reglages>) { await this.rafraichir(); }
	override async onDidReceiveSettings(_: DidReceiveSettingsEvent<Reglages>) { await this.rafraichir(); }
	override async onSendToPlugin(ev: SendToPluginEvent<JSONValue, Reglages>) { await repondreSource(ev as never); }

	override async onDialRotate(ev: DialRotateEvent<Reglages>) {
		const r = lire(ev.payload.settings);
		const connu = this.valeurs.get(ev.action.id);
		if (!connu) return void (await ev.action.showAlert());
		const v = Math.min(r.max, Math.max(r.min, Math.round((connu.v + ev.payload.ticks * r.step) * 1000) / 1000));
		connu.v = v;
		await this.afficher(ev.action, r, connu);
		try { await enki.demander("blocks.set", { block: r.block, key: r.key, value: v }); } catch { await ev.action.showAlert(); }
	}

	override async onDialDown(ev: DialDownEvent<Reglages>) { await this.basculer(ev.action, ev.payload.settings); }
	override async onTouchTap(ev: TouchTapEvent<Reglages>) { await this.basculer(ev.action, ev.payload.settings); }

	private async basculer(a: { id: string; showAlert(): Promise<void>; setFeedback(f: JSONObject): Promise<void> }, s: Reglages) {
		const r = lire(s);
		const connu = this.valeurs.get(a.id);
		if (!r.pushKey || !connu) return void (await a.showAlert());
		try {
			const nouveau = await enki.demander("blocks.set", { block: r.block, key: r.pushKey, value: !connu.coupe });
			connu.coupe = nouveau === true;
			await this.afficher(a, r, connu);
		} catch { await a.showAlert(); }
	}

	private async afficher(a: { setFeedback(f: JSONObject): Promise<void> }, r: ReturnType<typeof lire>, c: { v: number; coupe: boolean }) {
		const unite = /db$/i.test(r.key) ? " dB" : "";
		const texte = c.coupe ? "Muted" : `${c.v > 0 && unite ? "+" : ""}${Number.isInteger(c.v) ? c.v : c.v.toFixed(1)}${unite}`;
		const part = r.max > r.min ? Math.round(((c.v - r.min) / (r.max - r.min)) * 100) : 0;
		await a.setFeedback({ title: r.block, value: texte, indicator: { value: c.coupe ? 0 : part } });
	}

	async rafraichir() {
		for (const a of this.actions) {
			if (!a.isDial()) continue;
			const r = lire(await a.getSettings());
			if (!enki.connecte) {
				this.valeurs.delete(a.id);
				await a.setFeedback({ title: r.block, value: "Enki ?", indicator: { value: 0 } });
				continue;
			}
			try {
				const reg = await enki.demander<JSONObject>("blocks.settings", { block: r.block });
				const c = { v: Number(reg[r.key] ?? 0), coupe: r.pushKey ? reg[r.pushKey] === true : false };
				this.valeurs.set(a.id, c);
				await this.afficher(a, r, c);
			} catch {
				this.valeurs.delete(a.id);
				await a.setFeedback({ title: r.block, value: "?", indicator: { value: 0 } });
			}
		}
	}
}
