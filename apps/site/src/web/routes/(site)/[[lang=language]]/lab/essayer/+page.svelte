<!-- apps/site/src/web/routes/(site)/[[lang=language]]/lab/essayer/+page.svelte -->

<script>
	import LabTool from '#lib/components/site/LabTool.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<LabTool tool="labTry" folder="layout_try" />
