<script lang="ts">
	import { onMount, untrack } from 'svelte';
	import { grosserBildschirm, videoUrl, vorschauUrl } from './api';
	import { datum } from './format';
	import { t } from './sprache.svelte';
	import Symbol from './Symbol.svelte';
	import type { MediumKurz } from './typen';

	/**
	 * Diashow für Fernseher und Beamer: Vollbild, sanfte Überblendung, Bildschirm bleibt an.
	 * Fernbedienung/Tastatur: OK oder Leertaste = Pause, Pfeile = blättern, Zurück oder Esc = beenden.
	 * Videos laufen ganz durch, dann geht es weiter.
	 */
	let { medien, start = 0, beenden }: { medien: MediumKurz[]; start?: number; beenden: () => void } = $props();

	const SEKUNDEN = [3, 5, 8, 15, 30];
	let sekunden = $state(Number(localStorage.getItem('pz-dia-sekunden')) || 5);
	let zufall = $state(localStorage.getItem('pz-dia-zufall') === '1');
	let pause = $state(false);
	let leisteSichtbar = $state(true);

	// Reihenfolge: normal ab dem gewählten Foto, oder gemischt
	function reihenfolgeMachen(ab: number): number[] {
		const r = medien.map((_, i) => i);
		if (zufall) {
			for (let i = r.length - 1; i > 0; i--) {
				const j = Math.floor(Math.random() * (i + 1));
				[r[i], r[j]] = [r[j], r[i]];
			}
			const s = r.indexOf(ab);
			[r[0], r[s]] = [r[s], r[0]];
			return r;
		}
		return [...r.slice(ab), ...r.slice(0, ab)];
	}
	let reihenfolge = $state(untrack(() => reihenfolgeMachen(start)));
	let pos = $state(0);
	const aktuell = $derived(medien[reihenfolge[pos]]);

	// Zwei Ebenen für die Überblendung: die obere blendet ein, wenn ihr Bild geladen ist
	const gross = grosserBildschirm();
	const quelle = (m: MediumKurz) => vorschauUrl(m, gross ? 'uhd' : 'gross');
	let ebenen: { id: string; src: string; video: boolean; sichtbar: boolean }[] = $state([]);

	function zeigen(m: MediumKurz) {
		const neu = { id: m.id + ':' + Date.now(), src: m.art === 'video' ? videoUrl(m.id) : quelle(m), video: m.art === 'video', sichtbar: false };
		ebenen = [...ebenen.slice(-1), neu];
	}
	function geladen(id: string) {
		const e = ebenen.find((x) => x.id === id);
		if (e) e.sichtbar = true;
		vorladen();
		planen();
	}
	function vorladen() {
		const n = medien[reihenfolge[(pos + 1) % reihenfolge.length]];
		if (n && n.art !== 'video') new Image().src = quelle(n);
	}

	let uhr: ReturnType<typeof setTimeout> | undefined;
	function planen() {
		clearTimeout(uhr);
		if (pause || aktuell?.art === 'video') return; // Videos melden sich selbst, wenn sie fertig sind
		uhr = setTimeout(() => weiter(1), sekunden * 1000);
	}
	function weiter(r: number) {
		if (!reihenfolge.length) return;
		pos = (pos + r + reihenfolge.length) % reihenfolge.length;
		zeigen(aktuell);
	}
	function pauseUmschalten() {
		pause = !pause;
		planen();
		zeigenLeiste();
	}

	// Steuerleiste und Mauszeiger nach 3 Sekunden Ruhe ausblenden
	let ruhe: ReturnType<typeof setTimeout> | undefined;
	function zeigenLeiste() {
		leisteSichtbar = true;
		clearTimeout(ruhe);
		ruhe = setTimeout(() => (leisteSichtbar = false), 3000);
	}

	// Browser melden beim Bildwechsel auch Mausbewegungen, wenn die Maus stillsteht: nur echte zählen
	let mausX = -1;
	let mausY = -1;
	function maus(e: MouseEvent) {
		if (Math.abs(e.screenX - mausX) + Math.abs(e.screenY - mausY) < 4) return;
		mausX = e.screenX;
		mausY = e.screenY;
		zeigenLeiste();
	}

	function taste(e: KeyboardEvent) {
		const k = e.key;
		if (k === 'Escape' || k === 'Backspace' || k === 'BrowserBack' || k === 'GoBack') beenden();
		else if (k === 'ArrowRight' || k === 'MediaTrackNext' || k === 'PageDown') weiter(1);
		else if (k === 'ArrowLeft' || k === 'MediaTrackPrevious' || k === 'PageUp') weiter(-1);
		else if (k === ' ' || k === 'Enter' || k === 'MediaPlayPause' || k === 'MediaPlay' || k === 'MediaPause') {
			// Steht der Fokus auf einem Knopf der Leiste, soll OK diesen Knopf drücken
			if (k === 'Enter' && document.activeElement instanceof HTMLButtonElement && leisteSichtbar) return;
			pauseUmschalten();
		} else if (k === 'ArrowUp' || k === 'ArrowDown') {
			zeigenLeiste();
			return;
		} else return;
		e.preventDefault();
		zeigenLeiste();
	}

	function sekundenWechseln() {
		sekunden = SEKUNDEN[(SEKUNDEN.indexOf(sekunden) + 1) % SEKUNDEN.length] ?? 5;
		localStorage.setItem('pz-dia-sekunden', String(sekunden));
		planen();
	}
	function zufallWechseln() {
		zufall = !zufall;
		localStorage.setItem('pz-dia-zufall', zufall ? '1' : '0');
		reihenfolge = reihenfolgeMachen(reihenfolge[pos]);
		pos = 0;
	}

	let el: HTMLDivElement | undefined = $state();
	onMount(() => {
		let sperre: WakeLockSentinel | null = null;
		const wachHalten = async () => {
			try {
				sperre = await navigator.wakeLock?.request('screen');
			} catch {
				/* nicht überall erlaubt */
			}
		};
		const sichtbar = () => document.visibilityState === 'visible' && wachHalten();
		wachHalten();
		document.addEventListener('visibilitychange', sichtbar);
		el?.requestFullscreen?.().catch(() => {});
		const vollbildEnde = () => !document.fullscreenElement && beendetDurchVollbild && beenden();
		let beendetDurchVollbild = false;
		setTimeout(() => (beendetDurchVollbild = true), 800);
		document.addEventListener('fullscreenchange', vollbildEnde);
		zeigen(aktuell);
		zeigenLeiste();
		return () => {
			clearTimeout(uhr);
			clearTimeout(ruhe);
			sperre?.release().catch(() => {});
			document.removeEventListener('visibilitychange', sichtbar);
			document.removeEventListener('fullscreenchange', vollbildEnde);
			if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
		};
	});
