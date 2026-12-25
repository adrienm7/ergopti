<!-- apps/site/src/web/lib/components/site/FoldedList.svelte -->

<!--
A long list under its name and its length. Folded, a list of a thousand rows
costs no layout; js/find.js searches the rows of every one on the page.
-->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/**
	 * @type {{id: string, label: string, count: number, open?: boolean, lang?: string,
	 *   head: import('svelte').Snippet, children: import('svelte').Snippet}}
	 */
	let { id, label, count, open = false, lang, head, children } = $props();
	const { number } = pageTranslator();
</script>

<details class="wrap part" {open}>
	<summary>
		<h2 {id}>{label}</h2>
		<small>{number(count)}</small>
	</summary>
	<table class="matrix entries">
		<caption class="spoken">{label}</caption>
		<thead><tr>{@render head()}</tr></thead>
		<tbody {lang}>{@render children()}</tbody>
	</table>
</details>

<style>
	@layer page {
		.part:last-of-type {
			margin-block-end: var(--band);
		}

		summary {
			border-block-start: var(--hairline) solid var(--line);
			cursor: pointer;
			line-height: 1.25;
			min-block-size: var(--target);
			padding-block: 1rem;
			/* The lines after the first start under the title, not under its arrow. */
			padding-inline-start: 1.125rem;
			text-indent: -1.125rem;
		}

		h2 {
			display: inline;
			font-size: var(--title-small);
			margin-inline-end: 0.5rem;
		}

		small {
			color: var(--muted);
			font-size: var(--text-small);
		}
	}
</style>
