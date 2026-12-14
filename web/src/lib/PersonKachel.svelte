<script lang="ts">
	import { goto } from '$app/navigation';
	import { gesichtUrl, patch } from './api';
	import { anzahl } from './format';
	import { menueZeigen } from './rechtsklick.svelte';
	import { t } from './sprache.svelte';
	import type { Person } from './typen';
	import { fehlerMelden, geaendert, melden } from './zustand.svelte';

	/** Rundes Gesicht mit Name und Anzahl Fotos; führt zur Seite der Person. */
	let { person, klein = false }: { person: Person; klein?: boolean } = $props();

	async function verstecken() {
		try {
			await patch(`/leute/${person.id}`, { versteckt: !person.versteckt });
			melden(person.versteckt ? t('Wieder sichtbar.') : t('Versteckt. Unter „Versteckte zeigen“ findest du die Person wieder.'));
			geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	function menue(e: MouseEvent) {
		menueZeigen(e, [
			{ text: t('Öffnen'), symbol: 'oeffnen', aktion: () => goto(`/leute/${person.id}`) },
			{ text: t('In neuem Tab öffnen'), symbol: 'oeffnen', aktion: () => window.open(`/leute/${person.id}`, '_blank') },
			'trenner',
			{ text: person.versteckt ? t('Wieder zeigen') : t('Verstecken'), symbol: 'auge', aktion: () => void verstecken() }
		]);
	}
</script>

<a class="person" class:klein class:versteckt={person.versteckt} href="/leute/{person.id}" oncontextmenu={menue}>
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
