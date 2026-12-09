<script lang="ts">
	import { get } from './api';
	import Dialog from './Dialog.svelte';
	import Symbol from './Symbol.svelte';
	import type { Krume } from './typen';
	import { bereichName, t } from './sprache.svelte';
	import { fehlerMelden, zustand } from './zustand.svelte';

	/** "Wohin?"-Dialog: durch die Ordner klicken und einen auswählen (für Verschieben). */
	let {
		offen = $bindable(false),
		titel,
		knopf,
		ausser = null,
		gewaehlt
	}: { offen?: boolean; titel?: string; knopf?: string; ausser?: string | null; gewaehlt: (id: string, name: string) => void } = $props();

	type Eintrag = { id: string; name: string; hatKinder?: boolean };
	let pfad: Krume[] = $state([]);
	let liste: Eintrag[] = $state([]);
	let stufe = $state(0);
	let laedt = $state(false);

	$effect(() => {
		if (offen) {
			pfad = [];
			zeigeWurzel();
		}
	});

	function zeigeWurzel() {
		pfad = [];
		stufe = 0;
		liste = zustand.bereiche.filter((b) => b.stufe >= 2).map((b) => ({ id: b.ordnerId, name: bereichName(b), hatKinder: true }));
	}

	async function oeffne(e: Eintrag) {
		laedt = true;
		try {
			const r = await get<{ ordner: { id: string; name: string; stufe: number }; unterordner: Eintrag[] }>(`/ordner/${e.id}/unterordner`);
			pfad = [...pfad, { id: e.id, name: e.name }];
			stufe = r.ordner.stufe;
			liste = r.unterordner.filter((u) => u.id !== ausser);
		} catch (f) {
			fehlerMelden(f);
		} finally {
			laedt = false;
		}
	}

	async function zurueck(i: number) {
		if (i < 0) return zeigeWurzel();
		const ziel = pfad[i];
		pfad = pfad.slice(0, i);
		await oeffne(ziel);
	}

	const aktuell = $derived(pfad.at(-1));
	const knopfText = $derived(knopf ?? t('Hierhin verschieben'));
</script>

<Dialog bind:offen titel={titel ?? t('Verschieben nach …')} breite={520}>
	<nav class="pfad">
		<button class="krume" onclick={() => zurueck(-1)}>{t('Bereiche')}</button>
		{#each pfad as k, i (k.id)}
			<span class="leise">/</span>
			<button class="krume" onclick={() => zurueck(i)} disabled={i === pfad.length - 1}>{k.name}</button>
		{/each}
	</nav>
	<div class="liste" class:laedt>
		{#each liste as e (e.id)}
			<button class="zeile" onclick={() => oeffne(e)}>
				<Symbol name="ordner" />
				<span>{e.name}</span>
				<Symbol name="rechts" groesse={16} />
			</button>
		{:else}
			<p class="leise leer">{pfad.length ? t('Keine Unterordner.') : t('Kein Bereich, in den du verschieben darfst.')}</p>
		{/each}
	</div>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (offen = false)}>{t('Abbrechen')}</button>
		<button
			class="knopf haupt"
			disabled={!aktuell || stufe < 2}
			onclick={() => {
				if (aktuell) gewaehlt(aktuell.id, aktuell.name);
				offen = false;
			}}>{aktuell ? `${knopfText}: ${aktuell.name}` : knopfText}</button
		>
	{/snippet}
</Dialog>

<style>
	.pfad {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 4px;
	}
	.krume {
		border: 0;
		background: none;
		padding: 2px 4px;
		border-radius: 6px;
		color: var(--pz-akzent);
		font: 500 var(--pz-text-sm) var(--pz-font);
		cursor: pointer;
	}
	.krume:disabled {
		color: var(--pz-text);
		cursor: default;
	}
	.liste {
		border: 1px solid var(--pz-linie);
		border-radius: 12px;
		max-height: 340px;
		overflow: auto;
	}
	.liste.laedt {
		opacity: 0.5;
	}
	.zeile {
		display: flex;
		align-items: center;
		gap: 10px;
		width: 100%;
		padding: 10px 12px;
		border: 0;
		border-bottom: 1px solid var(--pz-linie);
		background: none;
		color: var(--pz-text);
		font: 400 var(--pz-text-sm) var(--pz-font);
		cursor: pointer;
		text-align: left;
	}
	.zeile:last-child {
		border-bottom: 0;
	}
	.zeile:hover {
		background: var(--pz-flaeche-2);
	}
	.zeile span {
		flex: 1;
	}
	.leer {
		padding: 16px;
	}
</style>
