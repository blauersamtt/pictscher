<script lang="ts">
	import { tick } from 'svelte';
	import { kontext, menueSchliessen } from './rechtsklick.svelte';
	import Symbol from './Symbol.svelte';

	let el: HTMLDivElement | undefined = $state();
	let links = $state(0);
	let oben = $state(0);

	// Am Fensterrand nicht abschneiden: notfalls nach links/oben aufklappen
	$effect(() => {
		if (!kontext.offen) return;
		const { x, y } = kontext;
		links = x;
		oben = y;
		void tick().then(() => {
			if (!el) return;
			const r = el.getBoundingClientRect();
			if (x + r.width > innerWidth - 8) links = Math.max(8, x - r.width);
			if (y + r.height > innerHeight - 8) oben = Math.max(8, innerHeight - r.height - 8);
			el.querySelector<HTMLElement>('button, a')?.focus();
		});
	});

	function taste(e: KeyboardEvent) {
		if (!kontext.offen) return;
		if (e.key === 'Escape') {
			e.preventDefault();
			menueSchliessen();
		} else if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
			e.preventDefault();
			const knoepfe = [...(el?.querySelectorAll<HTMLElement>('button, a') ?? [])];
			const i = knoepfe.indexOf(document.activeElement as HTMLElement);
			const n = knoepfe.length;
			knoepfe[(i + (e.key === 'ArrowDown' ? 1 : n - 1)) % n]?.focus();
		}
	}
</script>

<svelte:window
	onkeydown={taste}
	onpointerdown={(e) => kontext.offen && !el?.contains(e.target as Node) && menueSchliessen()}
	onblur={menueSchliessen}
	onresize={menueSchliessen}
	onscrollcapture={menueSchliessen}
/>

{#if kontext.offen}
	<div class="kontext" role="menu" tabindex="-1" bind:this={el} style:left="{links}px" style:top="{oben}px" oncontextmenu={(e) => e.preventDefault()}>
		{#each kontext.eintraege as m, i (i)}
			{#if m === 'trenner'}
				<hr />
			{:else if m.href}
				<a role="menuitem" href={m.href} download={m.download ? '' : undefined} class:gefahr={m.gefahr} onclick={menueSchliessen}>
					{#if m.symbol}<Symbol name={m.symbol} groesse={18} />{/if}{m.text}
				</a>
			{:else}
				<button
					role="menuitem"
					class:gefahr={m.gefahr}
					onclick={() => {
						menueSchliessen();
						m.aktion?.();
					}}
				>
					{#if m.symbol}<Symbol name={m.symbol} groesse={18} />{/if}{m.text}
				</button>
			{/if}
		{/each}
	</div>
{/if}

<style>
	.kontext {
		position: fixed;
		z-index: 200;
		min-width: 220px;
		max-width: 320px;
		padding: 6px;
		border-radius: 12px;
		border: 1px solid var(--pz-linie);
		background: var(--pz-flaeche);
		box-shadow: 0 16px 40px rgb(0 0 0 / 0.22);
		display: grid;
		animation: auf 0.08s ease-out;
	}
	@keyframes auf {
		from {
			opacity: 0;
			transform: scale(0.97);
		}
	}
	button,
	a {
		display: flex;
		align-items: center;
		gap: 10px;
		padding: 7px 10px;
		border: 0;
		border-radius: 8px;
		background: none;
		color: var(--pz-text);
		font: inherit;
		font-weight: 500;
		text-align: left;
		text-decoration: none;
		cursor: pointer;
		white-space: nowrap;
	}
	button:hover,
	a:hover,
	button:focus-visible,
	a:focus-visible {
		background: var(--pz-flaeche-2);
		outline: none;
	}
	.gefahr {
		color: var(--pz-err);
	}
	hr {
		border: 0;
		border-top: 1px solid var(--pz-linie);
		margin: 4px 0;
	}
</style>
