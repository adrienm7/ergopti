<!-- apps/site/src/web/lib/components/site/Ideas.svelte -->

<!-- Short ideas side by side: each a title and a sentence of the catalogue, in cards where asked. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{path: string, ids: readonly string[], values?: object, cards?: boolean, pairs?: boolean, before?: Function, after?: Function}} */
	let { path, ids, values, cards = false, pairs = false, before, after } = $props();
	const { t } = pageTranslator();
</script>

<ul class={['features', { cards, pairs }]}>
	{#each ids as id (id)}
		<li class={{ card: cards }}>
			{@render before?.(id)}
			<h3>{t(`${path}.${id}.title`)}</h3>
			<p>{t(`${path}.${id}.text`, values)}</p>
			{@render after?.(id)}
		</li>
	{/each}
</ul>
