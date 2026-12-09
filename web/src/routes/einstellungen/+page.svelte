<script lang="ts">
	import { get, loeschen, patch, post, put } from '../../lib/api';
	import Dialog from '../../lib/Dialog.svelte';
	import KiEinstellungen from '../../lib/KiEinstellungen.svelte';
	import { tvAnsichtAnwenden, tvWahl, type TvWahl } from '../../lib/raumnavigation';
	import { anzahl, bytes, zeitpunkt } from '../../lib/format';
	import { spracheEinstellen, spracheZustand, sprachNamen, t, type SprachWahl } from '../../lib/sprache.svelte';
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
	let sprachWahl = $state<SprachWahl>(spracheZustand.wahl);
	const SPRACHEN = ['de', 'fr', 'en'] as const;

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
		const uhr = setInterval(async () => {
			try {
				status = await get<Status>('/status');
			} catch {
				/* nächstes Mal */
			}
		}, 3000);
		return () => clearInterval(uhr);
	});

	// ── Arbeitstempo im Hintergrund ──
	type Tempo = 'sanft' | 'normal' | 'voll';
	interface Arbeitstempo {
		tempo: Tempo;
		videoHardware: 'aktiv' | 'aus' | 'nicht gefunden' | 'gestört';
	}
	let arbeitstempo = $state<Arbeitstempo | null>(null);
	$effect(() => {
		if (istAdmin) get<Arbeitstempo>('/arbeitstempo').then((a) => (arbeitstempo = a), fehlerMelden);
	});
	async function tempoWaehlen(tempo: Tempo) {
		try {
			arbeitstempo = await put<Arbeitstempo>('/arbeitstempo', { tempo });
			melden(t('Arbeitstempo gespeichert.'));
		} catch (f) {
			fehlerMelden(f);
		}
	}
	const TEMPI: { wert: Tempo; titel: string; text: string }[] = $derived([
		{ wert: 'sanft', titel: t('Sanft (empfohlen)'), text: t('Tagsüber gemächlich mit Pausen, damit das NAS kühl und leise bleibt. Nachts von 1 bis 7 Uhr zügiger.') },
		{ wert: 'normal', titel: t('Normal'), text: t('Tagsüber mit kurzen Pausen, nachts ohne.') },
		{ wert: 'voll', titel: t('Volle Leistung'), text: t('Ohne Pausen. Für das erste Einlesen, wenn Wärme und Lüfter egal sind.') }
	]);
	const HARDWARE: Record<Arbeitstempo['videoHardware'], string> = $derived({
		aktiv: t('Videos werden mit der Grafikeinheit umgewandelt (spart viel Rechenleistung).'),
		aus: t('Videos werden mit dem Prozessor umgewandelt (abgeschaltet mit PZ_VIDEO_HARDWARE=aus).'),
		'nicht gefunden': t('Videos werden mit dem Prozessor umgewandelt. Tipp: Gerät /dev/dri an den Container geben, dann übernimmt die Grafikeinheit (siehe Anleitung).'),
		gestört: t('Die Grafikeinheit hat mehrmals versagt, Videos laufen über den Prozessor. Rechte von /dev/dri prüfen.')
	});

	const ARBEIT: Record<string, string> = $derived({
		vorschau: t('Vorschaubilder'),
		video: t('Videos umwandeln'),
		abgleich: t('Änderungen übernehmen'),
		vollscan: t('Ordner durchsuchen')
	});

	// ── Passwort ──
	let pwAlt = $state('');
	let pwNeu = $state('');
	let pwNeu2 = $state('');
	async function passwortAendern(e: SubmitEvent) {
		e.preventDefault();
		if (pwNeu.length < 8) return melden(t('Das neue Passwort braucht mindestens 8 Zeichen.'), 'fehler');
		if (pwNeu !== pwNeu2) return melden(t('Die beiden neuen Passwörter sind nicht gleich.'), 'fehler');
		try {
			await post('/ich/passwort', { alt: pwAlt, neu: pwNeu });
			pwAlt = pwNeu = pwNeu2 = '';
			melden(t('Passwort geändert. Andere Geräte sind jetzt abgemeldet.'));
		} catch (f) {
			fehlerMelden(f);
		}
	}

	// ── Adressen ──
	async function adressenSpeichern(e: SubmitEvent) {
		e.preventDefault();
		try {
			await put('/adressen', { heimnetz: heimnetz.trim() || null, tailscale: tailscale.trim() || null });
			melden(t('Adressen gespeichert.'));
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
			melden(t('{name} kann sich jetzt als „{benutzer}“ anmelden.', { name: neuName, benutzer: neuBenutzer }));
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
			melden(t('Neues Passwort für {name} gesetzt.', { name: pwPerson.anzeigename }));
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
			melden(t('„{name}“ ist eingebunden. Die Fotos werden jetzt eingelesen.', { name: bibName }));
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
			melden(t('„{name}“ wird neu durchsucht.', { name: b.name }));
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
	}
	async function entfernen(b: Bibliothek) {
		if (!confirm(t('„{name}“ aus Pictscher entfernen? Die Dateien auf dem NAS bleiben unangetastet.', { name: b.name }))) return;
		try {
			await loeschen(`/bibliotheken/${b.id}`);
			await laden();
			await bereicheLaden();
		} catch (f) {
			fehlerMelden(f);
		}
	}
</script>

<svelte:head><title>{t('Einstellungen')} · pictscher</title></svelte:head>

<main>
	<h1>{t('Einstellungen')}</h1>

	<section class="panel">
		<h2>{t('Mein Konto')}</h2>
		<p class="leise">
			{t('Angemeldet als')} <b>{zustand.benutzer?.anzeigename}</b> <span class="mono">({zustand.benutzer?.benutzername})</span>{istAdmin ? ` · ${t('Admin')}` : ''}
		</p>
		<form class="raster" onsubmit={passwortAendern}>
			<label class="feld"><span>{t('Aktuelles Passwort')}</span><input class="eingabe" type="password" bind:value={pwAlt} required autocomplete="current-password" /></label>
			<label class="feld"><span>{t('Neues Passwort')}</span><input class="eingabe" type="password" bind:value={pwNeu} required autocomplete="new-password" /></label>
			<label class="feld"><span>{t('Neues Passwort wiederholen')}</span><input class="eingabe" type="password" bind:value={pwNeu2} required autocomplete="new-password" /></label>
			<div><button class="knopf haupt">{t('Passwort ändern')}</button></div>
		</form>
	</section>

	<section class="panel">
		<h2>{t('Anzeige')}</h2>
		<label class="feld">
			<span>{t('Sprache')}</span>
			<select class="eingabe" bind:value={sprachWahl} onchange={() => spracheEinstellen(sprachWahl)}>
				<option value="auto">{t('Automatisch')}</option>
				{#each SPRACHEN as s (s)}<option value={s}>{sprachNamen[s]}</option>{/each}
			</select>
			<small>{t('Gilt nur für diesen Browser. «Automatisch» folgt der Sprache des Browsers.')}</small>
		</label>
		<label class="feld">
			<span>{t('Fernseher-Ansicht')}</span>
			<select class="eingabe" bind:value={tv} onchange={() => tvAnsichtAnwenden(tv)}>
				<option value="auto">{t('Automatisch (auf Smart-TVs an)')}</option>
				<option value="an">{t('An: grosse Schrift, Bedienung mit Fernbedienung')}</option>
				<option value="aus">{t('Aus')}</option>
			</select>
			<small>{t('Gilt nur für dieses Gerät. Tipp für Fernseher und Beamer: Diashow mit der Taste S oder dem Knopf „Diashow“.')}</small>
		</label>
	</section>

	{#if istAdmin}
		<section class="panel">
			<div class="kopf">
				<h2>{t('Personen')}</h2>
				<button class="knopf" onclick={() => (personOffen = true)}><Symbol name="plus" groesse={18} />{t('Person hinzufügen')}</button>
			</div>
			<p class="leise">
				{t('Jede Person bekommt einen eigenen privaten Ordner und sieht den Familien-Ordner. Weitere Freigaben legst du direkt beim Ordner fest.')}
			</p>
			<div class="rollbar">
				<table class="liste">
					<thead><tr><th>{t('Name')}</th><th>{t('Benutzername')}</th><th>{t('Zuletzt aktiv')}</th><th>{t('Rolle')}</th><th></th></tr></thead>
					<tbody>
						{#each personen as p (p.id)}
							<tr class:gesperrt={p.deaktiviert_am}>
								<td><b>{p.anzeigename}</b>{#if p.deaktiviert_am}<span class="marke-pille">{t('gesperrt')}</span>{/if}</td>
								<td class="mono">{p.benutzername}</td>
								<td class="leise">{p.zuletzt_aktiv ? zeitpunkt(p.zuletzt_aktiv) : t('nie')}</td>
								<td>
									<select
										class="eingabe"
										value={p.ist_admin ? 'admin' : 'person'}
										disabled={p.id === zustand.benutzer?.id}
										onchange={(e) => personAendern(p, { istAdmin: e.currentTarget.value === 'admin' })}
									>
										<option value="person">{t('Person')}</option>
										<option value="admin">{t('Admin')}</option>
									</select>
								</td>
								<td class="aktionen">
									<button
										class="knopf still"
										onclick={() => {
											pwPerson = p;
											pwPersonOffen = true;
										}}>{t('Passwort')}</button
									>
									{#if p.id !== zustand.benutzer?.id}
										<button class="knopf still" onclick={() => personAendern(p, { deaktiviert: !p.deaktiviert_am })}>{p.deaktiviert_am ? t('Entsperren') : t('Sperren')}</button>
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
				<h2>{t('Ordner auf dem NAS')}</h2>
				<button class="knopf" onclick={() => (bibOffen = true)}><Symbol name="plus" groesse={18} />{t('Ordner einbinden')}</button>
			</div>
			<p class="leise">
				{t('Ein bestehendes Fotoarchiv bindest du ein, ohne etwas zu kopieren. Im Container liegen solche Ordner unter /extern.')}
			</p>
			<ul class="bibs">
				{#each bibliotheken as b (b.id)}
					<li>
						<Symbol name={b.art === 'familie' ? 'familie' : b.art === 'extern' ? 'extern' : 'ordner'} />
						<div class="was">
							<b>{b.name}</b>
							<span class="leise klein mono">{b.pfad}</span>
							<span class="leise klein">
								{anzahl(Number(b.medien), 'Foto', 'Fotos')}{b.nur_lesen ? ` · ${t('nur ansehen')}` : ''} · {b.zuletzt_gescannt_am
									? t('zuletzt durchsucht {zeit}', { zeit: zeitpunkt(b.zuletzt_gescannt_am) })
									: t('noch nie durchsucht')}
							</span>
						</div>
						<button class="knopf still" onclick={() => scannen(b)}>{t('Neu durchsuchen')}</button>
						{#if b.art === 'extern'}<button class="knopf still gefahr" onclick={() => entfernen(b)}>{t('Entfernen')}</button>{/if}
					</li>
				{/each}
			</ul>
		</section>
	{/if}

	<section class="panel">
		<h2>{t('Erreichbarkeit')}</h2>
		<p class="leise">{t('Diese Adressen nutzt die Handy-App. Pictscher ist nur im Heimnetz und über ein VPN wie Tailscale erreichbar.')}</p>
		<form class="raster" onsubmit={adressenSpeichern}>
			<label class="feld"><span>{t('Adresse im Heimnetz')}</span><input class="eingabe mono" bind:value={heimnetz} disabled={!istAdmin} placeholder="http://192.168.1.10:3210" /></label>
			<label class="feld"><span>{t('Tailscale-Adresse')}</span><input class="eingabe mono" bind:value={tailscale} disabled={!istAdmin} placeholder="http://nas.tailnet.ts.net:3210" /></label>
			{#if istAdmin}<div><button class="knopf haupt">{t('Speichern')}</button></div>{/if}
		</form>
	</section>

	{#if istAdmin && arbeitstempo}
		<section class="panel">
			<h2>{t('Hintergrundarbeit')}</h2>
			<p class="leise">{t('Wie stark Pictscher rechnen darf, um Vorschaubilder zu erstellen, Videos umzuwandeln und Fotos zu erkennen.')}</p>
			<div class="tempi">
				{#each TEMPI as tp (tp.wert)}
					<label class="tempo" class:gewaehlt={arbeitstempo.tempo === tp.wert}>
						<input type="radio" name="tempo" value={tp.wert} checked={arbeitstempo.tempo === tp.wert} onchange={() => tempoWaehlen(tp.wert)} />
						<span><b>{tp.titel}</b><small>{tp.text}</small></span>
					</label>
				{/each}
			</div>
			<p class="leise">{HARDWARE[arbeitstempo.videoHardware]}</p>
		</section>
	{/if}

	<KiEinstellungen />

	{#if status}
		<section class="panel">
			<h2>{t('System')}</h2>
			<dl>
				<dt>{t('Version')}</dt>
				<dd class="mono">{status.version}</dd>
				<dt>{t('Fotos und Videos')}</dt>
				<dd>{anzahl(status.medien, 'Datei', 'Dateien')} · {bytes(status.bytes)}</dd>
				<dt>{t('Im Hintergrund')}</dt>
				<dd>
					{#if arbeitOffen}
						{#each Object.entries(status.arbeit).filter(([, a]) => a.offen + a.laeuft) as [art, a] (art)}
							<div>{t('{arbeit}: noch {n}', { arbeit: ARBEIT[art] ?? art, n: a.offen + a.laeuft })}</div>
						{/each}
					{:else}
						{t('Alles erledigt.')}
					{/if}
					{#each Object.entries(status.arbeit).filter(([, a]) => a.fehler) as [art, a] (art)}
						<div class="fehlertext">{t('{arbeit}: {n} fehlgeschlagen', { arbeit: ARBEIT[art] ?? art, n: a.fehler })}</div>
					{/each}
				</dd>
			</dl>
			{#if status.update}
				<div class="update">
					<b>{t('Version {version} ist verfügbar.', { version: status.update.version })}</b>
					<span class="leise"
						>{t('Unter Unraid: Docker → „Update“ beim Pictscher-Container. Mit Docker Compose:')} <span class="mono">docker compose pull && docker compose up -d</span></span>
					<a class="knopf" href={status.update.url} target="_blank" rel="noreferrer">{t('Was ist neu?')}</a>
				</div>
			{/if}
		</section>
	{/if}
	<p class="leise klein fuss">{t('Pictscher ist freie Software (AGPL-3.0) · ein zerokool-Projekt')}</p>
</main>

<Dialog bind:offen={personOffen} titel={t('Person hinzufügen')}>
	<form id="person" class="raster" onsubmit={personAnlegen}>
		<label class="feld"><span>{t('Name')}</span><input class="eingabe" bind:value={neuName} required maxlength="80" placeholder={t('z. B. Mia')} /></label>
		<label class="feld">
			<span>{t('Benutzername')}</span>
			<input class="eingabe mono" bind:value={neuBenutzer} oninput={() => (neuBenutzerAngepasst = true)} required autocapitalize="none" />
			<small>{t('Klein geschrieben, ohne Leerzeichen.')}</small>
		</label>
		<label class="feld">
			<span>{t('Startpasswort')}</span>
			<input class="eingabe" type="text" bind:value={neuPasswort} required minlength="8" autocomplete="off" />
			<small>{t('Gib es der Person weiter. Sie kann es danach selbst ändern.')}</small>
		</label>
		<label class="haken"><input type="checkbox" bind:checked={neuAdmin} /> {t('Admin (darf Personen und Ordner verwalten)')}</label>
	</form>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (personOffen = false)}>{t('Abbrechen')}</button>
		<button class="knopf haupt" form="person">{t('Hinzufügen')}</button>
	{/snippet}
</Dialog>

<Dialog bind:offen={pwPersonOffen} titel={t('Neues Passwort für {name}', { name: pwPerson?.anzeigename ?? '' })}>
	<form id="pwperson" onsubmit={personPasswort}>
		<input class="eingabe" type="text" bind:value={pwPersonNeu} required minlength="8" autocomplete="off" placeholder={t('mindestens 8 Zeichen')} />
	</form>
	<p class="leise klein">{t('Die Person wird dabei auf allen Geräten abgemeldet.')}</p>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (pwPersonOffen = false)}>{t('Abbrechen')}</button>
		<button class="knopf haupt" form="pwperson">{t('Setzen')}</button>
	{/snippet}
</Dialog>

<Dialog bind:offen={bibOffen} titel={t('Ordner einbinden')}>
	<form id="bib" class="raster" onsubmit={bibliothekEinbinden}>
		<label class="feld"><span>{t('Name')}</span><input class="eingabe" bind:value={bibName} required maxlength="80" placeholder={t('z. B. Fotoarchiv')} /></label>
		<label class="feld">
			<span>{t('Pfad im Container')}</span>
			<input class="eingabe mono" bind:value={bibPfad} required />
			<small>{t('Der Ordner muss dem Container bereitgestellt sein, z. B. unter /extern/fotoarchiv.')}</small>
		</label>
		<label class="haken"><input type="checkbox" bind:checked={bibNurLesen} /> {t('Nur ansehen (Pictscher verändert dort nichts)')}</label>
	</form>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (bibOffen = false)}>{t('Abbrechen')}</button>
		<button class="knopf haupt" form="bib">{t('Einbinden')}</button>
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
