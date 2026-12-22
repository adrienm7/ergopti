<!-- apps/site/src/web/lib/components/site/PageTitle.svelte -->

<!-- The top of a page: what it is part of, its title and its lead. -->

<script>
	/** @type {{title: string, lead?: string, kicker?: string}} */
	let { title, lead, kicker } = $props();
</script>

<header class="page-title wrap">
	{#if kicker}<p class="kicker">{kicker}</p>{/if}
	<h1>{title}</h1>
	{#if lead}<p class="lead">{lead}</p>{/if}
</header>
