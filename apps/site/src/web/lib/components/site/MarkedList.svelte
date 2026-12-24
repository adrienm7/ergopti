<!-- apps/site/src/web/lib/components/site/MarkedList.svelte -->

<!-- Good points with a green tick, or bad ones with a red cross. The shape and the heading
     above say it too: the colour is never alone, and a screen reader skips the mark. -->

<script>
	/** @type {{items: string[], good: boolean}} */
	let { items, good } = $props();
	const shape = $derived(good ? 'M4 13l5 5L20 7' : 'M6 6l12 12M18 6L6 18');
</script>

<ul class="marked" class:good>
	{#each items as item (item)}
		<li>
			<svg viewBox="0 0 24 24" aria-hidden="true"><path d={shape} /></svg>
			{item}
		</li>
	{/each}
</ul>

<style>
	@layer components {
		/* As strong as the discs of a card's list (.notes li ul), which it replaces. */
		ul.marked {
			--mark: var(--bad-mark);
			display: grid;
			gap: 0.625rem;
			list-style: none;
			padding: 0;
		}

		ul.good {
			--mark: var(--good-mark);
		}

		li {
			display: grid;
			gap: 0.625rem;
			grid-template-columns: auto minmax(0, 1fr);
		}

		/* As high as one line, so the mark sits in the middle of the first one. */
		svg {
			block-size: 1.6em;
			block-size: 1lh;
			fill: none;
			inline-size: 1.125em;
			stroke: var(--mark);
			stroke-linecap: round;
			stroke-linejoin: round;
			stroke-width: 3;
		}
	}
</style>
