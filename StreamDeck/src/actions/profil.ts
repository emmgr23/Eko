/** Ouvrir un profil dans la fenêtre ; allumée quand c'est lui qui y est. */
import { action, type DidReceiveSettingsEvent, type SendToPluginEvent, type KeyDownEvent, SingletonAction, type WillAppearEvent } from "@elgato/streamdeck";
import { enki, type JSONValue } from "../enki";
import { court, repondreSource, suivre } from "./commun";

type Reglages = { profile?: string };

@action({ UUID: "com.emm.enki.profile" })
export class OuvrirProfil extends SingletonAction<Reglages> {
	constructor() { super(); suivre(this, ["session.state"]); }

	override async onWillAppear(_: WillAppearEvent<Reglages>) { await this.rafraichir(); }
	override async onDidReceiveSettings(_: DidReceiveSettingsEvent<Reglages>) { await this.rafraichir(); }
	override async onSendToPlugin(ev: SendToPluginEvent<JSONValue, Reglages>) { await repondreSource(ev as never); }

	override async onKeyDown(ev: KeyDownEvent<Reglages>) {
		const nom = ev.payload.settings.profile;
		if (!nom) return void (await ev.action.showAlert());
		try { await enki.demander("profiles.open", { name: nom }); } catch { await ev.action.showAlert(); }
	}

	async rafraichir() {
		for (const a of this.actions) {
			if (!a.isKey()) continue;
			const s = await a.getSettings();
			await a.setState(enki.connecte && s.profile && enki.etat?.profile === s.profile ? 1 : 0);
			await a.setTitle(enki.connecte ? court(s.profile ?? "") : "Enki ?");
		}
	}
}
