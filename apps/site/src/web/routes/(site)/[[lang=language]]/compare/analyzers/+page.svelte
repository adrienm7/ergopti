<!-- apps/site/src/web/routes/(site)/[[lang=language]]/compare/analyzers/+page.svelte -->

<script>
	import ToolFamily from '#lib/components/site/ToolFamily.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<ToolFamily id="analyzers" features={data.features} tools={data.tools} more={data.more} />
