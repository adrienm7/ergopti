<!-- apps/site/src/web/routes/(site)/playground/+page.svelte -->

<script>
	import { asset, resolve } from '$app/paths';
	import Board from '#lib/components/site/Board.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';
	import products from '#manifest/products.json' with { type: 'json' };

	let { data } = $props();
	const { t, list } = translator();
	const TRIES = ['expand', 'double', 'capslock', 'undo'];
	/** The layout the live part starts with, which has the ★ key. */
	const LAYOUT = `${products.products.layout.current.slug}_plus`;
</script>

<svelte:head>
	{@html data.head}
	<script type="module" src={asset('js/playground.js')}></script>
</svelte:head>

<PageTitle title={t('playground.heading')} lead={t('playground.lead')} />

<section class="wrap" aria-labelledby="playground-board">
	<h2 id="playground-board" class="spoken">{t('playground.board')}</h2>
	<Board
		svg={data.board}
		label={t('playground.board')}
		caption={t('playground.caption')}
		tappable
	/>
	<section
		class="live"
		aria-label={t('playground.name')}
		data-playground="{resolve('/')}js/playground/index.js"
		data-layout={LAYOUT}
		data-words={data.words}
	>
		<button class="button" type="button" hidden>{t('playground.start')}</button>
		<p role="status"></p>
		<noscript><p>{t('playground.noscript')}</p></noscript>
	</section>
</section>

<section class="band wrap">
	<h2>{t('playground.try.title')}</h2>
	<ul class="features">
		{#each TRIES as id (id)}
			<li>
				<h3>{t(`playground.try.${id}.title`)}</h3>
				<p>{t(`playground.try.${id}.text`)}</p>
			</li>
		{/each}
	</ul>
</section>

<section class="band wrap">
	<h2>{t('playground.limits.title')}</h2>
	<ul class="limits">
		{#each list('playground.limits.items') as item (item)}<li>{item}</li>{/each}
	</ul>
	<a class="more" href={resolve(ROUTES.app)}>{t('playground.limits.link')}</a>
</section>

<style>
	@layer page {
		h2 {
			font-size: var(--title);
		}

		/* Holds the height of the live part, so that starting it moves nothing below. */
		.live {
			align-content: start;
			display: grid;
			gap: 1rem;
			justify-items: center;
			margin-block: 2rem var(--band);
			min-block-size: 25rem;
		}

		@media (max-width: 47.99rem) {
			.live {
				min-block-size: 34rem;
			}
		}

		.live :global(.controls) {
			align-items: center;
			display: flex;
			flex-wrap: wrap;
			gap: 0.5rem 1.5rem;
			justify-content: center;
		}

		.live :global(.controls label) {
			align-items: center;
			display: inline-flex;
			gap: 0.5rem;
			min-block-size: var(--target);
		}

		.live :global(select),
		.live :global(textarea),
		.live :global(.figures button) {
			background: var(--raised);
			border: var(--hairline) solid var(--edge);
			border-radius: var(--radius-small);
			color: var(--ink);
			font: inherit;
			min-block-size: var(--target);
			padding: 0.5rem 0.75rem;
		}

		.live :global(input) {
			accent-color: var(--accent);
			block-size: 1.25rem;
			inline-size: 1.25rem;
		}

		.live :global(.field) {
			display: grid;
			font-weight: 600;
			gap: 0.5rem;
			inline-size: min(100%, 44rem);
		}

		.live :global(textarea) {
			font-size: 1.25rem;
			font-weight: 400;
			inline-size: 100%;
			resize: vertical;
		}

		.live :global(p) {
			color: var(--muted);
			max-inline-size: 38rem;
			text-align: center;
		}

		.live :global(.figures button) {
			cursor: pointer;
			margin-inline-start: 1rem;
		}

		.limits {
			display: grid;
			gap: 0.75rem;
			list-style: disc;
			margin-block: 1.5rem;
			max-inline-size: 38rem;
			padding-inline-start: 1.25rem;
		}
	}
</style>
