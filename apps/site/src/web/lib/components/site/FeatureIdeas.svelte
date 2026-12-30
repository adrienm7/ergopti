<!-- apps/site/src/web/lib/components/site/FeatureIdeas.svelte -->

<!-- Some features of the app side by side, in the words of the feature pages: a name and a sentence, or all that is said. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{features: {id: string, name: string, summary: string, details?: string|null, example?: string|null, on?: boolean|null}[], full?: boolean, cards?: boolean, after?: Function}} */
	let { features, full = false, cards = false, after } = $props();
	const { t } = pageTranslator();
</script>

<ul class={['features', 'pairs', { cards }]}>
	{#each features as { id, name, summary, details, example, on } (id)}
		<li class={{ card: cards }}>
			<h3>{name}</h3>
			<p>{summary}{full && details ? ` ${details}` : ''}</p>
			{#if full && example}<p>{t('features.system.example')} {example}</p>{/if}
			{#if full && on === false}<p>{t('features.system.starts_off')}</p>{/if}
			{@render after?.(id)}
		</li>
	{/each}
</ul>
