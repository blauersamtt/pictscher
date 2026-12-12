<script lang="ts">
	import { kachel, kachelSetzen, KACHEL_MAX, KACHEL_MIN, KACHEL_SCHRITT, KACHEL_STANDARD } from './kachelgroesse.svelte';
	import { t } from './sprache.svelte';

	/** Regler für die Grösse der Vorschaubilder. Tastatur: Pfeiltasten, Bild auf/ab, Pos1/Ende. */
</script>

<label class="regler" title={t('Grösse der Vorschaubilder (auch mit Ctrl + Mausrad)')}>
	<svg width="14" height="14" viewBox="0 0 24 24" aria-hidden="true"><rect x="5" y="5" width="14" height="14" rx="2" /></svg>
	<input
		type="range"
		min={KACHEL_MIN}
		max={KACHEL_MAX}
		step={KACHEL_SCHRITT}
		value={kachel.px ?? KACHEL_STANDARD}
		oninput={(e) => kachelSetzen(Number(e.currentTarget.value))}
		aria-label={t('Grösse der Vorschaubilder')}
	/>
	<svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="3" /></svg>
</label>

<style>
	.regler {
		display: inline-flex;
		align-items: center;
		gap: 8px;
		height: 32px;
		padding: 0 12px;
		border-radius: var(--pz-radius-pille);
		border: 1px solid var(--pz-linie);
		background: var(--pz-flaeche);
		color: var(--pz-text-leise);
	}
	svg {
		fill: none;
		stroke: currentColor;
		stroke-width: 1.75;
		flex: none;
	}
	input {
		width: 120px;
		accent-color: var(--pz-akzent);
		margin: 0;
	}
	.regler:focus-within {
		border-color: var(--pz-akzent);
	}
</style>