</script>

<svelte:window onkeydown={taste} />

<!-- svelte-ignore a11y_no_static_element_interactions, a11y_click_events_have_key_events (Tasten laufen über das ganze Fenster) -->
<div class="dia" class:ruhig={!leisteSichtbar} bind:this={el} onmousemove={maus} onclick={zeigenLeiste} role="dialog" aria-label={t('Diashow')} tabindex="-1">
	{#each ebenen as e (e.id)}
		{#if e.video}
			<!-- svelte-ignore a11y_media_has_caption -->
			<video class="ebene" class:sichtbar={e.sichtbar} src={e.src} autoplay playsinline onloadeddata={() => geladen(e.id)} onended={() => weiter(1)} onerror={() => weiter(1)}></video>
		{:else}
			<img class="ebene" class:sichtbar={e.sichtbar} src={e.src} alt="" onload={() => geladen(e.id)} onerror={() => weiter(1)} />
		{/if}
	{/each}

	{#if aktuell?.aufgenommen_am}
		<div class="unterschrift">{datum(aktuell.aufgenommen_am)}</div>
	{/if}

	<div class="leiste" class:weg={!leisteSichtbar}>
		<button class="knopf" onclick={() => weiter(-1)} aria-label={t('Vorheriges')}><Symbol name="links" groesse={28} /></button>
		<button class="knopf haupt" onclick={pauseUmschalten} aria-label={pause ? t('Weiter') : t('Pause')}>
			<Symbol name={pause ? 'video' : 'pause'} groesse={28} gefuellt={pause} />
		</button>
		<button class="knopf" onclick={() => weiter(1)} aria-label={t('Nächstes')}><Symbol name="rechts" groesse={28} /></button>
		<button class="knopf text" onclick={sekundenWechseln} title={t('Wie lange jedes Foto bleibt')}>{sekunden} s</button>
		<button class="knopf text" class:an={zufall} onclick={zufallWechseln}>{t('Gemischt')}</button>
		<span class="zaehler">{pos + 1} / {reihenfolge.length}</span>
		<button class="knopf" onclick={beenden} aria-label={t('Diashow beenden')}><Symbol name="schliessen" groesse={28} /></button>
	</div>
</div>

<style>
	.dia {
		position: fixed;
		inset: 0;
		z-index: 80;
		background: #000;
		color: #f2f3ef;
		overflow: hidden;
	}
	.ruhig {
		cursor: none;
	}
	.ebene {
		position: absolute;
		inset: 0;
		width: 100%;
		height: 100%;
		object-fit: contain;
		opacity: 0;
		transition: opacity 1.2s ease;
	}
	.ebene.sichtbar {
		opacity: 1;
	}
	.unterschrift {
		position: absolute;
		/* Abstand zum Rand: viele Fernseher schneiden aussen etwas ab */
		left: max(4vw, 32px);
		bottom: max(4vh, 24px);
		font: 500 clamp(14px, 1.4vw, 28px) var(--pz-font);
		text-shadow: 0 1px 6px rgb(0 0 0 / 0.8);
		opacity: 0.8;
	}
	.leiste {
		position: absolute;
		left: 50%;
		bottom: max(5vh, 28px);
		translate: -50% 0;
		display: flex;
		align-items: center;
		gap: 10px;
		padding: 10px 14px;
		border-radius: 999px;
		background: rgb(20 20 20 / 0.72);
		backdrop-filter: blur(12px);
		transition: opacity 0.4s;
	}
	.leiste.weg {
		opacity: 0;
		pointer-events: none;
	}
	.knopf {
		min-width: clamp(48px, 3.4vw, 72px);
		height: clamp(48px, 3.4vw, 72px);
		display: grid;
		place-items: center;
		border-radius: 999px;
		border: 0;
		background: rgb(255 255 255 / 0.1);
		color: inherit;
		font: 600 clamp(15px, 1.1vw, 22px) var(--pz-font);
		cursor: pointer;
	}
	.knopf.text {
		padding: 0 18px;
	}
	.knopf.haupt {
		background: var(--pz-akzent);
		color: var(--pz-akzent-text, #111);
	}
	.knopf.an {
		background: rgb(255 255 255 / 0.85);
		color: #111;
	}
	.knopf:focus-visible {
		outline: 4px solid var(--pz-akzent);
		outline-offset: 3px;
	}
	.zaehler {
		font: 500 clamp(13px, 1vw, 20px) var(--pz-mono);
		opacity: 0.7;
		padding: 0 6px;
	}
</style>
