<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { post } from './api';
	import Symbol, { type SymbolName } from './Symbol.svelte';
	import { fehlerMelden, zustand } from './zustand.svelte';

	let { offen = $bindable(false) }: { offen?: boolean } = $props();

	const SYMBOL: Record<string, SymbolName> = { eigen: 'ordner', familie: 'familie', extern: 'extern', geteilt: 'geteilt' };
	const pfad = $derived(page.url.pathname);

	let thema = $state(typeof localStorage !== 'undefined' ? (localStorage.getItem('pz-thema') ?? '') : '');
	function themaWechseln() {
		const dunkel = thema ? thema === 'dunkel' : matchMedia('(prefers-color-scheme: dark)').matches;
		thema = dunkel ? 'hell' : 'dunkel';
		localStorage.setItem('pz-thema', thema);
		document.documentElement.dataset.theme = thema;
	}

	let suchtext = $state('');
	$effect(() => {
		// Suchfeld zeigt den aktuellen Begriff, solange man auf der Suchseite ist
		if (pfad === '/suche') suchtext = page.url.searchParams.get('q') ?? '';
	});
	function suchen(e: SubmitEvent) {
		e.preventDefault();
		const q = suchtext.trim();
		if (!q) return;
		offen = false;
		void goto(`/suche?q=${encodeURIComponent(q)}`);
	}

	async function abmelden() {
		try {
			await post('/abmelden');
			zustand.benutzer = null;
			await goto('/anmelden');
		} catch (f) {
			fehlerMelden(f);
		}
	}
</script>

