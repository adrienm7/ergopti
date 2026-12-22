<!-- apps/site/src/web/lib/components/site/Board.svelte -->

<!--
The layout drawn by keyviz, as a picture. keyviz's own colours are set from the
site's tokens; a narrow screen shows the whole keyboard, fitted to its width.
`tappable` keeps the keys a finger wide there, and the board scrolls in its box.
-->

<script>
	import '#lib/design/board.css';
	import Scroller from '#lib/components/site/Scroller.svelte';

	/** @type {{svg: string, label: string, caption: string, tappable?: boolean, stage?: boolean}} */
	let { svg, label, caption, tappable = false, stage = false } = $props();
</script>

{#snippet drawing()}
	<div class="keyviz-root" role="img" aria-label={label}>
		{@html svg}
	</div>
{/snippet}

<figure class="board" class:tappable class:stage>
	{#if tappable}
		<Scroller {label}>{@render drawing()}</Scroller>
	{:else}
		{@render drawing()}
	{/if}
	<figcaption>{caption}</figcaption>
</figure>
