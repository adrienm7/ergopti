<!-- apps/site/src/web/routes/(site)/[[lang=language]]/compare/trainers/+page.svelte -->

<script>
	import CompareCatalogue from '#lib/components/site/CompareCatalogue.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<CompareCatalogue id="trainers" features={data.features} ours={data.ours} entries={data.entries} />