<nav class="leiste" class:offen>
	<a class="logo" href="/" onclick={() => (offen = false)}>
		<img src="/mark.svg" alt="" width="28" height="28" />
		<span>pictscher</span>
	</a>

	<div class="gruppe">
		<span class="ueber">Ordner</span>
		{#each zustand.bereiche as b (b.ordnerId)}
			<a href="/ordner/{b.ordnerId}" class:aktiv={pfad === `/ordner/${b.ordnerId}`} onclick={() => (offen = false)} title={b.von ? `geteilt von ${b.von}` : undefined}>
				<Symbol name={SYMBOL[b.art]} groesse={18} />
				<span class="name">{b.name}</span>
				{#if b.stufe === 1}<span class="marke">ansehen</span>{/if}
			</a>
		{/each}
	</div>

	<form class="suche" onsubmit={suchen} role="search">
		<Symbol name="suchen" groesse={16} />
		<input type="search" placeholder="Suchen, z. B. Hund am Strand" bind:value={suchtext} aria-label="Fotos durchsuchen" />
	</form>

	<div class="gruppe">
		<span class="ueber">Fotos</span>
		<a href="/zeitleiste" class:aktiv={pfad === '/zeitleiste'} onclick={() => (offen = false)}><Symbol name="zeitleiste" groesse={18} /><span class="name">Zeitleiste</span></a>
		<a href="/favoriten" class:aktiv={pfad === '/favoriten'} onclick={() => (offen = false)}><Symbol name="stern" groesse={18} /><span class="name">Favoriten</span></a>
		<a href="/leute" class:aktiv={pfad.startsWith('/leute')} onclick={() => (offen = false)}><Symbol name="person" groesse={18} /><span class="name">Personen</span></a>
		<a href="/orte" class:aktiv={pfad === '/orte'} onclick={() => (offen = false)}><Symbol name="ort" groesse={18} /><span class="name">Orte</span></a>
		<a href="/duplikate" class:aktiv={pfad === '/duplikate'} onclick={() => (offen = false)}><Symbol name="duplikat" groesse={18} /><span class="name">Duplikate</span></a>
		<a href="/papierkorb" class:aktiv={pfad === '/papierkorb'} onclick={() => (offen = false)}><Symbol name="papierkorb" groesse={18} /><span class="name">Papierkorb</span></a>
	</div>

	<div class="unten">
		<a href="/einstellungen" class:aktiv={pfad.startsWith('/einstellungen')} onclick={() => (offen = false)}><Symbol name="einstellungen" groesse={18} /><span class="name">Einstellungen</span></a>
		<div class="person">
			<span class="kreis">{zustand.benutzer?.anzeigename.slice(0, 1).toUpperCase()}</span>
			<span class="name">{zustand.benutzer?.anzeigename}</span>
			<button class="knopf still rund" onclick={themaWechseln} title="Hell/Dunkel"><Symbol name={thema === 'dunkel' ? 'sonne' : 'mond'} groesse={18} /></button>
			<button class="knopf still rund" onclick={abmelden} title="Abmelden"><Symbol name="abmelden" groesse={18} /></button>
		</div>
	</div>
</nav>
{#if offen}<button class="vorhang" aria-label="Menü schliessen" onclick={() => (offen = false)}></button>{/if}

<style>
	.suche {
		display: flex;
		align-items: center;
		gap: 8px;
		padding: 0 10px;
		height: 36px;
		border: 1px solid var(--pz-linie);
		border-radius: 10px;
		background: var(--pz-flaeche, transparent);
		color: var(--pz-text-leise);
	}
	.suche:focus-within {
		border-color: var(--pz-akzent);
	}
	.suche input {
		flex: 1;
		min-width: 0;
		border: 0;
		outline: 0;
		background: transparent;
		color: var(--pz-text);
		font: inherit;
		font-size: var(--pz-text-sm, 14px);
	}
	.leiste {
		position: sticky;
		top: 0;
		height: 100vh;
		width: var(--seitenleiste);
		flex: none;
		display: flex;
		flex-direction: column;
		gap: 22px;
		padding: 18px 12px;
		border-right: 1px solid var(--pz-linie);
		background: var(--pz-bg);
		overflow-y: auto;
	}
	.logo {
		display: flex;
		align-items: center;
		gap: 10px;
		padding: 2px 8px;
		text-decoration: none;
		font: 600 19px var(--pz-font);
		letter-spacing: -0.03em;
	}
	.logo img {
		border-radius: 7px;
	}
	.gruppe {
		display: grid;
		gap: 1px;
	}
	.ueber {
		padding: 0 10px 6px;
		font: 500 11px var(--pz-mono);
		text-transform: uppercase;
		letter-spacing: 0.08em;
		color: var(--pz-text-leise);
	}
	a:not(.logo) {
		display: flex;
		align-items: center;
		gap: 10px;
		padding: 7px 10px;
		border-radius: 9px;
		text-decoration: none;
		color: var(--pz-text);
		font-weight: 500;
	}
	a:not(.logo):hover {
		background: var(--pz-flaeche-2);
	}
	a.aktiv {
		background: color-mix(in srgb, var(--pz-akzent) 14%, transparent);
		color: var(--pz-akzent);
	}
	.name {
		flex: 1;
		min-width: 0;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.marke {
		font: 500 10px var(--pz-mono);
		color: var(--pz-text-leise);
	}
	.unten {
		margin-top: auto;
		display: grid;
		gap: 8px;
	}
	.person {
		display: flex;
		align-items: center;
		gap: 6px;
		padding: 8px 6px 0 8px;
		border-top: 1px solid var(--pz-linie);
	}
	.kreis {
		display: grid;
		place-items: center;
		width: 28px;
		height: 28px;
		border-radius: 50%;
		background: var(--pz-akzent);
		color: var(--pz-akzent-text);
		font-weight: 700;
		font-size: 13px;
		flex: none;
	}
	.vorhang {
		display: none;
	}
	@media (max-width: 860px) {
		.leiste {
			position: fixed;
			z-index: 30;
			left: 0;
			translate: -100% 0;
			transition: translate var(--pz-dauer) var(--pz-kurve);
		}
		.leiste.offen {
			translate: 0 0;
			box-shadow: 0 0 40px rgb(0 0 0 / 0.3);
		}
		.vorhang {
			display: block;
			position: fixed;
			inset: 0;
			z-index: 29;
			border: 0;
			background: rgb(0 0 0 / 0.4);
		}
	}
</style>
