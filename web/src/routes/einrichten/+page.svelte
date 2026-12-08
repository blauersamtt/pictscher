<script lang="ts">
	import { onMount } from 'svelte';
	import { get, post } from '../../lib/api';

	/**
	 * Der Einrichtungs-Assistent beim allerersten Start:
	 * 1. Willkommen  2. Konto des Admins  3. Erreichbarkeit (Heimnetz/Tailscale)  4. Fertig
	 */
	let schritt = $state(1);
	let bibliothek = $state('');
	let anzeigename = $state('');
	let benutzername = $state('');
	let benutzernameAngepasst = $state(false);
	let passwort = $state('');
	let passwort2 = $state('');
	let heimnetz = $state('');
	let tailscale = $state('');
	let fehler = $state('');
	let laeuft = $state(false);

	onMount(async () => {
		heimnetz = location.origin;
		try {
			bibliothek = (await get<{ bibliothek: string }>('/einrichtung')).bibliothek;
		} catch {
			/* egal */
		}
	});

	// Benutzername aus dem Namen vorschlagen, bis man ihn selbst ändert
	$effect(() => {
		if (!benutzernameAngepasst) {
			benutzername = anzeigename
				.toLowerCase()
				.normalize('NFD')
				.replace(/[̀-ͯ]/g, '')
				.replace(/[^a-z0-9._-]+/g, '')
				.slice(0, 32);
		}
	});

	function kontoWeiter(e: SubmitEvent) {
		e.preventDefault();
		fehler = '';
		if (passwort.length < 8) fehler = 'Das Passwort braucht mindestens 8 Zeichen.';
		else if (passwort !== passwort2) fehler = 'Die beiden Passwörter sind nicht gleich.';
		else if (!/^[a-z0-9][a-z0-9._-]{1,31}$/.test(benutzername)) fehler = 'Benutzername: 2–32 Zeichen, nur a–z, 0–9, Punkt, Strich und Unterstrich.';
		else schritt = 3;
	}

	async function einrichten(e: SubmitEvent) {
		e.preventDefault();
		fehler = '';
		laeuft = true;
		try {
			await post('/einrichtung', { anzeigename, benutzername, passwort, heimnetz: heimnetz.trim() || null, tailscale: tailscale.trim() || null });
			schritt = 4;
		} catch (f) {
			fehler = f instanceof Error ? f.message : String(f);
		} finally {
			laeuft = false;
		}
	}
</script>

<svelte:head><title>Einrichten · pictscher</title></svelte:head>

