<!-- apps/site/src/web/lib/components/site/LiveBoard.svelte -->

<!--
The keyboard package at work on its own page: a still drawing, then the live
board its readers would mount, with the package's own look and selectors.
-->

<script>
	import { asset, resolve } from '$app/paths';
	import Drawing from '#lib/components/site/Drawing.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{svg: string}} The drawing shown until the live board is there. */
	let { svg } = $props();
	const { t } = pageTranslator();
</script>

<svelte:head>
	<script type="module" src={asset('js/keyviz.js')}></script>
</svelte:head>

<section class="live-board" aria-labelledby="live-board">
	<h2 id="live-board">{t('developers.keyviz.title')}</h2>
	<p>{t('developers.keyviz.lead')}</p>
	<div
		class="place"
		data-live-board="{resolve('/')}js/keyviz/index.js"
		data-layout={t('developers.keyviz.layout')}
	>
		<Drawing {svg} label={t('developers.keyviz.drawing')} />
	</div>
	<p>{t('developers.keyviz.other')}</p>
</section>

<style>
	@layer page {
		.live-board {
			display: grid;
			gap: 1rem;
			min-inline-size: 0;
		}

		h2 {
			font-size: 1.75rem;
		}

		p {
			max-inline-size: 38rem;
		}

		/* Holds the live board's height, so that its arrival moves nothing below. */
		.place {
			min-block-size: 34rem;
			min-inline-size: 0;
		}

		/* The still drawing shows whole, as wide as the page. */
		.place > :global(.keyviz-root > .keyviz) {
			min-inline-size: 0;
		}
	}
</style>
