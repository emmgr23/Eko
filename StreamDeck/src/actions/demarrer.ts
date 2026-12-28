/** Démarrer / Arrêter : le profil de la fenêtre, ou un profil choisi. */
import { action, type DidReceiveSettingsEvent, type SendToPluginEvent, type KeyDownEvent, SingletonAction, type WillAppearEvent } from "@elgato/streamdeck";
import { enki, type JSONObject, type JSONValue } from "../enki";
import { court, repondreSource, suivre } from "./commun";

type Reglages = { profile?: string };

@action({ UUID: "com.emm.enki.toggle" })
export class Demarrer extends SingletonAction<Reglages> {
	constructor() { super(); suivre(this, ["session.state"]); }

	override async onWillAppear(_: WillAppearEvent<Reglages>) { await this.rafraichir(); }
	override async onDidReceiveSettings(_: DidReceiveSettingsEvent<Reglages>) { await this.rafraichir(); }
	override async onSendToPlugin(ev: SendToPluginEvent<JSONValue, Reglages>) { await repondreSource(ev as never); }

	override async onKeyDown(ev: KeyDownEvent<Reglages>) {
		const profil = ev.payload.settings.profile || undefined;
		const p: JSONObject = profil ? { profile: profil } : {};
		try {
			await enki.demander(enki.enMarche(profil) ? "session.stop" : "session.start", p);
		} catch {
			await ev.action.showAlert();
		}
	}

	async rafraichir() {
		for (const a of this.actions) {
			if (!a.isKey()) continue;
			const s = await a.getSettings();
			const profil = s.profile || enki.etat?.profile || "";
			await a.setState(enki.connecte && enki.enMarche(s.profile || undefined) ? 1 : 0);
			await a.setTitle(enki.connecte ? court(profil) : "Enki ?");
		}
	}
}
