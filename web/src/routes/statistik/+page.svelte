<script lang="ts">
	import { get } from '../../lib/api';
	import { anzahl, bytes, datum, monat, zahl } from '../../lib/format';
	import Infokarte from '../../lib/Infokarte.svelte';
	import Punktzahl from '../../lib/Punktzahl.svelte';
	import { bereichName, t } from '../../lib/sprache.svelte';
	import { fehlerMelden, zustand } from '../../lib/zustand.svelte';

	/** Antwort von GET /api/statistik. Der Server zählt nur, was ich sehen darf (auch als Admin). */
	interface Statistik {
		fotos: number;
		videos: number;
		bytes: number;
		favoriten: number;
		ohneDatum: number;
		mitOrt: number;
		zeitraum: { von: string | null; bis: string | null };
		bereiche: { art: string; name: string; anzahl: number; fotos: number; videos: number; bytes: number }[];
		backup: { anzahl: number; bytes: number };
		jahre: { jahr: number; anzahl: number }[];
		kameras: { name: string; anzahl: number }[];
		orte: number;
		laender: number;
		leute: number;
		tage: { tag: string; anzahl: number }[];
		neu: { monat: string; anzahl: number }[];
	}

	let s = $state<Statistik | null>(null);
	let fehler = $state('');

	$effect(() => {
		void zustand.aenderung;
		get<Statistik>('/statistik').then(
			(r) => (s = r),
			(f) => {
				fehler = f instanceof Error ? f.message : String(f);
				fehlerMelden(f);
			}
		);
	});

	const gesamt = $derived(s ? s.fotos + s.videos : 0);

	/** Bytes als Zahl und Einheit getrennt, damit die Zahl in Punktschrift erscheinen kann. */
	function bytesTeile(n: number): { zahl: string; einheit: string } {
		const text = bytes(n);
		const i = text.lastIndexOf(' ');
		return { zahl: text.slice(0, i), einheit: text.slice(i + 1) };
	}

	function anteil(teil: number, ganz: number): string {
		if (!ganz) return '0 %';
		const p = (teil / ganz) * 100;
		return `${p < 1 && p > 0 ? '<1' : Math.round(p)} %`;
	}

	// ── Speicher nach Bereich: ein Balken, Farbe folgt dem Bereich (feste Reihenfolge nach Art), höchstens 6 ──
	const ART_REIHE: Record<string, number> = { eigen: 0, familie: 1, backup: 2, gemeinsam: 3, extern: 4, geteilt: 5 };
	const segmente = $derived.by(() => {
		if (!s) return [];
		const nachGroesse = [...s.bereiche].sort((a, b) => b.bytes - a.bytes);
		const behalten = nachGroesse.slice(0, nachGroesse.length > 6 ? 5 : 6);
		const rest = nachGroesse.slice(behalten.length);
		const liste = behalten
			.toSorted((a, b) => (ART_REIHE[a.art] ?? 9) - (ART_REIHE[b.art] ?? 9) || a.name.localeCompare(b.name))
			.map((b, i) => ({ name: bereichName(b), anzahl: b.anzahl, bytes: b.bytes, farbe: `var(--reihe-${i})` }));
		if (rest.length) {
			liste.push({
				name: t('Weitere ({n})', { n: rest.length }),
				anzahl: rest.reduce((x, b) => x + b.anzahl, 0),
				bytes: rest.reduce((x, b) => x + b.bytes, 0),
				farbe: 'var(--pz-graphit-400)'
			});
		}
		return liste;
	});

	// ── Fotos pro Jahr ──
	const jahre = $derived.by(() => {
		if (!s?.jahre.length) return [];
		// Lücken füllen, damit leere Jahre als leere Säule sichtbar sind
		const von = s.jahre[0].jahr;
		const bis = s.jahre.at(-1)!.jahr;
		const nach = new Map(s.jahre.map((j) => [j.jahr, j.anzahl]));
		if (bis - von > 80) return s.jahre; // Ausreisser (falsches Kameradatum): nicht 100 leere Säulen zeigen
		return Array.from({ length: bis - von + 1 }, (_, i) => ({ jahr: von + i, anzahl: nach.get(von + i) ?? 0 }));
	});
	const jahrMax = $derived(Math.max(1, ...jahre.map((j) => j.anzahl)));
	const jahrSchritt = $derived(Math.max(1, Math.ceil(jahre.length / 12)));

	// ── Neu dazugekommen (12 Monate), als Linie ──
	const neuMax = $derived(Math.max(1, ...(s?.neu.map((n) => n.anzahl) ?? [])));
	const linie = $derived.by(() => {
		if (!s) return { pfad: '', flaeche: '' };
		const n = s.neu.length;
		const punkte = s.neu.map((m, i) => [((i + 0.5) / n) * 100, 100 - (m.anzahl / neuMax) * 88]);
		const pfad = punkte.map(([x, y], i) => `${i ? 'L' : 'M'}${x.toFixed(2)},${y.toFixed(2)}`).join(' ');
		return { pfad, flaeche: `${pfad} L${punkte.at(-1)![0].toFixed(2)},100 L${punkte[0][0].toFixed(2)},100 Z` };
	});
	const neuSumme = $derived(s?.neu.reduce((x, m) => x + m.anzahl, 0) ?? 0);

	const kameraMax = $derived(Math.max(1, ...(s?.kameras.map((k) => k.anzahl) ?? [])));

	function kurzMonat(schluessel: string): string {
		return monat(schluessel).split(' ')[0].slice(0, 3);
	}
