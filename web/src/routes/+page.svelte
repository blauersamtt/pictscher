<script lang="ts">
	import { goto } from '$app/navigation';
	import { t } from '../lib/sprache.svelte';
	import { zustand } from '../lib/zustand.svelte';

	// Startseite = Ordneransicht: direkt in den ersten Bereich (normalerweise "Meine Fotos")
	$effect(() => {
		const erster = zustand.bereiche[0];
		if (erster) goto(`/ordner/${erster.ordnerId}`, { replaceState: true });
	});
</script>

{#if !zustand.bereiche.length}
	<main style="padding: 48px">
		<h1>{t('Willkommen')}</h1>
		<p class="leise">{t('Für dich ist noch kein Bereich freigegeben. Frag die Person, die Pictscher eingerichtet hat.')}</p>
	</main>
{/if}
