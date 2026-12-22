<!-- apps/site/src/web/routes/(site)/ergopti/+page.svelte -->

<script>
	import Community from '#lib/components/site/Community.svelte';
	import { resolve } from '$app/paths';
	import Figures from '#lib/components/site/Figures.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import Keys from '#lib/components/site/Keys.svelte';
	import LayeredBoard from '#lib/components/site/LayeredBoard.svelte';
	import Ranking from '#lib/components/site/Ranking.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES, TRY_LAYOUT } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number } = translator();
	const measure = (value, { unit, digits }) =>
		`${number(value, { minimumFractionDigits: digits })}${unit === '%' ? '%' : ` ${unit}`}`;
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
		<a class="button" href="{resolve(ROUTES.download)}#layout">{t('layout.download')}</a>
		<a class="more" href={resolve(TRY_LAYOUT)}>{t('layout.try')}</a>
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
</Section>

<Section kicker={t('layout.facts.kicker')} title={t('layout.facts.title')}>
	<Ideas path="layout.facts" ids={data.facts.map(({ id }) => id)} cards pairs>
		{#snippet before(id)}
			<p class="sketch" aria-hidden="true">
				<Keys keys={data.facts.find((fact) => fact.id === id).keys} />
			</p>
		{/snippet}
	</Ideas>
</Section>

<Section
	tone="alt"
	kicker={t('layout.next.kicker')}
	title={t('layout.next.title')}
	lead={t('layout.next.text')}
>
	<article class="column chart">
		<Ranking title={t('home.measure.french')} note={t('home.measure.corpus')} rows={data.french} />
	</article>
	<p class="next-page">
		<a class="more" href={resolve(ROUTES.compare)}>{t('layout.next.link')}</a>
	</p>
</Section>

<Section
	tone="night"
	kicker={t('layout.honest.kicker')}
	title={t('layout.honest.title')}
	lead={t('layout.honest.text')}
>
	<Figures items={data.behind.map((row) => figure(row, 'layout.honest.better'))} />
	<p class="next-page actions">
		<a class="more" href={resolve(ROUTES.compromises)}>{t('layout.honest.compromises')}</a>
		<a class="more" href={resolve(ROUTES.notFor)}>{t('layout.honest.not_for')}</a>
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
