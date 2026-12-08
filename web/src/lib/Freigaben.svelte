<script lang="ts">
	import { get, put } from './api';
	import Dialog from './Dialog.svelte';
	import { fehlerMelden, zustand } from './zustand.svelte';

	/** Wer darf diesen Ordner (und alles darunter) sehen, hochladen, bearbeiten? */
	let { offen = $bindable(false), ordnerId, ordnerName }: { offen?: boolean; ordnerId: string; ordnerName: string } = $props();

	interface Freigabe {
		benutzerId: string;
		anzeigename: string;
		benutzername: string;
		stufe: number;
	}
	interface Person {
		id: string;
		anzeigename: string;
		benutzername: string;
	}

	const STUFEN = [
		{ wert: 1, name: 'Ansehen', text: 'Fotos ansehen und herunterladen' },
		{ wert: 2, name: 'Hochladen', text: 'zusätzlich Fotos hochladen und Ordner anlegen' },
		{ wert: 3, name: 'Bearbeiten', text: 'zusätzlich umbenennen, verschieben, löschen, freigeben' }
	];

	let freigaben: Freigabe[] = $state([]);
	let personen: Person[] = $state([]);
	let neuePerson = $state('');
	let neueStufe = $state(1);

	$effect(() => {
		if (offen) laden();
	});

	async function laden() {
		try {
			const [f, p] = await Promise.all([
				get<{ freigaben: Freigabe[] }>(`/ordner/${ordnerId}/freigaben`),
				get<{ personen: Person[] }>('/personen')
			]);
			freigaben = f.freigaben;
			personen = p.personen;
		} catch (e) {
			fehlerMelden(e);
		}
	}

	const waehlbar = $derived(personen.filter((p) => p.id !== zustand.benutzer?.id && !freigaben.some((f) => f.benutzerId === p.id)));

	async function setzen(benutzerId: string, stufe: number) {
		try {
			await put(`/ordner/${ordnerId}/freigaben`, { benutzerId, stufe });
			await laden();
		} catch (e) {
			fehlerMelden(e);
		}
	}
</script>

<Dialog bind:offen titel="„{ordnerName}“ freigeben" breite={560}>
	<p class="leise">Freigaben gelten für diesen Ordner und alle Unterordner.</p>

	{#if freigaben.length}
		<ul>
			{#each freigaben as f (f.benutzerId)}
				<li>
					<span class="kreis">{f.anzeigename.slice(0, 1).toUpperCase()}</span>
					<span class="wer"><b>{f.anzeigename}</b><span class="leise mono klein">{f.benutzername}</span></span>
					<select class="eingabe" value={f.stufe} onchange={(e) => setzen(f.benutzerId, Number(e.currentTarget.value))}>
						{#each STUFEN as s (s.wert)}<option value={s.wert}>{s.name}</option>{/each}
						<option value={0}>Entfernen</option>
					</select>
				</li>
			{/each}
		</ul>
	{:else}
		<p class="leer">Noch für niemanden freigegeben.</p>
	{/if}

	{#if waehlbar.length}
		<div class="neu">
			<select class="eingabe" bind:value={neuePerson}>
				<option value="" disabled>Person wählen …</option>
				{#each waehlbar as p (p.id)}<option value={p.id}>{p.anzeigename}</option>{/each}
			</select>
			<select class="eingabe" bind:value={neueStufe}>
				{#each STUFEN as s (s.wert)}<option value={s.wert}>{s.name}</option>{/each}
			</select>
			<button
				class="knopf haupt"
				disabled={!neuePerson}
				onclick={async () => {
					await setzen(neuePerson, neueStufe);
					neuePerson = '';
				}}>Freigeben</button
			>
		</div>
		<p class="leise klein">{STUFEN.find((s) => s.wert === neueStufe)?.name}: {STUFEN.find((s) => s.wert === neueStufe)?.text}.</p>
	{:else if personen.length <= 1}
		<p class="leise klein">Es gibt noch keine weiteren Personen. Admins laden sie unter Einstellungen → Personen ein.</p>
	{/if}

	{#snippet aktionen()}
		<button class="knopf" onclick={() => (offen = false)}>Fertig</button>
	{/snippet}
</Dialog>

<style>
	ul {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
		gap: 8px;
	}
	li {
		display: flex;
		align-items: center;
		gap: 10px;
	}
	.wer {
		flex: 1;
		display: grid;
	}
	li select {
		width: 150px;
	}
	.kreis {
		display: grid;
		place-items: center;
		width: 32px;
		height: 32px;
		border-radius: 50%;
		background: var(--pz-flaeche-2);
		font-weight: 600;
	}
	.leer {
		padding: 12px;
		border-radius: 10px;
		background: var(--pz-flaeche-2);
		color: var(--pz-text-leise);
	}
	.neu {
		display: grid;
		grid-template-columns: 1fr 140px auto;
		gap: 8px;
		padding-top: 12px;
		border-top: 1px solid var(--pz-linie);
	}
	@media (max-width: 520px) {
		.neu {
			grid-template-columns: 1fr;
		}
	}
</style>
