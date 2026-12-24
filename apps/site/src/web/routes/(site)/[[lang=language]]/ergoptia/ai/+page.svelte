<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/ai/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import Figures from '#lib/components/site/Figures.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Scroller from '#lib/components/site/Scroller.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t, number } = pageTranslator();
	const DOES = ['continue', 'correct', 'rewrite'];
	const PRIVATE = ['passwords', 'excluded', 'off'];
	const ENGINES = ['ollama', 'mlx', 'server'];
	const figures = [
		{ value: number(data.models), text: t('ai.models.count_text') },
		{ value: number(data.makers.length), text: t('ai.models.makers_text') },
		{ value: `${data.range.min} – ${data.range.max}`, text: t('ai.models.range_text') }
	];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle kicker={t('products.app')} title={t('ai.heading')} lead={t('ai.lead')} />
<AppPages />

<Section kicker={t('ai.does.kicker')} title={t('ai.does.title')}>
	<Ideas
		path="ai.does.items"
		ids={DOES}
		values={{ ms: data.defaults.debounceMs, suggestions: data.defaults.numPredictions }}
	/>
</Section>

<Section tone="night" kicker={t('ai.privacy.kicker')} title={t('ai.privacy.title')}>
	<Ideas path="ai.privacy.items" ids={PRIVATE} />
</Section>

<Section
	kicker={t('ai.engines.kicker')}
	title={t('ai.engines.title')}
	lead={t('ai.engines.lead', { count: ENGINES.length })}
>
	<Ideas path="ai.engines.items" ids={ENGINES} cards />
</Section>

<Section
	tone="alt"
	kicker={t('ai.remote.kicker')}
	title={t('ai.remote.title')}
	lead={t('ai.remote.lead', { characters: data.defaults.contextLength })}
>
	<p class="note">{t('ai.remote.keys')}</p>
	<details class="fold providers column">
		<summary>{t('ai.remote.list', { count: data.providers.length })}</summary>
		<ul>
			{#each data.providers as name (name)}<li>{name}</li>{/each}
		</ul>
	</details>
</Section>

<Section kicker={t('ai.models.kicker')} title={t('ai.models.title')} lead={t('ai.models.lead')}>
	<Figures items={figures} />
	<details class="fold makers">
		<summary>{t('ai.models.list')}</summary>
		<Scroller label={t('ai.models.caption')}>
			<table class="matrix">
				<caption class="spoken">{t('ai.models.caption')}</caption>
				<thead>
					<tr>
						<th scope="col">{t('ai.models.maker')}</th>
						<th class="words" scope="col">{t('ai.models.families')}</th>
						<th class="amount" scope="col">{t('ai.models.count')}</th>
						<th scope="col">{t('ai.models.sizes')}</th>
					</tr>
				</thead>
				<tbody>
					{#each data.makers as { name, families, models, range } (name)}
						<tr>
							<th scope="row">{name}</th>
							<td>{families}</td>
							<td class="amount">{models}</td>
							<td>{range ?? '–'}</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</Scroller>
	</details>
</Section>

<Section
	tone="alt"
	kicker={t('ai.profiles.kicker')}
	title={t('ai.profiles.title')}
	lead={t('ai.profiles.lead')}
>
	<ul class="chips">
		{#each data.profiles as label (label)}<li>{label}</li>{/each}
	</ul>
</Section>

<style>
	@layer page {
		.fold {
			margin-block-start: 2.5rem;
		}

		.providers ul {
			columns: 12rem;
			padding-block-end: 1rem;
		}
	}
</style>
