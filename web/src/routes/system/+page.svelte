<script lang="ts">
	import { get } from '../../lib/api';
	import { bytes, zahl, zeitpunkt } from '../../lib/format';
	import Infokarte, { type Stimmung } from '../../lib/Infokarte.svelte';
	import Punktzahl from '../../lib/Punktzahl.svelte';
	import { gebiet, t } from '../../lib/sprache.svelte';
	import Symbol, { type SymbolName } from '../../lib/Symbol.svelte';
	import { zustand } from '../../lib/zustand.svelte';

	/** Antwort von GET /api/system/zustand (nur für Admins). */
	interface Systemzustand {
		version: string;
		node: string;
		gestartetAm: string;
		laufzeitSekunden: number;
		datenbank: { erreichbar: boolean; bytes: number | null; version: string | null };
		speicher: { was: 'bibliothek' | 'daten'; pfad: string; frei: number | null; gesamt: number | null }[];
		ki: { eingerichtet: boolean; erreichbar: boolean; geraet: string | null; version: string | null; letzterFehler: string | null };
		ffmpeg: { vorhanden: boolean; version: string | null; hardware: 'aktiv' | 'aus' | 'nicht gefunden' | 'gestört' };
		arbeit: Record<'vorschau' | 'video' | 'ki' | 'abgleich', { offen: number; fehler: number }>;
		fehler: { art: string; zeit: string | null; text: string }[];
	}

	type Zustand = 'ok' | 'laeuft' | 'aus' | 'warnung' | 'fehler';
	interface Pruefung {
		titel: string;
		zustand: Zustand;
		satz: string;
		detail?: string;
		symbol: SymbolName;
	}

	const istAdmin = $derived(zustand.benutzer?.istAdmin ?? false);
	let z = $state<Systemzustand | null>(null);
	let fehler = $state('');
	let geholtAm = $state<Date | null>(null);

	async function laden() {
		try {
			z = await get<Systemzustand>('/system/zustand');
			fehler = '';
			geholtAm = new Date();
		} catch (f) {
			fehler = f instanceof Error ? f.message : String(f);
		}
	}

	// Alle 15 Sekunden nachführen, solange die Seite offen ist
	$effect(() => {
		if (!istAdmin) return;
		laden();
		const uhr = setInterval(laden, 15_000);
		return () => clearInterval(uhr);
	});

	const STIMMUNG: Record<Zustand, Stimmung> = { ok: 'ok', laeuft: 'blau', aus: 'ruhig', warnung: 'warnung', fehler: 'fehler' };
	const MARKE: Record<Zustand, string> = $derived({
		ok: t('In Ordnung'),
		laeuft: t('Läuft'),
		aus: t('Aus'),
		warnung: t('Achtung'),
		fehler: t('Problem')
	});
	const MARKE_SYMBOL: Record<Zustand, SymbolName> = { ok: 'haken', laeuft: 'wiederherstellen', aus: 'augeZu', warnung: 'info', fehler: 'schliessen' };
	const ARBEIT: Record<string, string> = $derived({
		vorschau: t('Vorschaubilder'),
		video: t('Videos umwandeln'),
		ki: t('Fotos erkennen (KI)'),
		abgleich: t('Änderungen übernehmen'),
		vollscan: t('Ordner durchsuchen')
	});

	function speicherPruefung(s: Systemzustand['speicher'][number]): Pruefung {
		const titel = s.was === 'bibliothek' ? t('Platz für Fotos') : t('Platz für Vorschaubilder');
		if (s.frei === null || !s.gesamt) return { titel, zustand: 'warnung', satz: t('Der freie Platz liess sich nicht lesen.'), detail: s.pfad, symbol: 'extern' };
		const anteil = s.frei / s.gesamt;
		const zustand: Zustand = anteil < 0.05 || s.frei < 5 * 1024 ** 3 ? 'fehler' : anteil < 0.15 ? 'warnung' : 'ok';
		const satz =
			zustand === 'fehler'
				? t('Fast voll: nur noch {frei} frei. Bald lassen sich keine Fotos mehr speichern.', { frei: bytes(s.frei) })
				: zustand === 'warnung'
					? t('Wird knapp: noch {frei} von {gesamt} frei.', { frei: bytes(s.frei), gesamt: bytes(s.gesamt) })
					: t('{frei} von {gesamt} frei.', { frei: bytes(s.frei), gesamt: bytes(s.gesamt) });
		return { titel, zustand, satz, detail: s.pfad, symbol: 'extern' };
	}

	const pruefungen = $derived.by((): Pruefung[] => {
		if (!z) return [];
		const liste: Pruefung[] = [];
		liste.push({
			titel: t('Datenbank'),
			zustand: z.datenbank.erreichbar ? 'ok' : 'fehler',
			satz: z.datenbank.erreichbar
				? t('Antwortet. Sie ist {groesse} gross.', { groesse: bytes(z.datenbank.bytes ?? 0) })
				: t('Antwortet nicht. Ohne Datenbank lassen sich keine Fotos anzeigen. Läuft der Datenbank-Container?'),
			detail: z.datenbank.version ? `PostgreSQL ${z.datenbank.version}` : undefined,
			symbol: 'duplikat'
		});
		for (const s of z.speicher) liste.push(speicherPruefung(s));

		if (!z.ki.eingerichtet) {
			liste.push({ titel: t('KI'), zustand: 'aus', satz: t('Keine KI eingerichtet. Gesichter erkennt Pictscher selbst, nur die Suche nach Inhalten ist aus.'), symbol: 'ki' });
		} else {
			liste.push({
				titel: t('KI'),
				zustand: z.ki.erreichbar ? 'ok' : 'warnung',
				satz: z.ki.erreichbar
					? t('Antwortet und rechnet auf: {geraet}.', { geraet: z.ki.geraet ?? '?' })
					: t('Antwortet gerade nicht. Fotos gehen trotzdem; erkannt wird erst wieder, wenn sie zurück ist.'),
				detail: z.ki.letzterFehler ?? (z.ki.version ? t('Version {version}', { version: z.ki.version }) : undefined),
				symbol: 'ki'
			});
		}

		const hw = z.ffmpeg.hardware;
		liste.push({
			titel: t('Videos (ffmpeg)'),
			zustand: !z.ffmpeg.vorhanden ? 'fehler' : hw === 'gestört' ? 'warnung' : 'ok',
			satz: !z.ffmpeg.vorhanden
				? t('ffmpeg fehlt. Videos bekommen keine Vorschaubilder und lassen sich nicht umwandeln.')
				: hw === 'aktiv'
					? t('Bereit. Videos werden mit der Grafikeinheit umgewandelt.')
					: hw === 'gestört'
						? t('Die Grafikeinheit hat mehrmals versagt, Videos laufen über den Prozessor. Rechte von /dev/dri prüfen.')
						: t('Bereit. Videos werden mit dem Prozessor umgewandelt.'),
			detail: z.ffmpeg.version ? t('Version {version}', { version: z.ffmpeg.version }) : undefined,
			symbol: 'video'
		});

		const arbeit = Object.entries(z.arbeit);
		const offen = arbeit.filter(([, a]) => a.offen > 0);
		const kaputt = arbeit.reduce((x, [, a]) => x + a.fehler, 0);
		liste.push({
			titel: t('Hintergrundarbeit'),
			zustand: kaputt ? 'warnung' : offen.length ? 'laeuft' : 'ok',
			satz: offen.length
				? t('Wird gerade erledigt: {liste}.', { liste: offen.map(([art, a]) => `${ARBEIT[art] ?? art} ${zahl(a.offen)}`).join(', ') })
				: t('Alles erledigt.'),
			detail: kaputt ? t('{n} Dateien liessen sich nicht verarbeiten (oft beschädigte oder ungewöhnliche Dateien).', { n: zahl(kaputt) }) : undefined,
			symbol: 'wiederherstellen'
		});
		return liste;
	});

	const RANG: Record<Zustand, number> = { ok: 0, aus: 0, laeuft: 1, warnung: 2, fehler: 3 };
	const gesamt = $derived<Zustand>(pruefungen.reduce<Zustand>((x, p) => (RANG[p.zustand] > RANG[x] ? p.zustand : x), 'ok'));
	const UEBERSCHRIFT: Record<Zustand, string> = $derived({
		ok: t('Alles in Ordnung'),
		aus: t('Alles in Ordnung'),
		laeuft: t('Alles in Ordnung, Pictscher arbeitet noch'),
		warnung: t('Etwas braucht Aufmerksamkeit'),
		fehler: t('Es gibt ein Problem')
	});
	const tage = $derived(z ? Math.floor(z.laufzeitSekunden / 86_400) : 0);
	const fotoPlatz = $derived(z?.speicher.find((s) => s.was === 'bibliothek'));
