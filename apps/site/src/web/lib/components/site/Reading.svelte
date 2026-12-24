<!-- apps/site/src/web/lib/components/site/Reading.svelte -->

<!--
A page made to be read: an article, a post or a glossary term, with its serif
headings, its contents, the words it uses and its sources.
-->

<script>
	import serif from '@fontsource/instrument-serif/files/instrument-serif-latin-400-normal.woff2?url';
	import '#lib/design/board.css';
	import '#lib/design/reading.css';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	/** @type {{page: object, before?: import('svelte').Snippet, after?: import('svelte').Snippet}}
	 *   `before` and `after` stand around the page's text, in its column. */
	let { page, before, after } = $props();
	const { t, locale, link } = pageTranslator();
	const dates = new Intl.DateTimeFormat(locale, { dateStyle: 'long', timeZone: 'UTC' });
	const PARENT = {
		articles: { route: ROUTES.learn, label: 'learn.name' },
		glossary: { route: ROUTES.glossary, label: 'learn.glossary' },
		posts: { route: ROUTES.blog, label: 'learn.blog' },
		layouts: { route: ROUTES.layouts, label: 'learn.layouts.name' }
	};
	const day = (iso) => dates.format(new Date(iso));
</script>

<svelte:head>
	<link rel="preload" href={serif} as="font" type="font/woff2" crossorigin="anonymous" />
</svelte:head>

<article class="reading wrap">
	<header>
		<p class="crumb">
			<a {...link(PARENT[page.folder].route)}>{t(PARENT[page.folder].label)}</a>
		</p>
		<h1>{page.title}</h1>
		{#if page.aliases.length}
			<p class="aliases">{t('learn.aliases', { names: page.aliases.join(', ') })}</p>
		{/if}
		<p class="summary">{page.summary}</p>
		<p class="meta">
			{#if page.published}
				{t('learn.published')} <time datetime={page.published}>{day(page.published)}</time> ·
			{/if}
			{t('learn.reading', { count: page.minutes })} · {t('learn.reviewed')}
			<time datetime={page.reviewed}>{day(page.reviewed)}</time>
		</p>
	</header>

	{#if page.contents.length}
		<nav class="contents" aria-labelledby="contents">
			<details open>
				<summary id="contents">{t('learn.contents')}</summary>
				<ol>
					{#each page.contents as { id, text } (id)}<li><a href="#{id}">{text}</a></li>{/each}
				</ol>
			</details>
		</nav>
	{/if}

	<div class="prose">
		{@render before?.()}
		{@html page.html}
		{@render after?.()}
	</div>

	<footer>
		{#if page.quotes.length}
			<section>
				<h2>{t('learn.quotes.title')}</h2>
				<ol class="sources">
					{#each page.quotes as quote, i (i)}
						<li id="original-{i + 1}">
							<q lang="en">{quote}</q>
							<a href="#quote-{i + 1}">{t('learn.quotes.back', { count: i + 1 })}</a>
						</li>
					{/each}
				</ol>
			</section>
		{/if}
		{#if page.terms.length}
			<section>
				<h2>{t('learn.terms')}</h2>
				<ul class="terms">
					{#each page.terms as term (term.href)}
						<li><a {...link(term.href)}>{term.title}</a></li>
					{/each}
				</ul>
			</section>
		{/if}
		{#if page.related.length}
			<section>
				<h2>{t('learn.related')}</h2>
				<ul class="next">
					{#each page.related as other (other.href)}
						<li><a {...link(other.href)}>{other.title}</a></li>
					{/each}
				</ul>
			</section>
		{/if}
		<section>
			<h2>{t('learn.sources')}</h2>
			<ol class="sources">
				{#each page.sources as source (source.url)}
					<li>
						<a href={source.url} rel="external">{source.title}</a>{#if source.publisher}, {source.publisher}{/if},
						{t('learn.accessed', { date: day(source.accessed) })}
					</li>
				{/each}
			</ol>
		</section>
	</footer>
</article>
