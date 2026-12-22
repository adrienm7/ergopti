<!-- apps/site/src/web/lib/components/site/EntryFinder.svelte -->

<!--
A field over the lists of a page: js/find.js searches the rows of the tables
that follow and shows the matches here, in place of the lists. The words it
shows are given to it as data attributes, so they stay in the catalogue.
Without a script the field is not shown and the lists are complete.
-->

<script>
	import { translator } from '#lib/i18n/index.js';

	/** @type {{lang: string}} The language of the entries. */
	let { lang } = $props();
	const { t } = translator();
</script>

<search
	class="wrap finder"
	data-none={t('expansion.find.none')}
	data-one={t('expansion.find.one')}
	data-other={t('expansion.find.other')}
	data-first={t('expansion.find.first')}
>
	<label class="search-label" for="find">{t('expansion.find.label')}</label>
	<input class="search-field" id="find" type="search" autocomplete="off" spellcheck="false" />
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
			padding-block-end: 1.5rem;
		}

		:global([data-script]) .finder {
			display: block;
		}

		.search-field {
			margin-block: 0.5rem;
			max-inline-size: 28rem;
		}
	}
</style>