</script>

<svelte:head><title>{t('Statistik')} · pictscher</title></svelte:head>

<main>
	<header>
		<p class="kicker">{t('Deine Sammlung')}</p>
		<h1>{t('Statistik')}</h1>
		<p class="leise">{t('Gezählt wird nur, was du sehen darfst. Private Bereiche und Handy-Backups anderer Personen zählen nicht mit.')}</p>
	</header>

	{#if fehler && !s}
		<p class="fehlertext">{fehler}</p>
	{:else if !s}
		<p class="leise">{t('Lädt …')}</p>
	{:else if !gesamt}
		<Infokarte kicker={t('Noch leer')}>
			<h2>{t('Noch keine Fotos')}</h2>
			<p class="leise">{t('Sobald Fotos da sind, siehst du hier, wie viele es sind und woher sie kommen.')}</p>
		</Infokarte>
	{:else}
		<div class="raster">
			<Infokarte kicker={t('Fotos und Videos')} stimmung="bernstein" breit>
				<div class="held">
					<Punktzahl text={zahl(gesamt)} punkt={9} />
					<div class="held-text">
						<p class="gross">{anzahl(s.fotos, 'Foto', 'Fotos')} · {anzahl(s.videos, 'Video', 'Videos')}</p>
						{#if s.zeitraum.von && s.zeitraum.bis}
							<p class="leise">{t('Aufgenommen zwischen {von} und {bis}.', { von: datum(s.zeitraum.von), bis: datum(s.zeitraum.bis) })}</p>
						{/if}
						{#if s.ohneDatum}<p class="leise">{t('{n} ohne Aufnahmedatum.', { n: zahl(s.ohneDatum) })}</p>{/if}
					</div>
				</div>
			</Infokarte>

			<Infokarte kicker={t('Speicherplatz nach Bereich')} breit>
				{@const b = bytesTeile(s.bytes)}
				<div class="zeile-gross">
					<Punktzahl text={b.zahl} punkt={6} /><span class="einheit">{b.einheit}</span>
					<span class="leise">{t('belegen deine sichtbaren Fotos und Videos')}</span>
				</div>
				<div class="balken" role="img" aria-label={t('Aufteilung des Speicherplatzes nach Bereich')}>
					{#each segmente as seg (seg.name)}
						{#if seg.bytes > 0}
							<span class="segment" style:flex-grow={seg.bytes} style:background={seg.farbe} title="{seg.name}: {bytes(seg.bytes)}"></span>
						{/if}
					{/each}
				</div>
				<ul class="legende">
					{#each segmente as seg (seg.name)}
						<li>
							<span class="punkt" style:background={seg.farbe}></span>
							<span class="name">{seg.name}</span>
							<span class="leise">{anzahl(seg.anzahl, 'Datei', 'Dateien')}</span>
							<span class="wert">{bytes(seg.bytes)}</span>
							<span class="leise anteil">{anteil(seg.bytes, s.bytes)}</span>
						</li>
					{/each}
				</ul>
			</Infokarte>

			<Infokarte kicker={t('Personen')} stimmung="blau">
				<Punktzahl text={zahl(s.leute)} />
				<p class="leise">{s.leute ? t('Erkannte Personen auf deinen Fotos.') : t('Noch niemand erkannt. Das macht die KI, wenn sie eingerichtet ist.')}</p>
				<a class="knopf" href="/leute">{t('Personen ansehen')}</a>
			</Infokarte>

			<Infokarte kicker={t('Orte')} stimmung="tuerkis">
				<Punktzahl text={zahl(s.orte)} />
				<p class="leise">{t('Orte in {n} Ländern. {m} Fotos haben eine Ortsangabe.', { n: zahl(s.laender), m: zahl(s.mitOrt) })}</p>
				<a class="knopf" href="/orte">{t('Orte ansehen')}</a>
			</Infokarte>

			<Infokarte kicker={t('Handy-Backup')} stimmung="magenta">
				<Punktzahl text={zahl(s.backup.anzahl)} />
				<p class="leise">
					{s.backup.anzahl
						? t('Dateien aus deinem Handy-Backup, zusammen {groesse}.', { groesse: bytes(s.backup.bytes) })
						: t('Noch nichts vom Handy gesichert. Das geht mit der Pictscher-App.')}
				</p>
			</Infokarte>

			<Infokarte kicker={t('Favoriten')} stimmung="bernstein">
				<Punktzahl text={zahl(s.favoriten)} />
				<p class="leise">{t('Mit dem Stern markiert.')}</p>
				<a class="knopf" href="/favoriten">{t('Favoriten ansehen')}</a>
			</Infokarte>

			{#if jahre.length}
				<Infokarte kicker={t('Fotos pro Jahr')} breit>
					<div class="saeulen" aria-hidden="true">
						{#each jahre as j, i (j.jahr)}
							<div class="saeule">
								<span class="tipp">{j.jahr} · {anzahl(j.anzahl, 'Datei', 'Dateien')}</span>
								<span class="stab" style:height="{(j.anzahl / jahrMax) * 100}%"></span>
								<span class="achse" class:leer={i % jahrSchritt !== 0 && i !== jahre.length - 1}>{j.jahr}</span>
							</div>
						{/each}
					</div>
					<table class="nur-vorlesen">
						<caption>{t('Fotos pro Jahr')}</caption>
						<tbody>
							{#each jahre as j (j.jahr)}<tr><th>{j.jahr}</th><td>{zahl(j.anzahl)}</td></tr>{/each}
						</tbody>
					</table>
				</Infokarte>
			{/if}

			<Infokarte kicker={t('Neu dazugekommen')} breit>
				<p class="leise">{t('In den letzten 12 Monaten kamen {n} Dateien dazu.', { n: zahl(neuSumme) })}</p>
				<div class="linie" aria-hidden="true">
					<svg viewBox="0 0 100 100" preserveAspectRatio="none">
						<line x1="0" x2="100" y1="100" y2="100" class="grund" />
						<path d={linie.flaeche} class="flaeche" />
						<path d={linie.pfad} class="strich" vector-effect="non-scaling-stroke" />
					</svg>
					<div class="spalten">
						{#each s.neu as m (m.monat)}
							<div class="spalte">
								<span class="punkt-hoch" style:bottom="{(m.anzahl / neuMax) * 0.88 * 158 + 19}px"></span>
								<span class="tipp">{monat(m.monat)} · {zahl(m.anzahl)}</span>
								<span class="achse">{kurzMonat(m.monat)}</span>
							</div>
						{/each}
					</div>
				</div>
				<table class="nur-vorlesen">
					<caption>{t('Neu dazugekommen')}</caption>
					<tbody>
						{#each s.neu as m (m.monat)}<tr><th>{monat(m.monat)}</th><td>{zahl(m.anzahl)}</td></tr>{/each}
					</tbody>
				</table>
			</Infokarte>

			{#if s.kameras.length}
				<Infokarte kicker={t('Meistgenutzte Kameras')}>
					<ol class="rangliste">
						{#each s.kameras as k (k.name)}
							<li>
								<span class="name">{k.name}</span>
								<span class="wert">{zahl(k.anzahl)}</span>
								<span class="spur"><span style:width="{(k.anzahl / kameraMax) * 100}%"></span></span>
							</li>
						{/each}
					</ol>
				</Infokarte>
			{/if}

			{#if s.tage.length}
				<Infokarte kicker={t('Fleissigste Tage')}>
					<ol class="tage">
						{#each s.tage as d (d.tag)}
							<li><span>{datum(`${d.tag}T00:00:00Z`)}</span><span class="wert">{anzahl(d.anzahl, 'Datei', 'Dateien')}</span></li>
						{/each}
					</ol>
				</Infokarte>
			{/if}
		</div>
	{/if}
</main>

<style>
	main {
		/* Farben für die Bereiche im Speicherbalken (geprüft auf Farbsehschwächen, hell und dunkel) */
		--reihe-0: #c2560f;
		--reihe-1: #4f5fe8;
		--reihe-2: #0e9384;
		--reihe-3: #b23fd0;
		--reihe-4: #d63b57;
		--reihe-5: #7a6a12;
		padding: 32px 32px 80px;
		max-width: 1180px;
		display: grid;
		gap: 24px;
	}
	:global(:root[data-theme='dunkel']) main {
		--reihe-0: #e8732a;
		--reihe-1: #6f7ff5;
		--reihe-2: #139e8f;
		--reihe-3: #b85fd6;
		--reihe-4: #e5506b;
		--reihe-5: #b0901c;
	}
	@media (prefers-color-scheme: dark) {
		:global(:root:not([data-theme='hell'])) main {
			--reihe-0: #e8732a;
			--reihe-1: #6f7ff5;
			--reihe-2: #139e8f;
			--reihe-3: #b85fd6;
			--reihe-4: #e5506b;
			--reihe-5: #b0901c;
		}
	}
	header {
		display: grid;
		gap: 6px;
		max-width: 680px;
	}
	.raster {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(250px, 1fr));
		gap: 18px;
	}
	.held {
		display: flex;
		flex-wrap: wrap;
		align-items: flex-end;
		gap: 20px 32px;
	}
	.held-text {
		display: grid;
		gap: 4px;
	}
	.gross {
		font-size: var(--pz-text-lg);
		font-weight: 600;
		letter-spacing: -0.01em;
	}
	.zeile-gross {
		display: flex;
		flex-wrap: wrap;
		align-items: flex-end;
		gap: 8px 12px;
	}
	.einheit {
		font: 600 var(--pz-text-lg) var(--pz-font);
	}
	.balken {
		display: flex;
		gap: 2px;
		height: 14px;
		border-radius: 999px;
		overflow: hidden;
		background: var(--pz-flaeche-2);
	}
	.segment {
		flex-basis: 0;
		min-width: 4px;
	}
	.legende,
	.rangliste,
	.tage {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
	}
	.legende li {
		display: grid;
		grid-template-columns: 12px minmax(0, 1fr) auto auto 48px;
		align-items: center;
		gap: 12px;
		padding: 9px 0;
		border-top: 1px solid color-mix(in srgb, var(--pz-linie) 70%, transparent);
	}
	.legende .punkt {
		width: 12px;
		height: 12px;
		border-radius: 50%;
	}
	.name {
		min-width: 0;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
		font-weight: 500;
	}
	.wert {
		font-variant-numeric: tabular-nums;
		font-weight: 600;
		text-align: right;
	}
	.anteil {
		text-align: right;
		font-variant-numeric: tabular-nums;
	}
	.knopf {
		justify-self: start;
	}

	/* Säulen: Fotos pro Jahr */
	.saeulen {
		display: flex;
		align-items: stretch;
		gap: 3px;
		height: 200px;
		padding-top: 28px;
	}
	.saeule {
		position: relative;
		flex: 1;
		min-width: 0;
		display: flex;
		flex-direction: column;
		justify-content: flex-end;
		align-items: center;
	}
	.stab {
		width: 100%;
		max-width: 36px;
		min-height: 2px;
		border-radius: 4px 4px 0 0;
		background: var(--pz-akzent);
		opacity: 0.85;
	}
	.saeule:hover .stab {
		opacity: 1;
	}
	.achse {
		margin-top: 6px;
		font: 500 12px var(--pz-mono);
		color: var(--pz-text-leise);
		white-space: nowrap;
	}
	.achse.leer {
		visibility: hidden;
	}
	.tipp {
		position: absolute;
		bottom: calc(100% - 22px);
		left: 50%;
		translate: -50% 0;
		z-index: 2;
		padding: 4px 10px;
		border-radius: 999px;
		background: var(--pz-night);
		color: var(--pz-paper);
		font: 500 12px var(--pz-font);
		white-space: nowrap;
		pointer-events: none;
		opacity: 0;
		transition: opacity var(--pz-dauer) var(--pz-kurve);
	}
	.saeule:hover .tipp,
	.spalte:hover .tipp {
		opacity: 1;
	}

	/* Linie: neu dazugekommen */
	.linie {
		position: relative;
		height: 190px;
		padding-bottom: 24px;
	}
	.linie svg {
		position: absolute;
		inset: 8px 0 24px;
		width: 100%;
		height: calc(100% - 32px);
		overflow: visible;
	}
	.grund {
		stroke: var(--pz-linie);
		stroke-width: 1;
		vector-effect: non-scaling-stroke;
	}
	.flaeche {
		fill: color-mix(in srgb, var(--pz-blende-blau) 14%, transparent);
	}
	.strich {
		fill: none;
		stroke: var(--reihe-1);
		stroke-width: 2;
		stroke-linejoin: round;
	}
	.spalten {
		position: absolute;
		inset: 8px 0 0;
		display: flex;
	}
	.spalte {
		position: relative;
		flex: 1;
		display: flex;
		flex-direction: column;
		justify-content: flex-end;
		align-items: center;
	}
	.spalte .achse {
		margin: 0;
	}
	.spalte .tipp {
		bottom: auto;
		top: -6px;
	}
	.punkt-hoch {
		position: absolute;
		left: 50%;
		width: 10px;
		height: 10px;
		margin-left: -5px;
		border-radius: 50%;
		background: var(--reihe-1);
		box-shadow: 0 0 0 2px var(--pz-flaeche);
		opacity: 0;
		transition: opacity var(--pz-dauer) var(--pz-kurve);
	}
	.spalte:hover .punkt-hoch {
		opacity: 1;
	}

	/* Ranglisten */
	.rangliste li {
		display: grid;
		grid-template-columns: minmax(0, 1fr) auto;
		gap: 4px 12px;
		padding: 8px 0;
	}
	.spur {
		grid-column: 1 / -1;
		height: 6px;
		border-radius: 999px;
		background: color-mix(in srgb, var(--pz-text) 8%, transparent);
		overflow: hidden;
	}
	.spur span {
		display: block;
		height: 100%;
		border-radius: 999px;
		background: var(--pz-akzent);
	}
	.tage li {
		display: flex;
		justify-content: space-between;
		gap: 12px;
		padding: 9px 0;
		border-top: 1px solid color-mix(in srgb, var(--pz-linie) 70%, transparent);
	}
	.tage li:first-child {
		border-top: 0;
	}
	@media (max-width: 860px) {
		main {
			padding: 18px 12px 80px;
		}
		.legende li {
			grid-template-columns: 12px minmax(0, 1fr) auto;
		}
		.legende li > .leise:not(.anteil),
		.legende .anteil {
			display: none;
		}
	}
	@media (prefers-reduced-motion: reduce) {
		.tipp,
		.punkt-hoch {
			transition: none;
		}
	}
</style>
