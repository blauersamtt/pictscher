<script lang="ts">
	import { get, post, put } from './api';
	import { anzahl } from './format';
	import type { KiStand } from './typen';
	import { fehlerMelden, melden, zustand } from './zustand.svelte';

	/** Stand der KI (für alle) und Schalter (für Admins). Aktualisiert sich, solange noch Fotos offen sind. */
	let stand = $state<KiStand | null>(null);
	const istAdmin = $derived(zustand.benutzer?.istAdmin ?? false);

	async function laden() {
		try {
			stand = await get<KiStand>('/ki/stand');
		} catch (f) {
			fehlerMelden(f);
		}
	}

	$effect(() => {
		laden();
		const t = setInterval(() => {
			if (stand?.offen) laden();
		}, 5000);
		return () => clearInterval(t);
	});

	async function setzen(werte: { an?: boolean; nurNachts?: boolean }) {
		try {
			await put('/ki/einstellungen', werte);
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function wiederholen() {
		try {
			const r = await post<{ anzahl: number }>('/ki/wiederholen');
			melden(`${r.anzahl} Fotos werden nochmals angeschaut.`);
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	const gesamt = $derived(stand ? stand.offen + stand.fertig + stand.fehler : 0);
	const prozent = $derived(stand && gesamt ? Math.round((stand.fertig / gesamt) * 100) : 0);
	const GERAET: Record<string, string> = { cpu: 'Prozessor', gpu: 'Grafikkarte (GPU)', openvino: 'Intel-Grafik (OpenVINO)' };
</script>

<section class="panel">
	<h2>KI</h2>
	{#if !stand}
		<p class="leise">Lädt …</p>
	{:else if !stand.eingerichtet}
		<p class="leise">
			Die KI ist nicht eingerichtet. Sie erkennt Gesichter, findet Fotos über Worte („Hund am Strand“) und liest Text in Bildern, alles lokal auf deinem NAS.
			Dafür braucht es den Container <span class="mono">pictscher-ki</span>; wie das geht, steht in der Anleitung.
		</p>
	{:else}
		<p>
			{#if !stand.an}
				<b>Ausgeschaltet.</b>
			{:else if !stand.erreichbar}
				<b class="warnung">Nicht erreichbar.</b> <span class="leise">Läuft der KI-Container? Pictscher versucht es jede Minute wieder.</span>
			{:else if stand.laedtModell}
				Lädt das Modell <span class="mono">{stand.laedtModell}</span> herunter (nur beim ersten Mal) …
			{:else if stand.offen}
				Schaut sich deine Fotos an: noch {stand.offen.toLocaleString('de-CH')} offen{stand.proMinute ? `, etwa ${stand.proMinute} pro Minute` : ''}.
			{:else}
				Alle Fotos angeschaut.
			{/if}
			{#if stand.erreichbar && stand.geraet}<span class="leise"> Rechnet auf: {GERAET[stand.geraet] ?? stand.geraet}.</span>{/if}
		</p>
		{#if gesamt}
			<div class="balken" title="{prozent} %"><span style:width="{prozent}%"></span></div>
			<p class="leise klein">
				{stand.fertig.toLocaleString('de-CH')} von {gesamt.toLocaleString('de-CH')} Fotos · {anzahl(stand.leute, 'Person', 'Personen')} erkannt{stand.fehler ? ` · ${stand.fehler} nicht lesbar` : ''}
			</p>
		{/if}

		{#if istAdmin}
			<div class="schalter">
				<label><input type="checkbox" checked={stand.an} onchange={(e) => setzen({ an: e.currentTarget.checked })} /> KI verwenden</label>
				<label><input type="checkbox" checked={stand.nurNachts} onchange={(e) => setzen({ nurNachts: e.currentTarget.checked })} /> Sparmodus: nur nachts rechnen (1 bis 7 Uhr)</label>
				{#if stand.fehler}<button class="knopf" onclick={wiederholen}>Nicht lesbare nochmals versuchen</button>{/if}
			</div>
			{#if stand.dienste?.length}
				<p class="leise klein mono">
					{#each stand.dienste as d (d)}{d}{d === stand.aktiverDienst ? ' ← aktiv' : ''}{stand.version && d === stand.aktiverDienst ? ` (v${stand.version})` : ''}<br />{/each}
				</p>
			{/if}
			{#if stand.letzterFehler}<p class="leise klein">Letzter Fehler: {stand.letzterFehler}</p>{/if}
		{/if}
	{/if}
	{#if stand && !stand.orte}
		<p class="leise klein">Ortsnamen sind aus (Ortsliste fehlt im Image).</p>
	{/if}
</section>

<style>
	.balken {
		height: 8px;
		border-radius: 4px;
		background: var(--pz-flaeche-2);
		overflow: hidden;
		margin: 12px 0 6px;
	}
	.balken span {
		display: block;
		height: 100%;
		background: var(--pz-akzent);
		transition: width 0.4s;
	}
	.klein {
		font-size: var(--pz-text-sm);
	}
	.warnung {
		color: var(--pz-err);
	}
	.schalter {
		display: grid;
		gap: 8px;
		margin-top: 16px;
		justify-items: start;
	}
	.schalter label {
		display: flex;
		gap: 8px;
		align-items: center;
	}
</style>
