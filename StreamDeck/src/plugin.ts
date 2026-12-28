/**
 * Plugin Stream Deck d'Enki : il se connecte à l'interface de pilotage
 * d'Enki (ws://127.0.0.1:4470) et à la Stream Deck.
 */
import streamDeck from "@elgato/streamdeck";
import { enki } from "./enki";
import { CommandeEnki } from "./actions/commande";
import { Demarrer } from "./actions/demarrer";
import { NouveauFichier, PauseEnregistrement } from "./actions/enregistrement";
import { Molette } from "./actions/molette";
import { OuvrirProfil } from "./actions/profil";
import { ReglageBloc } from "./actions/reglage";
import { Scene } from "./actions/scene";
import { Vumetre } from "./actions/vumetre";

streamDeck.logger.setLevel("info");

for (const a of [new Demarrer(), new OuvrirProfil(), new NouveauFichier(), new PauseEnregistrement(),
	new Vumetre(), new ReglageBloc(), new CommandeEnki(), new Molette(), new Scene()]) {
	streamDeck.actions.registerAction(a);
}

enki.on("connecte", () => streamDeck.logger.info(`Enki connecté (protocole v${enki.version})`));
enki.on("deconnecte", () => streamDeck.logger.info("Enki déconnecté, nouvelle tentative toutes les 2 s"));
enki.demarrer();

streamDeck.connect();
