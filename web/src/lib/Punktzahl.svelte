<script lang="ts" module>
	/** 5×7-Punktschrift für Ziffern und die Trennzeichen von de-CH, fr-CH und en-GB. */
	const ZIFFERN: Record<string, string[]> = {
		'0': ['01110', '10001', '10011', '10101', '11001', '10001', '01110'],
		'1': ['00100', '01100', '00100', '00100', '00100', '00100', '01110'],
		'2': ['01110', '10001', '00001', '00010', '00100', '01000', '11111'],
		'3': ['11111', '00010', '00100', '00010', '00001', '10001', '01110'],
		'4': ['00010', '00110', '01010', '10010', '11111', '00010', '00010'],
		'5': ['11111', '10000', '11110', '00001', '00001', '10001', '01110'],
		'6': ['00110', '01000', '10000', '11110', '10001', '10001', '01110'],
		'7': ['11111', '00001', '00010', '00100', '01000', '01000', '01000'],
		'8': ['01110', '10001', '10001', '01110', '10001', '10001', '01110'],
		'9': ['01110', '10001', '10001', '01111', '00001', '00010', '01100'],
		'.': ['0', '0', '0', '0', '0', '0', '1'],
		',': ['0', '0', '0', '0', '0', '1', '1'],
		'’': ['1', '1', '0', '0', '0', '0', '0'],
		"'": ['1', '1', '0', '0', '0', '0', '0'],
		' ': ['0', '0', '0', '0', '0', '0', '0'],
		'+': ['000', '000', '010', '111', '010', '000', '000'],
		'%': ['11001', '11010', '00010', '00100', '01000', '01011', '10011']
	};
	// Schmale Leerzeichen (fr-CH trennt Tausender damit) wie ein Leerzeichen behandeln
	const ERSATZ: Record<string, string> = { ' ': ' ', ' ': ' ', ' ': ' ' };

	interface Punkt {
		x: number;
		y: number;
		an: boolean;
		n: number;
	}

	export function punkteFuer(text: string): { punkte: Punkt[]; breite: number } {
		const punkte: Punkt[] = [];
		let x = 0;
		let n = 0;
		for (const roh of text) {
			const z = ZIFFERN[ERSATZ[roh] ?? roh];
			if (!z) continue;
			const b = z[0].length;
			for (let sp = 0; sp < b; sp++) {
				for (let y = 0; y < 7; y++) punkte.push({ x: x + sp, y, an: z[y][sp] === '1', n: n++ });
			}
			x += b + 1;
		}
		return { punkte, breite: Math.max(0, x - 1) };
	}
</script>

<script lang="ts">
	/**
	 * Grosse Zahl in Punktschrift, wie auf einer Anzeigetafel. Jeder Punkt ist ein kleiner Kreis;
	 * beim ersten Erscheinen leuchten sie nacheinander auf (nicht bei «weniger Bewegung»).
	 * Bildschirmleser bekommen die Zahl als Text.
	 */
	let { text, punkt = 6 }: { text: string; punkt?: number } = $props();

	const raster = $derived(punkteFuer(text));
</script>

<span class="punktzahl" role="img" aria-label={text}>
	<svg width={raster.breite * punkt} height={7 * punkt} viewBox="0 0 {raster.breite} 7" aria-hidden="true">
		{#each raster.punkte as p (p.n)}
			<circle cx={p.x + 0.5} cy={p.y + 0.5} r="0.4" class:an={p.an} style:--i={p.n} />
		{/each}
	</svg>
</span>

<style>
	.punktzahl {
		display: inline-block;
		line-height: 0;
		color: var(--pz-text);
	}
	svg {
		display: block;
		overflow: visible;
	}
	circle {
		fill: currentColor;
		opacity: 0.08;
	}
	circle.an {
		opacity: 1;
	}
	/* Aufleuchten erst, wenn die umgebende Karte sichtbar wird (.einblenden.da) */
	:global(.einblenden) circle.an {
		opacity: 0.08;
	}
	:global(.einblenden.da) circle.an {
		animation: aufleuchten 420ms var(--pz-kurve) both;
		animation-delay: calc(var(--i) * 4ms + 120ms);
	}
	@keyframes aufleuchten {
		from {
			opacity: 0.08;
		}
		to {
			opacity: 1;
		}
	}
	@media (prefers-reduced-motion: reduce) {
		:global(.einblenden) circle.an,
		:global(.einblenden.da) circle.an {
			opacity: 1;
			animation: none;
		}
	}
</style>
