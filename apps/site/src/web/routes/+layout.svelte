<!-- apps/site/src/web/routes/+layout.svelte -->

<!-- Each section brings its own shell: (site)/+layout.svelte for the pages, LegacyShell for the tools. Every page counts its visit once the site has a counter. -->

<script>
	import { asset } from '$app/paths';

	let { children, data } = $props();
</script>

<svelte:head>
	{#if data.counter}
		<script type="module" src={asset('js/statistics.js')} data-endpoint={data.counter}></script>
	{/if}
</svelte:head>

{@render children()}
