<script lang="ts">
	import { page } from '$app/state';
	import { goto } from '$app/navigation';
	import { loeschen, patch, post, put } from './api';
	import Dialog from './Dialog.svelte';
	import Statusanzeige from './Statusanzeige.svelte';
	import { menueZeigen } from './rechtsklick.svelte';
	import Symbol, { type SymbolName } from './Symbol.svelte';
	import type { Bereich } from './typen';
	import { bereichName, t } from './sprache.svelte';
	import { bereicheLaden, fehlerMelden, geaendert, melden, zustand } from './zustand.svelte';

	let { offen = $bindable(false) }: { offen?: boolean } = $props();

	const SYMBOL: Record<string, SymbolName> = { eigen: 'person', familie: 'familie', gemeinsam: 'ordner', backup: 'wolke', extern: 'extern', geteilt: 'geteilt' };

	const sichtbar = $derived(zustand.bereiche.filter((b) => !b.ausgeblendet));
	const versteckt = $derived(zustand.bereiche.filter((b) => b.ausgeblendet));
	let versteckteZeigen = $state(false);

	// ── Neuer Hauptordner / neuer Ordner in einem Bereich ──
	let hauptOffen = $state(false);
	let hauptName = $state('');
	let fuerAlle = $state(true);
	let neuIn = $state<Bereich | null>(null);
	let neuName = $state('');
	let neuOffen = $state(false);

	function hauptordnerNeu() {
		hauptName = '';
		fuerAlle = true;
		hauptOffen = true;
	}

	async function hauptordnerAnlegen(e: SubmitEvent) {
		e.preventDefault();
		try {
			const r = await post<{ id: string }>('/hauptordner', { name: hauptName.trim(), fuerAlle });
			hauptOffen = false;
			await bereicheLaden();
			offen = false;
			await goto(`/ordner/${r.id}`);
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function ordnerInBereichAnlegen(e: SubmitEvent) {
		e.preventDefault();
		if (!neuIn) return;
		try {
			const r = await post<{ id: string }>(`/ordner/${neuIn.ordnerId}/unterordner`, { name: neuName.trim() });
			neuOffen = false;
			geaendert();
			offen = false;
			await goto(`/ordner/${r.id}`);
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function ausblenden(b: Bereich, aus: boolean) {
		try {
			await put(`/bereiche/${b.ordnerId}/ausgeblendet`, { aus });
			await bereicheLaden();
			if (aus) melden(t('„{name}“ ist ausgeblendet. Unten in der Liste kannst du es wieder einblenden.', { name: bereichName(b) }));
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function hauptordnerEntfernen(b: Bereich) {
		if (!confirm(t('Den leeren Hauptordner „{name}“ entfernen?', { name: b.name }))) return;
		try {
			await loeschen(`/hauptordner/${b.ordnerId}`);
			await bereicheLaden();
			if (pfad === `/ordner/${b.ordnerId}`) await goto('/');
		} catch (f) {
			fehlerMelden(f);
		}
	}

	// ── Hauptordner umbenennen ──
	let umbenennenIn = $state<Bereich | null>(null);
	let umbenennenName = $state('');
	let umbenennenOffen = $state(false);

	async function hauptordnerUmbenennen(e: SubmitEvent) {
		e.preventDefault();
		if (!umbenennenIn) return;
		try {
			await patch(`/ordner/${umbenennenIn.ordnerId}`, { name: umbenennenName.trim() });
			umbenennenOffen = false;
			await bereicheLaden();
			geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	function bereichMenue(e: MouseEvent, b: Bereich) {
		menueZeigen(e, [
			{ text: t('Öffnen'), symbol: 'oeffnen', aktion: () => goto(`/ordner/${b.ordnerId}`) },
			b.stufe >= 2 && {
				text: t('Neuer Ordner darin'),
				symbol: 'ordnerPlus',
				aktion: () => {
					neuName = '';
					neuIn = b;
					neuOffen = true;
				}
			},
			(b.art === 'gemeinsam' || b.art === 'familie') && b.stufe >= 3 && {
				text: t('Umbenennen'),
				symbol: 'umbenennen',
				aktion: () => {
					umbenennenName = b.name;
					umbenennenIn = b;
					umbenennenOffen = true;
				}
			},
			{ text: t('Als ZIP herunterladen'), symbol: 'herunterladen', href: `/api/ordner/${b.ordnerId}/zip`, download: true },
			'trenner',
			b.ausgeblendet
				? { text: t('Wieder einblenden'), symbol: 'auge', aktion: () => ausblenden(b, false) }
				: { text: t('Ausblenden'), symbol: 'augeZu', aktion: () => ausblenden(b, true) },
			b.art === 'gemeinsam' && b.stufe >= 3 && { text: t('Hauptordner entfernen'), symbol: 'papierkorb', gefahr: true, aktion: () => hauptordnerEntfernen(b) },
			'trenner',
			{ text: t('Neuer Hauptordner …'), symbol: 'plus', aktion: hauptordnerNeu }
		]);
	}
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

{#snippet eintrag(href: string, symbol: SymbolName, text: string, aktiv = pfad === href)}
	<a {href} class:aktiv aria-current={aktiv ? 'page' : undefined} onclick={() => (offen = false)}><Symbol name={symbol} groesse={18} /><span class="name">{text}</span></a>
{/snippet}

<nav class="leiste" class:offen>
	<a class="logo" href="/" onclick={() => (offen = false)}>
		<img src="/mark.svg" alt="" width="28" height="28" />
		<span>pictscher</span>
	</a>

	<form class="suche" onsubmit={suchen} role="search">
		<Symbol name="suchen" groesse={16} />
		<input type="search" placeholder={t('Suchen, z. B. Hund am Strand')} bind:value={suchtext} aria-label={t('Fotos durchsuchen')} />
	</form>

	<div class="gruppe">
		<span class="ueber">{t('Fotos')}</span>
		{@render eintrag('/', 'zeitleiste', t('Zeitleiste'), pfad === '/' || pfad === '/zeitleiste')}
		{@render eintrag('/favoriten', 'stern', t('Favoriten'))}
		{@render eintrag('/leute', 'person', t('Personen'), pfad.startsWith('/leute'))}
		{@render eintrag('/orte', 'ort', t('Orte'))}
	</div>

	<!-- svelte-ignore a11y_no_static_element_interactions -->
	<div class="gruppe" oncontextmenu={(e) => menueZeigen(e, [{ text: t('Neuer Hauptordner …'), symbol: 'plus', aktion: hauptordnerNeu }])}>
		<div class="kopf">
			<span class="ueber">{t('Ordner')}</span>
			<button class="plus" onclick={hauptordnerNeu} title={t('Neuer Hauptordner')} aria-label={t('Neuer Hauptordner')}><Symbol name="plus" groesse={15} /></button>
		</div>
		{#each [...sichtbar, ...(versteckteZeigen ? versteckt : [])] as b (b.ordnerId)}
			<a
				href="/ordner/{b.ordnerId}"
				class:aktiv={pfad === `/ordner/${b.ordnerId}`}
				class:blass={b.ausgeblendet}
				onclick={() => (offen = false)}
				oncontextmenu={(e) => bereichMenue(e, b)}
				title={b.von ? t('geteilt von {name}', { name: b.von }) : b.art === 'backup' ? t('Handy-Backups, ein Ordner pro Person') : undefined}
			>
				<Symbol name={SYMBOL[b.art]} groesse={18} />
				<span class="name">{bereichName(b)}</span>
				{#if b.ausgeblendet}
					<button
						class="einblenden"
						title={t('Wieder einblenden')}
						onclick={(e) => {
							e.preventDefault();
							e.stopPropagation();
							void ausblenden(b, false);
						}}><Symbol name="auge" groesse={15} /></button
					>
				{:else if b.stufe === 1}<span class="marke">{t('ansehen')}</span>{/if}
			</a>
		{/each}
		{#if versteckt.length}
			<button class="versteckte" onclick={() => (versteckteZeigen = !versteckteZeigen)}>
				{versteckteZeigen ? t('Ausgeblendete verbergen') : t('{n} ausgeblendet', { n: versteckt.length })}
			</button>
		{/if}
	</div>

	<div class="gruppe">
		<span class="ueber">{t('Werkzeuge')}</span>
		{@render eintrag('/duplikate', 'duplikat', t('Duplikate'))}
		{@render eintrag('/papierkorb', 'papierkorb', t('Papierkorb'))}
	</div>

	<div class="unten">
		<Statusanzeige onklick={() => (offen = false)} />
		<div class="gruppe">
			<span class="ueber">{t('Verwaltung')}</span>
			{@render eintrag('/statistik', 'statistik', t('Statistik'))}
			{#if zustand.benutzer?.istAdmin}{@render eintrag('/system', 'system', t('Systemzustand'))}{/if}
			{@render eintrag('/einstellungen', 'einstellungen', t('Einstellungen'), pfad.startsWith('/einstellungen'))}
		</div>
		<div class="person">
			<span class="kreis">{zustand.benutzer?.anzeigename.slice(0, 1).toUpperCase()}</span>
			<span class="name">{zustand.benutzer?.anzeigename}</span>
			<button class="knopf still rund" onclick={themaWechseln} title={t('Hell/Dunkel')}><Symbol name={thema === 'dunkel' ? 'sonne' : 'mond'} groesse={18} /></button>
			<button class="knopf still rund" onclick={abmelden} title={t('Abmelden')}><Symbol name="abmelden" groesse={18} /></button>
		</div>
	</div>
</nav>
<Dialog bind:offen={hauptOffen} titel={t('Neuer Hauptordner')}>
	<form id="hauptordner" onsubmit={hauptordnerAnlegen}>
		<!-- svelte-ignore a11y_autofocus -->
		<input class="eingabe" bind:value={hauptName} placeholder={t('Name, z. B. Ferien oder Hochzeit')} required autofocus maxlength="200" />
		<label class="haekchen"><input type="checkbox" bind:checked={fuerAlle} /> {t('Alle im Haushalt dürfen hinein')}</label>
	</form>
	<p class="leise klein">{t('Entsteht als echter Ordner auf dem NAS, gleich neben «Familie».')}
		{fuerAlle ? t('Alle Personen können Fotos ansehen und hinzufügen.') : t('Nur du siehst ihn; teilen kannst du ihn später.')}</p>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (hauptOffen = false)}>{t('Abbrechen')}</button>
		<button class="knopf haupt" form="hauptordner">{t('Anlegen')}</button>
	{/snippet}
</Dialog>

<Dialog bind:offen={neuOffen} titel={t('Neuer Ordner in „{name}“', { name: neuIn ? bereichName(neuIn) : '' })}>
	<form id="neuInBereich" onsubmit={ordnerInBereichAnlegen}>
		<!-- svelte-ignore a11y_autofocus -->
		<input class="eingabe" bind:value={neuName} placeholder={t('Name')} required autofocus maxlength="200" />
	</form>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (neuOffen = false)}>{t('Abbrechen')}</button>
		<button class="knopf haupt" form="neuInBereich">{t('Anlegen')}</button>
	{/snippet}
</Dialog>

<Dialog bind:offen={umbenennenOffen} titel={t('Hauptordner umbenennen')}>
	<form id="hauptUmbenennen" onsubmit={hauptordnerUmbenennen}>
		<!-- svelte-ignore a11y_autofocus -->
		<input class="eingabe" bind:value={umbenennenName} placeholder={t('Name')} required autofocus maxlength="200" />
	</form>
	<p class="leise klein">{t('Der Ordner auf dem NAS bekommt den neuen Namen. Fotos, Freigaben und Gesichter bleiben.')}</p>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (umbenennenOffen = false)}>{t('Abbrechen')}</button>
		<button class="knopf haupt" form="hauptUmbenennen">{t('Umbenennen')}</button>
	{/snippet}
</Dialog>

{#if offen}<button class="vorhang" aria-label={t('Menü schliessen')} onclick={() => (offen = false)}></button>{/if}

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
		gap: 20px;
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
	.kopf {
		display: flex;
		align-items: center;
		justify-content: space-between;
		padding-right: 4px;
	}
	.plus {
		display: grid;
		place-items: center;
		width: 24px;
		height: 24px;
		margin-bottom: 6px;
		border: 0;
		border-radius: 7px;
		background: none;
		color: var(--pz-text-leise);
		cursor: pointer;
	}
	.plus:hover {
		background: var(--pz-flaeche-2);
		color: var(--pz-text);
	}
	a.blass {
		opacity: 0.55;
	}
	.einblenden {
		display: grid;
		place-items: center;
		padding: 2px;
		border: 0;
		background: none;
		color: var(--pz-text-leise);
		cursor: pointer;
	}
	.versteckte {
		justify-self: start;
		margin: 2px 0 0 10px;
		padding: 2px 0;
		border: 0;
		background: none;
		color: var(--pz-text-leise);
		font: 500 12px var(--pz-font);
		cursor: pointer;
	}
	.versteckte:hover {
		color: var(--pz-text);
	}
	.haekchen {
		display: flex;
		align-items: center;
		gap: 8px;
		margin-top: 12px;
		font-weight: 500;
	}
	.ueber {
		padding: 0 10px 6px;
		font: 500 12px var(--pz-mono);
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
		/* Reiner Akzent auf dem getönten Grund hatte nur 3.8:1 Kontrast (WCAG verlangt 4.5:1, axe 2026-12) */
		color: color-mix(in srgb, var(--pz-akzent) 75%, var(--pz-text));
	}
	.name {
		flex: 1;
		min-width: 0;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.marke {
		font: 500 12px var(--pz-mono);
		color: var(--pz-text-leise);
	}
	.unten {
		margin-top: auto;
		display: grid;
		/* Nie breiter als die Leiste: bei langen Namen fiel sonst der zweite Knopf unten rechts aus dem Bild (Audit 2026-12) */
		grid-template-columns: minmax(0, 1fr);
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
