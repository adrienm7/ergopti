<!-- apps/site/src/web/lib/components/site/Scroller.svelte -->

<!--
A box that scrolls sideways when what it holds is wider than the screen. It
takes the focus, so that the arrow keys can scroll it (WCAG 2.1.1). A `stuck` one
keeps the head of its table in sight (components.css).
-->

<script>
	/** @type {{label: string, stuck?: boolean, children: import('svelte').Snippet}} */
	let { label, stuck = false, children } = $props();
</script>

<!-- svelte-ignore a11y_no_noninteractive_tabindex -->
<section class={['scroll', { stuck }]} aria-label={label} tabindex="0">
	{@render children()}
</section>
