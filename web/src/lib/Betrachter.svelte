<script lang="ts">
	import { get, gesichtUrl, grosserBildschirm, originalUrl, patch, post, videoUrl, vorschauUrl } from './api';
	import Diashow from './Diashow.svelte';
	import { menueZeigen } from './rechtsklick.svelte';
	import { bytes, datumZeit } from './format';
	import Symbol from './Symbol.svelte';
	import type { Krume, MediumDetails, MediumKurz } from './typen';
	import { t } from './sprache.svelte';
	import { fehlerMelden, geaendert, melden, ordnerName } from './zustand.svelte';

	/**
	 * Vollbild-Betrachter: Pfeiltasten/Wischen blättern, Esc schliesst, I = Infos, F = Favorit.
	 * Zeigt für Fotos das grosse Vorschaubild (schnell, auch für HEIC/RAW), Original per Download.
	 */
	let {
		medien,
		index = $bindable(null),
		darfLoeschen = false,
		darfFavorit = true,
		still = false,
		diashowAb = $bindable(null)
	}: {
		medien: MediumKurz[];
		index?: number | null;
		darfLoeschen?: boolean;
		/** Favorit setzen braucht Bearbeitungsrecht; wo die Seite weiss, dass es fehlt, gar nicht erst anbieten. */
		darfFavorit?: boolean;
		/** Nach dem Löschen nicht alles neu laden lassen (die Liste dahinter nimmt das Foto selbst heraus). */
		still?: boolean;
		diashowAb?: number | null;
	} = $props();

	// Auf 4K-Fernsehern und Beamern: erst die normale Vorschau zeigen, dann die scharfe 4K-Fassung nachladen
	const scharfLaden = grosserBildschirm();
	let scharf: { id: string; src: string } | null = $state(null);
	$effect(() => {
		const aktuell = m;
		if (!scharfLaden || !aktuell || aktuell.art === 'video') return;
		const src = vorschauUrl(aktuell, 'uhd');
		const bild = new Image();
		bild.onload = () => {
			if (m?.id === aktuell.id) scharf = { id: aktuell.id, src };
		};
		bild.src = src;
	});

	const m = $derived(index !== null ? medien[index] : null);
	let infoOffen = $state(false);
	let details: (MediumDetails & { brotkrumen?: Krume[] }) | null = $state(null);
	interface KiInfo {
		gesichter: { id: number; person: { id: string; name: string | null } | null }[];
		ort: string | null;
		land: string | null;
		bildtext: string | null;
	}
	let ki: KiInfo | null = $state(null);
	let benennen: number | null = $state(null);
	let neuerName = $state('');

	async function gesichtBenennen(e: SubmitEvent, gesichtId: number) {
		e.preventDefault();
		const name = neuerName.trim();
		if (!name || !m) return;
		try {
			await patch(`/gesichter/${gesichtId}`, { name });
			benennen = null;
			neuerName = '';
			ki = await get<KiInfo>(`/medien/${m.id}/ki`);
			geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}
	let startX = 0;

	$effect(() => {
		const aktuell = m;
		details = null;
		ki = null;
		benennen = null;
		if (!aktuell || !infoOffen) return;
		get<KiInfo>(`/medien/${aktuell.id}/ki`)
			.then((r) => {
				if (m?.id === aktuell.id) ki = r;
			})
			.catch(() => {});
		get<{ medium: MediumDetails; ordner: { brotkrumen: Krume[] } }>(`/medien/${aktuell.id}`)
			.then((r) => {
				if (m?.id === aktuell.id) details = { ...r.medium, brotkrumen: r.ordner.brotkrumen };
			})
			.catch(fehlerMelden);
	});

	// Nachbarn vorladen, damit das Blättern sofort geht
	$effect(() => {
		if (index === null) return;
		for (const k of [index - 1, index + 1]) {
			const n = medien[k];
			if (n && n.art !== 'video') new Image().src = vorschauUrl(n, 'gross');
		}
	});

	function schliessen() {
		index = null;
	}
	function blaettern(r: number) {
		if (index === null) return;
		const neu = index + r;
		if (neu >= 0 && neu < medien.length) index = neu;
	}

	async function favorit() {
		if (!m || !darfFavorit) return;
		const neu = !m.favorit;
		try {
			await patch(`/medien/${m.id}`, { favorit: neu });
			m.favorit = neu;
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function weg() {
		if (!m || index === null) return;
		if (!confirm(t('„{name}“ in den Papierkorb legen?', { name: m.dateiname }))) return;
		try {
			const r = await post<{ anzahl: number }>('/medien/loeschen', { ids: [m.id] });
			if (r.anzahl === 0) {
				melden(t('Hier darfst du nichts löschen: die Fotos liegen in Ordnern, die du nur ansehen darfst.'));
				return;
			}
			const i = index;
			medien.splice(i, 1);
			index = medien.length ? Math.min(i, medien.length - 1) : null;
			melden(t('In den Papierkorb gelegt.'));
			if (!still) geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	/** Rechtsklick aufs grosse Bild: dieselben Dinge wie oben in der Leiste. */
	function bildMenue(e: MouseEvent) {
		if (!m || index === null) return;
		if ((e.target as HTMLElement).closest('button, a')) return;
		menueZeigen(e, [
			darfFavorit && { text: m.favorit ? t('Kein Favorit mehr') : t('Als Favorit'), symbol: 'stern', aktion: favorit },
			{ text: t('Diashow'), symbol: 'diashow', aktion: () => (diashowAb = index) },
			{ text: t('Original herunterladen'), symbol: 'herunterladen', href: originalUrl(m.id, true) },
			{ text: infoOffen ? t('Infos ausblenden') : t('Infos zeigen'), symbol: 'info', aktion: () => (infoOffen = !infoOffen) },
			'trenner',
			darfLoeschen && { text: t('In den Papierkorb'), symbol: 'papierkorb', gefahr: true, aktion: weg },
			'trenner',
			{ text: t('Schliessen'), symbol: 'schliessen', aktion: schliessen }
		]);
	}

	function taste(e: KeyboardEvent) {
		if (index === null || diashowAb !== null) return;
		if (e.target instanceof HTMLInputElement) return;
		if (e.key === 'Escape' || e.key === 'BrowserBack' || e.key === 'GoBack' || e.key === 'Backspace') schliessen();
		else if (e.key === 'ArrowRight') blaettern(1);
		else if (e.key === 'ArrowLeft') blaettern(-1);
		else if (e.key === 'i') infoOffen = !infoOffen;
		else if (e.key === 'f') favorit();
		else if (e.key === 's') diashowAb = index;
		else if (e.key === 'Delete' && darfLoeschen) weg();
		else return;
		e.preventDefault();
	}
</script>

<svelte:window onkeydown={taste} />

{#if m && index !== null}
	<div
		class="betrachter"
		role="dialog"
		aria-modal="true"
		aria-label={m.dateiname}
		tabindex="-1"
		ontouchstart={(e) => (startX = e.touches[0].clientX)}
		ontouchend={(e) => {
			const d = e.changedTouches[0].clientX - startX;
			if (Math.abs(d) > 60) blaettern(d < 0 ? 1 : -1);
		}}
	>
		<header>
			<button class="knopf still rund hell" onclick={schliessen} title={t('Schliessen (Esc)')}><Symbol name="schliessen" /></button>
			<div class="titel">
				<b>{m.dateiname}</b>
				<span>{datumZeit(m.aufgenommen_am)}</span>
			</div>
			<div class="werkzeuge">
				{#if darfFavorit}
					<button class="knopf still rund hell" class:an={m.favorit} onclick={favorit} title={t('Favorit (F)')}>
						<Symbol name="stern" gefuellt={m.favorit} />
					</button>
				{/if}
				<button class="knopf still rund hell" onclick={() => (diashowAb = index)} title={t('Diashow (S)')}><Symbol name="diashow" /></button>
				<a class="knopf still rund hell" href={originalUrl(m.id, true)} title={t('Original herunterladen')}><Symbol name="herunterladen" /></a>
				<button class="knopf still rund hell" class:an={infoOffen} onclick={() => (infoOffen = !infoOffen)} title={t('Infos (I)')}><Symbol name="info" /></button>
				{#if darfLoeschen}
					<button class="knopf still rund hell" onclick={weg} title={t('In den Papierkorb (Entf)')}><Symbol name="papierkorb" /></button>
				{/if}
			</div>
		</header>

		<div class="buehne" role="presentation" oncontextmenu={bildMenue}>
			{#key m.id}
				{#if m.art === 'video'}
					<!-- svelte-ignore a11y_media_has_caption -->
					<video src={videoUrl(m.id)} poster={vorschauUrl(m, 'gross')} controls autoplay playsinline></video>
				{:else}
					<img src={scharf?.id === m.id ? scharf.src : vorschauUrl(m, 'gross')} alt={m.dateiname} />
				{/if}
			{/key}
			{#if index > 0}
				<button class="pfeil links" onclick={() => blaettern(-1)} aria-label={t('Vorheriges')}><Symbol name="links" groesse={28} /></button>
			{/if}
			{#if index < medien.length - 1}
				<button class="pfeil rechts" onclick={() => blaettern(1)} aria-label={t('Nächstes')}><Symbol name="rechts" groesse={28} /></button>
			{/if}
		</div>

		{#if infoOffen}
			<aside class="info">
				<h3>{t('Infos')}</h3>
				{#if !details}
					<p class="leise">{t('Lädt …')}</p>
				{:else}
					<dl>
						<dt>{t('Datei')}</dt>
						<dd>{details.dateiname}<br /><span class="leise">{bytes(details.groesse)}{details.breite ? ` · ${details.breite} × ${details.hoehe}` : ''}</span></dd>
						<dt>{t('Aufgenommen')}</dt>
						<dd>{datumZeit(details.aufgenommen_am) || '–'}</dd>
						{#if details.brotkrumen}
							<dt>{t('Ordner')}</dt>
							<dd>
								<a href="/ordner/{details.brotkrumen.at(-1)?.id}" onclick={schliessen}>{details.brotkrumen.map((k) => ordnerName(k.id, k.name)).join(' / ')}</a>
							</dd>
						{/if}
						{#if ki?.gesichter.length}
							<dt>{t('Personen')}</dt>
							<dd class="gesichter">
								{#each ki.gesichter as g (g.id)}
									{#if g.person}
										<a class="chip" href="/leute/{g.person.id}" onclick={schliessen}><img src={gesichtUrl(g.id)} alt="" />{g.person.name ?? t('Unbenannt')}</a>
									{:else if benennen === g.id}
										<form class="chip" onsubmit={(e) => gesichtBenennen(e, g.id)}>
											<img src={gesichtUrl(g.id)} alt="" />
											<!-- svelte-ignore a11y_autofocus -->
											<input bind:value={neuerName} placeholder={t('Name')} autofocus aria-label={t('Name der Person')} />
										</form>
									{:else}
										<button class="chip" onclick={() => ((benennen = g.id), (neuerName = ''))}><img src={gesichtUrl(g.id)} alt="" />{t('Wer ist das?')}</button>
									{/if}
								{/each}
							</dd>
						{/if}
						{#if details.kamera_modell}
							<dt>{t('Kamera')}</dt>
							<dd>
								{[details.kamera_marke, details.kamera_modell].filter(Boolean).join(' ')}
								{#if details.objektiv}<br /><span class="leise">{details.objektiv}</span>{/if}
							</dd>
						{/if}
						{#if details.blende || details.belichtung || details.iso}
							<dt>{t('Belichtung')}</dt>
							<dd class="mono">
								{[details.blende && `ƒ/${details.blende}`, details.belichtung && `${details.belichtung} s`, details.iso && `ISO ${details.iso}`, details.brennweite && `${details.brennweite} mm`]
									.filter(Boolean)
									.join(' · ')}
							</dd>
						{/if}
						{#if details.breitengrad !== null && details.laengengrad !== null}
							<dt>{t('Ort')}</dt>
							<dd class="mono">
								{#if ki?.ort || ki?.land}<span class="ortname">{[ki.ort, ki.land].filter(Boolean).join(', ')}</span><br />{/if}
								<a href="https://www.openstreetmap.org/?mlat={details.breitengrad}&mlon={details.laengengrad}#map=15/{details.breitengrad}/{details.laengengrad}" target="_blank" rel="noreferrer"
									>{details.breitengrad.toFixed(5)}, {details.laengengrad.toFixed(5)}</a
								>
							</dd>
						{/if}
						{#if ki?.bildtext}
							<dt>{t('Text im Bild')}</dt>
							<dd class="bildtext">{ki.bildtext.length > 240 ? ki.bildtext.slice(0, 240) + ' …' : ki.bildtext}</dd>
						{/if}
						{#if details.art === 'video'}
							<dt>{t('Video')}</dt>
							<dd class="mono">{details.video_codec ?? '?'}{details.video_status === 'offen' ? ` · ${t('wird fürs Web umgewandelt …')}` : ''}</dd>
						{/if}
					</dl>
				{/if}
			</aside>
		{/if}
	</div>
{/if}

{#if diashowAb !== null && medien.length}
	<Diashow {medien} start={Math.min(diashowAb, medien.length - 1)} beenden={() => (diashowAb = null)} />
{/if}

<style>
	.betrachter {
		position: fixed;
		inset: 0;
		z-index: 50;
		background: var(--pz-betrachter);
		color: #f2f3ef;
		display: grid;
		grid-template-columns: 1fr auto;
		grid-template-rows: auto 1fr;
	}
	header {
		grid-column: 1 / -1;
		display: flex;
		align-items: center;
		gap: 12px;
		padding: 10px 14px;
		background: linear-gradient(rgb(0 0 0 / 0.6), transparent);
		position: absolute;
		inset: 0 0 auto 0;
		z-index: 2;
	}
	.titel {
		flex: 1;
		min-width: 0;
		display: grid;
	}
	.titel b {
		font-weight: 600;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.titel span {
		font: 500 12px var(--pz-mono);
		opacity: 0.7;
	}
	.werkzeuge {
		display: flex;
		gap: 4px;
	}
	.hell {
		color: #f2f3ef;
	}
	.hell:hover {
		background: rgb(255 255 255 / 0.12);
	}
	.an {
		color: var(--pz-bernstein);
	}
	.buehne {
		grid-row: 1 / -1;
		position: relative;
		display: grid;
		place-items: center;
		min-height: 0;
		overflow: hidden;
	}
	.buehne img,
	.buehne video {
		max-width: 100%;
		max-height: 100vh;
		object-fit: contain;
	}
	.pfeil {
		position: absolute;
		top: 50%;
		translate: 0 -50%;
		width: 48px;
		height: 72px;
		border: 0;
		border-radius: 12px;
		background: rgb(0 0 0 / 0.25);
		color: #fff;
		display: grid;
		place-items: center;
		cursor: pointer;
		opacity: 0.6;
	}
	.pfeil:hover {
		opacity: 1;
		background: rgb(0 0 0 / 0.5);
	}
	.pfeil.links {
		left: 12px;
	}
	.pfeil.rechts {
		right: 12px;
	}
	.info {
		grid-row: 1 / -1;
		width: 320px;
		background: var(--pz-graphit-900);
		border-left: 1px solid var(--pz-graphit-700);
		padding: 72px 20px 20px;
		overflow: auto;
	}
	.info h3 {
		margin-bottom: 14px;
	}
	dl {
		margin: 0;
		display: grid;
		gap: 4px;
	}
	dt {
		font: 500 11px var(--pz-mono);
		text-transform: uppercase;
		letter-spacing: 0.06em;
		color: var(--pz-graphit-400);
		margin-top: 12px;
	}
	dd {
		margin: 0;
		word-break: break-word;
	}
	.info .leise {
		color: var(--pz-graphit-400);
	}
	.gesichter {
		display: flex;
		flex-wrap: wrap;
		gap: 6px;
	}
	.chip {
		display: inline-flex;
		align-items: center;
		gap: 6px;
		height: 30px;
		padding: 0 10px 0 3px;
		border-radius: 15px;
		border: 0;
		background: rgb(255 255 255 / 0.1);
		color: inherit;
		font: inherit;
		font-size: var(--pz-text-sm);
		text-decoration: none;
		cursor: pointer;
	}
	.chip img {
		width: 24px;
		height: 24px;
		border-radius: 50%;
		object-fit: cover;
	}
	.chip input {
		width: 110px;
		border: 0;
		outline: 0;
		background: transparent;
		color: inherit;
		font: inherit;
	}
	.ortname {
		font-family: var(--pz-font);
	}
	.bildtext {
		font-size: var(--pz-text-sm);
		white-space: pre-wrap;
	}
	.info a {
		color: var(--pz-bernstein);
		text-decoration: none;
	}
	@media (max-width: 700px) {
		.info {
			position: absolute;
			inset: auto 0 0 0;
			width: auto;
			max-height: 55vh;
			border-left: 0;
			border-top: 1px solid var(--pz-graphit-700);
			padding-top: 20px;
			z-index: 3;
		}
	}
</style>
