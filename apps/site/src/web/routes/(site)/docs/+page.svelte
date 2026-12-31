<!-- apps/site/src/web/routes/(site)/docs/+page.svelte -->

<!--
The contributors' documentation: a search, the recipes, the apps and the
packages. The search is a plain form to the search page, so it needs no script here.
-->

<script>
	import { resolve } from '$app/paths';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { REPOSITORY, ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
	/** The groups whose title says enough. */
	const WITHOUT_LEAD = ['apps'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle kicker={t('nav.docs')} title={t('docs.heading')} lead={t('docs.lead')} />

<search class="wrap" data-pagefind-ignore="all">
	<form method="get" action={resolve(ROUTES.search)}>
		<label class="search-label" for="docs-query">{t('docs.search.label')}</label>
		<input class="search-field" id="docs-query" name="q" type="search" autocomplete="off" />
		<input name="in" type="hidden" value="docs" />
		<button class="button" type="submit">{t('docs.search.submit')}</button>
	</form>
	<p><a class="more" href="{REPOSITORY}/blob/dev/CONTRIBUTING.md">{t('docs.start')}</a></p>
</search>

{#each data.groups as { id, entries }, i (id)}
	<Section
		tone={i % 2 ? '' : 'alt'}
		kicker={t(`docs.${id}.kicker`)}
		title={t(`docs.${id}.title`)}
		lead={WITHOUT_LEAD.includes(id) ? undefined : t(`docs.${id}.lead`)}
	>
		<ul>
			{#each entries as { title, route, text } (route)}
				<li class="card">
					<h3><a class="title-link" {...link(route)}>{title}</a></h3>
					<p>{text}</p>
				</li>
			{/each}
		</ul>
	</Section>
{/each}

<style>
	@layer page {
		search {
			display: grid;
			gap: 1.25rem;
			justify-content: center;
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

		ul {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 20rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		/* Four cards make two rows of two, never three and one alone. */
		ul:has(> :nth-child(4):last-child) {
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 26rem), 1fr));
		}

		/* Nor seven or ten: rows of four where four fit, else of two. The product is far beyond
		   either bound, so a card asks for the first one or the second, never between. */
		ul:has(> :is(:nth-child(7), :nth-child(10)):last-child) {
			--four: calc(4 * 15rem + 3 * var(--gap));
			--least: clamp(15rem, (var(--four) - 100%) * 999, 26rem);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, var(--least)), 1fr));
		}

		li {
			display: grid;
			gap: 0.625rem;
			position: relative;
		}

		h3 {
			font-size: 1.125rem;
			overflow-wrap: anywhere;
		}
	}
</style>
