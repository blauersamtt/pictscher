<script lang="ts">
	// Fehlerseite für Seitenwechsel, die nicht klappen: vor allem ohne Verbindung (Seitenteile lassen sich nicht laden)
	// oder bei einer unbekannten Adresse. Vorher zeigte SvelteKit nur «500 Internal Error» (Audit 2026-12).
	import { page } from '$app/state';
	import { t } from '../lib/sprache.svelte';

	const offline = $derived(typeof navigator !== 'undefined' && !navigator.onLine);
	const nichtGefunden = $derived(page.status === 404);
</script>

<div class="leer" role="alert">
	{#if offline}
		<h2>{t('Keine Verbindung')}</h2>
		<p class="leise">{t('Pictscher ist gerade nicht erreichbar. Prüfe die Verbindung und lade die Seite neu.')}</p>
	{:else if nichtGefunden}
		<h2>{t('Seite nicht gefunden')}</h2>
		<p class="leise">{t('Diese Adresse gibt es in Pictscher nicht.')}</p>
	{:else}
		<h2>{t('Die Seite liess sich nicht laden')}</h2>
		<p class="leise">{t('Pictscher ist gerade nicht erreichbar. Prüfe die Verbindung und lade die Seite neu.')}</p>
	{/if}
	<div class="knoepfe">
		<button class="knopf haupt" onclick={() => location.reload()}>{t('Neu laden')}</button>
		<a class="knopf" href="/">{t('Zur Übersicht')}</a>
	</div>
</div>

<style>
	.leer {
		display: grid;
		justify-items: center;
		gap: 10px;
		padding: 90px 20px;
		text-align: center;
		color: var(--pz-text-leise);
	}
	.leer h2 {
		color: var(--pz-text);
	}
	.knoepfe {
		display: flex;
		gap: 8px;
		flex-wrap: wrap;
		justify-content: center;
	}
</style>
