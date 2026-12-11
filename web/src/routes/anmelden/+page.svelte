<script lang="ts">
	import Zerokool from '../../lib/Zerokool.svelte';
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { post } from '../../lib/api';
	import { t } from '../../lib/sprache.svelte';
	import type { Benutzer } from '../../lib/typen';
	import { bereicheLaden, zustand } from '../../lib/zustand.svelte';

	let benutzername = $state('');
	let passwort = $state('');
	let fehler = $state('');
	let laeuft = $state(false);

	async function anmelden(e: SubmitEvent) {
		e.preventDefault();
		fehler = '';
		laeuft = true;
		try {
			const r = await post<{ benutzer: Benutzer }>('/anmelden', { benutzername, passwort });
			zustand.benutzer = r.benutzer;
			await bereicheLaden();
			const weiter = page.url.searchParams.get('weiter');
			// Nur auf eigene Seiten weiterleiten: «//fremd.example» oder «/\fremd.example» wären fremde Adressen
			let ziel = '/';
			try {
				const u = new URL(weiter ?? '/', location.origin);
				if (u.origin === location.origin && weiter?.startsWith('/') && !/^\/[/\\]/.test(weiter)) ziel = u.pathname + u.search + u.hash;
			} catch {
				/* ungültig: zur Startseite */
			}
			await goto(ziel, { replaceState: true });
		} catch (f) {
			fehler = f instanceof Error ? f.message : String(f);
		} finally {
			laeuft = false;
		}
	}
</script>

<main>
	<form class="panel" onsubmit={anmelden}>
		<div class="kopf">
			<img src="/mark.svg" alt="" width="48" height="48" />
			<h1>pictscher</h1>
		</div>
		<label class="feld">
			<span>{t('Benutzername')}</span>
			<input class="eingabe" bind:value={benutzername} autocomplete="username" autocapitalize="none" required />
		</label>
		<label class="feld">
			<span>{t('Passwort')}</span>
			<input class="eingabe" type="password" bind:value={passwort} autocomplete="current-password" required />
		</label>
		{#if fehler}<p class="fehlertext">{fehler}</p>{/if}
		<button class="knopf haupt gross" disabled={laeuft}>{laeuft ? t('Anmelden …') : t('Anmelden')}</button>
	</form>
	<div class="fuss"><Zerokool /></div>
</main>

<style>
	main {
		min-height: 100vh;
		display: grid;
		place-content: center;
		gap: 18px;
		padding: 24px;
	}
	form {
		width: min(380px, calc(100vw - 48px));
		display: grid;
		gap: 16px;
		padding: 32px;
	}
	.kopf {
		display: flex;
		align-items: center;
		gap: 12px;
		margin-bottom: 8px;
	}
	.kopf img {
		border-radius: 12px;
	}
	.kopf h1 {
		font-weight: 600;
		letter-spacing: -0.04em;
	}
	.fuss {
		text-align: center;
	}
</style>
