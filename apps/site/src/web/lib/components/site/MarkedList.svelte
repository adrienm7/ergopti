<!-- apps/site/src/web/lib/components/site/MarkedList.svelte -->

<!-- Good points with a green tick, or bad ones with a red cross; the heading above says which. -->

<script>
	import Verdict from './Verdict.svelte';

	/** @type {{items: string[], good: boolean}} */
	let { items, good } = $props();
</script>

<ul class="marked">
	{#each items as item (item)}
		<li><Verdict {good} />{item}</li>
	{/each}
</ul>

<style>
	@layer components {
		/* As strong as the discs of a card's list (.notes li ul), which it replaces. */
		ul.marked {
			display: grid;
			gap: 0.625rem;
			list-style: none;
			padding: 0;
		}

		li {
			display: grid;
			gap: 0.625rem;
			grid-template-columns: auto minmax(0, 1fr);
		}
	}
</style>
