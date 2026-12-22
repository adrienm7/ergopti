<!-- apps/site/src/web/lib/components/site/Drawing.svelte -->

<!-- A keyboard drawn by keyviz, as one picture with a name; the stylesheet hangs on its box. -->

<script>
	import '#lib/design/board.css';

	/** @type {{svg?: string, label: string, width?: string}} `width`: the screens it is for. */
	let { svg = '', label, width = '', ...rest } = $props();
</script>

<div class="keyviz-root {width}" role="img" aria-label={label} {...rest}>
	{@html svg}
</div>
