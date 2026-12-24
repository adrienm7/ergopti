<!-- apps/site/src/web/routes/(site)/[[lang=language]]/compare/optimizers/+page.svelte -->

<script>
	import ToolFamily from '#lib/components/site/ToolFamily.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<ToolFamily id="optimizers" features={data.features} tools={data.tools} more={data.more} />
