<script lang="ts">
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { untrack } from 'svelte';
	import { ApiFehler, get, loeschen, patch, post, vorschauUrl } from '../../../lib/api';
	import Betrachter from '../../../lib/Betrachter.svelte';
	import Dialog from '../../../lib/Dialog.svelte';
	import { anzahl } from '../../../lib/format';
	import Fotoraster from '../../../lib/Fotoraster.svelte';
	import Freigaben from '../../../lib/Freigaben.svelte';
	import { ausDrop, ausEingabe, dateienHochladen } from '../../../lib/hochladen.svelte';
	import OrdnerWahl from '../../../lib/OrdnerWahl.svelte';
	import Symbol from '../../../lib/Symbol.svelte';
	import type { OrdnerAntwort } from '../../../lib/typen';
	import { bereicheLaden, fehlerMelden, geaendert, melden, zustand } from '../../../lib/zustand.svelte';

	const id = $derived(page.params.id ?? '');
	let daten = $state<OrdnerAntwort | null>(null);
	let fehler = $state('');
	let auswahl: string[] = $state([]);
	let auswaehlen = $state(false);
	let offen = $state<number | null>(null);
	let dia: number | null = $state(null);

	let neuOffen = $state(false);
	let neuName = $state('');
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
					? 'Diesen Ordner gibt es nicht (mehr), oder du darfst ihn nicht sehen.'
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
		const t = setTimeout(laden, 4000);
		return () => clearTimeout(t);
	});

	async function ordnerAnlegen(e: SubmitEvent) {
		e.preventDefault();
		try {
			await post(`/ordner/${id}/unterordner`, { name: neuName.trim() });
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
			await patch(`/ordner/${id}`, { name: umbenennenName.trim() });
			umbenennenOffen = false;
			await laden();
			await bereicheLaden();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function ordnerLoeschen() {
		if (!o || !daten) return;
		menueOffen = false;
		const n = daten.unterordner.reduce((s, u) => s + u.anzahl, daten.medien.length);
		if (!confirm(`Ordner „${o.name}“${n ? ` mit ${anzahl(n, 'Foto', 'Fotos')}` : ''} in den Papierkorb legen?`)) return;
		const eltern = daten.brotkrumen.at(-2);
		try {
			await loeschen(`/ordner/${id}`);
			melden(`„${o.name}“ liegt im Papierkorb.`);
			await bereicheLaden();
			goto(eltern ? `/ordner/${eltern.id}` : '/');
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function zielGewaehlt(zielId: string, zielName: string) {
		try {
			if (wahlZweck === 'ordner') {
				await post(`/ordner/${id}/verschieben`, { zielId });
				melden(`Ordner nach „${zielName}“ verschoben.`);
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
		melden(`${anzahl(r.anzahl, 'Foto', 'Fotos')} nach „${zielName}“ verschoben.`);
		auswahl = [];
		auswaehlen = false;
		await laden();
		geaendert();
	}

	async function auswahlLoeschen() {
		if (!confirm(`${anzahl(auswahl.length, 'Foto', 'Fotos')} in den Papierkorb legen?`)) return;
		try {
			const r = await post<{ anzahl: number }>('/medien/loeschen', { ids: auswahl });
			melden(`${anzahl(r.anzahl, 'Foto', 'Fotos')} im Papierkorb.`);
			auswahl = [];
			auswaehlen = false;
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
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

<svelte:head><title>{o?.name ?? 'Ordner'} · pictscher</title></svelte:head>
<svelte:window onkeydown={taste} onclick={() => (menueOffen = false)} />

<!-- svelte-ignore a11y_no_static_element_interactions -->
<main
	class:zieht={zieheDateien}
	ondragover={seiteDrueber}
	ondragleave={(e) => e.currentTarget === e.target && (zieheDateien = false)}
	ondrop={seiteAbgelegt}
>
	{#if fehler}
		<div class="leer">
			<h2>Ordner nicht verfügbar</h2>
			<p class="leise">{fehler}</p>
			<a class="knopf" href="/">Zur Übersicht</a>
		</div>
	{:else if daten && o}
		<header>
			<nav class="krumen" aria-label="Pfad">
				{#each daten.brotkrumen.slice(0, -1) as k (k.id)}
					<a
						href="/ordner/{k.id}"
						class:ziel={zielOrdner === k.id}
						ondragover={(e) => ordnerDrueber(e, k.id)}
						ondragleave={() => (zielOrdner = null)}
						ondrop={(e) => aufOrdnerAbgelegt(e, k.id, k.name)}>{k.name}</a
					>
					<span class="trenner">/</span>
				{/each}
			</nav>
			<div class="titelzeile">
				<h1>{o.name}</h1>
				{#if o.nurLesen}<span class="marke-pille">nur ansehen</span>{/if}
				<div class="werkzeuge">
					{#if daten.medien.length}<button class="knopf" onclick={() => (dia = 0)} title="Diashow"><Symbol name="diashow" groesse={18} /><span class="text">Diashow</span></button>{/if}
					{#if darfHochladen}
						<button class="knopf" onclick={() => (neuOffen = true)}><Symbol name="ordnerPlus" groesse={18} /><span class="text">Neuer Ordner</span></button>
						<button class="knopf haupt" onclick={() => dateiEingabe?.click()}><Symbol name="hochladen" groesse={18} /><span class="text">Hochladen</span></button>
					{/if}
					<button
						class="knopf rund"
						class:an={auswaehlen}
						onclick={() => {
							auswaehlen = !auswaehlen;
							if (!auswaehlen) auswahl = [];
						}}
						title="Auswählen"
						aria-pressed={auswaehlen}><Symbol name="auswahl" groesse={18} /></button
					>
					<div class="menue-anker">
						<button
							class="knopf rund"
							onclick={(e) => {
								e.stopPropagation();
								menueOffen = !menueOffen;
							}}
							title="Mehr"
							aria-haspopup="menu"
							aria-expanded={menueOffen}><Symbol name="mehr" groesse={18} /></button
						>
						{#if menueOffen}
							<div class="menue" role="menu">
								{#if darfHochladen}
									<button role="menuitem" onclick={() => ordnerEingabe?.click()}><Symbol name="hochladen" groesse={18} />Ganzen Ordner hochladen</button>
								{/if}
								<a role="menuitem" href="/api/ordner/{id}/zip" download><Symbol name="herunterladen" groesse={18} />Als ZIP herunterladen</a>
								{#if darfBearbeiten || (o.stufe >= 3 && o.nurLesen)}
									<button role="menuitem" onclick={() => (freigabeOffen = true)}><Symbol name="freigeben" groesse={18} />Freigeben …</button>
								{/if}
								{#if darfBearbeiten && !o.istWurzel}
									<hr />
									<button
										role="menuitem"
										onclick={() => {
											umbenennenName = o.name;
											umbenennenOffen = true;
										}}><Symbol name="umbenennen" groesse={18} />Umbenennen</button
									>
									<button
										role="menuitem"
										onclick={() => {
											wahlZweck = 'ordner';
											wahlOffen = true;
										}}><Symbol name="verschieben" groesse={18} />Verschieben …</button
									>
									<button role="menuitem" class="gefahr" onclick={ordnerLoeschen}><Symbol name="papierkorb" groesse={18} />In den Papierkorb</button>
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
			{#if daten.unterordner.length}<h2 class="abschnitt">Fotos</h2>{/if}
			<div style:--kachel="{kachel}px">
				<Fotoraster medien={daten.medien} bind:auswahl {auswaehlen} ziehbar={darfBearbeiten} oeffnen={(i) => (offen = i)} />
			</div>
			<div class="zoom">
				<input type="range" min="96" max="320" step="8" bind:value={kachel} aria-label="Grösse der Vorschaubilder" />
			</div>
		{:else if !daten.unterordner.length}
			<div class="leer">
				<Symbol name="ordner" groesse={44} />
				<h2>Dieser Ordner ist leer</h2>
				{#if darfHochladen}
					<p class="leise">Zieh Fotos oder ganze Ordner hierher, oder</p>
					<button class="knopf haupt" onclick={() => dateiEingabe?.click()}><Symbol name="hochladen" groesse={18} />Fotos hochladen</button>
				{/if}
			</div>
		{/if}
	{:else}
		<div class="leer"><p class="leise">Lädt …</p></div>
	{/if}

	{#if zieheDateien}
		<div class="ablage"><Symbol name="hochladen" groesse={28} /><b>Loslassen zum Hochladen in „{o?.name}“</b></div>
	{/if}
</main>

{#if auswahl.length}
	<div class="auswahlleiste">
		<b>{anzahl(auswahl.length, 'Foto', 'Fotos')} ausgewählt</b>
		{#if darfBearbeiten}
			<button
				class="knopf"
				onclick={() => {
					wahlZweck = 'medien';
					wahlOffen = true;
				}}><Symbol name="verschieben" groesse={18} />Verschieben</button
			>
			<button class="knopf gefahr" onclick={auswahlLoeschen}><Symbol name="papierkorb" groesse={18} />Löschen</button>
		{/if}
		<button
			class="knopf still"
			onclick={() => {
				auswahl = [];
				auswaehlen = false;
			}}>Fertig</button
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

<Dialog bind:offen={neuOffen} titel="Neuer Ordner">
	<form id="neu" onsubmit={ordnerAnlegen}>
		<!-- svelte-ignore a11y_autofocus -->
		<input class="eingabe" bind:value={neuName} placeholder="Name" required autofocus maxlength="200" />
	</form>
	<p class="leise klein">Der Ordner entsteht auch genau so auf dem NAS.</p>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (neuOffen = false)}>Abbrechen</button>
		<button class="knopf haupt" form="neu">Anlegen</button>
	{/snippet}
</Dialog>

<Dialog bind:offen={umbenennenOffen} titel="Ordner umbenennen">
	<form id="umbenennen" onsubmit={umbenennen}>
		<!-- svelte-ignore a11y_autofocus -->
		<input class="eingabe" bind:value={umbenennenName} required autofocus maxlength="200" />
	</form>
	<p class="leise klein">Der Ordner wird auch auf dem NAS umbenannt.</p>
	{#snippet aktionen()}
		<button class="knopf" onclick={() => (umbenennenOffen = false)}>Abbrechen</button>
		<button class="knopf haupt" form="umbenennen">Umbenennen</button>
	{/snippet}
</Dialog>

<OrdnerWahl
	bind:offen={wahlOffen}
	titel={wahlZweck === 'ordner' ? `„${o?.name}“ verschieben nach …` : `${anzahl(auswahl.length, 'Foto', 'Fotos')} verschieben nach …`}
	knopf="Hierhin verschieben"
	ausser={wahlZweck === 'ordner' ? id : null}
	gewaehlt={zielGewaehlt}
/>

{#if o}<Freigaben bind:offen={freigabeOffen} ordnerId={id} ordnerName={o.name} />{/if}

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
