<!-- apps/site/src/web/lib/components/site/EntryFinder.svelte -->

<!--
A field that finds an abbreviation: js/find.js searches the lists that follow it
on the page, or the file `source` names, and shows the matches here. The words it
shows are given to it as data attributes, so they stay in the catalogue.
Without a script the field is not shown and the lists are complete.
-->

<script>
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{lang?: string, source?: string}} The entries' language, and the file that holds them. */
	let { lang, source } = $props();
	const { t, list } = pageTranslator();
</script>

<svelte:head>
	<script type="module" src={asset('js/find.js')}></script>
</svelte:head>

<search
	class="wrap finder"
	data-none={t('expansion.find.none')}
	data-one={t('expansion.find.one')}
	data-other={t('expansion.find.other')}
	data-first={t('expansion.find.first')}
	data-failed={t('expansion.find.failed')}
	data-source={source}
>
	<label class="search-label" for="find">{t('expansion.find.label')}</label>
	<input class="search-field" id="find" type="search" autocomplete="off" spellcheck="false" />
	<ul>
		{#each list('expansion.find.tries') as attempt (attempt)}
			<li><button type="button">{attempt}</button></li>
		{/each}
	</ul>
	<p role="status"></p>
	<table class="matrix entries" hidden>
		<caption class="spoken">{t('expansion.find.results')}</caption>
		<thead>
			<tr>
				<th scope="col">{t('expansion.family.typed')}</th>
				<th scope="col">{t('expansion.family.written')}</th>
			</tr>
		</thead>
		<tbody {lang}></tbody>
	</table>
</search>

<style>
	@layer page {
		.finder {
			display: none;
			gap: 0.5rem;
			justify-items: center;
			padding-block: 2rem 1.5rem;
		}

		:global([data-script]) .finder {
			display: grid;
		}

		.search-field {
			max-inline-size: 28rem;
		}

		ul {
			display: flex;
			flex-wrap: wrap;
			gap: 0.5rem;
			justify-content: center;
		}

		button {
			background: var(--tint);
			border: 0;
			border-radius: var(--round);
			color: var(--accent);
			cursor: pointer;
			/* « -> » is what one types, not an arrow. */
			font-variant-ligatures: none;
			font-weight: 600;
			min-block-size: var(--target);
			min-inline-size: var(--target);
			padding-inline: 1rem;
		}

		button:hover {
			text-decoration: underline;
		}
	}
</style>
