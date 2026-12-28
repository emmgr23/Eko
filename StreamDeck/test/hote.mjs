// Essai de bout en bout du plugin, sans Stream Deck ni Enki réels :
// un faux Enki (protocole v1 de PILOTAGE.md) et un faux logiciel Stream
// Deck (protocole WebSocket d'Elgato) ; le vrai plugin compilé entre les deux.
import { spawn } from "node:child_process";
import { WebSocketServer } from "ws";

const PORT_ENKI = 14470, PORT_SD = 14480;
const attendre = (ms) => new Promise((r) => setTimeout(r, ms));
const resultats = [];
const verifier = (nom, ok, detail = "") => { resultats.push({ nom, ok }); console.log(`${ok ? "OK   " : "FAUX "} ${nom}${detail ? ` : ${detail}` : ""}`); };

// ---------- Faux Enki ----------
const enki = {
	profils: ["Main", "Film"], fenetre: "Main", enMarche: false,
	blocs: { Volume: { gainDB: -6, muet: false }, Micro: { gainDB: 0, muet: false } },
	recues: [], enPause: false, sceneActive: 0,
};
let changerAilleurs;
let serveurEnki;
function lancerEnki() {
	serveurEnki = new WebSocketServer({ port: PORT_ENKI, host: "127.0.0.1" });
	serveurEnki.on("connection", (ws) => {
		const abos = new Set();
		const etat = () => ({ profile: enki.fenetre, running: enki.enMarche, starting: false, background: [] });
		const pousser = (event, data) => { if ([...abos].some((m) => m === "*" || m === event || (m.endsWith("*") && event.startsWith(m.slice(0, -1))))) ws.send(JSON.stringify({ op: "event", event, data })); };
		changerAilleurs = (bloc, cle, v) => { enki.blocs[bloc][cle] = v; pousser("blocks.changed", { blocks: [{ id: bloc, name: bloc, type: "volume", inputs: [], output: "sound", settings: enki.blocs[bloc] }] }); };
		ws.send(JSON.stringify({ op: "hello", api: "enki", version: 1, app: "1.0", commands: 17 }));
		const niveaux = setInterval(() => { if (enki.enMarche) pousser("levels", { left: -12.4, right: -3.1 }); }, 100);
		ws.on("close", () => clearInterval(niveaux));
		ws.on("message", (d) => {
			const m = JSON.parse(String(d));
			if (m.op !== "request") return;
			enki.recues.push(m);
			const p = m.params ?? {};
			const rep = (result) => ws.send(JSON.stringify({ op: "response", id: m.id, ok: true, result }));
			const err = (code) => ws.send(JSON.stringify({ op: "response", id: m.id, ok: false, error: { code, message: code } }));
			switch (m.command) {
				case "events.subscribe": p.events.forEach((e) => abos.add(e)); rep([...abos]); pousser("session.state", etat()); pousser("recorders.state", { active: 1, paused: enki.enPause ? 1 : 0 }); pousser("profiles.changed", enki.profils.map((n) => ({ name: n, window: n === enki.fenetre, running: false }))); break;
				case "session.start": enki.enMarche = true; rep(etat()); pousser("session.state", etat()); break;
				case "session.stop": enki.enMarche = false; rep(etat()); pousser("session.state", etat()); break;
				case "session.toggle": enki.enMarche = !enki.enMarche; rep(etat()); pousser("session.state", etat()); break;
				case "profiles.list": rep(enki.profils.map((n) => ({ name: n, window: n === enki.fenetre, running: false }))); break;
				case "profiles.open": enki.fenetre = p.name; rep(etat()); pousser("session.state", etat()); break;
				case "blocks.list": rep(Object.keys(enki.blocs).map((n) => ({ id: n, name: n, type: "volume", inputs: ["sound"], output: "sound" }))); break;
				case "blocks.settings": enki.blocs[p.block] ? rep(enki.blocs[p.block]) : err("not_found"); break;
				case "blocks.set": if (!enki.blocs[p.block]) return err("not_found"); enki.blocs[p.block][p.key] = p.value; rep(p.value); pousser("blocks.changed", { blocks: [{ id: p.block, name: p.block, type: "volume", inputs: [], output: "sound", settings: enki.blocs[p.block] }] }); break;
				case "recorders.split": rep(1); break;
				case "recorders.pause": enki.enPause = p.paused ?? !enki.enPause; rep(1); pousser("recorders.state", { active: 1, paused: enki.enPause ? 1 : 0 }); break;
				case "api.describe": rep({ version: 1, commands: [{ name: "session.toggle" }, { name: "plugin.demo.go" }, { name: "api.echo" }], events: [], media: [] }); break;
				case "plugin.demo.go": rep(p); break;
				case "scenes.list": rep([1, 2, 3, 4, 5, 6].map((k) => ({ scene: k, name: k <= 2 ? ["Début", "Jeu"][k - 1] : null, connected: k <= 2, onAir: enki.sceneActive === k - 1 }))); break;
				case "scenes.select": enki.sceneActive = p.scene - 1; rep({ scene: p.scene, onAir: true }); break;
				case "scenes.thumbnail": rep({ scene: p.scene, onAir: enki.sceneActive === p.scene - 1, live: true, image: `data:image/jpeg;base64,SCENE${p.scene}${enki.sceneActive === p.scene - 1 ? "ROUGE" : ""}` }); break;
				default: err("unknown_command");
			}
		});
	});
}

