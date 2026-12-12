<script lang="ts" module>
	/** Farbstimmung des weichen Verlaufs. ok/warnung/fehler nur für Zustände (Ampel), die anderen für Zahlen. */
	export type Stimmung = 'ruhig' | 'bernstein' | 'blau' | 'tuerkis' | 'magenta' | 'ok' | 'warnung' | 'fehler';
</script>

<script lang="ts">
	import type { Snippet } from 'svelte';
	import { einblenden } from './einblenden';

	/**
	 * Runde Karte mit weichem Farbverlauf («Mesh») und feinem Korn. Blendet einmal ein, wenn sie sichtbar wird.
	 * Nichts darin wächst beim Darüberfahren; Text bleibt in den normalen Textfarben, damit er lesbar ist.
	 */
	let {
		kicker = '',
		stimmung = 'ruhig',
		breit = false,
		children
	}: { kicker?: string; stimmung?: Stimmung; breit?: boolean; children: Snippet } = $props();
</script>

<section class="infokarte {stimmung}" class:breit use:einblenden>
	{#if kicker}<p class="kicker">{kicker}</p>{/if}
	{@render children()}
</section>

<style>
	.infokarte {
		--a: var(--pz-blende-sonne);
		--b: var(--pz-blende-bernstein);
		--c: var(--pz-blende-blau);
		--staerke: 34%;
		position: relative;
		isolation: isolate;
		overflow: hidden;
		display: grid;
		align-content: start;
		gap: 14px;
		min-width: 0;
		padding: 26px 28px;
		border-radius: 32px;
		border: 1px solid color-mix(in srgb, var(--pz-linie) 70%, transparent);
		color: var(--pz-text);
		background:
			radial-gradient(circle at 8% 0%, color-mix(in srgb, var(--a) var(--staerke), transparent) 0, transparent 46%),
			radial-gradient(circle at 100% 12%, color-mix(in srgb, var(--b) calc(var(--staerke) * 0.8), transparent) 0, transparent 52%),
			radial-gradient(circle at 78% 110%, color-mix(in srgb, var(--c) calc(var(--staerke) * 0.7), transparent) 0, transparent 55%),
			radial-gradient(circle at 0% 100%, color-mix(in srgb, var(--a) calc(var(--staerke) * 0.4), transparent) 0, transparent 40%),
			var(--pz-flaeche);
	}
	/* Feines Korn über dem Verlauf, damit er nicht nach Plastik aussieht */
	.infokarte::after {
		content: '';
		position: absolute;
		inset: 0;
		z-index: -1;
		pointer-events: none;
		opacity: 0.55;
		mix-blend-mode: soft-light;
		background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='180' height='180'%3E%3Cfilter id='k'%3E%3CfeTurbulence type='fractalNoise' baseFrequency='.85' numOctaves='3' stitchTiles='stitch'/%3E%3CfeColorMatrix type='saturate' values='0'/%3E%3C/filter%3E%3Crect width='100%25' height='100%25' filter='url(%23k)'/%3E%3C/svg%3E");
	}
	.breit {
		grid-column: 1 / -1;
	}
	.ruhig {
		--a: var(--pz-graphit-300);
		--b: var(--pz-blende-sonne);
		--c: var(--pz-graphit-200);
		--staerke: 26%;
	}
	.bernstein {
		--a: var(--pz-blende-sonne);
		--b: var(--pz-blende-bernstein);
		--c: var(--pz-blende-koralle);
	}
	.blau {
		--a: var(--pz-blende-blau);
		--b: var(--pz-blende-tuerkis);
		--c: var(--pz-blende-magenta);
	}
	.tuerkis {
		--a: var(--pz-blende-tuerkis);
		--b: var(--pz-blende-sonne);
		--c: var(--pz-blende-blau);
	}
	.magenta {
		--a: var(--pz-blende-magenta);
		--b: var(--pz-blende-koralle);
		--c: var(--pz-blende-sonne);
	}
	.ok {
		--a: var(--pz-gesichert);
		--b: var(--pz-blende-tuerkis);
		--c: var(--pz-gesichert);
	}
	.warnung {
		--a: var(--pz-blende-sonne);
		--b: var(--pz-blende-bernstein);
		--c: var(--pz-blende-sonne);
		--staerke: 40%;
	}
	.fehler {
		--a: var(--pz-fehler);
		--b: var(--pz-blende-koralle);
		--c: var(--pz-fehler);
		--staerke: 38%;
	}
	/* Dunkel: Verläufe leiser, damit der helle Text gut lesbar bleibt */
	:global(:root[data-theme='dunkel']) .infokarte {
		--staerke: 20%;
	}
	@media (prefers-color-scheme: dark) {
		:global(:root:not([data-theme='hell'])) .infokarte {
			--staerke: 20%;
		}
	}
	@media (max-width: 860px) {
		.infokarte {
			padding: 20px;
			border-radius: 28px;
		}
	}
</style>
