<!-- apps/site/src/web/routes/(site)/[[lang=language]]/+page.svelte -->

<script>
	import { resolve } from '$app/paths';
	import AppFeatures from '#lib/components/site/AppFeatures.svelte';
	import Board from '#lib/components/site/Board.svelte';
	import Community from '#lib/components/site/Community.svelte';
	import EntryFinder from '#lib/components/site/EntryFinder.svelte';
	import Expansions from '#lib/components/site/Expansions.svelte';
	import FeatureIdeas from '#lib/components/site/FeatureIdeas.svelte';
	import Figures from '#lib/components/site/Figures.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import MainDownload from '#lib/components/site/MainDownload.svelte';
	import PhonePictures from '#lib/components/site/PhonePictures.svelte';
	import Pledge from '#lib/components/site/Pledge.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import TapHold from '#lib/components/site/TapHold.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { LEGAL_PUBLISHED, REPOSITORY, ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number, link } = pageTranslator();
	const TOOLS = [
		{ id: 'lab', route: ROUTES.lab },
		{ id: 'trainer', route: ROUTES.trainer }
	];
	const LIMITS = ['phone', 'cloud', 'signature', 'packages'];
	const pictures = (...scenes) => scenes.map((scene) => data.pictures[scene]);
	/** The trainer's sketch: a sentence, typed as far as this letter. */
	const SENTENCE = t('home.hero.title');
	const TYPED = 10;
	/** The title around its word that leans under the stars, as on the shared picture. */
	const MAGIC = t('home.hero.magic');
	const [BEFORE, AFTER] = SENTENCE.split(MAGIC);
	/** A star of four points around its middle, and each one's place and size. */
	const STAR = 'M0-12l2.7 9.3L12 0 2.7 2.7 0 12l-2.7-9.3L-12 0l9.3-2.7z';
	const STARS = [
		[40, 22, 1.2],
		[13, 27, 0.6],
		[21, 9, 0.45]
	];
</script>

<svelte:head>{@html data.head}</svelte:head>