// ---------- Faux Stream Deck ----------
const envois = [];   // tout ce que le plugin envoie
let sd;
const reglages = {
	k1: { action: "com.emm.enki.toggle", controller: "Keypad", settings: {} },
	k2: { action: "com.emm.enki.profile", controller: "Keypad", settings: { profile: "Film" } },
	k3: { action: "com.emm.enki.meter", controller: "Keypad", settings: {} },
	k4: { action: "com.emm.enki.setting", controller: "Keypad", settings: { block: "Volume", key: "muet", mode: "toggle" } },
	k5: { action: "com.emm.enki.record-split", controller: "Keypad", settings: {} },
	k7: { action: "com.emm.enki.record-pause", controller: "Keypad", settings: {} },
	k8: { action: "com.emm.enki.scene", controller: "Keypad", settings: { switcher: "Sélecteur de scènes", scene: "2" } },
	k6: { action: "com.emm.enki.command", controller: "Keypad", settings: { command: "plugin.demo.go", params: "{\"x\": 2}" } },
	d1: { action: "com.emm.enki.dial", controller: "Encoder", settings: {} },
};
const serveurSD = new WebSocketServer({ port: PORT_SD, host: "127.0.0.1" });
const enregistre = new Promise((ok) => serveurSD.on("connection", (ws) => {
	sd = ws;
	ws.on("message", (d) => {
		const m = JSON.parse(String(d));
		if (m.event === "registerPlugin") return ok();
		envois.push(m);
		if (m.event === "getSettings") ws.send(JSON.stringify({ event: "didReceiveSettings", action: reglages[m.context].action, context: m.context, device: "D", payload: { controller: reglages[m.context].controller, settings: reglages[m.context].settings, isInMultiAction: false, coordinates: { column: 0, row: 0 } } }));
	});
}));
const envoyerSD = (event, ctx, payload = {}) => sd.send(JSON.stringify({ event, action: reglages[ctx].action, context: ctx, device: "D",
	payload: { controller: reglages[ctx].controller, coordinates: { column: 0, row: 0 }, isInMultiAction: false, settings: reglages[ctx].settings, state: 0, ...payload } }));
const derniers = (ctx, event) => envois.filter((m) => m.context === ctx && m.event === event);
const dernier = (ctx, event) => derniers(ctx, event).at(-1);

