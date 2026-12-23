<!-- apps/site/src/web/routes/(site)/compare/apps/+page.svelte -->

<script>
	import CompareCatalogue from '#lib/components/site/CompareCatalogue.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<CompareCatalogue id="apps" features={data.features} entries={data.entries} />
