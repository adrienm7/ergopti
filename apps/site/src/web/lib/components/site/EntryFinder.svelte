<!-- apps/site/src/web/lib/components/site/EntryFinder.svelte -->

<!--
A field that finds an entry: js/find.js searches the lists that follow it
on the page, or the file `source` names, and shows the matches here. The words it
shows are given to it as data attributes, so they stay in the catalogue.
Without a script the field is not shown and the lists are complete.
-->

<script>
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';

	/**
	 * The entries' language, the file that holds them, the words of the field, the two columns of
	 * the results, and whether the first one holds plain words instead of what is typed.
	 * @type {{lang?: string, source?: string, words?: string, columns?: string[], plain?: boolean}}
	 */
	let {
		lang,
		source,
		words = 'expansion.find',
		columns = ['expansion.family.typed', 'expansion.family.written'],
		plain = false
	} = $props();
	const { t, list } = pageTranslator();
</script>

<svelte:head>
	<script type="module" src={asset('js/find.js')}></script>
</svelte:head>

<search
	class="wrap finder"
	data-none={t(`${words}.none`)}
	data-one={t(`${words}.one`)}
	data-other={t(`${words}.other`)}
	data-first={t(`${words}.first`)}
	data-failed={t(`${words}.failed`)}
	data-source={source}
	data-plain={plain || undefined}
>
	<label class="search-label" for="find">{t(`${words}.label`)}</label>
	<input class="search-field" id="find" type="search" autocomplete="off" spellcheck="false" />
	<ul>
		{#each list(`${words}.tries`) as attempt (attempt)}
			<li><button type="button">{attempt}</button></li>
		{/each}
	</ul>
	<p role="status"></p>
	<table class="matrix entries" hidden>
		<caption class="spoken">{t(`${words}.results`)}</caption>
		<thead>
			<tr>
				{#each columns as column (column)}<th scope="col">{t(column)}</th>{/each}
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
			max-inline-size: 100%;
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
			/* In the largest text, a long word breaks instead of leaving the window. */
			overflow-wrap: anywhere;
			padding-inline: 1rem;
		}

		button:hover {
			text-decoration: underline;
		}
	}
</style>
