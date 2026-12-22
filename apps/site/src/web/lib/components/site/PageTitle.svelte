<!-- apps/site/src/web/lib/components/site/PageTitle.svelte -->

<!-- The top of a plain page: its title and its lead. -->

<script>
	/** @type {{title: string, lead?: string}} */
	let { title, lead } = $props();
</script>

<header class="page-title wrap">
	<h1>{title}</h1>
	{#if lead}<p class="lead">{lead}</p>{/if}
</header>
