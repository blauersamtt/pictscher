<script lang="ts">
	import Symbol from '../../lib/Symbol.svelte';
	import { page } from '$app/state';
	import { get } from '../../lib/api';
	import Auswahlleiste from '../../lib/Auswahlleiste.svelte';
	import Betrachter from '../../lib/Betrachter.svelte';
	import { FotoAktionen } from '../../lib/fotoaktionen.svelte';
	import { anzahl } from '../../lib/format';
	import Fotoraster from '../../lib/Fotoraster.svelte';
	import PersonKachel from '../../lib/PersonKachel.svelte';
	import { t } from '../../lib/sprache.svelte';
	import type { MediumKurz, Person } from '../../lib/typen';
	import { fehlerMelden } from '../../lib/zustand.svelte';

	/** Suche in Worten: Personen, Orte, Text im Bild, Dateinamen und Bildinhalt (KI). */
	const q = $derived(page.url.searchParams.get('q')?.trim() ?? '');

	let leute: Person[] = $state([]);
	let medien: MediumKurz[] = $state([]);
	let genau = $state(0);
	let kiAus = $state(false);
	let laedt = $state(false);
	let offen: number | null = $state(null);
	let dia: number | null = $state(null);

	const aktionen = new FotoAktionen({
		medien: () => medien,
		oeffnen: (i) => (offen = i),
		weg: (ids) => {
			genau = medien.slice(0, genau).filter((m) => !ids.includes(m.id)).length;
			medien = medien.filter((m) => !ids.includes(m.id));
		}
	});

	let lauf = 0;
	$effect(() => {
		const begriff = q;
		const meiner = ++lauf;
		leute = [];
		medien = [];
		if (!begriff) return;
		laedt = true;
		get<{ leute: Person[]; medien: MediumKurz[]; genau: number; kiAus: boolean }>(`/suche?q=${encodeURIComponent(begriff)}`)
			.then((r) => {
				if (meiner !== lauf) return;
				leute = r.leute;
				medien = r.medien;
				genau = r.genau;
				kiAus = r.kiAus;
			})
			.catch(fehlerMelden)
			.finally(() => {
				if (meiner === lauf) laedt = false;
			});
	});
</script>

<svelte:head><title>{q ? `${q} · ` : ''}{t('Suche')} · pictscher</title></svelte:head>

<main>
	<header>
		<h1>{q ? t('„{begriff}“', { begriff: q }) : t('Suche')}</h1>
		<p class="leise">{laedt ? t('Sucht …') : q ? anzahl(medien.length, 'Treffer', 'Treffer') : ''}</p>
		{#if medien.length}<button class="knopf" onclick={() => (dia = 0)} title={t('Diashow')}><Symbol name="diashow" groesse={18} /><span class="text">{t('Diashow')}</span></button>{/if}
	</header>

	{#if !q}
		<p class="leise">
			{t('Tippe links oben, was auf dem Foto sein soll: „Hund am Strand“, „Geburtstagskuchen“, einen Namen, einen Ort oder Text, der auf dem Bild steht.')}
		</p>
	{/if}

	{#if leute.length}
		<section class="leute">
			{#each leute as p (p.id)}<PersonKachel person={p} klein />{/each}
		</section>
	{/if}

	{#if medien.length}
		{#if genau > 0 && genau < medien.length}
			<h2>{t('Genaue Treffer')}</h2>
			<Fotoraster
				medien={medien.slice(0, genau)}
				bind:auswahl={aktionen.auswahl}
				oeffnen={(i) => (offen = i)}
				kontextmenue={(e, i) => aktionen.menue(e, medien[i], i)}
			/>
			<h2>{t('Ähnlich')}</h2>
			<Fotoraster
				medien={medien.slice(genau)}
				bind:auswahl={aktionen.auswahl}
				oeffnen={(i) => (offen = genau + i)}
				kontextmenue={(e, i) => aktionen.menue(e, medien[genau + i], genau + i)}
			/>
		{:else}
			<Fotoraster {medien} bind:auswahl={aktionen.auswahl} oeffnen={(i) => (offen = i)} kontextmenue={(e, i) => aktionen.menue(e, medien[i], i)} />
		{/if}
	{:else if q && !laedt}
		<div class="leer">
			<h2>{t('Nichts gefunden')}</h2>
			<p class="leise">{t('Versuch es mit anderen Worten, auf Deutsch oder Englisch.')}</p>
		</div>
	{/if}

	{#if kiAus && q && !laedt}
		<p class="hinweis leise">
			{t('Die Suche nach Bildinhalten braucht den KI-Dienst. Er ist gerade nicht erreichbar, darum siehst du nur Treffer nach Namen, Orten und Text.')}
		</p>
	{/if}
</main>

<Betrachter {medien} bind:index={offen} bind:diashowAb={dia} darfLoeschen still />
<Auswahlleiste {aktionen} />

<style>
	header > .knopf {
		margin-left: auto;
		align-self: center;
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
	h2 {
		font-size: var(--pz-text-md);
		margin: 24px 0 10px;
	}
	.leute {
		display: flex;
		flex-wrap: wrap;
		gap: 18px;
		margin-bottom: 24px;
	}
	.leer {
		padding: 80px 0;
		text-align: center;
		display: grid;
		gap: 8px;
	}
	.hinweis {
		margin-top: 24px;
		font-size: var(--pz-text-sm);
	}
	@media (max-width: 860px) {
		main {
			padding: 16px 8px 80px;
		}
		header,
		h2,
		.leute {
			padding: 0 8px;
		}
	}
</style>
