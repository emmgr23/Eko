/** Vumètre vivant sur la touche ; un appui démarre ou arrête le profil. */
import { action, type KeyDownEvent, SingletonAction, type WillAppearEvent } from "@elgato/streamdeck";
import { enki } from "../enki";
import { PLANCHER_DB, vumetre } from "../images";
import { suivre } from "./commun";

@action({ UUID: "com.emm.enki.meter" })
export class Vumetre extends SingletonAction {
	constructor() { super(); suivre(this, ["levels", "session.state"]); }

	override async onWillAppear(_: WillAppearEvent) { await this.rafraichir(); }

	override async onKeyDown(ev: KeyDownEvent) {
		try { await enki.demander("session.toggle"); } catch { await ev.action.showAlert(); }
	}

	async rafraichir() {
		const enMarche = enki.connecte && enki.enMarche();
		const g = enMarche ? enki.niveaux.left : PLANCHER_DB, d = enMarche ? enki.niveaux.right : PLANCHER_DB;
		const texte = !enki.connecte ? "Enki ?" : enMarche ? `${Math.round(Math.max(g, d))} dB` : "Off";
		const image = vumetre(g, d, texte, !enki.connecte);
		for (const a of this.actions) if (a.isKey()) await a.setImage(image);
	}
}
