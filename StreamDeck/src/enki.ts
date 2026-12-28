/**
 * Client de l'interface de pilotage d'Enki (PILOTAGE.md, protocole v1).
 * Une seule connexion pour tout le plugin : elle se rouvre seule quand
 * Enki est quitté puis relancé, et retrouve ses abonnements.
 */
import { EventEmitter } from "node:events";
import WebSocket from "ws";

export type JSONValue = null | boolean | number | string | JSONValue[] | { [k: string]: JSONValue };
export type JSONObject = { [k: string]: JSONValue };

export type EtatSession = { profile: string; running: boolean; starting: boolean; background: string[] };
export type Profil = { name: string; window: boolean; running: boolean };
export type Bloc = { id: string; name: string; type: string; inputs: string[]; output: string | null };
export type Niveaux = { left: number; right: number };
export type EtatEnregistreurs = { active: number; paused: number };
export type BlocChange = Bloc & { settings: JSONObject };

export class ErreurEnki extends Error {
	constructor(readonly code: string, message: string) { super(message); }
}

/** Port de l'interface de pilotage (ServeurPilotage.port côté Enki). */
export const PORT_ENKI = Number(process.env.ENKI_PORT ?? 4470);
/** 2 s entre deux tentatives : Enki relancé est retrouvé vite, sans charger le Mac. */
const ATTENTE_RECONNEXION_MS = 2000;
/** 3 s pour une réponse : Enki répond en 1 à 2 ms (mesuré le 29/10), au-delà il est bloqué. */
const DELAI_REPONSE_MS = 3000;
/** Événements suivis par le plugin, tous demandés à chaque connexion. */
const ABONNEMENTS = ["session.state", "profiles.changed", "levels", "blocks.changed", "recorders.state"];

export class Enki extends EventEmitter {
	private ws?: WebSocket;
	private suivant = 1;
	private attentes = new Map<number, { ok: (v: JSONValue) => void; ko: (e: Error) => void; minuteur: NodeJS.Timeout }>();
	private relance?: NodeJS.Timeout;
	private arrete = false;

	connecte = false;
	version = 0;
	etat?: EtatSession;
	profils: Profil[] = [];
	niveaux: Niveaux = { left: -120, right: -120 };
	enregistreurs: EtatEnregistreurs = { active: 0, paused: 0 };

	demarrer(): void {
		this.arrete = false;
		this.ouvrir();
	}

	arreter(): void {
		this.arrete = true;
		clearTimeout(this.relance);
		this.ws?.close();
	}

	private ouvrir(): void {
		if (this.arrete) return;
		const ws = new WebSocket(`ws://127.0.0.1:${PORT_ENKI}`);
		this.ws = ws;
		ws.on("message", (d) => this.recevoir(String(d)));
		ws.on("close", () => this.perdu());
		ws.on("error", () => { /* « close » suit toujours : la relance s'y fait. */ });
	}

	private perdu(): void {
		const avant = this.connecte;
		this.connecte = false;
		for (const [, a] of this.attentes) { clearTimeout(a.minuteur); a.ko(new ErreurEnki("offline", "Enki is not running.")); }
		this.attentes.clear();
		if (avant) this.emit("deconnecte");
		if (!this.arrete) this.relance = setTimeout(() => this.ouvrir(), ATTENTE_RECONNEXION_MS);
	}

	private recevoir(texte: string): void {
		let m: JSONObject;
		try { m = JSON.parse(texte); } catch { return; }
		switch (m.op) {
			case "hello":
				this.connecte = true;
				this.version = Number(m.version ?? 0);
				this.emit("connecte");
				this.demander("events.subscribe", { events: ABONNEMENTS }).catch(() => undefined);
				break;
			case "response": {
				const a = this.attentes.get(Number(m.id));
				if (!a) return;
				this.attentes.delete(Number(m.id));
				clearTimeout(a.minuteur);
				if (m.ok) a.ok(m.result ?? null);
				else {
					const e = (m.error ?? {}) as JSONObject;
					a.ko(new ErreurEnki(String(e.code ?? "error"), String(e.message ?? "Error")));
				}
				break;
			}
			case "event":
				this.evenement(String(m.event), m.data ?? null);
				break;
			// Autre sorte de message (version plus récente d'Enki) : ignorée.
		}
	}

	private evenement(nom: string, d: JSONValue): void {
		if (nom === "session.state") this.etat = d as unknown as EtatSession;
		else if (nom === "profiles.changed") this.profils = d as unknown as Profil[];
		else if (nom === "levels") this.niveaux = d as unknown as Niveaux;
		else if (nom === "recorders.state") this.enregistreurs = d as unknown as EtatEnregistreurs;
		this.emit(nom, d);
		this.emit("evenement", nom, d);
	}

	/** Envoie une commande ; rejetée si Enki est absent ou refuse. */
	demander<T = JSONValue>(commande: string, params: JSONObject = {}): Promise<T> {
		const ws = this.ws;
		if (!this.connecte || !ws || ws.readyState !== WebSocket.OPEN) {
			return Promise.reject(new ErreurEnki("offline", "Enki is not running."));
		}
		const id = this.suivant++;
		return new Promise<T>((ok, ko) => {
			const minuteur = setTimeout(() => {
				this.attentes.delete(id);
				ko(new ErreurEnki("timeout", `No answer from Enki to “${commande}”.`));
			}, DELAI_REPONSE_MS);
			this.attentes.set(id, { ok: ok as (v: JSONValue) => void, ko, minuteur });
			ws.send(JSON.stringify({ op: "request", id, command: commande, params }));
		});
	}

	/** En marche ? Le profil de la fenêtre, ou un autre en arrière-plan. */
	enMarche(profil?: string): boolean {
		const e = this.etat;
		if (!e) return false;
		if (!profil || profil === e.profile) return e.running;
		return e.background.includes(profil);
	}
}

export const enki = new Enki();
