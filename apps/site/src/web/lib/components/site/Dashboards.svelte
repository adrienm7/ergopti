<!-- apps/site/src/web/lib/components/site/Dashboards.svelte -->

<!--
The app's two windows of statistics, the real ones, on example data. They weigh far
more than a page: js/dashboards.js opens the one the visitor asks for.
-->

<script>
	import { asset, resolve } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';

	const { t } = pageTranslator();
	const WINDOWS = ['typing', 'apps'];
	const words = JSON.stringify(
		Object.fromEntries(
			['loading', 'opened', 'failed'].map((id) => [id, t(`statistics.live.${id}`)])
		)
	);
</script>

<svelte:head><script type="module" src={asset('js/dashboards.js')}></script></svelte:head>

<figure
	class="dashboards"
	data-dashboards="js/dashboards/index.js"
	data-root={resolve('/')}
	data-words={words}
>
	<ul class="choice">
		{#each WINDOWS as id (id)}
			<li>
				<button class="button" type="button" value={id} aria-pressed="false" hidden
					>{t(`statistics.live.${id}`)}</button
				>
			</li>
		{/each}
	</ul>
	<p role="status"></p>
	<noscript><p>{t('statistics.live.noscript')}</p></noscript>
	<section data-window aria-label={t('statistics.live.name')}></section>
	<figcaption>{t('statistics.live.note')}</figcaption>
</figure>

<style>
	@layer page {
		.dashboards {
			display: grid;
			gap: 1.5rem;
			margin-block-start: var(--gap-large);
		}

		.choice {
			display: flex;
			flex-wrap: wrap;
			gap: 1rem;
			justify-content: center;
		}

		.dashboards :is(p, figcaption) {
			text-align: center;
		}

		.dashboards p:empty,
		[data-window]:empty {
			display: none;
		}

		.dashboards :global(iframe) {
			block-size: min(48rem, 85vh);
			border: var(--hairline) solid var(--edge);
			border-radius: var(--radius);
			display: block;
			inline-size: 100%;
		}
	}
</style>
