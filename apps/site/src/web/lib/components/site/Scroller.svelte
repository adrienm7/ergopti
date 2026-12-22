<!-- apps/site/src/web/lib/components/site/Scroller.svelte -->

<!--
A box that scrolls sideways when what it holds is wider than the screen. It
takes the focus, so that the arrow keys can scroll it (WCAG 2.1.1).
-->

<script>
	/** @type {{label: string, children: import('svelte').Snippet}} */
	let { label, children } = $props();
</script>

<!-- svelte-ignore a11y_no_noninteractive_tabindex -->
<section class="scroll" aria-label={label} tabindex="0">
	{@render children()}
</section>