<main>
	<div class="karte panel">
		<ol class="punkte" aria-label="Schritt {schritt} von 4">
			{#each [1, 2, 3, 4] as s (s)}<li class:an={s <= schritt}></li>{/each}
		</ol>

		{#if schritt === 1}
			<img src="/mark.svg" alt="" width="64" height="64" class="marke" />
			<h1>Willkommen bei pictscher</h1>
			<p>Deine Fotos, in echten Ordnern, auf deinem NAS. Was du hier anlegst, verschiebst oder umbenennst, passiert genau so auch auf der Festplatte.</p>
			<div class="hinweis">
				<b>So ist es aufgebaut</b>
				<ul>
					<li><span class="mono">Benutzer/&lt;Name&gt;</span> – dein privater Bereich</li>
					<li><span class="mono">Familie</span> – für alle, die du einlädst</li>
					<li>Weitere Ordner (z. B. ein altes Fotoarchiv) kannst du später einbinden.</li>
				</ul>
				{#if bibliothek}<p class="leise klein">Speicherort im Container: <span class="mono">{bibliothek}</span></p>{/if}
			</div>
			<button class="knopf haupt gross" onclick={() => (schritt = 2)}>Los geht's</button>
		{:else if schritt === 2}
			<h1>Dein Konto</h1>
			<p class="leise">Du wirst Admin: Du kannst später weitere Personen einladen und Ordner einbinden.</p>
			<form onsubmit={kontoWeiter}>
				<label class="feld"><span>Dein Name</span><input class="eingabe" bind:value={anzeigename} required maxlength="80" placeholder="z. B. Noah" /></label>
				<label class="feld">
					<span>Benutzername</span>
					<input class="eingabe mono" bind:value={benutzername} oninput={() => (benutzernameAngepasst = true)} required autocapitalize="none" />
					<small>Zum Anmelden. Klein geschrieben, ohne Leerzeichen.</small>
				</label>
				<label class="feld"><span>Passwort</span><input class="eingabe" type="password" bind:value={passwort} required autocomplete="new-password" /></label>
				<label class="feld"><span>Passwort wiederholen</span><input class="eingabe" type="password" bind:value={passwort2} required autocomplete="new-password" /></label>
				{#if fehler}<p class="fehlertext">{fehler}</p>{/if}
				<div class="knoepfe">
					<button type="button" class="knopf" onclick={() => (schritt = 1)}>Zurück</button>
					<button class="knopf haupt">Weiter</button>
				</div>
			</form>
		{:else if schritt === 3}
			<h1>Erreichbarkeit</h1>
			<p class="leise">
				Pictscher ist nur in deinem Heimnetz und über ein VPN wie Tailscale erreichbar, nie offen im Internet. Diese Adressen braucht später die Handy-App.
			</p>
			<form onsubmit={einrichten}>
				<label class="feld">
					<span>Adresse im Heimnetz</span>
					<input class="eingabe mono" bind:value={heimnetz} placeholder="http://192.168.1.10:3210" />
					<small>So erreichst du Pictscher zu Hause.</small>
				</label>
				<label class="feld">
					<span>Tailscale-Adresse <span class="leise">(optional)</span></span>
					<input class="eingabe mono" bind:value={tailscale} placeholder="http://nas.tailnet-name.ts.net:3210" />
					<small>Für unterwegs. Lässt sich später in den Einstellungen ergänzen.</small>
				</label>
				{#if fehler}<p class="fehlertext">{fehler}</p>{/if}
				<div class="knoepfe">
					<button type="button" class="knopf" onclick={() => (schritt = 2)}>Zurück</button>
					<button class="knopf haupt" disabled={laeuft}>{laeuft ? 'Wird eingerichtet …' : 'Einrichten'}</button>
				</div>
			</form>
		{:else}
			<img src="/mark.svg" alt="" width="64" height="64" class="marke" />
			<h1>Fertig, {anzeigename}!</h1>
			<p>Pictscher ist bereit. Du kannst jetzt Fotos hochladen oder sie direkt auf dem NAS in deinen Ordner legen: Pictscher findet sie von selbst.</p>
			<button class="knopf haupt gross" onclick={() => (location.href = '/')}>Zu meinen Fotos</button>
		{/if}
	</div>
	<p class="leise klein fuss">Ein zerokool-Projekt</p>
</main>

<style>
	main {
		min-height: 100vh;
		display: grid;
		place-content: center;
		gap: 18px;
		padding: 24px;
	}
	.karte {
		width: min(520px, calc(100vw - 48px));
		display: grid;
		gap: 18px;
		padding: 36px;
	}
	.punkte {
		display: flex;
		gap: 6px;
		list-style: none;
		margin: 0 0 6px;
		padding: 0;
	}
	.punkte li {
		height: 4px;
		flex: 1;
		border-radius: 2px;
		background: var(--pz-flaeche-2);
	}
	.punkte li.an {
		background: var(--pz-akzent);
	}
	.marke {
		border-radius: 16px;
	}
	form {
		display: grid;
		gap: 16px;
	}
	.hinweis {
		background: var(--pz-flaeche-2);
		border-radius: 12px;
		padding: 16px 18px;
		display: grid;
		gap: 8px;
	}
	.hinweis ul {
		margin: 0;
		padding-left: 18px;
		display: grid;
		gap: 4px;
	}
	.knoepfe {
		display: flex;
		justify-content: space-between;
		gap: 8px;
		margin-top: 4px;
	}
	.fuss {
		text-align: center;
	}
</style>
