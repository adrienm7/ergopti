<!-- apps/site/src/web/lib/components/site/Verdict.svelte -->

<!-- A green tick or a red cross as high as the line beside it, whose words say the same:
     a screen reader skips the mark. -->

<script>
	/** @type {{good: boolean}} */
	let { good } = $props();
	const shape = $derived(good ? 'M4 13l5 5L20 7' : 'M6 6l12 12M18 6L6 18');
</script>

<svg class:good viewBox="0 0 24 24" aria-hidden="true"><path d={shape} /></svg>

<style>
	@layer components {
		svg {
			block-size: 1.6em;
			block-size: 1lh;
			display: inline-block;
			fill: none;
			inline-size: 1.125em;
			stroke: var(--bad-mark);
			stroke-linecap: round;
			stroke-linejoin: round;
			stroke-width: 3;
			vertical-align: bottom;
		}

		.good {
			stroke: var(--good-mark);
		}
	}
</style>
