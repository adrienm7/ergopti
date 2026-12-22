<!-- apps/site/src/web/routes/+layout.svelte -->

<!-- Each section brings its own shell: (site)/+layout.svelte for the pages, LegacyShell for the tools. Every page counts its visit, but a former address, which only forwards. -->

<script>
	import { asset } from '$app/paths';
	import { page } from '$app/state';
	import { LEGACY_PAGES } from '#lib/js/siteNavigation.js';

	let { children, data } = $props();
</script>

<svelte:head>
	{#if data.counter && !Object.hasOwn(LEGACY_PAGES, page.route.id ?? '')}
		<script
			type="module"
			src={asset('js/statistics.js')}
			data-endpoint={data.counter.endpoint}
			data-origin={data.counter.origin}
		></script>
	{/if}
</svelte:head>

{@render children()}
