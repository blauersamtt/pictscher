<script lang="ts">
	import { bytes } from './format';
	import { erledigteEntfernen, warteschlange, zusammenfassung } from './hochladen.svelte';
	import { t } from './sprache.svelte';
	import Symbol from './Symbol.svelte';

	const s = $derived(zusammenfassung());
	let aufgeklappt = $state(false);

	const STATUS = $derived({
		wartet: t('wartet'),
		laeuft: t('lädt hoch'),
		fertig: t('fertig'),
		doppelt: t('schon vorhanden'),
		uebersprungen: t('übersprungen'),
		fehler: t('Fehler')
	});
</script>

{#if warteschlange.offen && s.anzahl}
	<section class="leiste" aria-live="polite">
		<button class="kopf" onclick={() => (aufgeklappt = !aufgeklappt)}>
			<Symbol name="hochladen" groesse={18} />
			<span class="text">
				{#if s.laeuft}
					{t('Lädt hoch · {i} von {n}', { i: s.fertig, n: s.anzahl })}
				{:else}
					{t('Fertig · {n} neu', { n: s.anzahl - s.fehler - s.doppelt })}{s.doppelt ? `, ${t('{n} schon vorhanden', { n: s.doppelt })}` : ''}{s.fehler
						? `, ${t('{n} Fehler', { n: s.fehler })}`
						: ''}
				{/if}
			</span>
			{#if !s.laeuft}
				<span
					class="zu"
					role="button"
					tabindex="0"
					aria-label={t('Schliessen')}
					onclick={(e) => {
						e.stopPropagation();
						erledigteEntfernen();
					}}
					onkeydown={(e) => e.key === 'Enter' && erledigteEntfernen()}><Symbol name="schliessen" groesse={16} /></span
				>
			{/if}
		</button>
		<div class="balken"><i style:width="{Math.round(s.anteil * 100)}%"></i></div>
		{#if aufgeklappt}
			<ul>
				{#each warteschlange.auftraege as a (a.id)}
					<li class={a.status}>
						<span class="name" title={a.relpfad ? `${a.relpfad}/${a.datei.name}` : a.datei.name}>{a.datei.name}</span>
						<span class="mono klein">{a.status === 'laeuft' ? `${Math.round((a.geladen / a.datei.size) * 100)} %` : (a.meldung ?? STATUS[a.status])}</span>
					</li>
				{/each}
			</ul>
			<p class="leise klein summe">{t('{groesse} insgesamt', { groesse: bytes(warteschlange.auftraege.reduce((x, a) => x + a.datei.size, 0)) })}</p>
		{/if}
	</section>
{/if}

<style>
	.leiste {
		position: fixed;
		right: 16px;
		bottom: 16px;
		z-index: 40;
		width: min(360px, calc(100vw - 32px));
		background: var(--pz-flaeche);
		border: 1px solid var(--pz-linie);
		border-radius: 14px;
		box-shadow: 0 12px 40px rgb(0 0 0 / 0.25);
		overflow: hidden;
	}
	.kopf {
		display: flex;
		align-items: center;
		gap: 10px;
		width: 100%;
		padding: 12px 14px;
		border: 0;
		background: none;
		color: var(--pz-text);
		font: 500 var(--pz-text-sm) var(--pz-font);
		cursor: pointer;
		text-align: left;
	}
	.text {
		flex: 1;
	}
	.zu {
		display: grid;
		place-items: center;
		width: 26px;
		height: 26px;
		border-radius: 50%;
	}
	.zu:hover {
		background: var(--pz-flaeche-2);
	}
	.balken {
		height: 3px;
		background: var(--pz-flaeche-2);
	}
	.balken i {
		display: block;
		height: 100%;
		background: var(--pz-akzent);
		transition: width 0.3s;
	}
	ul {
		list-style: none;
		margin: 0;
		padding: 6px 0;
		max-height: 260px;
		overflow: auto;
	}
	li {
		display: flex;
		justify-content: space-between;
		gap: 12px;
		padding: 4px 14px;
	}
	.name {
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	li.fehler {
		color: var(--pz-err);
	}
	li.doppelt,
	li.uebersprungen,
	li.wartet {
		color: var(--pz-text-leise);
	}
	.summe {
		padding: 0 14px 10px;
	}
</style>
