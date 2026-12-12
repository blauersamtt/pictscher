<script lang="ts">
	import { t } from '../lib/sprache.svelte';
	import Zeitleiste from '../lib/Zeitleiste.svelte';
	import { zustand } from '../lib/zustand.svelte';

	// Startseite = Zeitleiste: alle Fotos, die ich sehen darf, neueste zuerst. «Meine Fotos» bleibt in der Seitenleiste.
</script>

<svelte:head><title>{t('Zeitleiste')} · pictscher</title></svelte:head>

{#if !zustand.bereiche.length}
	<main style="padding: 48px">
		<h1>{t('Willkommen')}</h1>
		<p class="leise">{t('Für dich ist noch kein Bereich freigegeben. Frag die Person, die Pictscher eingerichtet hat.')}</p>
	</main>
{:else}
	<Zeitleiste />
{/if}
