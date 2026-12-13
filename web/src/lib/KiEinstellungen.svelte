<script lang="ts">
	import { get, post, put } from './api';
	import { anzahl, zahl } from './format';
	import type { KiStand } from './typen';
	import { t } from './sprache.svelte';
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
		const uhr = setInterval(() => {
			if (stand && (stand.eingerichtet ? stand.offen : stand.gesichterOffen)) laden();
		}, 5000);
		return () => clearInterval(uhr);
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
			melden(t('{n} Fotos werden nochmals angeschaut.', { n: zahl(r.anzahl) }));
			await laden();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	const gesamt = $derived(stand ? stand.offen + stand.fertig + stand.fehler : 0);
	const prozent = $derived(stand && gesamt ? Math.round((stand.fertig / gesamt) * 100) : 0);
	const GERAET: Record<string, string> = $derived({ cpu: t('Prozessor'), gpu: t('Grafikkarte (GPU)'), openvino: t('Intel-Grafik (OpenVINO)') });
</script>

<section class="panel">
	<h2>KI</h2>
	{#if !stand}
		<p class="leise">{t('Lädt …')}</p>
	{:else if !stand.eingerichtet}
		<p>
			{#if !stand.an}
				<b>{t('Ausgeschaltet.')}</b>
			{:else if stand.gesichterOffen}
				{t('Sucht Gesichter in deinen Fotos: noch {n} offen.', { n: zahl(stand.gesichterOffen) })}
			{:else}
				{t('Gesichter in allen Fotos gesucht.')}
			{/if}
			<span class="leise"> {t('{personen} erkannt', { personen: anzahl(stand.leute, 'Person', 'Personen') })}</span>
		</p>
		<p class="leise">
			{t('Gesichter erkennt Pictscher selbst. Mit dem KI-Container findest du Fotos zusätzlich über Worte („Hund am Strand“) und Text in Bildern, und auch kleine Gesichter in Gruppenfotos werden erkannt.')}
			{t('Dafür braucht es den Container pictscher-ki; wie das geht, steht in der Anleitung.')}
		</p>
		{#if istAdmin}
			<div class="schalter">
				<label><input type="checkbox" checked={stand.an} onchange={(e) => setzen({ an: e.currentTarget.checked })} /> {t('Gesichter erkennen')}</label>
				<label><input type="checkbox" checked={stand.nurNachts} onchange={(e) => setzen({ nurNachts: e.currentTarget.checked })} /> {t('Sparmodus: nur nachts rechnen (1 bis 7 Uhr)')}</label>
			</div>
			{#if stand.letzterFehler}<p class="leise klein">{t('Letzter Fehler: {fehler}', { fehler: stand.letzterFehler })}</p>{/if}
		{/if}
	{:else}
		<p>
			{#if !stand.an}
				<b>{t('Ausgeschaltet.')}</b>
			{:else if !stand.erreichbar}
				<b class="warnung">{t('Nicht erreichbar.')}</b> <span class="leise">{t('Läuft der KI-Container? Pictscher versucht es jede Minute wieder.')} {t('Gesichter sucht Pictscher solange selbst.')}</span>
			{:else if stand.laedtModell}
				{t('Lädt das Modell {modell} herunter (nur beim ersten Mal) …', { modell: stand.laedtModell })}
			{:else if stand.offen}
				{stand.proMinute
					? t('Schaut sich deine Fotos an: noch {n} offen, etwa {m} pro Minute.', { n: zahl(stand.offen), m: stand.proMinute })
					: t('Schaut sich deine Fotos an: noch {n} offen.', { n: zahl(stand.offen) })}
			{:else}
				{t('Alle Fotos angeschaut.')}
			{/if}
			{#if stand.erreichbar && stand.geraet}<span class="leise"> {t('Rechnet auf: {geraet}.', { geraet: GERAET[stand.geraet] ?? stand.geraet })}</span>{/if}
		</p>
		{#if gesamt}
			<div class="balken" title="{prozent} %"><span style:width="{prozent}%"></span></div>
			<p class="leise klein">
				{t('{i} von {n} Fotos', { i: zahl(stand.fertig), n: zahl(gesamt) })} · {t('{personen} erkannt', { personen: anzahl(stand.leute, 'Person', 'Personen') })}{stand.fehler
					? ` · ${t('{n} nicht lesbar', { n: zahl(stand.fehler) })}`
					: ''}
			</p>
		{/if}

		{#if istAdmin}
			<div class="schalter">
				<label><input type="checkbox" checked={stand.an} onchange={(e) => setzen({ an: e.currentTarget.checked })} /> {t('KI verwenden')}</label>
				<label><input type="checkbox" checked={stand.nurNachts} onchange={(e) => setzen({ nurNachts: e.currentTarget.checked })} /> {t('Sparmodus: nur nachts rechnen (1 bis 7 Uhr)')}</label>
				{#if stand.fehler}<button class="knopf" onclick={wiederholen}>{t('Nicht lesbare nochmals versuchen')}</button>{/if}
			</div>
			{#if stand.dienste?.length}
				<p class="leise klein mono">
					{#each stand.dienste as d (d)}{d}{d === stand.aktiverDienst ? ` ← ${t('aktiv')}` : ''}{stand.version && d === stand.aktiverDienst ? ` (v${stand.version})` : ''}<br />{/each}
				</p>
			{/if}
			{#if stand.letzterFehler}<p class="leise klein">{t('Letzter Fehler: {fehler}', { fehler: stand.letzterFehler })}</p>{/if}
		{/if}
	{/if}
	{#if stand && !stand.orte}
		<p class="leise klein">{t('Ortsnamen sind aus (Ortsliste fehlt im Image).')}</p>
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
