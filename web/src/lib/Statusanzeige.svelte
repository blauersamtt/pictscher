<script lang="ts">
	import { get } from './api';
	import { zahl } from './format';
	import { t } from './sprache.svelte';
	import Symbol from './Symbol.svelte';
	import { zustand } from './zustand.svelte';

	/**
	 * Kleine Anzeige unten in der Seitenleiste: läuft gerade ein Backup vom Handy, ein Upload oder Arbeit im
	 * Hintergrund? Fragt alle 10 Sekunden nach (nur solange der Tab sichtbar ist). Admins kommen per Klick
	 * zum Systemzustand.
	 */

	interface Aktivitaet {
		uploads: { name: string; eigen: boolean; backup: boolean; dateien: number; seit: string }[];
		arbeit: Record<'vorschau' | 'video' | 'ki' | 'abgleich', number>;
	}

	let { onklick }: { onklick?: () => void } = $props();

	let a = $state<Aktivitaet | null>(null);

	async function laden() {
		try {
			a = await get<Aktivitaet>('/system/aktivitaet');
		} catch {
			// Älterer Server oder kurz nicht erreichbar: Anzeige bleibt einfach, wie sie war
		}
	}

	$effect(() => {
		if (!zustand.benutzer) return;
		let uhr: ReturnType<typeof setInterval> | undefined;
		const starten = () => {
			clearInterval(uhr);
			if (document.hidden) return;
			void laden();
			uhr = setInterval(laden, 10_000);
		};
		starten();
		document.addEventListener('visibilitychange', starten);
		return () => {
			clearInterval(uhr);
			document.removeEventListener('visibilitychange', starten);
		};
	});

	const ARBEIT = $derived<Record<string, string>>({
		vorschau: t('Vorschaubilder'),
		video: t('Videos'),
		ki: t('KI'),
		abgleich: t('Ordner')
	});
	const offen = $derived(a ? Object.entries(a.arbeit).filter(([, n]) => n > 0) : []);
	const summe = $derived(offen.reduce((s, [, n]) => s + n, 0));
	const admin = $derived(zustand.benutzer?.istAdmin ?? false);

	function uploadText(u: Aktivitaet['uploads'][number]): string {
		if (u.backup) return u.eigen ? t('Dein Handy-Backup läuft') : t('Backup von {name} läuft', { name: u.name });
		return u.eigen ? t('Du lädst Fotos hoch') : t('{name} lädt Fotos hoch', { name: u.name });
	}
</script>

{#snippet inhalt()}
	{#if a}
		{#each a.uploads as u (u.name + u.backup)}
			<span class="zeile">
				<span class="symbol aktiv"><Symbol name={u.backup ? 'wolke' : 'hochladen'} groesse={16} /></span>
				<span class="text">
					<span class="titel">{uploadText(u)}</span>
					{#if u.dateien}<span class="unter">{u.dateien === 1 ? t('1 Datei angekommen') : t('{n} Dateien angekommen', { n: zahl(u.dateien) })}</span>{/if}
				</span>
			</span>
		{/each}
		{#if summe > 0}
			<span class="zeile">
				<span class="symbol aktiv drehen"><Symbol name="wiederherstellen" groesse={16} /></span>
				<span class="text">
					<span class="titel">{t('Pictscher arbeitet im Hintergrund')}</span>
					<span class="unter">{offen.map(([art, n]) => `${ARBEIT[art] ?? art} ${zahl(n)}`).join(' · ')}</span>
				</span>
			</span>
		{:else if !a.uploads.length}
			<span class="zeile">
				<span class="punkt"></span>
				<span class="text"><span class="titel ruhig">{t('Alles erledigt')}</span></span>
			</span>
		{/if}
	{/if}
{/snippet}

{#if a}
	{#if admin}
		<a class="status" href="/system" title={t('Zum Systemzustand')} onclick={() => onklick?.()}>{@render inhalt()}</a>
	{:else}
		<div class="status">{@render inhalt()}</div>
	{/if}
{/if}

<style>
	.status {
		display: grid;
		min-width: 0;
		gap: 8px;
		padding: 10px 12px;
		border: 1px solid var(--pz-linie);
		border-radius: 12px;
		background: var(--pz-flaeche, transparent);
		color: var(--pz-text);
		text-decoration: none;
	}
	a.status:hover {
		border-color: var(--pz-akzent);
		background: var(--pz-flaeche-2);
	}
	.zeile {
		display: flex;
		align-items: flex-start;
		gap: 10px;
		min-width: 0;
	}
	.symbol {
		display: grid;
		place-items: center;
		flex: none;
		margin-top: 1px;
		color: var(--pz-text-leise);
	}
	.symbol.aktiv {
		color: var(--pz-akzent);
	}
	.drehen :global(svg) {
		animation: drehen 1.6s linear infinite;
	}
	@keyframes drehen {
		to {
			rotate: -360deg;
		}
	}
	@media (prefers-reduced-motion: reduce) {
		.drehen :global(svg) {
			animation: none;
		}
	}
	.punkt {
		flex: none;
		width: 8px;
		height: 8px;
		margin: 6px 4px 0;
		border-radius: 50%;
		background: var(--pz-ok);
	}
	.text {
		display: grid;
		min-width: 0;
	}
	.titel {
		font: 500 13px var(--pz-font);
	}
	.titel.ruhig {
		color: var(--pz-text-leise);
	}
	.unter {
		font: 500 12px var(--pz-mono);
		color: var(--pz-text-leise);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
</style>
