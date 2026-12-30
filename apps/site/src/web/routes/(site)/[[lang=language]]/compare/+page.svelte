<!-- apps/site/src/web/routes/(site)/[[lang=language]]/compare/+page.svelte -->

<script>
	import Catalogue from '#lib/components/site/Catalogue.svelte';
	import CompareNav from '#lib/components/site/CompareNav.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Ranking from '#lib/components/site/Ranking.svelte';
	import Scroller from '#lib/components/site/Scroller.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { isLongTitle } from '#lib/js/tables.js';
	import { COMPARISONS, ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number, link } = pageTranslator();
	const families = Object.entries(COMPARISONS).filter(([, route]) => route !== ROUTES.compare);
	const language = (table) => t(`compare.layouts.languages.${table.language}`);
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={t('compare.subnav.label')}
	title={t('compare.layouts.heading')}
	lead={t('compare.layouts.lead')}
/>
<CompareNav />

<Section
	kicker={t('compare.layouts.ranking.kicker')}
	title={t('compare.layouts.ranking.title')}
	lead={t('compare.layouts.ranking.lead')}
>
	<ul class="rankings">
		{#each data.tables as table (table.id)}
			<li>
				<Ranking
					title={language(table)}
					note={t(`compare.layouts.corpora.${table.id}`)}
					rows={table.ranking}
				/>
			</li>
		{/each}
	</ul>
	<p class="next-page">
		<a class="more" {...link(ROUTES.scoring)}>{t('compare.layouts.how')}</a>
	</p>
</Section>

{#snippet measured(row)}
	<tr class:ours={row.ours}>
		<th scope="row">{row.name}</th>
		{#each row.values as { value, best, digits }, i (i)}
			<td class="amount">
				{#if best}<strong>{number(value, { minimumFractionDigits: digits })}</strong>{:else}{number(
						value,
						{ minimumFractionDigits: digits }
					)}{/if}
			</td>
		{/each}
	</tr>
{/snippet}

<Section
	tone="alt"
	kicker={t('compare.layouts.measures.kicker')}
	title={t('compare.layouts.measures.title')}
	lead={t('compare.layouts.measures.lead')}
>
	{#each data.tables as table (table.id)}
		<h3>{language(table)}</h3>
		<Scroller label={language(table)} stuck>
			<table class="matrix">
				<thead>
					<tr>
						<th scope="col">{t('compare.layouts.layout')}</th>
						<th class="amount" scope="col">{t('compare.layouts.score')}</th>
						{#each table.metrics as metric (metric.id)}
							<th class="amount" class:long={isLongTitle(metric.name)} scope="col"
								>{metric.name} ({metric.unit})</th
							>
						{/each}
					</tr>
					{#each table.rows.filter((row) => row.ours) as row (row.id)}{@render measured(row)}{/each}
				</thead>
				<tbody>
					{#each table.rows.filter((row) => !row.ours) as row (row.id)}{@render measured(
							row
						)}{/each}
				</tbody>
			</table>
		</Scroller>
		<p class="small">
			{t('compare.layouts.method', {
				title: t(`compare.layouts.corpora.${table.id}`),
				licence: table.licence
			})}
		</p>
	{/each}
</Section>

<Section
	kicker={t('compare.pair.index.kicker')}
	title={t('compare.pair.index.title')}
	lead={t('compare.pair.index.lead')}
>
	<ul class="pairs">
		{#each data.pairs as { path, names: [first, second] } (path)}
			<li><a class="more" {...link(path)}>{t('compare.pair.index.pair', { first, second })}</a></li>
		{/each}
	</ul>
</Section>

<Section
	tone="alt"
	kicker={t('compare.honest.kicker')}
	title={t('compare.layouts.facts')}
	lead={t('compare.layouts.facts_lead')}
>
	<Catalogue entries={data.entries} />
</Section>

<Section
	tone="alt"
	kicker={t('compare.families.kicker')}
	title={t('compare.families.title')}
	lead={t('compare.families.lead')}
>
	<ul class="families">
		{#each families as [id, route] (id)}
			<li>
				<a class="more" {...link(route)}>{t(`compare.subnav.${id}`)}</a>
				<p>{t(`compare.families.${id}`)}</p>
			</li>
		{/each}
	</ul>
</Section>

<style>
	@layer page {
		.families {
			display: grid;
			gap: var(--gap-large);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 14rem), 1fr));
			margin-block-start: var(--gap);
		}

		.rankings {
			display: grid;
			gap: var(--gap-large);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 26rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		/* A list to run down, not a cloud: every pair starts on the line of others. */
		.pairs {
			column-gap: var(--gap-large);
			display: grid;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 15rem), 1fr));
			margin: 2rem auto 0;
			max-inline-size: 52rem;
		}

		/* Two short lines in a narrow column: justified, their words would drift apart. */
		.families p {
			text-align: start;
		}

		h3 {
			font-size: var(--title-small);
			margin-block-start: 3rem;
		}

		td {
			font-variant-numeric: tabular-nums;
		}
	}
</style>