</script>

<svelte:head><title>{t('Systemzustand')} · pictscher</title></svelte:head>

<main>
	<header>
		<p class="kicker">{t('Verwaltung')}</p>
		<h1>{t('Systemzustand')}</h1>
		<p class="leise">{t('Hier siehst du auf einen Blick, ob Pictscher rund läuft. Grün heisst in Ordnung, gelb Achtung, rot Problem.')}</p>
	</header>

	{#if !istAdmin}
		<Infokarte kicker={t('Nur für Admins')}>
			<p>{t('Den Systemzustand sehen nur Admins.')}</p>
		</Infokarte>
	{:else if !z}
		<p class={fehler ? 'fehlertext' : 'leise'}>{fehler || t('Lädt …')}</p>
	{:else}
		<div class="raster">
			<Infokarte kicker={t('Gesamt')} stimmung={STIMMUNG[gesamt]} breit>
				<div class="held">
					<span class="marke {gesamt}"><Symbol name={MARKE_SYMBOL[gesamt]} groesse={16} />{MARKE[gesamt]}</span>
					<h2>{UEBERSCHRIFT[gesamt]}</h2>
					<p class="leise">
						{t('Version {version}, läuft seit {zeit}.', { version: z.version, zeit: zeitpunkt(z.gestartetAm) })}
						{#if geholtAm}{t('Zuletzt geprüft {zeit}.', { zeit: geholtAm.toLocaleTimeString(gebiet()) })}{/if}
					</p>
					{#if fehler}<p class="fehlertext">{fehler}</p>{/if}
				</div>
			</Infokarte>

			<Infokarte kicker={t('Läuft ohne Neustart seit')} stimmung="ruhig">
				<div class="zahl"><Punktzahl text={zahl(tage)} /><span class="einheit">{tage === 1 ? t('Tag') : t('Tagen')}</span></div>
			</Infokarte>
			{#if fotoPlatz?.frei != null}
				{@const teile = bytes(fotoPlatz.frei).split(' ')}
				<Infokarte kicker={t('Frei für Fotos')} stimmung="ruhig">
					<div class="zahl"><Punktzahl text={teile[0]} /><span class="einheit">{teile[1]}</span></div>
				</Infokarte>
			{/if}

			{#each pruefungen as p (p.titel)}
				<Infokarte kicker={p.titel} stimmung={STIMMUNG[p.zustand]}>
					<span class="marke {p.zustand}"><Symbol name={MARKE_SYMBOL[p.zustand]} groesse={16} />{MARKE[p.zustand]}</span>
					<p class="satz">{p.satz}</p>
					{#if p.detail}<p class="leise klein mono detail">{p.detail}</p>{/if}
				</Infokarte>
			{/each}

			<Infokarte kicker={t('Letzte Fehler')} breit>
				{#if z.fehler.length}
					<ol class="fehlerliste">
						{#each z.fehler as f, i (i)}
							<li>
								<span class="wann leise">{f.zeit ? zeitpunkt(f.zeit) : '–'}</span>
								<span class="was">{ARBEIT[f.art] ?? f.art}</span>
								<span class="text mono">{f.text || t('ohne Meldung')}</span>
							</li>
						{/each}
					</ol>
					<p class="leise klein">{t('Pfade und Dateinamen sind weggekürzt. Die ganze Meldung steht im Protokoll des Servers (Docker-Log).')}</p>
				{:else}
					<p class="satz">{t('Keine Fehler gemerkt.')}</p>
				{/if}
			</Infokarte>
		</div>
	{/if}
</main>

<style>
	main {
		padding: 32px 32px 80px;
		max-width: 1180px;
		display: grid;
		gap: 24px;
	}
	header {
		display: grid;
		gap: 6px;
		max-width: 680px;
	}
	.raster {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(260px, 1fr));
		gap: 18px;
	}
	.held {
		display: grid;
		gap: 10px;
		justify-items: start;
	}
	.held h2 {
		font-size: var(--pz-text-xl);
	}
	.zahl {
		display: flex;
		align-items: flex-end;
		gap: 10px;
	}
	.einheit {
		font: 600 var(--pz-text-lg) var(--pz-font);
	}
	.marke {
		justify-self: start;
		display: inline-flex;
		align-items: center;
		gap: 6px;
		padding: 4px 12px 4px 8px;
		border-radius: 999px;
		font: 600 13px var(--pz-font);
		background: color-mix(in srgb, var(--pz-flaeche) 70%, transparent);
		border: 1px solid currentColor;
	}
	.marke.ok {
		color: var(--pz-ok);
	}
	.marke.laeuft {
		color: var(--pz-text);
	}
	.marke.aus {
		color: var(--pz-text-leise);
	}
	.marke.warnung {
		color: var(--pz-akzent);
	}
	.marke.fehler {
		color: var(--pz-err);
	}
	.satz {
		font-size: var(--pz-text-md);
		font-weight: 500;
	}
	.detail {
		overflow-wrap: anywhere;
	}
	.fehlerliste {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
	}
	.fehlerliste li {
		display: grid;
		grid-template-columns: 170px 170px minmax(0, 1fr);
		gap: 4px 14px;
		padding: 9px 0;
		border-top: 1px solid color-mix(in srgb, var(--pz-linie) 70%, transparent);
	}
	.fehlerliste li:first-child {
		border-top: 0;
	}
	.was {
		font-weight: 500;
	}
	.text {
		font-size: 12px;
		overflow-wrap: anywhere;
	}
	@media (max-width: 860px) {
		main {
			padding: 18px 12px 80px;
		}
		.fehlerliste li {
			grid-template-columns: 1fr;
		}
	}
</style>