<div class="hero wrap">
	<h1>
		{BEFORE}<em
			>{MAGIC}<svg viewBox="0 0 60 40" aria-hidden="true"
				>{#each STARS as [x, y, size] (x)}<path
						d={STAR}
						transform="translate({x} {y}) scale({size})"
					/>{/each}</svg
			></em
		>{AFTER}
	</h1>
	<p class="lead">{t('home.hero.lead')}</p>
	<div class="actions">
		<MainDownload {...data.main} />
		<a class="more" {...link(ROUTES.app)}>{t('home.hero.app')}</a>
	</div>
	<ul class="shows">
		<li><Expansions entries={data.expansions} /></li>
		<li><PhonePictures pictures={pictures('common')} /></li>
	</ul>
	<Pledge
		text={t('pledge.home')}
		code={REPOSITORY}
		proofs={[
			{ route: `${ROUTES.app}#privacy`, label: t('pledge.online') },
			...(LEGAL_PUBLISHED ? [{ route: ROUTES.privacy, label: t('pledge.policy') }] : [])
		]}
	/>
</div>

<Section
	id="computer"
	tone="alt"
	kicker={t('home.computer.kicker')}
	title={t('home.computer.title')}
	lead={t('home.computer.lead')}
>
	<AppFeatures features={data.computer} />
	<p class="next-page"><a class="more" {...link(ROUTES.features)}>{t('home.computer.link')}</a></p>
</Section>

<Section
	kicker={t('home.expansion.kicker')}
	title={t('home.expansion.title')}
	lead={t('home.expansion.lead')}
>
	<EntryFinder source="{resolve(ROUTES.expansion)}/entries.json" />
	<p class="next-page">
		<a class="more" {...link(ROUTES.expansion)}
			>{t('home.expansion.link', { count: data.entries })}</a
		>
	</p>
</Section>

<Section
	tone="alt"
	kicker={t('app.taphold.kicker')}
	title={t('app.taphold.title')}
	lead={t('app.taphold.lead', { ms: data.threshold })}
>
	<TapHold threshold={data.threshold} />
	<p class="next-page"><a class="more" {...link(ROUTES.keys)}>{t('app.taphold.link')}</a></p>
</Section>

<Section
	id="phone"
	kicker={t('home.phone.kicker')}
	title={t('home.phone.title')}
	lead={t('home.phone.lead', { stage: data.main.stage })}
>
	<PhonePictures pictures={pictures('accents', 'drawn')} />
	<FeatureIdeas features={data.phone} />
	<p class="next-page"><a class="more" {...link(ROUTES.phone)}>{t('phone.link')}</a></p>
</Section>

<Section
	tone="night"
	kicker={t('home.figures.kicker')}
	title={t('home.figures.title')}
	lead={t('home.figures.lead')}
>
	<Figures
		items={[
			...Object.entries(data.counts).map(([id, value]) => ({
				value: number(value),
				text: t(`home.figures.${id}`)
			})),
			...data.figures.map(({ id, value, unit, conditions }) => ({
				value: `${number(value)} ${unit}`,
				text: t(`home.figures.${id}`),
				note: conditions
			}))
		]}
	/>
</Section>

<Section
	id="layout"
	kicker={t('home.layout.kicker')}
	title={t('home.layout.title')}
	lead={t('home.layout.lead')}
>
	<Board
		svg={data.svg}
		pressed={data.pressed}
		label={t('home.layout.board')}
		caption={t('home.layout.caption', { version: data.version })}
	/>
	<p class="actions">
		<a class="more" {...link(ROUTES.layout)}>{t('home.layout.link')}</a>
		<a class="more" {...link(ROUTES.compare)}>{t('home.layout.compare')}</a>
	</p>
</Section>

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
					{#if id === 'lab'}
						<span class="columns">
							{#each data.french as row (row.id)}<span
									class:ours={row.ours}
									style="--share: {row.share}%"
								></span>{/each}
						</span>
					{:else}
						<span class="typed"
							><span class="done">{SENTENCE.slice(0, TYPED)}</span><span class="next"
								>{SENTENCE.slice(TYPED, TYPED + 1)}</span
							>{SENTENCE.slice(TYPED + 1)}</span
						>
					{/if}
				</div>
				<p class="kind">{t(`home.tools.${id}.kind`)}</p>
				<h3>{t(`products.${id}`)}</h3>
				<p>{data.tools[id]}</p>
				<a class="more" {...link(route)}>{t(`home.tools.${id}.link`)}</a>
			</li>
		{/each}
	</ul>
</Section>

<Section kicker={t('home.limits.kicker')} title={t('home.limits.title')}>
	<Ideas path="home.limits.items" ids={LIMITS} pairs />
</Section>

<Section
	tone="alt"
	kicker={t('home.learn.kicker')}
	title={t('home.learn.title')}
	lead={t('home.learn.lead')}
>
	<ul class="articles">
		{#each data.articles as article (article.href)}
			<li>
				<a class="more" {...link(article.href)} lang={data.articlesLanguage}>{article.title}</a>
			</li>
		{/each}
		<li><a class="more" {...link(ROUTES.learn)}>{t('home.learn.link')}</a></li>
	</ul>
</Section>

<Community />

<style>
	@layer page {
		/* The page's one sentence, larger than any other title of the site. */
		h1 {
			/* The largest text of a narrow screen stops where its longest word fits. */
			font-size: min(clamp(3.25rem, 1.2rem + 8.2vw, 8rem), 20vw);
			font-weight: 800;
			margin-block-end: 0.3em;
		}

		/* The word that leans, in the accent, under its stars. */
		em {
			color: var(--accent);
			position: relative;
			white-space: nowrap;
		}

		em svg {
			block-size: auto;
			fill: currentcolor;
			/* Above the period, inside the line: they never meet the line above. */
			inline-size: 0.5em;
			inset-block-start: 0.12em;
			inset-inline-end: -0.52em;
			position: absolute;
		}

		/* The computer, then the phone: side by side once both fit. */
		.shows {
			align-items: center;
			display: grid;
			gap: 0 var(--gap-large);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
			margin-inline: auto;
			max-inline-size: 68rem;
			text-align: start;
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

		.articles {
			display: grid;
			justify-items: center;
			margin-block-start: 2rem;
			text-align: center;
		}
	}
</style>
