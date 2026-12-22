<!-- apps/site/src/web/lib/components/site/Stories.svelte -->

<!-- Pages to read as a list: title, date when there is one, summary. -->

<script>
	import { resolve } from '$app/paths';
	import { translator } from '#lib/i18n/index.js';

	/** @type {{pages: {href: string, title: string, summary: string, published?: string}[], level?: 2|3}} */
	let { pages, level = 3 } = $props();
	const { locale } = translator();
	const dates = new Intl.DateTimeFormat(locale, { dateStyle: 'long', timeZone: 'UTC' });
</script>

<ul class="stories">
	{#each pages as page (page.href)}
		<li>
			<svelte:element this={`h${level}`}>
				<a class="title-link" href={resolve(page.href)}>{page.title}</a>
			</svelte:element>
			{#if page.published}
				<time datetime={page.published}>{dates.format(new Date(page.published))}</time>
			{/if}
			<p>{page.summary}</p>
		</li>
	{/each}
</ul>
