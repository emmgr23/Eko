/** Enregistreurs du profil de la fenêtre : nouveau fichier, et pause. */
import { action, type KeyDownEvent, SingletonAction, type WillAppearEvent } from "@elgato/streamdeck";
import { suivre } from "./commun";
import { enki } from "../enki";

@action({ UUID: "com.emm.enki.record-split" })
export class NouveauFichier extends SingletonAction {
	override async onKeyDown(ev: KeyDownEvent) {
		try {
			const n = await enki.demander<number>("recorders.split");
			await (n > 0 ? ev.action.showOk() : ev.action.showAlert());
		} catch { await ev.action.showAlert(); }
	}
}

@action({ UUID: "com.emm.enki.record-pause" })
export class PauseEnregistrement extends SingletonAction {
	/** L'état vient d'Enki (événement recorders.state) : la touche suit aussi une pause décidée ailleurs. */
	constructor() { super(); suivre(this, ["recorders.state"]); }

	override async onWillAppear(_: WillAppearEvent) { await this.rafraichir(); }

	override async onKeyDown(ev: KeyDownEvent) {
		try {
			const n = await enki.demander<number>("recorders.pause", { paused: enki.enregistreurs.paused === 0 });
			if (n === 0) await ev.action.showAlert();
		} catch { await ev.action.showAlert(); }
	}

	async rafraichir() {
		const enPause = enki.connecte && enki.enregistreurs.paused > 0;
		for (const a of this.actions) if (a.isKey()) await a.setState(enPause ? 1 : 0);
	}
}
