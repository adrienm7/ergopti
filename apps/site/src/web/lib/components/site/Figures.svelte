<!-- apps/site/src/web/lib/components/site/Figures.svelte -->

<!-- Large figures in cards, each with what it counts and the conditions it was measured in. -->

<script>
	/** @type {{items: {value: string, text: string, note?: string}[]}} */
	let { items } = $props();
</script>

<ul class="figures">
	{#each items as { value, text, note } (text)}
		<li class="card">
			<strong>{value}</strong>
			{text}
			{#if note}<small>{note}</small>{/if}
		</li>
	{/each}
</ul>
