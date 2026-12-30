<!-- apps/site/src/web/lib/components/site/SearchDialog.svelte -->

<!--
The search over the page being read. js/site.js opens it from the header's
button or its shortcut, and loads js/search.js only then. It fills a phone's screen; a
click outside, Escape or its button closes it, and the browser gives the focus back.
-->

<script>
	import Finder from '#lib/components/site/Finder.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	const { t } = pageTranslator();
</script>

<dialog class="search-dialog" aria-labelledby="search-title" closedby="any">
	<h2 id="search-title">{t('search.heading')}</h2>
	<button
		class="search-close"
		type="button"
		aria-label={t('search.close')}
		title={t('search.close')}
	>
		<svg viewBox="0 0 24 24" width="24" height="24" aria-hidden="true">
			<path
				d="m6 6 12 12M18 6 6 18"
				fill="none"
				stroke="currentColor"
				stroke-width="2"
				stroke-linecap="round"
			/>
		</svg>
	</button>
	<Finder />
</dialog>
