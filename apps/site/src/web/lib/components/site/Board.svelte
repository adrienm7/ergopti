<!-- apps/site/src/web/lib/components/site/Board.svelte -->

<!--
The layout drawn by keyviz, as a picture. keyviz's own colours are set from the
site's tokens; on a narrow screen the letter keys fill the width and the outer
modifiers run off its edges.
-->

<script>
	import '#lib/design/board.css';
	import Scroller from '#lib/components/site/Scroller.svelte';

	/** @type {{svg: string, label: string, caption: string, whole?: boolean, stage?: boolean}} */
	let { svg, label, caption, whole = false, stage = false } = $props();
</script>

{#snippet drawing()}
	<div class="keyviz-root" role="img" aria-label={label}>
		{@html svg}
	</div>
{/snippet}

<figure class="board" class:whole class:stage>
	{#if whole}
		<Scroller {label}>{@render drawing()}</Scroller>
	{:else}
		{@render drawing()}
	{/if}
	<figcaption>{caption}</figcaption>
</figure>
