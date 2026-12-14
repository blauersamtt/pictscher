<script lang="ts">
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { get, gesichtUrl, patch, post } from '../../../lib/api';
	import Auswahlleiste from '../../../lib/Auswahlleiste.svelte';
	import Betrachter from '../../../lib/Betrachter.svelte';
	import { FotoAktionen } from '../../../lib/fotoaktionen.svelte';
	import Dialog from '../../../lib/Dialog.svelte';
	import { anzahl } from '../../../lib/format';
	import Fotoraster from '../../../lib/Fotoraster.svelte';
	import Symbol from '../../../lib/Symbol.svelte';
	import { t } from '../../../lib/sprache.svelte';
	import type { MediumKurz, Person } from '../../../lib/typen';
	import { fehlerMelden, geaendert, melden, zustand } from '../../../lib/zustand.svelte';

	/** Eine Person: alle Fotos mit ihr, Namen geben, verstecken, mit einer anderen zusammenführen. */
	const id = $derived(page.params.id);

	let person: Person | null = $state(null);
	let medien: MediumKurz[] = $state([]);
	let name = $state('');
	let offen: number | null = $state(null);
	let dia: number | null = $state(null);
	let zusammenOffen = $state(false);
	let andere: Person[] = $state([]);

	const aktionen = new FotoAktionen({
		medien: () => medien,
		oeffnen: (i) => (offen = i),
		weg: (ids) => (medien = medien.filter((m) => !ids.includes(m.id)))
	});

	$effect(() => {
		void zustand.aenderung;
		const aktuell = id;
		get<{ person: Person; medien: MediumKurz[] }>(`/leute/${aktuell}`)
			.then((r) => {
				if (aktuell !== id) return;
				person = r.person;
				medien = r.medien;
				name = r.person.name ?? '';
			})
			.catch(fehlerMelden);
	});

	async function benennen(e: SubmitEvent) {
		e.preventDefault();
		if (!person || name.trim() === (person.name ?? '')) return;
		try {
			await patch(`/leute/${person.id}`, { name: name.trim() || null });
			person.name = name.trim() || null;
			melden(person.name ? t('Gespeichert: {name}', { name: person.name }) : t('Name entfernt'));
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function verstecken() {
		if (!person) return;
		try {
			await patch(`/leute/${person.id}`, { versteckt: !person.versteckt });
			person.versteckt = !person.versteckt;
			melden(person.versteckt ? t('Versteckt. Unter „Versteckte zeigen“ findest du die Person wieder.') : t('Wieder sichtbar.'));
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function zusammenOeffnen() {
		try {
			andere = (await get<{ leute: Person[] }>('/leute?alle=1')).leute.filter((p) => p.id !== person?.id);
			zusammenOffen = true;
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function zusammenfuehren(mit: Person) {
		if (!person) return;
		try {
			await post(`/leute/${person.id}/zusammenfuehren`, { mitId: mit.id });
			zusammenOffen = false;
			melden(t('Zusammengeführt.'));
			geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}
</script>

<svelte:head><title>{person?.name ?? t('Person')} · pictscher</title></svelte:head>

<main>
	<a class="zurueck leise" href="/leute"><Symbol name="links" groesse={16} /> {t('Personen')}</a>
	{#if person}
		<header>
			<img src={gesichtUrl(person.gesichtId)} alt="" />
			<div class="kopf">
				<form onsubmit={benennen}>
					<input class="eingabe name" placeholder={t('Name eingeben')} bind:value={name} onblur={() => benennen(new SubmitEvent('submit'))} aria-label={t('Name')} maxlength="80" />
				</form>
				<p class="leise">{anzahl(medien.length, 'Foto', 'Fotos')} · {t('Der Name gilt für die ganze Familie.')}</p>
				<div class="knoepfe">
					{#if medien.length}<button class="knopf" onclick={() => (dia = 0)} title={t('Diashow')}><Symbol name="diashow" groesse={18} /><span class="text">{t('Diashow')}</span></button>{/if}
					<button class="knopf" onclick={zusammenOeffnen}><Symbol name="zusammen" groesse={16} /> {t('Ist dieselbe wie …')}</button>
					<button class="knopf" onclick={verstecken}><Symbol name="auge" groesse={16} /> {person.versteckt ? t('Wieder zeigen') : t('Verstecken')}</button>
				</div>
			</div>
		</header>
		<Fotoraster {medien} bind:auswahl={aktionen.auswahl} oeffnen={(i) => (offen = i)} kontextmenue={(e, i) => aktionen.menue(e, medien[i], i)} />
	{/if}
</main>

<Betrachter {medien} bind:index={offen} bind:diashowAb={dia} darfLoeschen still />
<Auswahlleiste {aktionen} />

{#if person}
	<Dialog titel={t('Mit wem zusammenführen?')} bind:offen={zusammenOffen}>
		<p class="leise">
			{person.name
				? t('Alle Fotos der gewählten Person kommen zu {name}.', { name: person.name })
				: t('Alle Fotos der gewählten Person kommen zu dieser Person.')}
		</p>
		<div class="auswahl">
			{#each andere as p (p.id)}
				<button class="wahl" onclick={() => zusammenfuehren(p)}>
					<img src={gesichtUrl(p.gesichtId)} alt="" loading="lazy" />
					<span>{p.name ?? t('Unbenannt')}</span>
					<small class="leise">{p.anzahl}</small>
				</button>
			{:else}
				<p class="leise">{t('Keine anderen Personen.')}</p>
			{/each}
		</div>
	</Dialog>
{/if}

<style>
	main {
		padding: 20px 32px 80px;
	}
	.zurueck {
		display: inline-flex;
		align-items: center;
		gap: 4px;
		text-decoration: none;
		margin-bottom: 16px;
	}
	header {
		display: flex;
		gap: 20px;
		align-items: center;
		margin-bottom: 24px;
	}
	header img {
		width: 96px;
		height: 96px;
		border-radius: 50%;
		object-fit: cover;
		flex: none;
	}
	.kopf {
		display: grid;
		gap: 8px;
		min-width: 0;
	}
	.name {
		font-size: var(--pz-text-xl);
		font-weight: 600;
		border-color: transparent;
		background: transparent;
		padding-left: 6px;
		margin-left: -6px;
		max-width: 420px;
		width: 100%;
	}
	.name:hover {
		border-color: var(--pz-linie);
	}
	.knoepfe {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
	}
	.auswahl {
		display: grid;
		gap: 4px;
		max-height: 50vh;
		overflow: auto;
		margin-top: 12px;
	}
	.wahl {
		display: flex;
		align-items: center;
		gap: 12px;
		padding: 6px 8px;
		border: 0;
		border-radius: 10px;
		background: transparent;
		color: inherit;
		font: inherit;
		text-align: left;
		cursor: pointer;
	}
	.wahl:hover {
		background: var(--pz-flaeche-2);
	}
	.wahl img {
		width: 40px;
		height: 40px;
		border-radius: 50%;
		object-fit: cover;
	}
	.wahl span {
		flex: 1;
	}
	@media (max-width: 860px) {
		main {
			padding: 16px 8px 80px;
		}
		.zurueck,
		header {
			padding: 0 8px;
		}
	}
</style>
