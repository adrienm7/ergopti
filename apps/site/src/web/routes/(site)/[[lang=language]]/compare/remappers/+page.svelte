<!-- apps/site/src/web/routes/(site)/[[lang=language]]/compare/remappers/+page.svelte -->

<script>
	import ToolFamily from '#lib/components/site/ToolFamily.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<ToolFamily id="remappers" features={data.features} tools={data.tools} more={data.more} />
