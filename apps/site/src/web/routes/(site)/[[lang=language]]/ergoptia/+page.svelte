<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import Community from '#lib/components/site/Community.svelte';
	import Downloads from '#lib/components/site/Downloads.svelte';
	import FeatureIdeas from '#lib/components/site/FeatureIdeas.svelte';
	import Figures from '#lib/components/site/Figures.svelte';
	import Film from '#lib/components/site/Film.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import Keys from '#lib/components/site/Keys.svelte';
	import MainDownload from '#lib/components/site/MainDownload.svelte';
	import Pledge from '#lib/components/site/Pledge.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import TapHold from '#lib/components/site/TapHold.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { LEGAL_PUBLISHED, REPOSITORY, ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, list, number, link } = pageTranslator();
	const READERS = ['code', 'writing', 'languages', 'comfort'];
	/** The features that have a page of their own. */
	const PAGES = {
		'french-corrections': { route: ROUTES.expansion, words: 'autocorrect' },
		'ai-suggestions': { route: ROUTES.ai, words: 'ai' },
		'touchpad-gestures': { route: ROUTES.actions, words: 'gestures' },
		'typing-statistics': { route: ROUTES.statistics, words: 'metrics' }
	};
</script>

<svelte:head>{@html data.head}</svelte:head>

<div class="hero wrap">
	<h1>{t('products.app')}</h1>
	<p class="tag">{t('app.hero.tag')}</p>
	<p class="lead">{t('app.hero.lead')}</p>
	<div class="actions">
		<MainDownload {...data.main} />
		<a class="more" href="#expansion">{t('app.hero.more')}</a>
	</div>
	<Pledge
		text={t('pledge.app')}
		code={REPOSITORY}
		proofs={[
			{ route: `${ROUTES.app}#privacy`, label: t('pledge.online') },
			...(LEGAL_PUBLISHED ? [{ route: ROUTES.privacy, label: t('pledge.policy') }] : [])
		]}
	/>
</div>
<AppPages />

<Section
	id="film"
	kicker={t('app.film.kicker')}
	title={t('app.film.title')}
	lead={t('app.film.lead')}
>
	<Film />
</Section>

<Section
	id="expansion"
	tone="alt"
	kicker={t('app.expansion.kicker')}
	title={t('app.expansion.title')}
	lead={t('app.expansion.lead')}
>
	<ul class="expansions">
		{#each data.expansions as { keys, output } (output)}
			<li>
				<Keys {keys} />
				<span class="arrow" role="img" aria-label={t('app.expansion.becomes')}>→</span>
				<samp>{output}</samp>
			</li>
		{/each}
	</ul>
	<p class="next-page">
		<a class="more" {...link(ROUTES.expansion)}
			>{t('app.expansion.link', { count: data.entries })}</a
		>
	</p>
</Section>

<Section
	id="taphold"
	kicker={t('app.taphold.kicker')}
	title={t('app.taphold.title')}
	lead={t('app.taphold.lead', { ms: data.threshold })}
>
	<TapHold threshold={data.threshold} />
	<p class="note">{t('app.taphold.mac')}</p>
	<p class="note">{t('app.taphold.letters')}</p>
	<p class="next-page"><a class="more" {...link(ROUTES.keys)}>{t('app.taphold.link')}</a></p>
</Section>

<Section
	id="features"
	tone="alt"
	kicker={t('app.features.kicker')}
	title={t('app.features.title')}
	lead={t('app.features.lead')}
>
	<FeatureIdeas features={data.features} cards>
		{#snippet after(id)}
			{#if PAGES[id]}
				<a class="more" {...link(PAGES[id].route)}>{t(`app.features.${PAGES[id].words}.link`)}</a>
			{/if}
		{/snippet}
	</FeatureIdeas>
</Section>

<Section kicker={t('app.readers.kicker')} title={t('app.readers.title')}>
	<Ideas path="app.readers.items" ids={READERS} pairs />
</Section>

<Section tone="alt" kicker={t('app.figures.kicker')} title={t('app.figures.title')}>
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
	id="privacy"
	tone="night"
	kicker={t('app.privacy.kicker')}
	title={t('app.privacy.title')}
	lead={t('app.privacy.lead')}
>
	<ul class="none">
		{#each list('app.privacy.none') as item (item)}<li>{item}</li>{/each}
	</ul>
	<div class="online column">
		<h3>{t('app.privacy.online_title')}</h3>
		<ul>
			{#each list('app.privacy.online') as item (item)}<li>{item}</li>{/each}
		</ul>
		{#if LEGAL_PUBLISHED}
			<a class="more" {...link(ROUTES.privacy)}>{t('app.privacy.link')}</a>
		{/if}
	</div>
</Section>

<Section
	id="download"
	tone="alt"
	kicker={t('app.download.kicker')}
	title={t('app.download.title')}
	lead={t('app.download.lead')}
>
	<Downloads systems={data.systems} />
	<p class="next-page"><a class="more" {...link(ROUTES.phone)}>{t('phone.link')}</a></p>
</Section>

<Community />

<style>
	@layer page {
		.expansions {
			display: grid;
			gap: 0.75rem;
			margin: var(--gap-large) auto 0;
			max-inline-size: 42rem;
		}

		.expansions li {
			align-items: center;
			background: var(--raised);
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius);
			display: grid;
			gap: 0.5rem clamp(0.625rem, 3vw, 1.25rem);
			grid-template-columns: minmax(0, 1.35fr) auto minmax(0, 1fr);
			padding: 1rem clamp(1rem, 4vw, 1.5rem);
		}

		.expansions samp {
			font-family: inherit;
			font-size: 1.1875rem;
			font-weight: 600;
		}

		.arrow {
			color: var(--accent);
			font-size: 1.25rem;
			position: relative;
		}

		.none {
			display: flex;
			flex-wrap: wrap;
			font-family: var(--display);
			font-size: var(--title-small);
			font-weight: 650;
			gap: 0.5rem 2.5rem;
			justify-content: center;
			letter-spacing: -0.02em;
			margin-block-start: var(--gap-large);
		}

		.online {
			margin-block-start: var(--gap-large);
		}

		.online h3 {
			font-size: var(--title-small);
		}

		.online ul {
			color: var(--muted);
			display: grid;
			gap: 0.75rem;
			list-style: disc;
			margin-block: 1rem;
			padding-inline-start: 1.25rem;
		}
	}
</style>
