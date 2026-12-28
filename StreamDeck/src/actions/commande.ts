/**
 * N'importe quelle commande d'Enki, avec ses paramètres en JSON : tout ce
 * qu'Enki saura faire demain (y compris les commandes des plugins,
 * « plugin.<id>.<nom> ») est déjà utilisable d'une touche.
 */
import { action, type KeyDownEvent, type SendToPluginEvent, SingletonAction } from "@elgato/streamdeck";
import { enki, type JSONObject, type JSONValue } from "../enki";
import { repondreSource } from "./commun";

type Reglages = { command?: string; params?: string };

@action({ UUID: "com.emm.enki.command" })
export class CommandeEnki extends SingletonAction<Reglages> {
	override async onSendToPlugin(ev: SendToPluginEvent<JSONValue, Reglages>) { await repondreSource(ev as never); }

	override async onKeyDown(ev: KeyDownEvent<Reglages>) {
		const s = ev.payload.settings;
		if (!s.command) return void (await ev.action.showAlert());
		let params: JSONObject = {};
		try {
			const p = s.params?.trim() ? JSON.parse(s.params) : {};
			if (p && typeof p === "object" && !Array.isArray(p)) params = p;
		} catch { return void (await ev.action.showAlert()); }
		try {
			await enki.demander(s.command, params);
			if (ev.action.isKey()) await ev.action.showOk();
		} catch { await ev.action.showAlert(); }
	}
}
