<script lang="ts">
	import { gesichtUrl } from './api';
	import { anzahl } from './format';
	import { t } from './sprache.svelte';
	import type { Person } from './typen';

	/** Rundes Gesicht mit Name und Anzahl Fotos; führt zur Seite der Person. */
	let { person, klein = false }: { person: Person; klein?: boolean } = $props();
</script>

<a class="person" class:klein class:versteckt={person.versteckt} href="/leute/{person.id}">
	<img src={gesichtUrl(person.gesichtId)} alt="" loading="lazy" />
	<span class="name" class:leise={!person.name}>{person.name ?? t('Unbenannt')}</span>
	{#if !klein}<span class="leise anzahl">{anzahl(person.anzahl, 'Foto', 'Fotos')}</span>{/if}
</a>

<style>
	.person {
		display: grid;
		justify-items: center;
		gap: 4px;
		text-align: center;
		color: inherit;
		text-decoration: none;
		min-width: 0;
	}
	img {
		width: 112px;
		height: 112px;
		border-radius: 50%;
		object-fit: cover;
		background: var(--pz-flaeche-2);
		transition: transform var(--pz-dauer, 0.15s) var(--pz-kurve, ease);
	}
	.person:hover img {
		transform: scale(1.04);
	}
	.klein img {
		width: 64px;
		height: 64px;
	}
	.name {
		font-weight: 500;
		max-width: 100%;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.anzahl {
		font-size: var(--pz-text-sm);
	}
	.versteckt img {
		opacity: 0.45;
	}
</style>
