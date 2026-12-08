<script lang="ts">
	import type { Snippet } from 'svelte';

	let {
		offen = $bindable(false),
		titel,
		breite = 440,
		children,
		aktionen
	}: { offen?: boolean; titel: string; breite?: number; children: Snippet; aktionen?: Snippet } = $props();

	let el: HTMLDialogElement | undefined = $state();

	$effect(() => {
		if (!el) return;
		if (offen && !el.open) el.showModal();
		if (!offen && el.open) el.close();
	});
</script>

<dialog bind:this={el} style:--breite="{breite}px" onclose={() => (offen = false)} onclick={(e) => e.target === el && (offen = false)}>
	{#if offen}
		<div class="innen">
			<h2>{titel}</h2>
			<div class="inhalt">{@render children()}</div>
			{#if aktionen}<div class="aktionen">{@render aktionen()}</div>{/if}
		</div>
	{/if}
</dialog>

<style>
	dialog {
		width: min(var(--breite), calc(100vw - 32px));
		padding: 0;
		border: 1px solid var(--pz-linie);
		border-radius: 16px;
		background: var(--pz-flaeche);
		color: var(--pz-text);
		box-shadow: 0 24px 64px rgb(0 0 0 / 0.35);
	}
	dialog::backdrop {
		background: rgb(11 13 16 / 0.55);
		backdrop-filter: blur(2px);
	}
	.innen {
		padding: 24px;
		display: grid;
		gap: 18px;
	}
	.inhalt {
		display: grid;
		gap: 14px;
	}
	.aktionen {
		display: flex;
		justify-content: flex-end;
		gap: 8px;
		flex-wrap: wrap;
	}
</style>
