<script lang="ts">
	import { t } from '../../lib/sprache.svelte';
	import Zeitleiste from '../../lib/Zeitleiste.svelte';
</script>

<svelte:head><title>{t('Favoriten')} · pictscher</title></svelte:head>
<Zeitleiste favoriten />
