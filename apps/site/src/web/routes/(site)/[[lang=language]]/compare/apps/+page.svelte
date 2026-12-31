<!-- apps/site/src/web/routes/(site)/[[lang=language]]/compare/apps/+page.svelte -->

<script>
	import CompareCatalogue from '#lib/components/site/CompareCatalogue.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<CompareCatalogue id="apps" features={data.features} ours={data.ours} entries={data.entries} />
