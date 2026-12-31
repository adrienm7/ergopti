<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergopti/+page.svelte -->

<script>
	import Board from '#lib/components/site/Board.svelte';
	import Community from '#lib/components/site/Community.svelte';
	import Figures from '#lib/components/site/Figures.svelte';
	import FingerLoads from '#lib/components/site/FingerLoads.svelte';
	import HomeRows from '#lib/components/site/HomeRows.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import Keys from '#lib/components/site/Keys.svelte';
	import LayeredBoard from '#lib/components/site/LayeredBoard.svelte';
	import Ranking from '#lib/components/site/Ranking.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES, TRY_LAYOUT } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number, link } = pageTranslator();
	const measure = (value, { unit, digits }) =>
		unit === '%'
			? number(value / 100, { style: 'percent', minimumFractionDigits: digits })
			: `${number(value, { minimumFractionDigits: digits })} ${unit}`;
	/** The facts that have a page of their own. */
	const FACT_PAGES = { extended: ROUTES.layoutPlus, emulated: ROUTES.download };
	const homeRow = data.measures.find(({ id }) => id === 'home_row');
	const resting = (whose) => measure(homeRow[whose], homeRow);
	const figure = (row, note) => ({
		value: measure(row.ours, row),
		text: t(`layout.numbers.${row.id}`),
		note: t(note, { ...row, value: measure(row.theirs, row) })
	});
</script>

<svelte:head>{@html data.head}</svelte:head>

<div class="hero wrap">
	<h1>{t('products.layout')}</h1>
	<p class="tag">{t('layout.tag')}</p>
	<p class="lead">{t('layout.lead')}</p>
	<div class="actions">
		<a class="button" {...link(`${ROUTES.download}#layout`)}>{t('layout.download')}</a>
		<a class="more" {...link(TRY_LAYOUT)}>{t('layout.try')}</a>
	</div>
	<LayeredBoard
		stage
		board={data.board}
		label={t('layout.board')}
		version={t('layout.version', { version: data.version })}
		route={ROUTES.layout}
	/>
</div>

<Section
	tone="alt"
	kicker={t('layout.numbers.kicker')}
	title={t('layout.numbers.title')}
	lead={t('layout.numbers.lead')}
>
	<Figures items={data.measures.map((row) => figure(row, 'layout.numbers.against'))} />
	<HomeRows
		rows={[
			{ name: t('products.layout'), keys: data.homeRows.ours, value: resting('ours') },
			{ name: 'AZERTY', keys: data.homeRows.theirs, value: resting('theirs') }
		]}
	/>
	<FingerLoads names={[t('products.layout'), 'AZERTY']} {...data.fingers} />
</Section>

<Section kicker={t('layout.facts.kicker')} title={t('layout.facts.title')}>
	<Ideas path="layout.facts" ids={data.facts.map(({ id }) => id)} cards pairs>
		{#snippet before(id)}
			<p class="sketch" aria-hidden="true">
				<Keys keys={data.facts.find((fact) => fact.id === id).keys} />
			</p>
		{/snippet}
		{#snippet after(id)}
			{#if FACT_PAGES[id]}
				<a class="more" {...link(FACT_PAGES[id])}>{t(`layout.facts.${id}.link`)}</a>
			{/if}
		{/snippet}
	</Ideas>
</Section>

<Section
	id="punctuation"
	tone="alt"
	kicker={t('layout.punctuation.kicker')}
	title={t('layout.punctuation.title')}
	lead={t('layout.punctuation.lead')}
>
	{#each data.punctuation as { id, svg } (id)}
		<Board
			{svg}
			label={t(`layout.punctuation.${id}.board`)}
			caption={t(`layout.punctuation.${id}.caption`)}
		/>
	{/each}
</Section>

<Section
	kicker={t('layout.next.kicker')}
	title={t('layout.next.title')}
	lead={t('layout.next.text')}
>
	<article class="column chart">
		<Ranking title={t('home.measure.french')} note={t('home.measure.corpus')} rows={data.french} />
	</article>
	<p class="next-page">
		<a class="more" {...link(ROUTES.compare)}>{t('layout.next.link')}</a>
	</p>
</Section>

<Section
	tone="night"
	kicker={t('layout.honest.kicker')}
	title={t('layout.honest.title')}
	lead={t('layout.honest.text', { count: data.behind.length })}
>
	<Figures items={data.behind.map((row) => figure(row, 'layout.honest.better'))} />
	<p class="next-page actions">
		<a class="more" {...link(ROUTES.compromises)}>{t('layout.honest.compromises')}</a>
		<a class="more" {...link(ROUTES.notFor)}>{t('layout.honest.not_for')}</a>
		<a class="more" {...link(ROUTES.layoutHistory)}>{t('history.link')}</a>
	</p>
</Section>

<Community />

<style>
	@layer page {
		.sketch {
			margin-block-end: 1.25rem;
		}

		.chart {
			margin-block-start: var(--gap-large);
		}
	}
</style>
