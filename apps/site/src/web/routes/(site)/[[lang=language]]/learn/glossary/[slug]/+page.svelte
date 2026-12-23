<!-- apps/site/src/web/routes/(site)/[[lang=language]]/learn/glossary/[slug]/+page.svelte -->

<script>
	import Reading from '#lib/components/site/Reading.svelte';

	let { data } = $props();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Reading page={data.page} />
