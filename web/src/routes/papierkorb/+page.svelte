<script lang="ts">
	import { get, loeschen, post } from '../../lib/api';
	import { anzahl, zeitpunkt } from '../../lib/format';
	import { t } from '../../lib/sprache.svelte';
	import { menueZeigen } from '../../lib/rechtsklick.svelte';
	import Symbol from '../../lib/Symbol.svelte';
	import { bereicheLaden, fehlerMelden, geaendert, melden } from '../../lib/zustand.svelte';

	interface Eintrag {
		id: string;
		urspruenglicher_pfad: string;
		ist_ordner: boolean;
		anzahl_medien: number;
		geloescht_am: string;
		endgueltig_am: string;
		bereich: string;
		von: string | null;
	}

	let eintraege: Eintrag[] = $state([]);
	let geladen = $state(false);

	async function laden() {
		try {
			eintraege = (await get<{ eintraege: Eintrag[] }>('/papierkorb')).eintraege;
		} catch (f) {
			fehlerMelden(f);
		} finally {
			geladen = true;
		}
	}
	laden();

	async function zurueck(e: Eintrag) {
		try {
			await post(`/papierkorb/${e.id}/wiederherstellen`);
			melden(t('„{name}“ ist wieder da.', { name: name(e) ?? '' }));
			eintraege = eintraege.filter((x) => x.id !== e.id);
			await bereicheLaden();
			geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async function endgueltig(e: Eintrag) {
		if (!confirm(t('„{name}“ endgültig löschen? Das lässt sich nicht rückgängig machen.', { name: name(e) ?? '' }))) return;
		try {
			await loeschen(`/papierkorb/${e.id}`);
			eintraege = eintraege.filter((x) => x.id !== e.id);
		} catch (f) {
			fehlerMelden(f);
		}
	}

	const name = (e: Eintrag) => e.urspruenglicher_pfad.split('/').at(-1);

	function menue(ev: MouseEvent, e: Eintrag) {
		menueZeigen(ev, [
			{ text: t('Zurückholen'), symbol: 'wiederherstellen', aktion: () => void zurueck(e) },
			'trenner',
			{ text: t('Endgültig löschen'), symbol: 'papierkorb', gefahr: true, aktion: () => void endgueltig(e) }
		]);
	}
	const tageBis = (iso: string) => Math.max(0, Math.ceil((Date.parse(iso) - Date.now()) / 86_400_000));
</script>

<svelte:head><title>{t('Papierkorb')} · pictscher</title></svelte:head>

<main>
	<header>
		<h1>{t('Papierkorb')}</h1>
		<p class="leise">{t('Gelöschtes bleibt 30 Tage hier und lässt sich zurückholen. Danach wird es endgültig gelöscht.')}</p>
	</header>

	{#if geladen && !eintraege.length}
		<div class="leer panel">
			<Symbol name="papierkorb" groesse={32} />
			<p>{t('Der Papierkorb ist leer.')}</p>
		</div>
	{:else}
		<ul>
			{#each eintraege as e (e.id)}
				<li class="panel" oncontextmenu={(ev) => menue(ev, e)}>
					<Symbol name={e.ist_ordner ? 'ordner' : 'bild'} />
					<div class="was">
						<b>{name(e)}</b>
						<span class="leise klein">
							{e.bereich}/{e.urspruenglicher_pfad}
							· {e.ist_ordner ? anzahl(e.anzahl_medien, 'Foto', 'Fotos') + ' · ' : ''}{e.von
								? t('gelöscht {zeit} von {name}', { zeit: zeitpunkt(e.geloescht_am), name: e.von })
								: t('gelöscht {zeit}', { zeit: zeitpunkt(e.geloescht_am) })}
						</span>
					</div>
					<span class="marke-pille">{t('noch {tage}', { tage: anzahl(tageBis(e.endgueltig_am), 'Tag', 'Tage') })}</span>
					<button class="knopf" onclick={() => zurueck(e)}><Symbol name="wiederherstellen" groesse={18} />{t('Zurückholen')}</button>
					<button class="knopf still gefahr" onclick={() => endgueltig(e)}>{t('Endgültig löschen')}</button>
				</li>
			{/each}
		</ul>
	{/if}
</main>

<style>
	main {
		padding: 28px 32px 80px;
		max-width: 1100px;
	}
	header {
		display: grid;
		gap: 6px;
		margin-bottom: 24px;
	}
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
		gap: 14px;
		padding: 14px 16px;
		flex-wrap: wrap;
	}
	.was {
		flex: 1;
		min-width: 220px;
		display: grid;
	}
	.leer {
		display: grid;
		justify-items: center;
		gap: 10px;
		padding: 48px;
		color: var(--pz-text-leise);
	}
	@media (max-width: 860px) {
		main {
			padding: 16px;
		}
	}
</style>
