<script lang="ts">
	// Fusszeile: Pictscher ist ein zerokool-Projekt, mit Logo und Link auf zerokool.ch
	import { t } from './sprache.svelte';

	let { lizenz = false }: { lizenz?: boolean } = $props();
</script>

<p class="zerokool leise klein">
	{#if lizenz}<span>{t('Pictscher ist freie Software (AGPL-3.0)')}</span><span aria-hidden="true">·</span>{/if}
	<a href="https://zerokool.ch" target="_blank" rel="noopener">
		<img src="/zerokool.svg" alt="" width="18" height="18" />{t('ein zerokool-Projekt')}
	</a>
</p>

<style>
	.zerokool {
		display: flex;
		align-items: center;
		justify-content: center;
		flex-wrap: wrap;
		gap: 6px;
		margin: 0;
		text-align: center;
	}
	a {
		display: inline-flex;
		align-items: center;
		gap: 6px;
		color: inherit;
		text-decoration: none;
	}
	a:hover {
		color: var(--pz-text);
		text-decoration: underline;
		text-underline-offset: 3px;
	}
	img {
		border-radius: 5px;
	}
</style>
