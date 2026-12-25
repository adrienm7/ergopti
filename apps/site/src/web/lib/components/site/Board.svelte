<!-- apps/site/src/web/lib/components/site/Board.svelte -->

<!--
The layout drawn by keyviz, as a picture. keyviz's own colours are set from the
site's tokens; a narrow screen shows the whole keyboard, fitted to its width.
`tappable` keeps the keys a finger wide there, and the board scrolls in its box:
the picture itself takes the focus, for the arrow keys to scroll it (WCAG 2.1.1).
A named region around it said the name twice, and Orca's « next landmark » never
left a region that starts with a picture.
-->

<script>
	import Drawing from '#lib/components/site/Drawing.svelte';

	/** @type {{svg: string, label: string, caption: string, tappable?: boolean, stage?: boolean}} */
	let { svg, label, caption, tappable = false, stage = false } = $props();
</script>

<figure class="board" class:tappable class:stage>
	<Drawing {svg} {label} tabindex={tappable ? 0 : undefined} />
	<figcaption>{caption}</figcaption>
</figure>
