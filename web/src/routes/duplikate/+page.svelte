<script lang="ts">
	import { get, originalUrl, post } from '../../lib/api';
	import Betrachter from '../../lib/Betrachter.svelte';
	import { anzahl, datumZeit } from '../../lib/format';
	import Fotoraster from '../../lib/Fotoraster.svelte';
	import { menueZeigen } from '../../lib/rechtsklick.svelte';
	import { t } from '../../lib/sprache.svelte';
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

	/** Rechtsklick auf ein Foto einer Gruppe */
	function fotoMenue(e: MouseEvent, gi: number, i: number) {
		const m = gruppen[gi]?.medien[i];
		if (!m) return;
		const drin = auswahl[gi]?.includes(m.id);
		menueZeigen(e, [
			{ text: t('Öffnen'), symbol: 'oeffnen', aktion: () => (offen = { gruppe: gi, index: i }) },
			{ text: t('Original herunterladen'), symbol: 'herunterladen', href: originalUrl(m.id, true) },
			'trenner',
			{
				text: drin ? t('Behalten') : t('Wegräumen'),
				symbol: drin ? 'haken' : 'papierkorb',
				aktion: () => (auswahl[gi] = drin ? auswahl[gi].filter((x) => x !== m.id) : [...(auswahl[gi] ?? []), m.id])
			}
		]);
	}

	async function wegraeumen() {
		if (!gewaehlt.length) return;
		try {
			const r = await post<{ anzahl: number }>('/medien/loeschen', { ids: gewaehlt });
			melden(t('{anzahl} im Papierkorb.', { anzahl: anzahl(r.anzahl, 'Foto', 'Fotos') }));
			geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}
</script>

<svelte:head><title>{t('Duplikate')} · pictscher</title></svelte:head>

<main>
	<header>
		<div>
			<h1>{t('Duplikate')}</h1>
			<p class="leise">{t('Gleiche Dateien und fast gleiche Fotos. Was du auswählst, kommt in den Papierkorb.')}</p>
		</div>
		{#if gewaehlt.length}
			<button class="knopf haupt" onclick={wegraeumen}>{t('{anzahl} wegräumen', { anzahl: anzahl(gewaehlt.length, 'Foto', 'Fotos') })}</button>
		{/if}
	</header>

	{#each gruppen as g, gi (g.medien.map((m) => m.id).join())}
		<section>
			<h2>
				{g.art === 'gleich' ? t('Gleiche Datei') : t('Fast gleich')}
				<span class="leise">· {anzahl(g.medien.length, 'Foto', 'Fotos')}{g.medien[0]?.aufgenommen_am ? ` · ${datumZeit(g.medien[0].aufgenommen_am)}` : ''}</span>
			</h2>
			<Fotoraster
				medien={g.medien}
				bind:auswahl={auswahl[gi]}
				auswaehlen
				oeffnen={(i) => (offen = { gruppe: gi, index: i })}
				kontextmenue={(e, i) => fotoMenue(e, gi, i)}
			/>
		</section>
	{/each}

	{#if geladen && !gruppen.length}
		<div class="leer">
			<h2>{t('Keine Duplikate gefunden')}</h2>
			<p class="leise">{t('Fast gleiche Fotos erkennt Pictscher, sobald die KI sie angeschaut hat.')}</p>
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
