<!-- apps/site/src/web/lib/components/site/AppFeatures.svelte -->

<!-- Some features of the app in cards, with a way to the page of those that have one. -->

<script>
	import FeatureIdeas from '#lib/components/site/FeatureIdeas.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	/** @type {{features: {id: string, name: string, summary: string}[]}} */
	let { features } = $props();
	const { t, link } = pageTranslator();
	/** The features that have a page of their own. */
	const PAGES = {
		'french-corrections': { route: ROUTES.expansion, words: 'autocorrect' },
		'ai-suggestions': { route: ROUTES.ai, words: 'ai' },
		'touchpad-gestures': { route: ROUTES.actions, words: 'gestures' },
		'typing-statistics': { route: ROUTES.statistics, words: 'metrics' }
	};
</script>

<FeatureIdeas {features} cards>
	{#snippet after(id)}
		{#if PAGES[id]}
			<a class="more" {...link(PAGES[id].route)}>{t(`app.features.${PAGES[id].words}.link`)}</a>
		{/if}
	{/snippet}
</FeatureIdeas>
