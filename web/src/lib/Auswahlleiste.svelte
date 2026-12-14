<script lang="ts">
	import { anzahl } from './format';
	import type { FotoAktionen } from './fotoaktionen.svelte';
	import OrdnerWahl from './OrdnerWahl.svelte';
	import Symbol from './Symbol.svelte';
	import { t } from './sprache.svelte';

	/** Leiste unten, sobald Fotos ausgewählt sind: verschieben, löschen, fertig. Dazu der «Wohin?»-Dialog. */
	let { aktionen }: { aktionen: FotoAktionen } = $props();

	function taste(e: KeyboardEvent) {
		if (e.key !== 'Escape' || !aktionen.auswahl.length) return;
		if (document.querySelector('.betrachter')) return; // dort schliesst Esc das Grossbild
		aktionen.fertig();
	}
</script>

<svelte:window onkeydown={taste} />

{#if aktionen.auswahl.length}
	<div class="auswahlleiste">
		<b>{t('{anzahl} ausgewählt', { anzahl: anzahl(aktionen.auswahl.length, 'Foto', 'Fotos') })}</b>
		<button class="knopf" onclick={() => aktionen.verschiebenOeffnen()}><Symbol name="verschieben" groesse={18} />{t('Verschieben')}</button>
		<button class="knopf gefahr" onclick={() => aktionen.loeschen()}><Symbol name="papierkorb" groesse={18} />{t('Löschen')}</button>
		<button class="knopf still" onclick={() => aktionen.fertig()}>{t('Fertig')}</button>
	</div>
{/if}

<OrdnerWahl
	bind:offen={aktionen.wahlOffen}
	titel={t('{anzahl} verschieben nach …', { anzahl: anzahl(aktionen.zuVerschieben.length, 'Foto', 'Fotos') })}
	knopf={t('Hierhin verschieben')}
	gewaehlt={(id, name) => aktionen.verschieben(id, name)}
/>

<style>
	.auswahlleiste {
		position: fixed;
		left: 50%;
		bottom: 20px;
		translate: -50% 0;
		z-index: 35;
		display: flex;
		align-items: center;
		gap: 10px;
		padding: 8px 8px 8px 18px;
		border-radius: 999px;
		background: var(--pz-flaeche);
		border: 1px solid var(--pz-linie);
		box-shadow: 0 14px 40px rgb(0 0 0 / 0.25);
		white-space: nowrap;
	}
	@media (max-width: 860px) {
		.auswahlleiste {
			left: 8px;
			right: 8px;
			translate: none;
			border-radius: 16px;
			flex-wrap: wrap;
		}
	}
</style>
