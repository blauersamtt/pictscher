<script lang="ts">
	import Symbol from './Symbol.svelte';
	import { untrack } from 'svelte';
	import { get } from './api';
	import Auswahlleiste from './Auswahlleiste.svelte';
	import Betrachter from './Betrachter.svelte';
	import { FotoAktionen } from './fotoaktionen.svelte';
	import { menueZeigen } from './rechtsklick.svelte';
	import { anzahl, monat, monatVon } from './format';
	import Fotoraster from './Fotoraster.svelte';
	import GroessenRegler from './GroessenRegler.svelte';
	import { kachelRad, kachelStil } from './kachelgroesse.svelte';
	import type { MediumKurz } from './typen';
	import { t } from './sprache.svelte';
	import { fehlerMelden, zustand } from './zustand.svelte';

	/** Alle sichtbaren Fotos nach Monat, neueste zuerst. Lädt beim Scrollen nach. */
	let { favoriten = false }: { favoriten?: boolean } = $props();

	let medien: MediumKurz[] = $state([]);
	let mehr = $state(true);
	let laedt = $state(false);
	let offen: number | null = $state(null);
	let dia: number | null = $state(null);
	let ende: HTMLDivElement | undefined = $state();

	const aktionen = new FotoAktionen({
		medien: () => medien,
		oeffnen: (i) => (offen = i),
		// Gelöschtes nur aus der Liste nehmen, damit man nicht wieder oben landet
		weg: (ids) => (medien = medien.filter((m) => !ids.includes(m.id)))
	});

	/** Rechtsklick neben die Fotos */
	function seitenMenue(e: MouseEvent) {
		if ((e.target as HTMLElement).closest('a, button, input, textarea, select')) return;
		menueZeigen(e, [
			medien.length > 0 && { text: t('Diashow'), symbol: 'diashow', aktion: () => (dia = 0) },
			medien.length > 0 && { text: t('Alle auswählen'), symbol: 'auswahl', aktion: () => aktionen.alleWaehlen() },
			aktionen.auswahl.length > 0 && { text: t('Auswahl aufheben'), symbol: 'auswahl', aktion: () => aktionen.fertig() }
		]);
	}

	const gruppen = $derived.by(() => {
		const g: { schluessel: string; start: number; medien: MediumKurz[] }[] = [];
		medien.forEach((m, i) => {
			const s = monatVon(m.aufgenommen_am);
			if (g.at(-1)?.schluessel !== s) g.push({ schluessel: s, start: i, medien: [] });
			g.at(-1)!.medien.push(m);
		});
		return g;
	});

	let lauf = 0;
	async function nachladen() {
		if (laedt || !mehr) return;
		laedt = true;
		const meiner = lauf;
		try {
			const letztes = medien.at(-1);
			const q = new URLSearchParams({ anzahl: '300' });
			if (favoriten) q.set('favoriten', '1');
			if (letztes) {
				// Fotos ohne Datum kommen am Schluss; der Server zählt sie als «Jahr 1»
				q.set('vor', letztes.aufgenommen_am ?? '0001-01-01T00:00:00.000Z');
				q.set('vorId', letztes.id);
			}
			const r = await get<{ medien: MediumKurz[]; mehr: boolean }>(`/zeitleiste?${q}`);
			if (meiner !== lauf) return; // inzwischen neu gestartet
			medien.push(...r.medien);
			mehr = r.mehr;
		} catch (f) {
			if (meiner !== lauf) return;
			fehlerMelden(f);
			mehr = false;
		} finally {
			if (meiner === lauf) laedt = false;
		}
	}

	// Neu laden, wenn sich etwas geändert hat (Hochladen fertig, Favorit, …)
	$effect(() => {
		void zustand.aenderung;
		void favoriten;
		untrack(() => {
			lauf++;
			medien = [];
			mehr = true;
			laedt = false;
			nachladen();
		});
	});

	$effect(() => {
		if (!ende) return;
		const b = new IntersectionObserver((e) => e[0].isIntersecting && nachladen(), { rootMargin: '1500px' });
		b.observe(ende);
		return () => b.disconnect();
	});
</script>

<main use:kachelRad style:--kachel={kachelStil()} oncontextmenu={seitenMenue}>
	<header>
		<h1>{favoriten ? t('Favoriten') : t('Zeitleiste')}</h1>
		<p class="leise">{medien.length ? anzahl(medien.length, 'Foto', 'Fotos') + (mehr ? '+' : '') : ''}</p>
		{#if medien.length}
			<button class="knopf" onclick={() => (dia = 0)} title={t('Diashow')}><Symbol name="diashow" groesse={18} /><span class="text">{t('Diashow')}</span></button>
			<button
				class="knopf still rund"
				class:an={aktionen.auswaehlen}
				onclick={() => (aktionen.auswaehlen ? aktionen.fertig() : (aktionen.auswaehlen = true))}
				title={t('Auswählen')}
				aria-pressed={aktionen.auswaehlen}><Symbol name="auswahl" groesse={18} /></button
			>
		{/if}
	</header>
	{#if medien.length}<div class="regler"><GroessenRegler /></div>{/if}

	{#each gruppen as g (g.schluessel)}
		<section>
			<h2>{g.schluessel === 'Ohne Datum' ? t('Ohne Datum') : monat(g.schluessel)}</h2>
			<Fotoraster
				medien={g.medien}
				bind:auswahl={aktionen.auswahl}
				auswaehlen={aktionen.auswaehlen}
				oeffnen={(i) => (offen = g.start + i)}
				kontextmenue={(e, i) => aktionen.menue(e, g.medien[i], g.start + i)}
			/>
		</section>
	{/each}

	{#if !laedt && !medien.length}
		<div class="leer">
			<h2>{favoriten ? t('Noch keine Favoriten') : t('Noch keine Fotos')}</h2>
			<p class="leise">{favoriten ? t('Markiere Fotos im Betrachter mit dem Stern (Taste F).') : t('Lade Fotos in einen Ordner hoch oder leg sie direkt auf dem NAS ab.')}</p>
		</div>
	{/if}
	<div bind:this={ende} class="ende">{laedt ? t('Lädt …') : ''}</div>
</main>

<Betrachter {medien} bind:index={offen} bind:diashowAb={dia} darfLoeschen still />
<Auswahlleiste {aktionen} />

<style>
	header > .knopf {
		align-self: center;
	}
	header > .knopf:first-of-type {
		margin-left: auto;
	}
	.knopf.an {
		background: var(--pz-akzent);
		border-color: var(--pz-akzent);
		color: var(--pz-akzent-text);
	}
	main {
		padding: 28px 32px 80px;
	}
	header {
		display: flex;
		align-items: baseline;
		gap: 14px;
		margin-bottom: 20px;
	}
	section {
		margin-bottom: 28px;
	}
	.regler {
		margin-bottom: 4px;
	}
	section h2 {
		position: sticky;
		top: 0;
		z-index: 5;
		padding: 10px 0;
		background: color-mix(in srgb, var(--pz-bg) 90%, transparent);
		backdrop-filter: blur(8px);
		font-size: var(--pz-text-md);
	}
	.leer {
		padding: 80px 0;
		text-align: center;
		display: grid;
		gap: 8px;
	}
	.ende {
		height: 40px;
		text-align: center;
		color: var(--pz-text-leise);
	}
	@media (max-width: 860px) {
		main {
			padding: 16px 8px 80px;
		}
		header {
			padding: 0 8px;
		}
		section h2 {
			top: 49px;
			padding-left: 8px;
		}
	}
</style>
