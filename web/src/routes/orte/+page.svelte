<script lang="ts">
	import { goto } from '$app/navigation';
	import { get, vorschauUrl } from '../../lib/api';
	import Betrachter from '../../lib/Betrachter.svelte';
	import { anzahl } from '../../lib/format';
	import Karte from '../../lib/Karte.svelte';
	import { menueZeigen } from '../../lib/rechtsklick.svelte';
	import { spracheZustand, t } from '../../lib/sprache.svelte';
	import type { MediumKurz } from '../../lib/typen';
	import { fehlerMelden } from '../../lib/zustand.svelte';

	/** Karte aller Fotos mit GPS und darunter die Orte, nach Anzahl Fotos. */
	interface Ort {
		land: string;
		landName: string;
		ort: string | null;
		anzahl: number;
		titelId: string;
	}

	let punkte: [string, number, number][] | null = $state(null);
	let orte: Ort[] = $state([]);
	let offen: number | null = $state(null);
	let einzel: MediumKurz[] = $state([]);

	Promise.all([get<{ punkte: [string, number, number][] }>('/karte'), get<{ orte: Ort[] }>('/orte')])
		.then(([k, o]) => {
			punkte = k.punkte;
			orte = o.orte;
		})
		.catch(fehlerMelden);

	async function fotoOeffnen(id: string) {
		try {
			const r = await get<{ medium: MediumKurz }>(`/medien/${id}`);
			einzel = [r.medium];
			offen = 0;
		} catch (f) {
			fehlerMelden(f);
		}
	}
</script>

<svelte:head><title>{t('Orte')} · pictscher</title></svelte:head>

<main>
	<header>
		<h1>{t('Orte')}</h1>
		<p class="leise">{punkte ? anzahl(punkte.length, 'Foto mit Ort', 'Fotos mit Ort') : ''}</p>
	</header>

	{#if punkte?.length}
		<!-- Die Karte wählt die Sprache der Ortsnamen beim Erstellen: nach einem Sprachwechsel neu aufbauen -->
		<div class="kartenrahmen">{#key spracheZustand.aktuell}<Karte {punkte} oeffnen={fotoOeffnen} />{/key}</div>
	{:else if punkte}
		<div class="leer">
			<h2>{t('Noch keine Fotos mit Ort')}</h2>
			<p class="leise">{t('Fotos vom Handy mit eingeschaltetem Standort erscheinen hier auf der Karte.')}</p>
		</div>
	{/if}

	{#if orte.length}
		<h2>{t('Alle Orte')}</h2>
		<div class="orte">
			{#each orte as o (o.land + (o.ort ?? ''))}
				<button
					class="ort"
					onclick={() => goto(`/suche?q=${encodeURIComponent(o.ort ?? o.landName)}`)}
					oncontextmenu={(e) =>
						menueZeigen(e, [
							{ text: t('Fotos von hier zeigen'), symbol: 'oeffnen', aktion: () => goto(`/suche?q=${encodeURIComponent(o.ort ?? o.landName)}`) },
							{ text: t('In neuem Tab öffnen'), symbol: 'oeffnen', aktion: () => window.open(`/suche?q=${encodeURIComponent(o.ort ?? o.landName)}`, '_blank') }
						])}
				>
					<img src={vorschauUrl({ id: o.titelId })} alt="" loading="lazy" />
					<span class="name">{o.ort ?? o.landName}</span>
					<span class="leise klein">{o.ort ? `${o.landName} · ` : ''}{anzahl(o.anzahl, 'Foto', 'Fotos')}</span>
				</button>
			{/each}
		</div>
		<p class="leise quelle">{t('Ortsnamen: GeoNames (CC BY 4.0), offline bestimmt.')}</p>
	{/if}
</main>

<Betrachter medien={einzel} bind:index={offen} />

<style>
	main {
		padding: 28px 32px 80px;
	}
	header {
		display: flex;
		align-items: baseline;
		gap: 14px;
		margin-bottom: 20px;
	}
	.kartenrahmen {
		height: min(62vh, 640px);
	}
	h2 {
		font-size: var(--pz-text-md);
		margin: 32px 0 12px;
	}
	.orte {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(160px, 1fr));
		gap: 16px;
	}
	.ort {
		display: grid;
		gap: 4px;
		padding: 0;
		border: 0;
		background: none;
		color: inherit;
		font: inherit;
		text-align: left;
		cursor: pointer;
	}
	.ort img {
		width: 100%;
		aspect-ratio: 1;
		object-fit: cover;
		border-radius: 12px;
		background: var(--pz-flaeche-2);
	}
	.ort:hover img {
		filter: brightness(1.06);
	}
	.name {
		font-weight: 500;
	}
	.klein,
	.quelle {
		font-size: var(--pz-text-sm);
	}
	.quelle {
		margin-top: 24px;
	}
	.leer {
		padding: 60px 0;
		text-align: center;
		display: grid;
		gap: 8px;
	}
	@media (max-width: 860px) {
		main {
			padding: 16px 12px 80px;
		}
		.orte {
			grid-template-columns: repeat(auto-fill, minmax(120px, 1fr));
		}
	}
</style>
