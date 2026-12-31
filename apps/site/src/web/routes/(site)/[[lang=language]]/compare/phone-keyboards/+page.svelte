<!-- apps/site/src/web/routes/(site)/[[lang=language]]/compare/phone-keyboards/+page.svelte -->

<script>
	import CompareCatalogue from '#lib/components/site/CompareCatalogue.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<CompareCatalogue id="phones" parts={data.parts} ours={data.ours} entries={data.entries} />
