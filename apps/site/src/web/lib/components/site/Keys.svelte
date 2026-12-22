<!-- apps/site/src/web/lib/components/site/Keys.svelte -->

<!-- Keys to press in order, drawn as keycaps: a kbd of kbds, as HTML writes a sequence. -->

<script>
	/** @type {{keys: string[]}} */
	let { keys } = $props();
</script>

<kbd class="keys">
	{#each keys as key, i (i)}<kbd>{key}</kbd>{/each}
</kbd>
