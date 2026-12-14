<script lang="ts">
	import { get, post } from '../../lib/api';
	import { bytes, zahl, zeitpunkt } from '../../lib/format';
	import Infokarte, { type Stimmung } from '../../lib/Infokarte.svelte';
	import Punktzahl from '../../lib/Punktzahl.svelte';
	import { gebiet, t } from '../../lib/sprache.svelte';
	import Symbol, { type SymbolName } from '../../lib/Symbol.svelte';
	import { fehlerMelden, melden, zustand } from '../../lib/zustand.svelte';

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
		laufend?: { art: string; seit: string | null }[];
		uploads?: { name: string; eigen: boolean; backup: boolean; dateien: number; seit: string }[];
		verbrauch?: Verbrauch | null;
	}

	interface Verbrauch {
		kerne: number;
		cpuProzent: number;
		systemLast: [number, number, number] | null;
		speicher: { belegt: number; grenze: number | null; nasGesamt: number; nasFrei: number };
		prozesse: { pid: number; art: 'server' | 'ffmpeg' | 'exiftool' | 'andere'; name: string; cpu: number; bytes: number; seitSekunden: number | null }[];
	}

	type Zustand = 'ok' | 'laeuft' | 'aus' | 'warnung' | 'fehler';
	interface Pruefung {
		titel: string;
		zustand: Zustand;
		satz: string;
		detail?: string;
		/** Was man tun kann, wenn etwas nicht stimmt */
		loesung?: string;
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
		if (s.frei === null || !s.gesamt)
			return {
				titel,
				zustand: 'warnung',
				satz: t('Der freie Platz liess sich nicht lesen.'),
				detail: s.pfad,
				loesung: t('Prüfe in Unraid beim Container Pictscher, ob dieser Ordner richtig eingebunden ist (Docker → Pictscher → Bearbeiten).'),
				symbol: 'extern'
			};
		const anteil = s.frei / s.gesamt;
		const zustand: Zustand = anteil < 0.05 || s.frei < 5 * 1024 ** 3 ? 'fehler' : anteil < 0.15 ? 'warnung' : 'ok';
		const satz =
			zustand === 'fehler'
				? t('Fast voll: nur noch {frei} frei. Bald lassen sich keine Fotos mehr speichern.', { frei: bytes(s.frei) })
				: zustand === 'warnung'
					? t('Wird knapp: noch {frei} von {gesamt} frei.', { frei: bytes(s.frei), gesamt: bytes(s.gesamt) })
					: t('{frei} von {gesamt} frei.', { frei: bytes(s.frei), gesamt: bytes(s.gesamt) });
		const loesung =
			zustand === 'ok'
				? undefined
				: s.was === 'bibliothek'
					? t('Platz schaffen: Papierkorb leeren, unter «Duplikate» doppelte Fotos entfernen oder eine grössere Festplatte einbauen.')
					: t('Vorschaubilder brauchen wenig Platz, aber sie liegen auf demselben Laufwerk. Dort andere Dateien aufräumen oder den Ordner «Daten» auf ein Laufwerk mit mehr Platz legen.');
		return { titel, zustand, satz, detail: s.pfad, loesung, symbol: 'extern' };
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
			loesung: z.datenbank.erreichbar
				? undefined
				: t('In Unraid unter Docker den Pictscher-Container neu starten (bei einer eigenen Datenbank deren Container). Klappt es nicht, zeigt das Log den Grund (Symbol anklicken → Logs).'),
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
				loesung: z.ki.erreichbar
					? undefined
					: t('In Unraid den Container pictscher-ki neu starten. Bleibt er rot, die KI-Adresse beim Container Pictscher prüfen und das Log von pictscher-ki ansehen.'),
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
			loesung: !z.ffmpeg.vorhanden
				? t('ffmpeg gehört ins Image von Pictscher. In Unraid unter Docker bei Pictscher «Force Update» wählen, damit das Image neu geladen wird.')
				: hw === 'gestört'
					? t('In Unraid beim Container Pictscher (Bearbeiten) prüfen, ob «Grafikeinheit (Videos)» auf /dev/dri steht. Bei Intel-Prozessoren hilft das Plugin «Intel GPU TOP». Hat das NAS keine Grafikeinheit, das Feld leeren: Dann versucht Pictscher es nicht mehr, und die Meldung verschwindet.')
					: undefined,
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
			loesung: kaputt
				? t('Unten bei «Letzte Fehler» steht zu jeder Meldung, was sie bedeutet. Nach einem Update lohnt sich «Nochmals versuchen»: Dann verarbeitet Pictscher diese Dateien neu.')
				: undefined,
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
	/** Was eine Fehlermeldung bedeutet und was man tun kann. */
	function fehlerLoesung(art: string, text: string): string {
		if (/No space left|ENOSPC/i.test(text)) return t('Der Speicher ist voll. Platz schaffen, dann «Nochmals versuchen».');
		if (/EACCES|EPERM|permission denied/i.test(text))
			return t('Pictscher darf diese Datei nicht lesen. In Unraid die Rechte des Ordners richten (Tools → New Permissions) und danach «Nochmals versuchen».');
		if (/ENOENT|no such file/i.test(text))
			return t('Die Datei oder der Ordner war beim Bearbeiten nicht mehr da (verschoben, umbenannt oder gelöscht). Meist harmlos: Beim nächsten Durchlauf ist es erledigt.');
		if (/Too many packets buffered/i.test(text)) return t('Ab Version 0.4.8 behoben. «Nochmals versuchen» wandelt das Video neu um.');
		if (/moov atom not found|Invalid data found|End of file|corrupt/i.test(text))
			return t('Das Video ist unvollständig oder beschädigt, etwa nach einer abgebrochenen Aufnahme oder Kopie. Wenn es noch auf dem Handy liegt, nochmals kopieren, sonst löschen.');
		if (/image files read|kein Vorschaubild/i.test(text))
			return t('In dieser RAW-Datei steckt kein Vorschaubild. Ab Version 0.4.8 versucht Pictscher weitere Wege; «Nochmals versuchen» startet neu.');
		if (/Zeitlimit|timed? ?out/i.test(text))
			return t('Das hat zu lange gedauert, meist ein sehr langes Video oder ein ausgelastetes NAS. Später «Nochmals versuchen».');
		if (/zu gross/i.test(text)) return t('Das Bild ist zu gross für eine Vorschau. Das Original lässt sich trotzdem öffnen und herunterladen.');
		if (art === 'vorschau' && /ffmpeg/i.test(text))
			return t('Aus diesem Video liess sich kein Standbild holen, meist ist es beschädigt. Ob es trotzdem abspielt, zeigt ein Klick darauf.');
		if (art === 'video') return t('Das Video liess sich nicht umwandeln. Das Original bleibt unverändert und lässt sich herunterladen.');
		return t('Unbekannter Fehler. Die ganze Meldung steht im Log von Pictscher (Unraid: Docker → Pictscher → Logs).');
	}

	let wiederholtGerade = $state(false);
	async function wiederholen() {
		wiederholtGerade = true;
		try {
			const r = await post<{ vorschau: number; video: number; ki: number }>('/system/fehler-wiederholen');
			const n = r.vorschau + r.video + r.ki;
			melden(
				n === 0
					? t('Fehlerliste geleert. Es gab keine Dateien, die nochmals verarbeitet werden müssen.')
					: n === 1
						? t('1 Datei wird nochmals verarbeitet.')
						: t('{n} Dateien werden nochmals verarbeitet.', { n: zahl(n) })
			);
			await laden();
		} catch (f) {
			fehlerMelden(f);
		} finally {
			wiederholtGerade = false;
		}
	}

	const WARUM: Record<string, string> = $derived({
		vorschau: t('Macht kleine Vorschaubilder, damit die Übersicht schnell lädt.'),
		video: t('Wandelt Videos um, damit sie im Browser und auf dem Handy flüssig laufen. Braucht am meisten Rechenleistung.'),
		ki: t('Erkennt Gesichter und Inhalte für die Suche.'),
		abgleich: t('Übernimmt Änderungen aus den Ordnern auf dem NAS.'),
		vollscan: t('Durchsucht alle Ordner nach neuen oder geänderten Dateien.')
	});
	const PROZESS: Record<string, string> = $derived({
		server: t('Pictscher (Server)'),
		ffmpeg: t('ffmpeg (Videos und Standbilder)'),
		exiftool: t('exiftool (Aufnahmedaten lesen)')
	});

	function seitText(sekunden: number | null): string {
		if (sekunden == null) return '–';
		if (sekunden < 60) return t('{n} s', { n: sekunden });
		if (sekunden < 3600) return t('{n} min', { n: Math.round(sekunden / 60) });
		if (sekunden < 86_400) return t('{n} h', { n: Math.round(sekunden / 3600) });
		return t('{n} Tg.', { n: Math.round(sekunden / 86_400) });
	}
	const sekundenSeit = (iso: string | null) => (iso ? Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 1000)) : null);

	const v = $derived(z?.verbrauch ?? null);
	/** Arbeitsspeicher: gegen die Grenze des Containers, sonst gegen den ganzen Speicher des NAS */
	const speicherGrenze = $derived(v ? (v.speicher.grenze ?? v.speicher.nasGesamt) : 0);
	const speicherAnteil = $derived(v && speicherGrenze ? v.speicher.belegt / speicherGrenze : 0);
	const laufendNachArt = $derived.by(() => {
		const m = new Map<string, { anzahl: number; seit: string | null }>();
		for (const a of z?.laufend ?? []) {
			const x = m.get(a.art);
			if (x) x.anzahl++;
			else m.set(a.art, { anzahl: 1, seit: a.seit });
		}
		return [...m.entries()];
	});
	/** Warum ist die Last hoch? Ein Satz, wenn es etwas zu sagen gibt. */
	const lastGrund = $derived.by(() => {
		if (!v || !z) return '';
		const ffmpeg = v.prozesse.filter((p) => p.art === 'ffmpeg').reduce((x, p) => x + p.cpu, 0);
		if (v.cpuProzent >= 30 && ffmpeg > 0 && z.ffmpeg.hardware !== 'aktiv')
			return t('Die Last kommt vor allem vom Umwandeln der Videos auf dem Prozessor. Mit der Grafikeinheit (/dev/dri) wäre sie viel kleiner. Wer es ruhiger mag: Einstellungen → Hintergrundarbeit auf «sanft».');
		if (v.cpuProzent >= 30) return t('Pictscher arbeitet gerade viel. Wer es ruhiger mag: Einstellungen → Hintergrundarbeit auf «sanft». Dann arbeitet es tagsüber mit Pausen und nachts zügig.');
		if (speicherAnteil >= 0.85) return t('Der Arbeitsspeicher wird knapp. Weniger parallele Vorschaubilder (Einstellung beim Container) oder mehr Speicher für den Container helfen.');
		return '';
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
					{#if p.loesung}
						<div class="loesung"><Symbol name="info" groesse={15} /><p><strong>{t('So geht es:')}</strong> {p.loesung}</p></div>
					{/if}
					{#if p.symbol === 'wiederherstellen' && Object.values(z.arbeit).some((a) => a.fehler > 0)}
						<button class="knopf" onclick={wiederholen} disabled={wiederholtGerade}><Symbol name="wiederherstellen" groesse={16} />{t('Nochmals versuchen')}</button>
					{/if}
				</Infokarte>
			{/each}

			<Infokarte kicker={t('Was Pictscher gerade tut')} breit>
				<div class="tut">
					{#if v}
						<div class="messwerte">
							<div class="messwert">
								<span class="leise klein">{t('Prozessor')}</span>
								<span class="gross">{zahl(Math.round(v.cpuProzent))} %</span>
								<span class="balken"><span style:width="{Math.min(100, v.cpuProzent)}%" class:hoch={v.cpuProzent >= 60}></span></span>
								<span class="leise klein">{t('von {n} Kernen', { n: v.kerne })}{#if v.systemLast}, {t('ganzes NAS: Last {last}', { last: v.systemLast[0].toLocaleString(gebiet()) })}{/if}</span>
							</div>
							<div class="messwert">
								<span class="leise klein">{t('Arbeitsspeicher')}</span>
								<span class="gross">{bytes(v.speicher.belegt)}</span>
								<span class="balken"><span style:width="{Math.min(100, speicherAnteil * 100)}%" class:hoch={speicherAnteil >= 0.85}></span></span>
								<span class="leise klein">
									{v.speicher.grenze
										? t('von {gesamt} (Grenze des Containers)', { gesamt: bytes(v.speicher.grenze) })
										: t('NAS: {frei} von {gesamt} frei', { frei: bytes(v.speicher.nasFrei), gesamt: bytes(v.speicher.nasGesamt) })}
								</span>
							</div>
						</div>
						{#if lastGrund}<div class="loesung"><Symbol name="info" groesse={15} /><p>{lastGrund}</p></div>{/if}
					{/if}

					<div class="spalte">
						<h3>{t('Aufgaben')}</h3>
						{#if !(z.uploads?.length) && !laufendNachArt.length}
							<p class="leise">{t('Gerade läuft nichts. Pictscher wartet auf neue Fotos.')}</p>
						{:else}
							<ul class="aufgaben">
								{#each z.uploads ?? [] as u (u.name + u.backup)}
									<li>
										<span class="was"><Symbol name={u.backup ? 'wolke' : 'hochladen'} groesse={16} />{u.backup ? t('Backup von {name}', { name: u.name }) : t('{name} lädt hoch', { name: u.name })}</span>
										<span class="leise klein">{u.dateien === 1 ? t('1 Datei angekommen') : t('{n} Dateien angekommen', { n: zahl(u.dateien) })} · {t('seit {zeit}', { zeit: seitText(sekundenSeit(u.seit)) })}</span>
										<span class="leise klein">{t('Fotos kommen vom Handy aufs NAS. Danach entstehen Vorschaubilder.')}</span>
									</li>
								{/each}
								{#each laufendNachArt as [art, l] (art)}
									<li>
										<span class="was"><Symbol name="wiederherstellen" groesse={16} />{ARBEIT[art] ?? art}{#if l.anzahl > 1} ×{l.anzahl}{/if}</span>
										<span class="leise klein">
											{t('seit {zeit}', { zeit: seitText(sekundenSeit(l.seit)) })}{#if art in z.arbeit && z.arbeit[art as keyof Systemzustand['arbeit']].offen > l.anzahl} · {t('{n} warten noch', { n: zahl(z.arbeit[art as keyof Systemzustand['arbeit']].offen - l.anzahl) })}{/if}
										</span>
										{#if WARUM[art]}<span class="leise klein">{WARUM[art]}</span>{/if}
									</li>
								{/each}
							</ul>
						{/if}
					</div>

					{#if v?.prozesse.length}
						<div class="spalte">
							<h3>{t('Prozesse')}</h3>
							<table class="prozesse">
								<thead>
									<tr><th>{t('Name')}</th><th class="zahlspalte">{t('Prozessor')}</th><th class="zahlspalte">{t('Speicher')}</th><th class="zahlspalte">{t('Läuft seit')}</th></tr>
								</thead>
								<tbody>
									{#each v.prozesse as p (p.pid)}
										<tr>
											<td>{PROZESS[p.art] ?? p.name}</td>
											<td class="zahlspalte mono">{p.cpu.toLocaleString(gebiet())} %</td>
											<td class="zahlspalte mono">{bytes(p.bytes)}</td>
											<td class="zahlspalte mono">{seitText(p.seitSekunden)}</td>
										</tr>
									{/each}
								</tbody>
							</table>
							<p class="leise klein">{t('100 % beim Prozessor heisst: ein Kern voll ausgelastet. Die Datenbank und die KI laufen in eigenen Containern und sind hier nicht dabei.')}</p>
						</div>
					{/if}
				</div>
			</Infokarte>

			<Infokarte kicker={t('Letzte Fehler')} breit>
				{#if z.fehler.length}
					<ol class="fehlerliste">
						{#each z.fehler as f, i (i)}
							<li>
								<span class="wann leise">{f.zeit ? zeitpunkt(f.zeit) : '–'}</span>
								<span class="was">{ARBEIT[f.art] ?? f.art}</span>
								<span class="text mono">{f.text || t('ohne Meldung')}</span>
								<span class="rat"><Symbol name="info" groesse={14} />{fehlerLoesung(f.art, f.text)}</span>
							</li>
						{/each}
					</ol>
					<div class="fuss">
						<p class="leise klein">{t('Pfade und Dateinamen sind weggekürzt. Die ganze Meldung steht im Protokoll des Servers (Docker-Log).')}</p>
						<button class="knopf" onclick={wiederholen} disabled={wiederholtGerade}><Symbol name="wiederherstellen" groesse={16} />{t('Nochmals versuchen')}</button>
					</div>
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
	.rat {
		grid-column: 3;
		display: flex;
		gap: 6px;
		align-items: flex-start;
		font-size: 13px;
		color: var(--pz-text-leise);
	}
	.rat :global(svg) {
		flex: none;
		margin-top: 2px;
	}
	.loesung {
		display: flex;
		gap: 8px;
		align-items: flex-start;
		padding: 10px 12px;
		border-radius: 10px;
		background: color-mix(in srgb, var(--pz-flaeche) 75%, transparent);
		font-size: 14px;
	}
	.loesung :global(svg) {
		flex: none;
		margin-top: 3px;
		color: var(--pz-akzent);
	}
	.fuss {
		display: flex;
		flex-wrap: wrap;
		gap: 12px;
		align-items: center;
		justify-content: space-between;
		margin-top: 8px;
	}
	.knopf {
		justify-self: start;
	}
	.tut {
		display: grid;
		gap: 22px;
	}
	.messwerte {
		display: grid;
		grid-template-columns: repeat(auto-fit, minmax(240px, 1fr));
		gap: 18px;
	}
	.messwert {
		display: grid;
		gap: 6px;
	}
	.gross {
		font: 600 var(--pz-text-xl) var(--pz-font);
	}
	.balken {
		height: 8px;
		border-radius: 999px;
		background: color-mix(in srgb, var(--pz-linie) 80%, transparent);
		overflow: hidden;
	}
	.balken span {
		display: block;
		height: 100%;
		border-radius: inherit;
		background: var(--pz-ok);
		transition: width 0.6s ease;
	}
	.balken span.hoch {
		background: var(--pz-akzent);
	}
	.spalte {
		display: grid;
		gap: 10px;
	}
	.spalte h3 {
		font: 500 12px var(--pz-mono);
		text-transform: uppercase;
		letter-spacing: 0.08em;
		color: var(--pz-text-leise);
	}
	.aufgaben {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
		gap: 12px;
	}
	.aufgaben li {
		display: grid;
		gap: 2px;
	}
	.aufgaben .was {
		display: flex;
		align-items: center;
		gap: 8px;
		font-weight: 600;
	}
	.prozesse {
		width: 100%;
		border-collapse: collapse;
		font-size: 14px;
	}
	.prozesse th {
		text-align: left;
		font: 500 12px var(--pz-font);
		color: var(--pz-text-leise);
		padding: 0 8px 6px 0;
	}
	.prozesse td {
		padding: 7px 8px 7px 0;
		border-top: 1px solid color-mix(in srgb, var(--pz-linie) 70%, transparent);
	}
	.zahlspalte {
		text-align: right !important;
		white-space: nowrap;
	}
	@media (max-width: 860px) {
		main {
			padding: 18px 12px 80px;
		}
		.fehlerliste li {
			grid-template-columns: 1fr;
		}
		.rat {
			grid-column: 1;
		}
	}
</style>