// ---------- Déroulé ----------
lancerEnki();
const info = { application: { font: "", language: "fr", platform: "mac", platformVersion: "26.0", version: "7.1.0.0" }, plugin: { uuid: "com.emm.enki", version: "1.0.0.0" },
	devicePixelRatio: 2, colors: { buttonPressedBackgroundColor: "#303030FF", buttonPressedBorderColor: "#646464FF", buttonPressedTextColor: "#969696FF", disabledColor: "#F7821B59", highlightColor: "#F7821BFF", mouseDownColor: "#CF6304FF" },
	devices: [{ id: "D", name: "Stream Deck +", size: { columns: 4, rows: 2 }, type: 7 }] };
const plugin = spawn("node", ["bin/plugin.js", "-port", String(PORT_SD), "-pluginUUID", "PLUGIN", "-registerEvent", "registerPlugin", "-info", JSON.stringify(info)],
	{ cwd: "com.emm.enki.sdPlugin", env: { ...process.env, ENKI_PORT: String(PORT_ENKI) }, stdio: ["ignore", "pipe", "pipe"] });
let journal = "";
plugin.stdout.on("data", (d) => (journal += d)); plugin.stderr.on("data", (d) => (journal += d));

try {
	await Promise.race([enregistre, attendre(5000).then(() => { throw new Error("le plugin ne s'est pas enregistré"); })]);
	verifier("Le plugin s'enregistre auprès de la Stream Deck", true);
	await attendre(400);
	verifier("Le plugin se connecte à Enki et s'abonne", enki.recues.some((m) => m.command === "events.subscribe"));
	for (const ctx of Object.keys(reglages)) envoyerSD("willAppear", ctx);
	await attendre(400);

	verifier("Démarrer / Arrêter : titre du profil de la fenêtre, état arrêté", dernier("k1", "setTitle")?.payload.title === "Main" && dernier("k1", "setState")?.payload.state === 0,
		JSON.stringify(dernier("k1", "setTitle")?.payload));
	envoyerSD("keyDown", "k1");
	await attendre(300);
	verifier("Appui : session.start envoyé, touche rouge (état 1)", enki.enMarche && dernier("k1", "setState")?.payload.state === 1);

	await attendre(300);
	const image = dernier("k3", "setImage")?.payload.image ?? "";
	const svg = decodeURIComponent(image.replace(/^data:image\/svg\+xml;charset=utf8,/, ""));
	verifier("Vumètre : image vivante pendant la session (niveau le plus fort affiché)", svg.includes("-3 dB") && svg.includes("#FF453A"), `${derniers("k3", "setImage").length} images`);

	verifier("Ouvrir un profil : éteinte tant que Film n'est pas dans la fenêtre", dernier("k2", "setState")?.payload.state === 0 && dernier("k2", "setTitle")?.payload.title === "Film");
	envoyerSD("keyDown", "k2");
	await attendre(300);
	verifier("Appui : profiles.open Film, touche allumée", enki.fenetre === "Film" && dernier("k2", "setState")?.payload.state === 1);
	enki.fenetre = "Main";

	envoyerSD("keyDown", "k4");
	await attendre(300);
	verifier("Réglage d'un bloc : sourdine du Volume basculée, touche allumée", enki.blocs.Volume.muet === true && dernier("k4", "setState")?.payload.state === 1);

	envoyerSD("keyDown", "k5");
	await attendre(300);
	verifier("Nouveau fichier : recorders.split puis coche verte", !!dernier("k5", "showOk"));

	envoyerSD("keyDown", "k6");
	await attendre(300);
	const cmd = enki.recues.find((m) => m.command === "plugin.demo.go");
	verifier("Commande Enki : commande de plugin avec ses paramètres JSON", cmd?.params?.x === 2 && !!dernier("k6", "showOk"));

	verifier("Scène : aperçu de la scène 2 et son nom, pas à l'antenne", dernier("k8", "setImage")?.payload.image === "data:image/jpeg;base64,SCENE2" && dernier("k8", "setTitle")?.payload.title === "Jeu");
	envoyerSD("keyDown", "k8");
	await attendre(300);
	verifier("Scène : appui, scenes.select 2, touche encadrée de rouge", enki.sceneActive === 1 && dernier("k8", "setImage")?.payload.image === "data:image/jpeg;base64,SCENE2ROUGE");
	enki.sceneActive = 0;
	await attendre(1200);
	verifier("Scène : changée ailleurs, la touche suit en 1 s", dernier("k8", "setImage")?.payload.image === "data:image/jpeg;base64,SCENE2");

	enki.blocs.Volume.muet = false;
	envoyerSD("didReceiveSettings", "d1");
	await attendre(300);
	envoyerSD("dialRotate", "d1", { ticks: 3, pressed: false });
	await attendre(300);
	verifier("Molette : 3 crans, gain de -6 à -3 dB, écran à jour", enki.blocs.Volume.gainDB === -3 && dernier("d1", "setFeedback")?.payload.value === "-3 dB",
		JSON.stringify(dernier("d1", "setFeedback")?.payload));
	envoyerSD("dialRotate", "d1", { ticks: 100, pressed: false });
	await attendre(300);
	verifier("Molette : bornée à +12 dB", enki.blocs.Volume.gainDB === 12 && dernier("d1", "setFeedback")?.payload.indicator.value === 100);
	envoyerSD("dialDown", "d1");
	await attendre(300);
	verifier("Molette : appui = sourdine, écran « Muted »", enki.blocs.Volume.muet === true && dernier("d1", "setFeedback")?.payload.value === "Muted");

	// Réglages changés dans Enki lui-même : la touche et la molette suivent.
	changerAilleurs("Volume", "muet", false);
	await attendre(300);
	verifier("Sourdine retirée dans Enki : la touche Réglage s'éteint seule", dernier("k4", "setState")?.payload.state === 0);
	changerAilleurs("Volume", "gainDB", -20);
	await attendre(300);
	verifier("Gain changé dans Enki : l'écran de la molette suit", dernier("d1", "setFeedback")?.payload.value === "-20 dB", JSON.stringify(dernier("d1", "setFeedback")?.payload));
	envoyerSD("keyDown", "k7");
	await attendre(300);
	verifier("Pause : l'état vient d'Enki, touche orange", enki.enPause === true && dernier("k7", "setState")?.payload.state === 1);
	envoyerSD("keyDown", "k7");
	await attendre(300);
	verifier("Pause : reprise, touche éteinte", enki.enPause === false && dernier("k7", "setState")?.payload.state === 0);

	envoyerSD("propertyInspectorDidAppear", "k2");
	await attendre(100);
	sd.send(JSON.stringify({ event: "sendToPlugin", action: reglages.k2.action, context: "k2", payload: { event: "datasource", source: "profiles" } }));
	await attendre(300);
	const liste = dernier("k2", "sendToPropertyInspector")?.payload;
	verifier("Inspecteur : la liste des profils vient d'Enki", liste?.online === true && liste?.items?.length === 2);

	// Enki quitté puis relancé.
	for (const c of serveurEnki.clients) c.terminate();
	serveurEnki.close();
	await attendre(400);
	verifier("Enki quitté : la touche dit « Enki ? »", dernier("k1", "setTitle")?.payload.title === "Enki ?");
	envoyerSD("keyDown", "k1");
	await attendre(200);
	verifier("Appui sans Enki : avertissement sur la touche", !!dernier("k1", "showAlert"));
	enki.enMarche = false;
	const t0 = Date.now();
	lancerEnki();
	while (Date.now() - t0 < 4000 && dernier("k1", "setTitle")?.payload.title !== "Main") await attendre(50);
	verifier("Enki relancé : reconnexion seule", dernier("k1", "setTitle")?.payload.title === "Main", `${Date.now() - t0} ms`);
} catch (e) {
	verifier(`Déroulé interrompu : ${e.message}`, false);
} finally {
	plugin.kill();
	serveurEnki.close(); serveurSD.close();
	const faux = resultats.filter((r) => !r.ok).length;
	console.log(`\n${resultats.length - faux} sur ${resultats.length} réussis`);
	if (faux) console.log(journal.slice(-3000));
	process.exit(faux ? 1 : 0);
}
