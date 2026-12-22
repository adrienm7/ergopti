<!-- apps/site/src/web/routes/(site)/+page.svelte -->

<script>
	import { resolve } from '$app/paths';
	import sample from '../../content/samples/draw-layout.txt?raw';
	import Board from '#lib/components/site/Board.svelte';
	import Keys from '#lib/components/site/Keys.svelte';
	import Ranking from '#lib/components/site/Ranking.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number } = translator();
	const percent = (value) => number(value, { minimumFractionDigits: 2 });
	const TOOLS = [
		{ id: 'layout', route: ROUTES.layout },
		{ id: 'app', route: ROUTES.app },
		{ id: 'lab', route: ROUTES.lab },
		{ id: 'trainer', route: ROUTES.trainer }
	];
</script>

<svelte:head>{@html data.head}</svelte:head>

<div class="hero wrap">
	<h1>{t('home.hero.title')}</h1>
	<p class="lead">{t('home.hero.lead')}</p>
	<div class="actions">
		<a class="button" href="{resolve(ROUTES.app)}#download">{t('home.hero.download')}</a>
		<a class="more" href={resolve(ROUTES.layout)}>{t('home.hero.layout')}</a>
	</div>
	<div class="stage">
		<Board
			svg={data.svg}
			label={t('home.hero.board')}
			caption={t('home.hero.caption', { version: data.version })}
		/>
	</div>
</div>

<section class="band alt">
	<div class="wrap">
		<div class="intro">
			<h2>{t('home.tools.title')}</h2>
			<p class="lead">{t('home.tools.lead')}</p>
		</div>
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
	</div>
</section>

<section class="band">
	<div class="wrap">
		<div class="intro">
			<h2>{t('home.measure.title')}</h2>
			<p class="lead">{t('home.measure.lead')}</p>
		</div>
		<div class="charts">
			<Ranking
				title={t('home.measure.french')}
				note={t('home.measure.corpus')}
				rows={data.french}
			/>
			<Ranking
				title={t('home.measure.english')}
				note={t('home.measure.corpus')}
				rows={data.english}
			/>
		</div>
		{#if data.sfb}
			<div class="honest">
				<h3>{t('home.measure.honest_title')}</h3>
				<p>
					{t('home.measure.honest', {
						...data.sfb,
						ours: percent(data.sfb.ours),
						theirs: percent(data.sfb.theirs)
					})}
				</p>
				<a class="more" href={resolve(ROUTES.scoring)}>{t('home.measure.link')}</a>
			</div>
		{/if}
	</div>
</section>

<section class="band night">
	<div class="wrap">
		<div class="intro"><h2>{t('home.facts.title')}</h2></div>
		<ul class="facts">
			{#each Object.entries(data.facts) as [id, value] (id)}
				<li><strong>{number(value)}</strong> {t(`home.facts.${id}`)}</li>
			{/each}
		</ul>
	</div>
</section>

<section class="band">
	<div class="wrap split">
		<div>
			<h2>{t('home.learn.title')}</h2>
			<p class="lead">{t('home.learn.lead')}</p>
			<a class="more" href={resolve(ROUTES.learn)}>{t('home.learn.link')}</a>
		</div>
		<ul class="articles">
			{#each data.articles as article (article.href)}
				<li>
					<h3><a href={resolve(article.href)}>{article.title}</a></h3>
					<p>{article.summary}</p>
				</li>
			{/each}
		</ul>
	</div>
</section>

<section class="band alt">
	<div class="wrap split code">
		<div>
			<h2>{t('home.developers.title')}</h2>
			<p class="lead">{t('home.developers.lead', { count: data.packages })}</p>
			<p class="small">{t('home.developers.pending')}</p>
			<a class="more" href={resolve(ROUTES.developers)}>{t('home.developers.link')}</a>
		</div>
		<figure class="night">
			<figcaption>{t('home.developers.code_title')}</figcaption>
			<pre><code>{sample}</code></pre>
		</figure>
	</div>
</section>

<style>
	@layer page {
		.hero {
			padding-block: clamp(3rem, 2rem + 4vw, 5.5rem) var(--band);
			text-align: center;
		}

		.hero h1 {
			font-size: var(--title-hero);
			letter-spacing: -0.035em;
			line-height: 1;
		}

		.hero .lead {
			margin: 1.5rem auto 2rem;
			max-inline-size: 38rem;
		}

		.stage {
			margin-block-start: clamp(2.5rem, 2rem + 3vw, 4rem);
		}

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

		.charts {
			display: grid;
			gap: 3rem 4rem;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.honest {
			border-inline-start: 0.1875rem solid var(--accent);
			margin-block-start: var(--gap-large);
			max-inline-size: 44rem;
			padding-inline-start: 1.5rem;
		}

		.honest p {
			color: var(--muted);
			margin-block-start: 0.5rem;
		}

		.facts {
			display: grid;
			gap: 2rem;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 13rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.facts li {
			color: var(--muted);
			text-align: center;
		}

		.facts strong {
			color: var(--ink);
			display: block;
			font-family: var(--display);
			font-size: var(--title);
			letter-spacing: -0.03em;
			line-height: 1.1;
		}

		.split {
			display: grid;
			gap: var(--gap-large);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
		}

		.split h2 {
			font-size: var(--title);
		}

		.split .lead {
			margin-block: 1rem;
		}

		.small {
			color: var(--muted);
			font-size: var(--text-small);
		}

		.articles li {
			border-block-start: var(--hairline) solid var(--line);
			padding-block: 1.5rem;
		}

		.articles h3 {
			font-size: var(--title-small);
		}

		.articles a {
			color: var(--ink);
		}

		.articles a:hover {
			color: var(--accent);
		}

		.articles p {
			color: var(--muted);
			margin-block-start: 0.5rem;
		}

		.code {
			align-items: center;
		}

		.code figure {
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius);
			overflow: hidden;
		}

		.code figcaption {
			border-block-end: var(--hairline) solid var(--line);
			color: var(--muted);
			font-size: var(--text-small);
			padding: 0.75rem 1.5rem;
		}

		.code pre {
			line-height: 1.7;
			overflow-wrap: anywhere;
			padding: 1.5rem;
			white-space: pre-wrap;
		}
	}
</style>
