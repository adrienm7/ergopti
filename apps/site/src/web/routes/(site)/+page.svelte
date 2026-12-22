<!-- apps/site/src/web/routes/(site)/+page.svelte -->

<script>
	import { resolve } from '$app/paths';
	import Board from '#lib/components/site/Board.svelte';
	import Community from '#lib/components/site/Community.svelte';
	import EntryFinder from '#lib/components/site/EntryFinder.svelte';
	import Keys from '#lib/components/site/Keys.svelte';
	import Ranking from '#lib/components/site/Ranking.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number, list } = translator();
	const TOOLS = [
		{ id: 'layout', route: ROUTES.layout },
		{ id: 'app', route: ROUTES.app },
		{ id: 'lab', route: ROUTES.lab },
		{ id: 'trainer', route: ROUTES.trainer }
	];
	const LIMITS = ['phone', 'cloud', 'signature', 'packages'];
	const percent = (value) => number(value, { minimumFractionDigits: 2 });
</script>

<svelte:head>{@html data.head}</svelte:head>

<div class="hero wrap">
	<h1>{t('home.hero.title')}</h1>
	<p class="lead">{t('home.hero.lead')}</p>
	<div class="actions">
		<a class="button" href="{resolve(ROUTES.app)}#download">{t('home.hero.download')}</a>
		<a class="more" href={resolve(ROUTES.layout)}>{t('home.hero.layout')}</a>
	</div>
	<ul class="promises">
		{#each list('app.privacy.none') as promise (promise)}<li>{promise}</li>{/each}
	</ul>
	<Board
		stage
		svg={data.svg}
		label={t('home.hero.board')}
		caption={t('home.hero.caption', { version: data.version })}
	/>
</div>

<Section
	tone="alt"
	kicker={t('home.tools.kicker')}
	title={t('home.tools.title')}
	lead={t('home.tools.lead')}
>
	<ul class="tools">
		{#each TOOLS as { id, route } (id)}
			<li class="card">
				<div class="sketch" aria-hidden="true">
					{#if id === 'layout'}
						<Keys keys={data.homeRow} />
					{:else if id === 'app'}
						<Keys keys={data.expansion.keys} /><samp class="typed">{data.expansion.output}</samp>
					{:else if id === 'lab'}
						<span class="columns">
							{#each data.french as row (row.id)}<span
									class:ours={row.ours}
									style="--share: {row.share}%"
								></span>{/each}
						</span>
					{:else}
						<span class="typed"
							><span class="done">{t('home.hero.title').slice(0, 13)}</span><span class="next"
								>{t('home.hero.title').slice(13, 14)}</span
							>{t('home.hero.title').slice(14)}</span
						>
					{/if}
				</div>
				<p class="kind">{t(`home.tools.${id}.kind`)}</p>
				<h3>{t(`products.${id}`)}</h3>
				<p>{t(`home.tools.${id}.text`)}</p>
				<a class="more" href={resolve(route)}>{t(`home.tools.${id}.link`)}</a>
			</li>
		{/each}
	</ul>
</Section>

<Section
	kicker={t('home.expansion.kicker')}
	title={t('home.expansion.title')}
	lead={t('home.expansion.lead')}
>
	<EntryFinder source="{resolve(ROUTES.expansion)}/entries.json" />
	<p class="next-page">
		<a class="more" href={resolve(ROUTES.expansion)}
			>{t('home.expansion.link', { count: data.entries })}</a
		>
	</p>
</Section>

<Section
	tone="alt"
	kicker={t('home.measure.kicker')}
	title={t('home.measure.title')}
	lead={t('home.measure.lead')}
>
	<article class="chart">
		<Ranking title={t('home.measure.french')} note={t('home.measure.corpus')} rows={data.french} />
		{#if data.sfb}
			<p class="honest">
				{t('home.measure.honest', {
					...data.sfb,
					ours: percent(data.sfb.ours),
					theirs: percent(data.sfb.theirs)
				})}
			</p>
		{/if}
		<p class="actions">
			<a class="more" href={resolve(ROUTES.compare)}>{t('home.measure.all')}</a>
			<a class="more" href={resolve(ROUTES.scoring)}>{t('home.measure.link')}</a>
		</p>
	</article>
</Section>

<Section
	tone="night"
	kicker={t('home.figures.kicker')}
	title={t('home.figures.title')}
	lead={t('home.figures.lead')}
>
	<ul class="figures">
		{#each Object.entries(data.counts) as [id, value] (id)}
			<li class="card"><strong>{number(value)}</strong> {t(`home.figures.${id}`)}</li>
		{/each}
		{#each data.figures as { id, value, unit, conditions } (id)}
			<li class="card">
				<strong>{number(value)} {unit}</strong>
				{t(`home.figures.${id}`)} <small>{conditions}</small>
			</li>
		{/each}
	</ul>
</Section>

<Section kicker={t('home.limits.kicker')} title={t('home.limits.title')}>
	<ul class="features pairs">
		{#each LIMITS as id (id)}
			<li>
				<h3>{t(`home.limits.items.${id}.title`)}</h3>
				<p>{t(`home.limits.items.${id}.text`)}</p>
			</li>
		{/each}
	</ul>
</Section>

<Section
	tone="alt"
	kicker={t('home.learn.kicker')}
	title={t('home.learn.title')}
	lead={t('home.learn.lead')}
>
	<ul class="articles">
		{#each data.articles as article (article.href)}
			<li><a class="more" href={resolve(article.href)}>{article.title}</a></li>
		{/each}
		<li><a class="more" href={resolve(ROUTES.learn)}>{t('home.learn.link')}</a></li>
	</ul>
</Section>

<Community />

<style>
	@layer page {
		.tools {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 26rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.tools li {
			align-items: start;
			display: flex;
			flex-direction: column;
		}

		.sketch {
			align-items: center;
			block-size: 5.5rem;
			display: flex;
			flex-wrap: wrap;
			gap: 0.5rem 1rem;
			inline-size: 100%;
			margin-block-end: 1.25rem;
		}

		.typed {
			font-family: inherit;
			font-size: 1.1875rem;
			font-weight: 600;
		}

		.done {
			color: var(--accent);
		}

		.next {
			border-inline-start: 0.125rem solid var(--accent);
		}

		.columns {
			align-items: end;
			block-size: 100%;
			display: flex;
			gap: 0.375rem;
			inline-size: 100%;
			max-inline-size: 13rem;
		}

		.columns span {
			background: var(--edge);
			block-size: var(--share);
			border-radius: 0.25rem 0.25rem 0 0;
			flex: 1;
			transform-origin: bottom;
		}

		.columns .ours {
			background: var(--accent);
		}

		.kind {
			font-size: var(--text-small);
			font-weight: 600;
		}

		.tools h3 {
			font-size: 1.875rem;
			margin-block: 0.25rem 0.625rem;
		}

		.tools .more {
			margin-block-start: auto;
			padding-block-start: 0.75rem;
		}

		.promises {
			color: var(--muted);
			display: flex;
			flex-wrap: wrap;
			font-size: var(--text-small);
			gap: 0.25rem 1.5rem;
			justify-content: center;
			margin-block: 2rem;
		}

		.next-page {
			text-align: center;
		}

		.chart {
			margin: var(--gap-large) auto 0;
			max-inline-size: 36rem;
		}

		.honest {
			color: var(--muted);
			margin-block: 2rem 1rem;
		}

		.figures {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 15rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.figures li {
			color: var(--muted);
			text-align: center;
		}

		.figures strong {
			color: var(--ink);
			display: block;
			font-family: var(--display);
			font-size: var(--title);
			letter-spacing: -0.03em;
			line-height: 1.1;
		}

		.figures small {
			display: block;
			font-size: var(--text-small);
		}

		.articles {
			display: grid;
			justify-items: center;
			margin-block-start: 2rem;
			text-align: center;
		}
	}
</style>
