<script lang="ts">
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { untrack } from 'svelte';
	import { ApiFehler, get, loeschen, originalUrl, patch, post, vorschauUrl } from '../../../lib/api';
	import Betrachter from '../../../lib/Betrachter.svelte';
	import Dialog from '../../../lib/Dialog.svelte';
	import { anzahl } from '../../../lib/format';
	import Fotoraster from '../../../lib/Fotoraster.svelte';
	import { menueZeigen, type MenueEintrag } from '../../../lib/rechtsklick.svelte';
	import Freigaben from '../../../lib/Freigaben.svelte';
	import { ausDrop, ausEingabe, dateienHochladen } from '../../../lib/hochladen.svelte';
	import OrdnerWahl from '../../../lib/OrdnerWahl.svelte';
	import Symbol from '../../../lib/Symbol.svelte';
	import { t } from '../../../lib/sprache.svelte';
	import type { OrdnerAntwort } from '../../../lib/typen';
	import { bereicheLaden, fehlerMelden, geaendert, melden, ordnerName, zustand } from '../../../lib/zustand.svelte';

	const id = $derived(page.params.id ?? '');
	let daten = $state<OrdnerAntwort | null>(null);
	let fehler = $state('');
	let auswahl: string[] = $state([]);
	let auswaehlen = $state(false);
	let offen = $state<number | null>(null);
	let dia: number | null = $state(null);

	let neuOffen = $state(false);
	let neuName = $state('');
	/** Worin «Neuer Ordner» anlegt (meist der offene Ordner, per Rechtsklick auch ein Unterordner) */
	let neuIn = $state('');
	/** Um welchen Ordner es bei Umbenennen, Verschieben und Freigeben geht */
	let ziel = $state<{ id: string; name: string }>({ id: '', name: '' });
	let umbenennenOffen = $state(false);
	let umbenennenName = $state('');
	let wahlOffen = $state(false);
	let wahlZweck: 'ordner' | 'medien' = $state('medien');
	let freigabeOffen = $state(false);
	let menueOffen = $state(false);
	let zieheDateien = $state(false);
	let zielOrdner = $state<string | null>(null);

	let dateiEingabe: HTMLInputElement | undefined = $state();
	let ordnerEingabe: HTMLInputElement | undefined = $state();

	let kachel = $state(Number(localStorage.getItem('pz-kachel') || 168));
	$effect(() => localStorage.setItem('pz-kachel', String(kachel)));

	const o = $derived(daten?.ordner);
	/** Name des offenen Ordners, wie er angezeigt wird («Meine Fotos» übersetzt) */
	const titel = $derived(o ? ordnerName(o.id, o.name) : '');
	const darfHochladen = $derived((o?.stufe ?? 0) >= 2 && !o?.nurLesen);
	const darfBearbeiten = $derived((o?.stufe ?? 0) >= 3 && !o?.nurLesen);

	async function laden() {
		const aktuell = id;
		try {
			const r = await get<OrdnerAntwort>(`/ordner/${aktuell}`);
			if (aktuell !== id) return;
			daten = r;
			fehler = '';
			const da = new Set(r.medien.map((m) => m.id));
			auswahl = auswahl.filter((x) => da.has(x));
		} catch (f) {
			if (aktuell !== id) return;
			daten = null;
			fehler =
				f instanceof ApiFehler && f.status === 404
					? t('Diesen Ordner gibt es nicht (mehr), oder du darfst ihn nicht sehen.')
					: f instanceof Error
						? f.message
						: String(f);
		}
	}

	// Beim Ordnerwechsel alles zurücksetzen und neu laden
	$effect(() => {
		void id;
		untrack(() => {
			auswahl = [];
			auswaehlen = false;
			offen = null;
			daten = null;
			laden();
		});
	});
	// Nach Änderungen (Hochladen fertig usw.) still neu laden
	$effect(() => {
		if (zustand.aenderung) untrack(laden);
	});
	// Solange noch Vorschaubilder entstehen, ab und zu nachschauen
	$effect(() => {
		if (!daten?.medien.some((m) => m.vorschau_status === 'offen')) return;
		const uhr = setTimeout(laden, 4000);
		return () => clearTimeout(uhr);
	});

	function neuerOrdner(inOrdner = id) {
		neuIn = inOrdner;
		neuName = '';
		neuOffen = true;
	}

	async function ordnerAnlegen(e: SubmitEvent) {
		e.preventDefault();
		try {
			await post(`/ordner/${neuIn || id}/unterordner`, { name: neuName.trim() });
			neuOffen = false;
			neuName = '';
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function umbenennen(e: SubmitEvent) {
		e.preventDefault();
		try {
			await patch(`/ordner/${ziel.id || id}`, { name: umbenennenName.trim() });
			umbenennenOffen = false;
			await laden();
			await bereicheLaden();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	function umbenennenOeffnen(oid: string, name: string) {
		ziel = { id: oid, name };
		umbenennenName = name;
		umbenennenOffen = true;
	}
	function ordnerVerschiebenOeffnen(oid: string, name: string) {
		ziel = { id: oid, name };
		wahlZweck = 'ordner';
		wahlOffen = true;
	}
	function freigabeOeffnen(oid: string, name: string) {
		ziel = { id: oid, name };
		freigabeOffen = true;
	}

	/** Legt den offenen Ordner (ohne Angabe) oder einen Unterordner in den Papierkorb. */
	async function ordnerLoeschen(unter?: { id: string; name: string; anzahl: number }) {
		if (!o || !daten) return;
		menueOffen = false;
		const n = unter ? unter.anzahl : daten.unterordner.reduce((s, u) => s + u.anzahl, daten.medien.length);
		const name = unter?.name ?? titel;
		const frage = n
			? t('Ordner „{name}“ mit {anzahl} in den Papierkorb legen?', { name, anzahl: anzahl(n, 'Foto', 'Fotos') })
			: t('Ordner „{name}“ in den Papierkorb legen?', { name });
		if (!confirm(frage)) return;
		const eltern = daten.brotkrumen.at(-2);
		try {
			await loeschen(`/ordner/${unter?.id ?? id}`);
			melden(t('„{name}“ liegt im Papierkorb.', { name }));
			await bereicheLaden();
			if (unter) await laden();
			else goto(eltern ? `/ordner/${eltern.id}` : '/');
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function zielGewaehlt(zielId: string, zielName: string) {
		try {
			if (wahlZweck === 'ordner') {
				await post(`/ordner/${ziel.id || id}/verschieben`, { zielId });
				melden(t('Ordner nach „{ziel}“ verschoben.', { ziel: zielName }));
				await bereicheLaden();
				await laden();
			} else {
				await medienVerschieben(auswahl, zielId, zielName);
			}
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function medienVerschieben(ids: string[], zielId: string, zielName: string) {
		if (zielId === id) return;
		const r = await post<{ anzahl: number }>('/medien/verschieben', { ids, zielId });
		melden(t('{anzahl} nach „{ziel}“ verschoben.', { anzahl: anzahl(r.anzahl, 'Foto', 'Fotos'), ziel: zielName }));
		auswahl = [];
		auswaehlen = false;
		await laden();
		geaendert();
	}

	async function auswahlLoeschen() {
		if (!auswahl.length) return;
		if (!confirm(t('{anzahl} in den Papierkorb legen?', { anzahl: anzahl(auswahl.length, 'Foto', 'Fotos') }))) return;
		try {
			const r = await post<{ anzahl: number }>('/medien/loeschen', { ids: auswahl });
			melden(t('{anzahl} im Papierkorb.', { anzahl: anzahl(r.anzahl, 'Foto', 'Fotos') }));
			auswahl = [];
			auswaehlen = false;
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function favoritUmschalten(i: number) {
		const m = daten?.medien[i];
		if (!m) return;
		try {
			await patch(`/medien/${m.id}`, { favorit: !m.favorit });
			m.favorit = !m.favorit;
		} catch (f) {
			fehlerMelden(f);
		}
	}

	// ── Rechtsklick ──
	function seitenMenue(e: MouseEvent) {
		if (!o || !daten) return;
		// Auf Links, Knöpfen und Eingaben bleibt das normale Browser-Menü
		if ((e.target as HTMLElement).closest('a, button, input, textarea, select')) return;
		menueZeigen(e, [
			darfHochladen && { text: t('Neuer Ordner'), symbol: 'ordnerPlus', aktion: () => neuerOrdner() },
			darfHochladen && { text: t('Fotos hochladen …'), symbol: 'hochladen', aktion: () => dateiEingabe?.click() },
			darfHochladen && { text: t('Ganzen Ordner hochladen …'), symbol: 'hochladen', aktion: () => ordnerEingabe?.click() },
			'trenner',
			daten.medien.length > 0 && { text: t('Diashow'), symbol: 'diashow', aktion: () => (dia = 0) },
			daten.medien.length > 0 && { text: t('Alle auswählen'), symbol: 'auswahl', aktion: () => (auswahl = daten!.medien.map((m) => m.id)) },
			{ text: t('Als ZIP herunterladen'), symbol: 'herunterladen', href: `/api/ordner/${id}/zip`, download: true },
			(darfBearbeiten || (o.stufe >= 3 && o.nurLesen)) && { text: t('Freigeben …'), symbol: 'freigeben', aktion: () => freigabeOeffnen(id, titel) },
			'trenner',
			darfBearbeiten && !o.istWurzel && { text: t('Umbenennen'), symbol: 'umbenennen', aktion: () => umbenennenOeffnen(id, o!.name) },
			darfBearbeiten && !o.istWurzel && { text: t('Verschieben …'), symbol: 'verschieben', aktion: () => ordnerVerschiebenOeffnen(id, o!.name) },
			darfBearbeiten && !o.istWurzel && { text: t('In den Papierkorb'), symbol: 'papierkorb', gefahr: true, aktion: () => ordnerLoeschen() }
		]);
	}

	function unterordnerMenue(e: MouseEvent, u: { id: string; name: string; anzahl: number }) {
		if (!o) return;
		menueZeigen(e, [
			{ text: t('Öffnen'), symbol: 'oeffnen', aktion: () => goto(`/ordner/${u.id}`) },
			darfHochladen && { text: t('Neuer Ordner darin'), symbol: 'ordnerPlus', aktion: () => neuerOrdner(u.id) },
			{ text: t('Als ZIP herunterladen'), symbol: 'herunterladen', href: `/api/ordner/${u.id}/zip`, download: true },
			darfBearbeiten && { text: t('Freigeben …'), symbol: 'freigeben', aktion: () => freigabeOeffnen(u.id, u.name) },
			'trenner',
			darfBearbeiten && { text: t('Umbenennen'), symbol: 'umbenennen', aktion: () => umbenennenOeffnen(u.id, u.name) },
			darfBearbeiten && { text: t('Verschieben …'), symbol: 'verschieben', aktion: () => ordnerVerschiebenOeffnen(u.id, u.name) },
			darfBearbeiten && { text: t('In den Papierkorb'), symbol: 'papierkorb', gefahr: true, aktion: () => ordnerLoeschen(u) }
		]);
	}

	function fotoMenue(e: MouseEvent, i: number) {
		const m = daten?.medien[i];
		if (!m) return;
		// Rechtsklick auf ein ausgewähltes Foto gilt für die ganze Auswahl
		const mehrere = auswahl.includes(m.id) && auswahl.length > 1;
		const gruppe = () => (mehrere ? auswahl : [m.id]);
		const was = mehrere ? anzahl(auswahl.length, 'Foto', 'Fotos') : '';
		const eintraege: (MenueEintrag | false)[] = mehrere
			? []
			: [
					{ text: t('Öffnen'), symbol: 'oeffnen', aktion: () => (offen = i) },
					{ text: m.favorit ? t('Kein Favorit mehr') : t('Als Favorit'), symbol: 'stern', aktion: () => favoritUmschalten(i) },
					{ text: t('Original herunterladen'), symbol: 'herunterladen', href: originalUrl(m.id, true) },
					{
						text: auswahl.includes(m.id) ? t('Nicht mehr auswählen') : t('Auswählen'),
						symbol: 'auswahl',
						aktion: () => (auswahl = auswahl.includes(m.id) ? auswahl.filter((x) => x !== m.id) : [...auswahl, m.id])
					}
				];
		menueZeigen(e, [
			...eintraege,
			'trenner',
			darfBearbeiten && {
				text: mehrere ? t('{anzahl} verschieben …', { anzahl: was }) : t('Verschieben …'),
				symbol: 'verschieben',
				aktion: () => {
					auswahl = gruppe();
					wahlZweck = 'medien';
					wahlOffen = true;
				}
			},
			darfBearbeiten && {
				text: mehrere ? t('{anzahl} in den Papierkorb', { anzahl: was }) : t('In den Papierkorb'),
				symbol: 'papierkorb',
				gefahr: true,
				aktion: () => {
					auswahl = gruppe();
					void auswahlLoeschen();
				}
			}
		]);
	}

	function hochladen(liste: { datei: File; relpfad: string }[], zielId = id) {
		if (liste.length) dateienHochladen(zielId, liste);
	}

	// ── Ziehen und Ablegen ──
	const sindDateien = (e: DragEvent) => e.dataTransfer?.types.includes('Files') ?? false;
	const sindMedien = (e: DragEvent) => e.dataTransfer?.types.includes('application/x-pictscher-medien') ?? false;

	function seiteDrueber(e: DragEvent) {
		if (!darfHochladen || !sindDateien(e)) return;
		e.preventDefault();
		zieheDateien = true;
	}
	async function seiteAbgelegt(e: DragEvent) {
		zieheDateien = false;
		if (!darfHochladen || !e.dataTransfer || !sindDateien(e)) return;
		e.preventDefault();
		hochladen(await ausDrop(e.dataTransfer));
	}
	function ordnerDrueber(e: DragEvent, ordnerId: string) {
		if (!sindMedien(e) && !sindDateien(e)) return;
		e.preventDefault();
		e.stopPropagation();
		zielOrdner = ordnerId;
	}
	async function aufOrdnerAbgelegt(e: DragEvent, ordnerId: string, name: string) {
		e.preventDefault();
		e.stopPropagation();
		zielOrdner = null;
		zieheDateien = false;
		if (!e.dataTransfer) return;
		if (sindMedien(e)) {
			try {
				const ids = JSON.parse(e.dataTransfer.getData('application/x-pictscher-medien')) as string[];
				await medienVerschieben(ids, ordnerId, name);
			} catch (f) {
				fehlerMelden(f);
			}
		} else if (sindDateien(e)) {
			hochladen(await ausDrop(e.dataTransfer), ordnerId);
		}
	}

	function taste(e: KeyboardEvent) {
		if (offen !== null || e.target instanceof HTMLInputElement || e.target instanceof HTMLSelectElement) return;
		if (e.key === 'Escape' && (auswahl.length || auswaehlen)) {
			auswahl = [];
			auswaehlen = false;
		} else if ((e.ctrlKey || e.metaKey) && e.key === 'a' && daten) {
			e.preventDefault();
			auswahl = daten.medien.map((m) => m.id);
		}
	}
</script>

<svelte:head><title>{titel || t('Ordner')} · pictscher</title></svelte:head>
<svelte:window onkeydown={taste} onclick={() => (menueOffen = false)} />

<!-- svelte-ignore a11y_no_static_element_interactions -->
<main
	class:zieht={zieheDateien}
	oncontextmenu={seitenMenue}
	ondragover={seiteDrueber}
	ondragleave={(e) => e.currentTarget === e.target && (zieheDateien = false)}
	ondrop={seiteAbgelegt}
>
	{#if fehler}
		<div class="leer">
			<h2>{t('Ordner nicht verfügbar')}</h2>
			<p class="leise">{fehler}</p>
			<a class="knopf" href="/">{t('Zur Übersicht')}</a>
		</div>
	{:else if daten && o}
		<header>
			<nav class="krumen" aria-label={t('Pfad')}>
				{#each daten.brotkrumen.slice(0, -1) as k (k.id)}
					<a
						href="/ordner/{k.id}"
						class:ziel={zielOrdner === k.id}
						ondragover={(e) => ordnerDrueber(e, k.id)}
						ondragleave={() => (zielOrdner = null)}
						ondrop={(e) => aufOrdnerAbgelegt(e, k.id, ordnerName(k.id, k.name))}>{ordnerName(k.id, k.name)}</a
					>
					<span class="trenner">/</span>
				{/each}
			</nav>
			<div class="titelzeile">
				<h1>{titel}</h1>
				{#if o.nurLesen}<span class="marke-pille">{t('nur ansehen')}</span>{/if}
				<div class="werkzeuge">
					{#if daten.medien.length}<button class="knopf" onclick={() => (dia = 0)} title={t('Diashow')}><Symbol name="diashow" groesse={18} /><span class="text">{t('Diashow')}</span></button>{/if}
					{#if darfHochladen}
						<button class="knopf" onclick={() => neuerOrdner()}><Symbol name="ordnerPlus" groesse={18} /><span class="text">{t('Neuer Ordner')}</span></button>
						<button class="knopf haupt" onclick={() => dateiEingabe?.click()}><Symbol name="hochladen" groesse={18} /><span class="text">{t('Hochladen')}</span></button>
					{/if}
					<button
						class="knopf rund"
						class:an={auswaehlen}
						onclick={() => {
							auswaehlen = !auswaehlen;
							if (!auswaehlen) auswahl = [];
						}}
						title={t('Auswählen')}
						aria-pressed={auswaehlen}><Symbol name="auswahl" groesse={18} /></button
					>
					<div class="menue-anker">
						<button
							class="knopf rund"
							onclick={(e) => {
								e.stopPropagation();
								menueOffen = !menueOffen;
							}}
							title={t('Mehr')}
							aria-haspopup="menu"
							aria-expanded={menueOffen}><Symbol name="mehr" groesse={18} /></button
						>
						{#if menueOffen}
							<div class="menue" role="menu">
								{#if darfHochladen}
									<button role="menuitem" onclick={() => ordnerEingabe?.click()}><Symbol name="hochladen" groesse={18} />{t('Ganzen Ordner hochladen')}</button>
								{/if}
								<a role="menuitem" href="/api/ordner/{id}/zip" download><Symbol name="herunterladen" groesse={18} />{t('Als ZIP herunterladen')}</a>
								{#if darfBearbeiten || (o.stufe >= 3 && o.nurLesen)}
									<button role="menuitem" onclick={() => freigabeOeffnen(id, titel)}><Symbol name="freigeben" groesse={18} />{t('Freigeben …')}</button>
								{/if}
								{#if darfBearbeiten && !o.istWurzel}
									<hr />
									<button role="menuitem" onclick={() => umbenennenOeffnen(id, o.name)}><Symbol name="umbenennen" groesse={18} />{t('Umbenennen')}</button>
									<button role="menuitem" onclick={() => ordnerVerschiebenOeffnen(id, o.name)}><Symbol name="verschieben" groesse={18} />{t('Verschieben …')}</button>
									<button role="menuitem" class="gefahr" onclick={() => ordnerLoeschen()}><Symbol name="papierkorb" groesse={18} />{t('In den Papierkorb')}</button>
								{/if}
							</div>
						{/if}
					</div>
				</div>
			</div>
			<p class="leise zahlen">
				{#if daten.unterordner.length}{anzahl(daten.unterordner.length, 'Ordner', 'Ordner')} · {/if}{anzahl(daten.medien.length, 'Foto', 'Fotos')}
			</p>
		</header>

		{#if daten.unterordner.length}
			<section class="ordnerraster">
				{#each daten.unterordner as u (u.id)}
					<a
						class="ordnerkarte"
						class:ziel={zielOrdner === u.id}
						href="/ordner/{u.id}"
						ondragover={(e) => ordnerDrueber(e, u.id)}
						ondragleave={() => (zielOrdner = null)}
						ondrop={(e) => aufOrdnerAbgelegt(e, u.id, u.name)}
						oncontextmenu={(e) => unterordnerMenue(e, u)}
					>
						<div class="stapel">
							{#if u.vorschau.length}
								{#each u.vorschau.slice(0, 3).toReversed() as v, i (v)}
									<img
										src={vorschauUrl({ id: v })}
										alt=""
										loading="lazy"
										draggable="false"
										class="lage{Math.min(u.vorschau.length, 3) - 1 - i}"
									/>
								{/each}
							{:else}
								<span class="leerordner"><Symbol name="ordner" groesse={40} /></span>
							{/if}
						</div>
						<b>{u.name}</b>
						<small>{anzahl(u.anzahl, 'Foto', 'Fotos')}</small>
					</a>
				{/each}
			</section>
		{/if}

		{#if daten.medien.length}
			{#if daten.unterordner.length}<h2 class="abschnitt">{t('Fotos')}</h2>{/if}
			<div style:--kachel="{kachel}px">
				<Fotoraster medien={daten.medien} bind:auswahl {auswaehlen} ziehbar={darfBearbeiten} oeffnen={(i) => (offen = i)} kontextmenue={fotoMenue} />
			</div>
			<div class="zoom">
				<input type="range" min="96" max="320" step="8" bind:value={kachel} aria-label={t('Grösse der Vorschaubilder')} />
			</div>
		{:else if !daten.unterordner.length}
			<div class="leer">
				<Symbol name="ordner" groesse={44} />
				<h2>{t('Dieser Ordner ist leer')}</h2>
				{#if darfHochladen}
					<p class="leise">{t('Zieh Fotos oder ganze Ordner hierher, oder')}</p>
					<button class="knopf haupt" onclick={() => dateiEingabe?.click()}><Symbol name="hochladen" groesse={18} />{t('Fotos hochladen')}</button>
					<p class="leise klein">{t('Tipp: Rechtsklick öffnet ein Menü mit allen Möglichkeiten.')}</p>
				{/if}
			</div>
		{/if}
	{:else}
		<div class="leer"><p class="leise">{t('Lädt …')}</p></div>
	{/if}

	{#if zieheDateien}
		<div class="ablage"><Symbol name="hochladen" groesse={28} /><b>{t('Loslassen zum Hochladen in „{name}“', { name: titel })}</b></div>
	{/if}
</main>

{#if auswahl.length}
	<div class="auswahlleiste">
		<b>{t('{anzahl} ausgewählt', { anzahl: anzahl(auswahl.length, 'Foto', 'Fotos') })}</b>
		{#if darfBearbeiten}
			<button
				class="knopf"
				onclick={() => {
					wahlZweck = 'medien';
					wahlOffen = true;
				}}><Symbol name="verschieben" groesse={18} />{t('Verschieben')}</button
			>
			<button class="knopf gefahr" onclick={auswahlLoeschen}><Symbol name="papierkorb" groesse={18} />{t('Löschen')}</button>
		{/if}
		<button
			class="knopf still"
			onclick={() => {
				auswahl = [];
				auswaehlen = false;
			}}>{t('Fertig')}</button
		>
	</div>
{/if}

<input
	bind:this={dateiEingabe}
	type="file"
	multiple
	accept="image/*,video/*,.dng,.cr2,.cr3,.nef,.arw,.orf,.rw2,.raf,.heic,.heif"
	hidden
	onchange={(e) => {
		if (e.currentTarget.files) hochladen(ausEingabe(e.currentTarget.files));
		e.currentTarget.value = '';
	}}
/>
<input
	bind:this={ordnerEingabe}
	type="file"
	webkitdirectory
	multiple
	hidden
	onchange={(e) => {
		if (e.currentTarget.files) hochladen(ausEingabe(e.currentTarget.files));
		e.currentTarget.value = '';
	}}
/>

{#if daten}
	<Betrachter medien={daten.medien} bind:index={offen} darfLoeschen={darfBearbeiten} bind:diashowAb={dia} />
{/if}

<Dialog bind:offen={neuOffen} titel={t('Neuer Ordner')}>
	<form id="neu" onsubmit={ordnerAnlegen}>
		<!-- svelte-ignore a11y_autofocus -->
		<input class="eingabe" bind:value={neuName} placeholder={t('Name')} required autofocus maxlength="200" />
	</form>
	<p class="leise klein">{t('Der Ordner entsteht auch genau so auf dem NAS.')}</p>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (neuOffen = false)}>{t('Abbrechen')}</button>
		<button class="knopf haupt" form="neu">{t('Anlegen')}</button>
	{/snippet}
</Dialog>

<Dialog bind:offen={umbenennenOffen} titel={t('„{name}“ umbenennen', { name: ziel.name })}>
	<form id="umbenennen" onsubmit={umbenennen}>
		<!-- svelte-ignore a11y_autofocus -->
		<input class="eingabe" bind:value={umbenennenName} required autofocus maxlength="200" />
	</form>
	<p class="leise klein">{t('Der Ordner wird auch auf dem NAS umbenannt.')}</p>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (umbenennenOffen = false)}>{t('Abbrechen')}</button>
		<button class="knopf haupt" form="umbenennen">{t('Umbenennen')}</button>
	{/snippet}
</Dialog>

<OrdnerWahl
	bind:offen={wahlOffen}
	titel={wahlZweck === 'ordner'
		? t('„{name}“ verschieben nach …', { name: ziel.name })
		: t('{anzahl} verschieben nach …', { anzahl: anzahl(auswahl.length, 'Foto', 'Fotos') })}
	knopf={t('Hierhin verschieben')}
	ausser={wahlZweck === 'ordner' ? ziel.id : null}
	gewaehlt={zielGewaehlt}
/>

{#if o && ziel.id}<Freigaben bind:offen={freigabeOffen} ordnerId={ziel.id} ordnerName={ziel.name} />{/if}

<style>
	main {
		position: relative;
		padding: 24px 32px 120px;
		min-height: 100vh;
	}
	header {
		margin-bottom: 22px;
	}
	.krumen {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 2px;
		min-height: 22px;
		font: 500 13px var(--pz-mono);
		color: var(--pz-text-leise);
	}
	.krumen a {
		color: inherit;
		text-decoration: none;
		padding: 1px 6px;
		border-radius: 6px;
		border: 2px solid transparent;
	}
	.krumen a:hover {
		color: var(--pz-text);
		background: var(--pz-flaeche-2);
	}
	.trenner {
		opacity: 0.5;
	}
	.titelzeile {
		display: flex;
		align-items: center;
		gap: 12px;
		flex-wrap: wrap;
		margin-top: 4px;
	}
	.titelzeile h1 {
		flex: 1;
		min-width: 0;
		overflow-wrap: anywhere;
	}
	.werkzeuge {
		display: flex;
		gap: 8px;
		align-items: center;
	}
	.knopf.an {
		background: var(--pz-akzent);
		border-color: var(--pz-akzent);
		color: var(--pz-akzent-text);
	}
	.zahlen {
		margin-top: 6px;
		font: 500 12px var(--pz-mono);
	}
	.menue-anker {
		position: relative;
	}
	.menue {
		position: absolute;
		right: 0;
		top: calc(100% + 6px);
		z-index: 20;
		min-width: 240px;
		padding: 6px;
		border-radius: 12px;
		border: 1px solid var(--pz-linie);
		background: var(--pz-flaeche);
		box-shadow: 0 16px 40px rgb(0 0 0 / 0.2);
		display: grid;
	}
	.menue button,
	.menue a {
		display: flex;
		align-items: center;
		gap: 10px;
		padding: 8px 10px;
		border: 0;
		border-radius: 8px;
		background: none;
		color: var(--pz-text);
		font: inherit;
		font-weight: 500;
		text-align: left;
		text-decoration: none;
		cursor: pointer;
	}
	.menue button:hover,
	.menue a:hover {
		background: var(--pz-flaeche-2);
	}
	.menue .gefahr {
		color: var(--pz-err);
	}
	.menue hr {
		border: 0;
		border-top: 1px solid var(--pz-linie);
		margin: 4px 0;
	}
	.ordnerraster {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(176px, 1fr));
		gap: 26px 20px;
		margin-bottom: 34px;
	}
	.ordnerkarte {
		text-decoration: none;
		color: var(--pz-text);
		display: grid;
		gap: 2px;
		padding: 6px;
		margin: -6px;
		border-radius: 14px;
		border: 2px solid transparent;
	}
	.ordnerkarte.ziel,
	.krumen a.ziel {
		border-color: var(--pz-akzent);
		background: color-mix(in srgb, var(--pz-akzent) 12%, transparent);
	}
	.stapel {
		position: relative;
		aspect-ratio: 4 / 3;
		margin: 8px 8px 10px 0;
	}
	.stapel img {
		position: absolute;
		inset: 0;
		width: 100%;
		height: 100%;
		object-fit: cover;
		border-radius: 8px;
		border: 2px solid var(--pz-bg);
		background: var(--pz-flaeche-2);
		transition: transform 0.18s ease;
	}
	.stapel .lage1 {
		transform: translate(5px, -4px) scale(0.96);
		opacity: 0.8;
	}
	.stapel .lage2 {
		transform: translate(9px, -8px) scale(0.92);
		opacity: 0.55;
	}
	.ordnerkarte:hover .lage0 {
		transform: translateY(-2px);
	}
	.leerordner {
		position: absolute;
		inset: 0;
		display: grid;
		place-items: center;
		border-radius: 8px;
		background: var(--pz-flaeche-2);
		color: var(--pz-text-leise);
	}
	.ordnerkarte b {
		font-weight: 600;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.ordnerkarte small {
		font: 500 12px var(--pz-mono);
		color: var(--pz-text-leise);
	}
	.abschnitt {
		font-size: 1rem;
		margin-bottom: 12px;
	}
	.leer {
		display: grid;
		justify-items: center;
		gap: 10px;
		padding: 90px 20px;
		text-align: center;
		color: var(--pz-text-leise);
	}
	.leer h2 {
		color: var(--pz-text);
	}
	.zoom {
		position: fixed;
		right: 24px;
		bottom: 18px;
		z-index: 10;
		padding: 6px 12px;
		border-radius: 999px;
		background: color-mix(in srgb, var(--pz-flaeche) 90%, transparent);
		border: 1px solid var(--pz-linie);
		backdrop-filter: blur(8px);
	}
	.zoom input {
		width: 110px;
		accent-color: var(--pz-akzent);
	}
	main.zieht {
		outline: 3px dashed var(--pz-akzent);
		outline-offset: -12px;
	}
	.ablage {
		position: fixed;
		left: 50%;
		bottom: 40px;
		translate: -50% 0;
		z-index: 30;
		display: flex;
		align-items: center;
		gap: 12px;
		padding: 14px 22px;
		border-radius: 14px;
		background: var(--pz-akzent);
		color: var(--pz-akzent-text);
		pointer-events: none;
	}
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
		main {
			padding: 14px 10px 120px;
		}
		.werkzeuge .text {
			display: none;
		}
		.ordnerraster {
			grid-template-columns: repeat(auto-fill, minmax(140px, 1fr));
			gap: 18px 14px;
		}
		.zoom {
			display: none;
		}
		.auswahlleiste {
			left: 8px;
			right: 8px;
			translate: none;
			border-radius: 16px;
			flex-wrap: wrap;
		}
	}
</style>
