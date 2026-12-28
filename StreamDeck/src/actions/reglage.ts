/**
 * Réglage d'un bloc sur une touche : basculer un interrupteur (couper un
 * micro…) ou poser une valeur (gain à -6 dB…). Allumée quand
 * l'interrupteur est sur marche.
 */
import { action, type DidReceiveSettingsEvent, type KeyDownEvent, type SendToPluginEvent, SingletonAction, type WillAppearEvent } from "@elgato/streamdeck";
import { enki, type BlocChange, type JSONObject, type JSONValue } from "../enki";
import { court, repondreSource, suivre, valeurTapee } from "./commun";

type Reglages = { block?: string; key?: string; mode?: "toggle" | "set"; value?: string };

@action({ UUID: "com.emm.enki.setting" })
export class ReglageBloc extends SingletonAction<Reglages> {
	constructor() {
		super();
		suivre(this, ["profiles.changed"]);
		// Un réglage changé ailleurs (dans Enki, par un script) : la touche suit sans redemander.
		enki.on("blocks.changed", (d: { blocks?: BlocChange[] }) => { this.suivreChangements(d.blocks ?? []).catch(() => undefined); });
	}

	private async suivreChangements(blocs: BlocChange[]) {
		for (const a of this.actions) {
			if (!a.isKey()) continue;
			const s = await a.getSettings();
			if (!s.block || !s.key || (s.mode ?? "toggle") !== "toggle") continue;
			const b = blocs.find((x) => x.id === s.block || x.name.toLowerCase() === s.block!.toLowerCase());
			if (b && typeof b.settings[s.key] === "boolean") await a.setState(b.settings[s.key] ? 1 : 0);
		}
	}

	override async onWillAppear(_: WillAppearEvent<Reglages>) { await this.rafraichir(); }
	override async onDidReceiveSettings(_: DidReceiveSettingsEvent<Reglages>) { await this.rafraichir(); }
	override async onSendToPlugin(ev: SendToPluginEvent<JSONValue, Reglages>) { await repondreSource(ev as never); }

	override async onKeyDown(ev: KeyDownEvent<Reglages>) {
		const s = ev.payload.settings;
		if (!s.block || !s.key) return void (await ev.action.showAlert());
		try {
			let valeur: JSONValue;
			if ((s.mode ?? "toggle") === "toggle") {
				const r = await enki.demander<JSONObject>("blocks.settings", { block: s.block });
				if (typeof r[s.key] !== "boolean") return void (await ev.action.showAlert());
				valeur = !r[s.key];
			} else {
				valeur = valeurTapee(s.value ?? "");
			}
			const nouveau = await enki.demander("blocks.set", { block: s.block, key: s.key, value: valeur });
			if (typeof nouveau === "boolean") await ev.action.setState(nouveau ? 1 : 0);
			else await ev.action.showOk();
		} catch { await ev.action.showAlert(); }
	}

	async rafraichir() {
		for (const a of this.actions) {
			if (!a.isKey()) continue;
			const s = await a.getSettings();
			await a.setTitle(enki.connecte ? court(s.block ?? "") : "Enki ?");
			if (!enki.connecte || !s.block || !s.key || (s.mode ?? "toggle") !== "toggle") continue;
			try {
				const r = await enki.demander<JSONObject>("blocks.settings", { block: s.block });
				await a.setState(r[s.key] === true ? 1 : 0);
			} catch { /* Bloc absent de ce profil : la touche garde son état. */ }
		}
	}
}
