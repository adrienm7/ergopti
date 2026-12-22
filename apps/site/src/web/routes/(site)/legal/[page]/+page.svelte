<!-- apps/site/src/web/routes/(site)/legal/[page]/+page.svelte -->

<script>
	import Legal from '#lib/components/site/Legal.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Legal {...data} />
