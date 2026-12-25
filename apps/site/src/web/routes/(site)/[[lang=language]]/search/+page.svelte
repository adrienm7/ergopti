<!-- apps/site/src/web/routes/(site)/[[lang=language]]/search/+page.svelte -->

<!--
The search. js/search.js fills the page from the Pagefind index the
build writes. The words it shows are given to it as data attributes, so they stay in the catalogue. Without a
script, the page says so and leads to the lists.
-->

<script>
	import { asset } from '$app/paths';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
</script>

<svelte:head>
	{@html data.head}
	<script type="module" src={asset('js/search.js')}></script>
</svelte:head>

<PageTitle title={t('search.heading')} />

<search
	class="wrap finder"
	data-pagefind-ignore="all"
	data-index={asset('pagefind/pagefind.js')}
	data-none={t('search.none')}
	data-one={t('search.one')}
	data-other={t('search.other')}
	data-failed={t('search.failed')}
>
	<form method="get">
		<label class="search-label" for="query">{t('search.label')}</label>
		<input
			class="search-field"
			id="query"
			name="q"
			type="search"
			autocomplete="off"
			spellcheck="false"
		/>
		<button class="button" type="submit">{t('search.submit')}</button>
		<label class="scope"><input name="in" type="checkbox" value="docs" /> {t('search.docs')}</label>
	</form>
	<p role="status"></p>
	<ol></ol>
	<button class="button" type="button" hidden>{t('search.more')}</button>
	<noscript>
		<p>{t('search.noscript')}</p>
	</noscript>
	<ul>
		<li><a {...link(ROUTES.learn)}>{t('nav.learn')}</a></li>
		<li><a {...link(ROUTES.glossary)}>{t('learn.glossary')}</a></li>
		<li><a {...link(ROUTES.developers)}>{t('nav.developers')}</a></li>
		<li><a {...link(ROUTES.docs)}>{t('nav.docs')}</a></li>
	</ul>
</search>

<style>
	@layer page {
		.finder {
			display: grid;
			gap: 1.25rem;
			/* A bounded column: large text wraps in it instead of widening the page. */
			grid-template-columns: minmax(0, 48rem);
			justify-content: center;
			justify-items: start;
			overflow-wrap: anywhere;
			padding-block-end: var(--band);
		}

		form {
			align-items: end;
			display: grid;
			gap: 0.5rem 0.75rem;
			grid-template-columns: minmax(0, 1fr) auto;
			inline-size: min(100%, 42rem);
		}

		label {
			grid-column: 1 / -1;
		}

		.scope {
			align-items: center;
			display: flex;
			gap: 0.625rem;
			min-block-size: var(--target);
		}

		.scope input {
			accent-color: var(--accent);
			block-size: 1.25rem;
			inline-size: 1.25rem;
		}

		ol {
			inline-size: min(100%, 48rem);
		}

		/* The script writes these: they are in no template. */
		ol :global(li) {
			border-block-start: var(--hairline) solid var(--line);
			padding-block: 1.125rem;
		}

		ol :global(a) {
			font-size: 1.1875rem;
			font-weight: 600;
		}

		ol :global(p) {
			color: var(--muted);
			margin-block-start: 0.25rem;
		}

		ol :global(mark) {
			background: var(--tint);
			color: var(--accent);
			font-weight: 600;
		}

		ul {
			display: flex;
			flex-wrap: wrap;
			gap: 0 1.5rem;
		}

		ul a {
			align-items: center;
			display: flex;
			min-block-size: var(--target);
		}
	}
</style>
