<!-- apps/site/src/web/lib/components/site/HomeRows.svelte -->

<!-- The keys under the resting fingers of several layouts, hand by hand, and what is typed there. -->

<script>
	import Keys from './Keys.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{rows: {name: string, keys: string[], value: string}[]}} */
	let { rows } = $props();
	const { t } = pageTranslator();
	const HAND = 4;
</script>

<figure class="column">
	<figcaption><h3>{t('layout.rest.title')}</h3></figcaption>
	<ul>
		{#each rows as { name, keys, value } (name)}
			<li>
				<h4>{name}</h4>
				<p class="row"><Keys keys={keys.slice(0, HAND)} /> <Keys keys={keys.slice(HAND)} /></p>
				<p>{t('layout.rest.share', { value })}</p>
			</li>
		{/each}
	</ul>
	<p class="note">{t('layout.rest.note')}</p>
</figure>

<style>
	@layer components {
		figure {
			margin-block-start: var(--gap-large);
			text-align: center;
		}

		ul {
			display: grid;
			gap: 2rem;
			margin-block-start: 1.5rem;
		}

		.row {
			display: flex;
			gap: clamp(1rem, 6vw, 3rem);
			justify-content: center;
			margin-block: 0.75rem 0.5rem;
		}
	}
</style>
