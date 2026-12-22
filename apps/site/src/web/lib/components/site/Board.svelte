<!-- apps/site/src/web/lib/components/site/Board.svelte -->

<!--
The layout drawn by keyviz, as a picture. keyviz's own colours are set from the
site's tokens; on a narrow screen the letter keys fill the width and the outer
modifiers run off its edges.
-->

<script>
	import '#lib/design/board.css';

	/** @type {{svg: string, label: string, caption: string}} */
	let { svg, label, caption } = $props();
</script>

<figure class="board">
	<div class="keyviz-root" role="img" aria-label={label}>
		{@html svg}
	</div>
	<figcaption>{caption}</figcaption>
</figure>
