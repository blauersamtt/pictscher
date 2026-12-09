<script lang="ts">
	import { get } from '../../lib/api';
	import PersonKachel from '../../lib/PersonKachel.svelte';
	import { t } from '../../lib/sprache.svelte';
	import type { KiStand, Person } from '../../lib/typen';
	import { fehlerMelden, zustand } from '../../lib/zustand.svelte';

	/** Alle erkannten Personen. Benannte zuerst, dann nach Anzahl Fotos. */
	let leute: Person[] = $state([]);
	let stand: KiStand | null = $state(null);
	let alle = $state(false);
	let geladen = $state(false);

	$effect(() => {
		void zustand.aenderung;
		const mitVersteckten = alle;
		Promise.all([get<{ leute: Person[] }>(`/leute${mitVersteckten ? '?alle=1' : ''}`), get<KiStand>('/ki/stand')])
			.then(([l, s]) => {
				leute = l.leute;
				stand = s;
			})
			.catch(fehlerMelden)
			.finally(() => (geladen = true));
	});

	const benannt = $derived(leute.filter((p) => p.name));
	const unbenannt = $derived(leute.filter((p) => !p.name));
</script>

<svelte:head><title>{t('Personen')} · pictscher</title></svelte:head>

<main>
	<header>
		<h1>{t('Personen')}</h1>
		<label class="leise schalter"><input type="checkbox" bind:checked={alle} /> {t('Versteckte zeigen')}</label>
	</header>

	{#if benannt.length}
		<section class="raster">
			{#each benannt as p (p.id)}<PersonKachel person={p} />{/each}
		</section>
	{/if}
	{#if unbenannt.length}
		<h2>{t('Noch ohne Namen')}</h2>
		<p class="leise">{t('Gib ihnen einen Namen, dann findest du sie auch über die Suche.')}</p>
		<section class="raster">
			{#each unbenannt as p (p.id)}<PersonKachel person={p} />{/each}
		</section>
	{/if}

	{#if geladen && !leute.length}
		<div class="leer">
			<h2>{t('Noch keine Personen erkannt')}</h2>
			<p class="leise">
				{#if stand && !stand.eingerichtet}
					{t('Die Gesichtserkennung braucht den KI-Dienst. Wie du ihn einrichtest, steht in der Anleitung.')}
				{:else if stand && stand.offen > 0}
					{t('Die KI schaut sich gerade deine Fotos an ({n} noch offen). Personen erscheinen, sobald jemand auf mindestens drei Fotos ist.', { n: stand.offen })}
				{:else}
					{t('Personen erscheinen, sobald jemand auf mindestens drei Fotos ist.')}
				{/if}
			</p>
		</div>
	{/if}
</main>

<style>
	main {
		padding: 28px 32px 80px;
	}
	header {
		display: flex;
		align-items: baseline;
		justify-content: space-between;
		gap: 14px;
		margin-bottom: 20px;
	}
	h2 {
		font-size: var(--pz-text-md);
		margin: 32px 0 4px;
	}
	.raster {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(128px, 1fr));
		gap: 24px 16px;
		margin-top: 16px;
	}
	.schalter {
		display: flex;
		gap: 6px;
		align-items: center;
		font-size: var(--pz-text-sm);
	}
	.leer {
		padding: 80px 0;
		text-align: center;
		display: grid;
		gap: 8px;
		max-width: 520px;
		margin: 0 auto;
	}
	@media (max-width: 860px) {
		main {
			padding: 16px 16px 80px;
		}
		.raster {
			grid-template-columns: repeat(auto-fill, minmax(96px, 1fr));
		}
	}
</style>
