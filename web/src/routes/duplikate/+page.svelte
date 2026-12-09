<script lang="ts">
	import { get, post } from '../../lib/api';
	import Betrachter from '../../lib/Betrachter.svelte';
	import { anzahl, datumZeit } from '../../lib/format';
	import Fotoraster from '../../lib/Fotoraster.svelte';
	import type { MediumKurz } from '../../lib/typen';
	import { fehlerMelden, geaendert, melden, zustand } from '../../lib/zustand.svelte';

	/**
	 * Duplikate: gleiche Dateien (doppelt kopiert) und fast gleiche Fotos (Serienbilder).
	 * Man wählt aus, was weg soll; es landet im Papierkorb.
	 */
	interface Gruppe {
		art: 'gleich' | 'aehnlich';
		medien: MediumKurz[];
	}

	let gruppen: Gruppe[] = $state([]);
	let geladen = $state(false);
	let auswahl: string[][] = $state([]);
	let offen: { gruppe: number; index: number | null } = $state({ gruppe: 0, index: null });

	$effect(() => {
		void zustand.aenderung;
		get<{ gruppen: Gruppe[] }>('/duplikate')
			.then((r) => {
				gruppen = r.gruppen;
				// Vorschlag: bei gleichen Dateien alle ausser der ersten auswählen
				auswahl = r.gruppen.map((g) => (g.art === 'gleich' ? g.medien.slice(1).map((m) => m.id) : []));
			})
			.catch(fehlerMelden)
			.finally(() => (geladen = true));
	});

	const gewaehlt = $derived(auswahl.flat());

	async function wegraeumen() {
		if (!gewaehlt.length) return;
		try {
			const r = await post<{ anzahl: number }>('/medien/loeschen', { ids: gewaehlt });
			melden(`${anzahl(r.anzahl, 'Foto', 'Fotos')} im Papierkorb.`);
			geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}
</script>

<svelte:head><title>Duplikate · pictscher</title></svelte:head>

<main>
	<header>
		<div>
			<h1>Duplikate</h1>
			<p class="leise">Gleiche Dateien und fast gleiche Fotos. Was du auswählst, kommt in den Papierkorb.</p>
		</div>
		{#if gewaehlt.length}
			<button class="knopf haupt" onclick={wegraeumen}>{anzahl(gewaehlt.length, 'Foto', 'Fotos')} wegräumen</button>
		{/if}
	</header>

	{#each gruppen as g, gi (g.medien.map((m) => m.id).join())}
		<section>
			<h2>
				{g.art === 'gleich' ? 'Gleiche Datei' : 'Fast gleich'}
				<span class="leise">· {anzahl(g.medien.length, 'Foto', 'Fotos')}{g.medien[0]?.aufgenommen_am ? ` · ${datumZeit(g.medien[0].aufgenommen_am)}` : ''}</span>
			</h2>
			<Fotoraster medien={g.medien} bind:auswahl={auswahl[gi]} auswaehlen oeffnen={(i) => (offen = { gruppe: gi, index: i })} />
		</section>
	{/each}

	{#if geladen && !gruppen.length}
		<div class="leer">
			<h2>Keine Duplikate gefunden</h2>
			<p class="leise">Fast gleiche Fotos erkennt Pictscher, sobald die KI sie angeschaut hat.</p>
		</div>
	{/if}
</main>

{#if gruppen[offen.gruppe]}
	<Betrachter medien={gruppen[offen.gruppe].medien} bind:index={offen.index} />
{/if}

<style>
	main {
		padding: 28px 32px 80px;
	}
	header {
		display: flex;
		justify-content: space-between;
		align-items: flex-start;
		gap: 16px;
		margin-bottom: 20px;
		position: sticky;
		top: 0;
		z-index: 6;
		padding: 8px 0;
		background: color-mix(in srgb, var(--pz-bg) 92%, transparent);
		backdrop-filter: blur(8px);
	}
	section {
		margin-bottom: 28px;
		max-width: 900px;
	}
	h2 {
		font-size: var(--pz-text-md);
		margin-bottom: 10px;
	}
	h2 .leise {
		font-weight: 400;
	}
	.leer {
		padding: 80px 0;
		text-align: center;
		display: grid;
		gap: 8px;
	}
	@media (max-width: 860px) {
		main {
			padding: 16px 8px 80px;
		}
		header,
		h2 {
			padding: 0 8px;
		}
	}
</style>
