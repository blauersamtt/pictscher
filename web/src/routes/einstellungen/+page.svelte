<script lang="ts">
	import { get, loeschen, patch, post, put } from '../../lib/api';
	import Dialog from '../../lib/Dialog.svelte';
	import KiEinstellungen from '../../lib/KiEinstellungen.svelte';
	import { tvAnsichtAnwenden, tvWahl, type TvWahl } from '../../lib/raumnavigation';
	import { anzahl, bytes, zeitpunkt } from '../../lib/format';
	import Symbol from '../../lib/Symbol.svelte';
	import { bereicheLaden, fehlerMelden, melden, zustand } from '../../lib/zustand.svelte';

	interface Person {
		id: string;
		benutzername: string;
		anzeigename: string;
		ist_admin: boolean;
		erstellt_am: string;
		deaktiviert_am: string | null;
		zuletzt_aktiv: string | null;
	}
	interface Bibliothek {
		id: string;
		name: string;
		pfad: string;
		art: 'eigen' | 'familie' | 'extern';
		nur_lesen: boolean;
		zuletzt_gescannt_am: string | null;
		besitzer: string | null;
		medien: number | string;
	}
	interface Status {
		version: string;
		update: { version: string; url: string } | null;
		medien: number;
		bytes: number;
		arbeit: Record<string, { offen: number; laeuft: number; fehler: number }>;
	}

	const istAdmin = $derived(zustand.benutzer?.istAdmin ?? false);
	let tv = $state<TvWahl>(tvWahl());

	let status = $state<Status | null>(null);
	let personen: Person[] = $state([]);
	let bibliotheken: Bibliothek[] = $state([]);
	let heimnetz = $state('');
	let tailscale = $state('');

	async function laden() {
		try {
			const [s, a] = await Promise.all([get<Status>('/status'), get<{ heimnetz: string | null; tailscale: string | null }>('/adressen')]);
			status = s;
			heimnetz = a.heimnetz ?? '';
			tailscale = a.tailscale ?? '';
			if (zustand.benutzer?.istAdmin) {
				const [p, b] = await Promise.all([get<{ benutzer: Person[] }>('/benutzer'), get<{ bibliotheken: Bibliothek[] }>('/bibliotheken')]);
				personen = p.benutzer;
				bibliotheken = b.bibliotheken;
			}
		} catch (f) {
			fehlerMelden(f);
		}
	}
	laden();

	// Solange im Hintergrund gearbeitet wird, den Stand nachführen
	const arbeitOffen = $derived(status ? Object.values(status.arbeit).reduce((s, a) => s + a.offen + a.laeuft, 0) : 0);
	$effect(() => {
		if (!arbeitOffen) return;
		const t = setInterval(async () => {
			try {
				status = await get<Status>('/status');
			} catch {
				/* nächstes Mal */
			}
		}, 3000);
		return () => clearInterval(t);
	});

	// ── Arbeitstempo im Hintergrund ──
	type Tempo = 'sanft' | 'normal' | 'voll';
	interface Arbeitstempo {
		tempo: Tempo;
		videoHardware: 'aktiv' | 'aus' | 'nicht gefunden' | 'gestört';
	}
	let arbeitstempo = $state<Arbeitstempo | null>(null);
	$effect(() => {
		if (istAdmin) get<Arbeitstempo>('/arbeitstempo').then((t) => (arbeitstempo = t), fehlerMelden);
	});
	async function tempoWaehlen(t: Tempo) {
		try {
			arbeitstempo = await put<Arbeitstempo>('/arbeitstempo', { tempo: t });
			melden('Arbeitstempo gespeichert.');
		} catch (f) {
			fehlerMelden(f);
		}
	}
	const TEMPI: { wert: Tempo; titel: string; text: string }[] = [
		{ wert: 'sanft', titel: 'Sanft (empfohlen)', text: 'Tagsüber gemächlich mit Pausen, damit das NAS kühl und leise bleibt. Nachts von 1 bis 7 Uhr zügiger.' },
		{ wert: 'normal', titel: 'Normal', text: 'Tagsüber mit kurzen Pausen, nachts ohne.' },
		{ wert: 'voll', titel: 'Volle Leistung', text: 'Ohne Pausen. Für das erste Einlesen, wenn Wärme und Lüfter egal sind.' }
	];
	const HARDWARE: Record<Arbeitstempo['videoHardware'], string> = {
		aktiv: 'Videos werden mit der Grafikeinheit umgewandelt (spart viel Rechenleistung).',
		aus: 'Videos werden mit dem Prozessor umgewandelt (abgeschaltet mit PZ_VIDEO_HARDWARE=aus).',
		'nicht gefunden': 'Videos werden mit dem Prozessor umgewandelt. Tipp: Gerät /dev/dri an den Container geben, dann übernimmt die Grafikeinheit (siehe Anleitung).',
		gestört: 'Die Grafikeinheit hat mehrmals versagt, Videos laufen über den Prozessor. Rechte von /dev/dri prüfen.'
	};

	const ARBEIT: Record<string, string> = { vorschau: 'Vorschaubilder', video: 'Videos umwandeln', abgleich: 'Änderungen übernehmen', vollscan: 'Ordner durchsuchen' };

	// ── Passwort ──
	let pwAlt = $state('');
	let pwNeu = $state('');
	let pwNeu2 = $state('');
	async function passwortAendern(e: SubmitEvent) {
		e.preventDefault();
		if (pwNeu.length < 8) return melden('Das neue Passwort braucht mindestens 8 Zeichen.', 'fehler');
		if (pwNeu !== pwNeu2) return melden('Die beiden neuen Passwörter sind nicht gleich.', 'fehler');
		try {
			await post('/ich/passwort', { alt: pwAlt, neu: pwNeu });
			pwAlt = pwNeu = pwNeu2 = '';
			melden('Passwort geändert. Andere Geräte sind jetzt abgemeldet.');
		} catch (f) {
			fehlerMelden(f);
		}
	}

	// ── Adressen ──
	async function adressenSpeichern(e: SubmitEvent) {
		e.preventDefault();
		try {
			await put('/adressen', { heimnetz: heimnetz.trim() || null, tailscale: tailscale.trim() || null });
			melden('Adressen gespeichert.');
		} catch (f) {
			fehlerMelden(f);
		}
	}

	// ── Personen ──
	let personOffen = $state(false);
	let neuName = $state('');
	let neuBenutzer = $state('');
	let neuBenutzerAngepasst = $state(false);
	let neuPasswort = $state('');
	let neuAdmin = $state(false);
	$effect(() => {
		if (!neuBenutzerAngepasst)
			neuBenutzer = neuName
				.toLowerCase()
				.normalize('NFD')
				.replace(/[̀-ͯ]/g, '')
				.replace(/[^a-z0-9._-]+/g, '')
				.slice(0, 32);
	});

	async function personAnlegen(e: SubmitEvent) {
		e.preventDefault();
		try {
			await post('/benutzer', { anzeigename: neuName.trim(), benutzername: neuBenutzer, passwort: neuPasswort, istAdmin: neuAdmin });
			melden(`${neuName} kann sich jetzt als „${neuBenutzer}“ anmelden.`);
			personOffen = false;
			neuName = neuBenutzer = neuPasswort = '';
			neuAdmin = neuBenutzerAngepasst = false;
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	let pwPerson = $state<Person | null>(null);
	let pwPersonOffen = $state(false);
	let pwPersonNeu = $state('');
	async function personPasswort(e: SubmitEvent) {
		e.preventDefault();
		if (!pwPerson) return;
		try {
			await patch(`/benutzer/${pwPerson.id}`, { passwort: pwPersonNeu });
			melden(`Neues Passwort für ${pwPerson.anzeigename} gesetzt.`);
			pwPersonOffen = false;
			pwPersonNeu = '';
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function personAendern(p: Person, werte: { istAdmin?: boolean; deaktiviert?: boolean }) {
		try {
			await patch(`/benutzer/${p.id}`, werte);
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	// ── Eingebundene Ordner ──
	let bibOffen = $state(false);
	let bibName = $state('');
	let bibPfad = $state('/extern/');
	let bibNurLesen = $state(true);
	async function bibliothekEinbinden(e: SubmitEvent) {
		e.preventDefault();
		try {
			await post('/bibliotheken', { name: bibName.trim(), pfad: bibPfad.trim(), nurLesen: bibNurLesen });
			melden(`„${bibName}“ ist eingebunden. Die Fotos werden jetzt eingelesen.`);
			bibOffen = false;
			bibName = '';
			bibPfad = '/extern/';
			bibNurLesen = true;
			await laden();
			await bereicheLaden();
		} catch (f) {
			fehlerMelden(f);
		}
	}
	async function scannen(b: Bibliothek) {
		try {
			await post(`/bibliotheken/${b.id}/scannen`);
			melden(`„${b.name}“ wird neu durchsucht.`);
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
	}
	async function entfernen(b: Bibliothek) {
		if (!confirm(`„${b.name}“ aus Pictscher entfernen? Die Dateien auf dem NAS bleiben unangetastet.`)) return;
		try {
			await loeschen(`/bibliotheken/${b.id}`);
			await laden();
			await bereicheLaden();
		} catch (f) {
			fehlerMelden(f);
		}
	}
</script>

<svelte:head><title>Einstellungen · pictscher</title></svelte:head>

<main>
	<h1>Einstellungen</h1>

	<section class="panel">
		<h2>Mein Konto</h2>
		<p class="leise">
			Angemeldet als <b>{zustand.benutzer?.anzeigename}</b> <span class="mono">({zustand.benutzer?.benutzername})</span>{istAdmin ? ' · Admin' : ''}
		</p>
		<form class="raster" onsubmit={passwortAendern}>
			<label class="feld"><span>Aktuelles Passwort</span><input class="eingabe" type="password" bind:value={pwAlt} required autocomplete="current-password" /></label>
			<label class="feld"><span>Neues Passwort</span><input class="eingabe" type="password" bind:value={pwNeu} required autocomplete="new-password" /></label>
			<label class="feld"><span>Neues Passwort wiederholen</span><input class="eingabe" type="password" bind:value={pwNeu2} required autocomplete="new-password" /></label>
			<div><button class="knopf haupt">Passwort ändern</button></div>
		</form>
	</section>

	<section class="panel">
		<h2>Anzeige</h2>
		<label class="feld">
			<span>Fernseher-Ansicht</span>
			<select class="eingabe" bind:value={tv} onchange={() => tvAnsichtAnwenden(tv)}>
				<option value="auto">Automatisch (auf Smart-TVs an)</option>
				<option value="an">An: grosse Schrift, Bedienung mit Fernbedienung</option>
				<option value="aus">Aus</option>
			</select>
			<small>Gilt nur für dieses Gerät. Tipp für Fernseher und Beamer: Diashow mit der Taste S oder dem Knopf „Diashow“.</small>
		</label>
	</section>

	{#if istAdmin}
		<section class="panel">
			<div class="kopf">
				<h2>Personen</h2>
				<button class="knopf" onclick={() => (personOffen = true)}><Symbol name="plus" groesse={18} />Person hinzufügen</button>
			</div>
			<p class="leise">Jede Person bekommt einen eigenen privaten Ordner und sieht den Familien-Ordner. Weitere Freigaben legst du direkt beim Ordner fest.</p>
			<div class="rollbar">
				<table class="liste">
					<thead><tr><th>Name</th><th>Benutzername</th><th>Zuletzt aktiv</th><th>Rolle</th><th></th></tr></thead>
					<tbody>
						{#each personen as p (p.id)}
							<tr class:gesperrt={p.deaktiviert_am}>
								<td><b>{p.anzeigename}</b>{#if p.deaktiviert_am}<span class="marke-pille">gesperrt</span>{/if}</td>
								<td class="mono">{p.benutzername}</td>
								<td class="leise">{p.zuletzt_aktiv ? zeitpunkt(p.zuletzt_aktiv) : 'nie'}</td>
								<td>
									<select
										class="eingabe"
										value={p.ist_admin ? 'admin' : 'person'}
										disabled={p.id === zustand.benutzer?.id}
										onchange={(e) => personAendern(p, { istAdmin: e.currentTarget.value === 'admin' })}
									>
										<option value="person">Person</option>
										<option value="admin">Admin</option>
									</select>
								</td>
								<td class="aktionen">
									<button
										class="knopf still"
										onclick={() => {
											pwPerson = p;
											pwPersonOffen = true;
										}}>Passwort</button
									>
									{#if p.id !== zustand.benutzer?.id}
										<button class="knopf still" onclick={() => personAendern(p, { deaktiviert: !p.deaktiviert_am })}>{p.deaktiviert_am ? 'Entsperren' : 'Sperren'}</button>
									{/if}
								</td>
							</tr>
						{/each}
					</tbody>
				</table>
			</div>
		</section>

		<section class="panel">
			<div class="kopf">
				<h2>Ordner auf dem NAS</h2>
				<button class="knopf" onclick={() => (bibOffen = true)}><Symbol name="plus" groesse={18} />Ordner einbinden</button>
			</div>
			<p class="leise">Ein bestehendes Fotoarchiv bindest du ein, ohne etwas zu kopieren. Im Container liegen solche Ordner unter <span class="mono">/extern</span>.</p>
			<ul class="bibs">
				{#each bibliotheken as b (b.id)}
					<li>
						<Symbol name={b.art === 'familie' ? 'familie' : b.art === 'extern' ? 'extern' : 'ordner'} />
						<div class="was">
							<b>{b.name}</b>
							<span class="leise klein mono">{b.pfad}</span>
							<span class="leise klein">
								{anzahl(Number(b.medien), 'Foto', 'Fotos')}{b.nur_lesen ? ' · nur ansehen' : ''} · zuletzt durchsucht {b.zuletzt_gescannt_am
									? zeitpunkt(b.zuletzt_gescannt_am)
									: 'noch nie'}
							</span>
						</div>
						<button class="knopf still" onclick={() => scannen(b)}>Neu durchsuchen</button>
						{#if b.art === 'extern'}<button class="knopf still gefahr" onclick={() => entfernen(b)}>Entfernen</button>{/if}
					</li>
				{/each}
			</ul>
		</section>
	{/if}

	<section class="panel">
		<h2>Erreichbarkeit</h2>
		<p class="leise">Diese Adressen nutzt die Handy-App. Pictscher ist nur im Heimnetz und über ein VPN wie Tailscale erreichbar.</p>
		<form class="raster" onsubmit={adressenSpeichern}>
			<label class="feld"><span>Adresse im Heimnetz</span><input class="eingabe mono" bind:value={heimnetz} disabled={!istAdmin} placeholder="http://192.168.1.10:3210" /></label>
			<label class="feld"><span>Tailscale-Adresse</span><input class="eingabe mono" bind:value={tailscale} disabled={!istAdmin} placeholder="http://nas.tailnet.ts.net:3210" /></label>
			{#if istAdmin}<div><button class="knopf haupt">Speichern</button></div>{/if}
		</form>
	</section>

	{#if istAdmin && arbeitstempo}
		<section class="panel">
			<h2>Hintergrundarbeit</h2>
			<p class="leise">Wie stark Pictscher rechnen darf, um Vorschaubilder zu erstellen, Videos umzuwandeln und Fotos zu erkennen.</p>
			<div class="tempi">
				{#each TEMPI as t (t.wert)}
					<label class="tempo" class:gewaehlt={arbeitstempo.tempo === t.wert}>
						<input type="radio" name="tempo" value={t.wert} checked={arbeitstempo.tempo === t.wert} onchange={() => tempoWaehlen(t.wert)} />
						<span><b>{t.titel}</b><small>{t.text}</small></span>
					</label>
				{/each}
			</div>
			<p class="leise">{HARDWARE[arbeitstempo.videoHardware]}</p>
		</section>
	{/if}

	<KiEinstellungen />

	{#if status}
		<section class="panel">
			<h2>System</h2>
			<dl>
				<dt>Version</dt>
				<dd class="mono">{status.version}</dd>
				<dt>Fotos und Videos</dt>
				<dd>{anzahl(status.medien, 'Datei', 'Dateien')} · {bytes(status.bytes)}</dd>
				<dt>Im Hintergrund</dt>
				<dd>
					{#if arbeitOffen}
						{#each Object.entries(status.arbeit).filter(([, a]) => a.offen + a.laeuft) as [art, a] (art)}
							<div>{ARBEIT[art] ?? art}: noch {a.offen + a.laeuft}</div>
						{/each}
					{:else}
						Alles erledigt.
					{/if}
					{#each Object.entries(status.arbeit).filter(([, a]) => a.fehler) as [art, a] (art)}
						<div class="fehlertext">{ARBEIT[art] ?? art}: {a.fehler} fehlgeschlagen</div>
					{/each}
				</dd>
			</dl>
			{#if status.update}
				<div class="update">
					<b>Version {status.update.version} ist verfügbar.</b>
					<span class="leise">Unter Unraid: Docker → „Update“ beim Pictscher-Container. Mit Docker Compose: <span class="mono">docker compose pull && docker compose up -d</span></span>
					<a class="knopf" href={status.update.url} target="_blank" rel="noreferrer">Was ist neu?</a>
				</div>
			{/if}
		</section>
	{/if}
	<p class="leise klein fuss">Pictscher ist freie Software (AGPL-3.0) · ein zerokool-Projekt</p>
</main>

<Dialog bind:offen={personOffen} titel="Person hinzufügen">
	<form id="person" class="raster" onsubmit={personAnlegen}>
		<label class="feld"><span>Name</span><input class="eingabe" bind:value={neuName} required maxlength="80" placeholder="z. B. Mia" /></label>
		<label class="feld">
			<span>Benutzername</span>
			<input class="eingabe mono" bind:value={neuBenutzer} oninput={() => (neuBenutzerAngepasst = true)} required autocapitalize="none" />
			<small>Klein geschrieben, ohne Leerzeichen.</small>
		</label>
		<label class="feld">
			<span>Startpasswort</span>
			<input class="eingabe" type="text" bind:value={neuPasswort} required minlength="8" autocomplete="off" />
			<small>Gib es der Person weiter. Sie kann es danach selbst ändern.</small>
		</label>
		<label class="haken"><input type="checkbox" bind:checked={neuAdmin} /> Admin (darf Personen und Ordner verwalten)</label>
	</form>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (personOffen = false)}>Abbrechen</button>
		<button class="knopf haupt" form="person">Hinzufügen</button>
	{/snippet}
</Dialog>

<Dialog bind:offen={pwPersonOffen} titel="Neues Passwort für {pwPerson?.anzeigename ?? ''}">
	<form id="pwperson" onsubmit={personPasswort}>
		<input class="eingabe" type="text" bind:value={pwPersonNeu} required minlength="8" autocomplete="off" placeholder="mindestens 8 Zeichen" />
	</form>
	<p class="leise klein">Die Person wird dabei auf allen Geräten abgemeldet.</p>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (pwPersonOffen = false)}>Abbrechen</button>
		<button class="knopf haupt" form="pwperson">Setzen</button>
	{/snippet}
</Dialog>

<Dialog bind:offen={bibOffen} titel="Ordner einbinden">
	<form id="bib" class="raster" onsubmit={bibliothekEinbinden}>
		<label class="feld"><span>Name</span><input class="eingabe" bind:value={bibName} required maxlength="80" placeholder="z. B. Fotoarchiv" /></label>
		<label class="feld">
			<span>Pfad im Container</span>
			<input class="eingabe mono" bind:value={bibPfad} required />
			<small>Der Ordner muss dem Container bereitgestellt sein, z. B. unter <span class="mono">/extern/fotoarchiv</span>.</small>
		</label>
		<label class="haken"><input type="checkbox" bind:checked={bibNurLesen} /> Nur ansehen (Pictscher verändert dort nichts)</label>
	</form>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (bibOffen = false)}>Abbrechen</button>
		<button class="knopf haupt" form="bib">Einbinden</button>
	{/snippet}
</Dialog>

<style>
	main {
		padding: 28px 32px 80px;
		max-width: 980px;
		display: grid;
		gap: 18px;
	}
	section {
		display: grid;
		gap: 12px;
		padding: 22px 24px;
		min-width: 0;
	}
	.kopf {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 12px;
		flex-wrap: wrap;
	}
	.raster {
		display: grid;
		gap: 14px;
		max-width: 460px;
	}
	.rollbar {
		overflow-x: auto;
	}
	.aktionen {
		text-align: right;
		white-space: nowrap;
	}
	tr.gesperrt td {
		opacity: 0.6;
	}
	td .marke-pille {
		margin-left: 8px;
	}
	td select {
		min-width: 110px;
	}
	.bibs {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
	}
	.bibs li {
		display: flex;
		align-items: center;
		gap: 14px;
		padding: 10px 0;
		border-top: 1px solid var(--pz-linie);
		flex-wrap: wrap;
	}
	.was {
		flex: 1;
		min-width: 220px;
		display: grid;
	}
	dl {
		display: grid;
		grid-template-columns: 180px 1fr;
		gap: 8px 16px;
		margin: 0;
	}
	dt {
		color: var(--pz-text-leise);
	}
	dd {
		margin: 0;
	}
	.update {
		display: grid;
		gap: 6px;
		justify-items: start;
		padding: 14px 16px;
		border-radius: 12px;
		background: color-mix(in srgb, var(--pz-akzent) 12%, transparent);
	}
	.haken {
		display: flex;
		align-items: center;
		gap: 8px;
	}
	.fuss {
		text-align: center;
		margin-top: 12px;
	}
	@media (max-width: 860px) {
		main {
			padding: 16px 10px 80px;
		}
		section {
			padding: 16px;
		}
		dl {
			grid-template-columns: 1fr;
		}
	}
	.tempi {
		display: grid;
		gap: 8px;
		margin: 12px 0;
	}
	.tempo {
		display: flex;
		gap: 10px;
		align-items: flex-start;
		padding: 10px 12px;
		border: 1px solid var(--pz-linie);
		border-radius: 10px;
		cursor: pointer;
	}
	.tempo.gewaehlt {
		border-color: var(--pz-akzent);
	}
	.tempo span {
		display: grid;
		gap: 2px;
	}
</style>
