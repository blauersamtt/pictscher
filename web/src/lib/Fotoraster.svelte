<script lang="ts">
	import { vorschauUrl } from './api';
	import { dauer } from './format';
	import { t } from './sprache.svelte';
	import Symbol from './Symbol.svelte';
	import type { MediumKurz } from './typen';

	/**
	 * Quadratisches Raster wie in Apple Fotos. Klick öffnet, im Auswahlmodus wählt ein Klick aus.
	 * Shift-Klick wählt einen Bereich. Ausgewählte Fotos lassen sich auf Ordner ziehen.
	 */
	let {
		medien,
		auswahl = $bindable([]),
		auswaehlen = false,
		ziehbar = false,
		oeffnen,
		kontextmenue
	}: {
		medien: MediumKurz[];
		auswahl?: string[];
		auswaehlen?: boolean;
		ziehbar?: boolean;
		oeffnen: (index: number) => void;
		/** Rechtsklick auf ein Foto */
		kontextmenue?: (e: MouseEvent, index: number) => void;
	} = $props();

	let letzter = -1;
	const gewaehlt = $derived(new Set(auswahl));

	function umschalten(i: number, bereich: boolean) {
		const id = medien[i].id;
		if (bereich && letzter >= 0) {
			const [a, b] = [Math.min(letzter, i), Math.max(letzter, i)];
			const neu = new Set(auswahl);
			for (let k = a; k <= b; k++) neu.add(medien[k].id);
			auswahl = [...neu];
		} else {
			auswahl = gewaehlt.has(id) ? auswahl.filter((x) => x !== id) : [...auswahl, id];
		}
		letzter = i;
	}

	function klick(e: MouseEvent, i: number) {
		if (auswaehlen || auswahl.length || e.shiftKey || e.metaKey || e.ctrlKey) {
			e.preventDefault();
			umschalten(i, e.shiftKey);
		} else {
			oeffnen(i);
		}
	}

	function ziehen(e: DragEvent, m: MediumKurz) {
		if (!ziehbar || !e.dataTransfer) return;
		const ids = gewaehlt.has(m.id) ? auswahl : [m.id];
		e.dataTransfer.setData('application/x-pictscher-medien', JSON.stringify(ids));
		e.dataTransfer.effectAllowed = 'move';
	}
</script>

<div class="raster" class:waehlt={auswaehlen || auswahl.length > 0}>
	{#each medien as m, i (m.id)}
		<button
			class="kachel"
			class:gewaehlt={gewaehlt.has(m.id)}
			onclick={(e) => klick(e, i)}
			oncontextmenu={kontextmenue ? (e) => kontextmenue(e, i) : undefined}
			draggable={ziehbar}
			ondragstart={(e) => ziehen(e, m)}
			title={m.dateiname}
		>
			{#if m.vorschau_status === 'fehler'}
				<span class="ersatz"><Symbol name="bild" groesse={28} /><small>{m.dateiname}</small></span>
			{:else}
				<img src={vorschauUrl(m)} alt={m.dateiname} loading="lazy" decoding="async" draggable="false" />
			{/if}
			{#if m.art === 'video'}
				<span class="video"><Symbol name="video" groesse={14} gefuellt />{dauer(m.dauer_ms)}</span>
			{/if}
			{#if m.art === 'raw'}<span class="raw">RAW</span>{/if}
			{#if m.favorit}<span class="fav"><Symbol name="stern" groesse={16} gefuellt /></span>{/if}
			<span
				class="haken"
				role="checkbox"
				aria-checked={gewaehlt.has(m.id)}
				aria-label={t('Auswählen')}
				tabindex="-1"
				onclick={(e) => {
					e.stopPropagation();
					umschalten(i, e.shiftKey);
				}}
				onkeydown={() => {}}
			>
				<Symbol name="haken" groesse={14} />
			</span>
		</button>
	{/each}
</div>

<style>
	.raster {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(var(--kachel, 168px), 1fr));
		gap: 3px;
	}
	.kachel {
		position: relative;
		aspect-ratio: 1;
		padding: 0;
		border: 0;
		background: var(--pz-flaeche-2);
		cursor: pointer;
		overflow: hidden;
		border-radius: 2px;
		content-visibility: auto;
		contain-intrinsic-size: var(--kachel, 168px);
	}
	.kachel img {
		width: 100%;
		height: 100%;
		object-fit: cover;
		transition: transform var(--pz-dauer) var(--pz-kurve);
	}
	.kachel:hover img {
		transform: scale(1.02);
	}
	.kachel.gewaehlt img {
		transform: scale(0.9);
		border-radius: var(--pz-radius-foto);
	}
	.kachel.gewaehlt {
		background: color-mix(in srgb, var(--pz-akzent) 18%, var(--pz-flaeche-2));
	}
	.ersatz {
		display: grid;
		place-items: center;
		align-content: center;
		gap: 6px;
		height: 100%;
		color: var(--pz-text-leise);
		padding: 8px;
	}
	.ersatz small {
		font-size: 11px;
		word-break: break-all;
	}
	.video,
	.raw {
		position: absolute;
		right: 6px;
		bottom: 6px;
		display: flex;
		align-items: center;
		gap: 3px;
		color: #fff;
		font: 600 11px var(--pz-mono);
		text-shadow: 0 1px 3px rgb(0 0 0 / 0.6);
		filter: drop-shadow(0 1px 2px rgb(0 0 0 / 0.5));
	}
	.raw {
		left: 6px;
		right: auto;
		top: 6px;
		bottom: auto;
		background: rgb(0 0 0 / 0.45);
		padding: 1px 5px;
		border-radius: 4px;
		text-shadow: none;
		font-size: 10px;
	}
	.fav {
		position: absolute;
		left: 6px;
		bottom: 6px;
		color: #fff;
		filter: drop-shadow(0 1px 2px rgb(0 0 0 / 0.6));
	}
	.haken {
		position: absolute;
		top: 6px;
		left: 6px;
		width: 22px;
		height: 22px;
		border-radius: 50%;
		display: grid;
		place-items: center;
		border: 1.5px solid #fff;
		background: rgb(0 0 0 / 0.25);
		color: transparent;
		opacity: 0;
		transition: opacity var(--pz-dauer);
	}
	.kachel:hover .haken,
	.waehlt .haken {
		opacity: 1;
	}
	.gewaehlt .haken {
		background: var(--pz-akzent);
		border-color: var(--pz-akzent);
		color: var(--pz-akzent-text);
	}
</style>
