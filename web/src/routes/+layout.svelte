<script lang="ts">
	import '@fontsource-variable/geist';
	import '@fontsource-variable/geist-mono';
	import '../../../brand/tokens.css';
	import '../lib/stil.css';
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { onMount } from 'svelte';
	import { ApiFehler, beiAbmeldungAufrufen, get } from '../lib/api';
	import Hochladeleiste from '../lib/Hochladeleiste.svelte';
	import Kontextmenue from '../lib/Kontextmenue.svelte';
	import Seitenleiste from '../lib/Seitenleiste.svelte';
	import { t } from '../lib/sprache.svelte';
	import Symbol from '../lib/Symbol.svelte';
	import { raumnavigationStarten, tvAnsichtAnwenden } from '../lib/raumnavigation';
	import type { Benutzer } from '../lib/typen';
	import { bereicheLaden, meldungen, zustand } from '../lib/zustand.svelte';

	let { children } = $props();

	/** Seiten ohne Anmeldung und ohne Seitenleiste */
	const OFFEN = ['/einrichten', '/anmelden'];
	const offeneSeite = $derived(OFFEN.includes(page.url.pathname));

	let bereit = $state(false);
	let fehler = $state('');
	let menue = $state(false);

	async function pruefen() {
		fehler = '';
		try {
			const e = await get<{ eingerichtet: boolean }>('/einrichtung');
			if (!e.eingerichtet) {
				if (page.url.pathname !== '/einrichten') await goto('/einrichten', { replaceState: true });
				bereit = true;
				return;
			}
			try {
				const r = await get<{ benutzer: Benutzer }>('/ich');
				zustand.benutzer = r.benutzer;
				await bereicheLaden();
				if (offeneSeite) await goto('/', { replaceState: true });
			} catch (f) {
				if (!(f instanceof ApiFehler && f.status === 401)) throw f;
				zustand.benutzer = null;
				if (page.url.pathname !== '/anmelden') {
					const weiter = page.url.pathname === '/' ? '' : `?weiter=${encodeURIComponent(page.url.pathname)}`;
					await goto(`/anmelden${weiter}`, { replaceState: true });
				}
			}
			bereit = true;
		} catch (f) {
			fehler = f instanceof Error ? f.message : String(f);
		}
	}

	onMount(() => {
		beiAbmeldungAufrufen(() => {
			if (zustand.benutzer) {
				zustand.benutzer = null;
				goto('/anmelden');
			}
		});
		pruefen();
		tvAnsichtAnwenden();
		return raumnavigationStarten();
	});
</script>

{#if fehler}
	<main class="mitte">
		<img src="/mark.svg" alt="" width="56" height="56" />
		<h2>{t('Pictscher antwortet nicht')}</h2>
		<p class="leise">{fehler}</p>
		<button class="knopf" onclick={pruefen}>{t('Nochmals versuchen')}</button>
	</main>
{:else if !bereit}
	<main class="mitte"><img class="pulsiert" src="/mark.svg" alt={t('Lädt')} width="48" height="48" /></main>
{:else if offeneSeite || !zustand.benutzer}
	{@render children()}
{:else}
	<div class="app">
		<Seitenleiste bind:offen={menue} />
		<div class="hauptbereich">
			<header class="mobil">
				<button class="knopf still rund" onclick={() => (menue = true)} aria-label={t('Menü')}><Symbol name="menue" /></button>
				<a href="/" class="mobil-logo"><img src="/mark.svg" alt="" width="24" height="24" />pictscher</a>
			</header>
			{@render children()}
		</div>
	</div>
	<Hochladeleiste />
{/if}

<Kontextmenue />

<div class="meldungen" aria-live="polite">
	{#each meldungen as m (m.id)}
		<div class="meldung {m.art}">{m.text}</div>
	{/each}
</div>

<style>
	.app {
		display: flex;
		min-height: 100vh;
	}
	.hauptbereich {
		flex: 1;
		min-width: 0;
	}
	.mitte {
		min-height: 100vh;
		display: grid;
		place-content: center;
		justify-items: center;
		gap: 14px;
		text-align: center;
		padding: 24px;
	}
	.mitte img {
		border-radius: 12px;
	}
	.pulsiert {
		animation: puls 1.2s ease-in-out infinite;
	}
	@keyframes puls {
		50% {
			opacity: 0.4;
		}
	}
	.mobil {
		display: none;
	}
	@media (max-width: 860px) {
		.mobil {
			display: flex;
			align-items: center;
			gap: 8px;
			padding: 8px 12px;
			position: sticky;
			top: 0;
			z-index: 20;
			background: color-mix(in srgb, var(--pz-bg) 88%, transparent);
			backdrop-filter: blur(10px);
			border-bottom: 1px solid var(--pz-linie);
		}
		.mobil-logo {
			display: flex;
			align-items: center;
			gap: 8px;
			text-decoration: none;
			font: 600 17px var(--pz-font);
			letter-spacing: -0.03em;
		}
		.mobil-logo img {
			border-radius: 6px;
		}
	}
	.meldungen {
		position: fixed;
		left: 50%;
		bottom: 20px;
		translate: -50% 0;
		z-index: 60;
		display: grid;
		gap: 8px;
		justify-items: center;
		pointer-events: none;
	}
	.meldung {
		padding: 10px 16px;
		border-radius: 12px;
		background: var(--pz-night);
		color: var(--pz-paper);
		font-weight: 500;
		box-shadow: 0 8px 30px rgb(0 0 0 / 0.3);
		max-width: min(560px, calc(100vw - 32px));
	}
	.meldung.fehler {
		background: var(--pz-fehler-tief);
		color: #fff;
	}
</style>
