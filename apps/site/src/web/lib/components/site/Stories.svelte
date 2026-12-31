<!-- apps/site/src/web/lib/components/site/Stories.svelte -->

<!-- Pages to read as a list: title and summary. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{pages: {href: string, title: string, summary: string}[], level?: 2|3}} */
	let { pages, level = 3 } = $props();
	const { link } = pageTranslator();
</script>

<ul class="stories">
	{#each pages as page (page.href)}
		<li>
			<svelte:element this={`h${level}`}>
				<a class="title-link" {...link(page.href)}>{page.title}</a>
			</svelte:element>
			<p>{page.summary}</p>
		</li>
	{/each}
</ul>
