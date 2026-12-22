<!-- apps/site/src/web/routes/(site)/compare/+page.svelte -->

<script>
	import { resolve } from '$app/paths';
	import Catalogue from '#lib/components/site/Catalogue.svelte';
	import CompareNav from '#lib/components/site/CompareNav.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Scroller from '#lib/components/site/Scroller.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number } = translator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('compare.layouts.heading')} lead={t('compare.layouts.lead')} />
<CompareNav />

{#each data.tables as table (table.id)}
	<section class="wrap measures">
		<h2>{t(`compare.layouts.languages.${table.language}`)}</h2>
		<Scroller label={t(`compare.layouts.languages.${table.language}`)}>
			<table class="matrix">
				<thead>
					<tr>
						<th scope="col">{t('compare.layouts.layout')}</th>
						<th scope="col">{t('compare.layouts.score')}</th>
						{#each table.metrics as metric (metric.id)}
							<th scope="col">{metric.name} ({metric.unit})</th>
						{/each}
					</tr>
				</thead>
				<tbody>
					{#each table.rows as row (row.id)}
						<tr class:ours={row.ours}>
							<th scope="row">{row.name}</th>
							{#each row.values as { value, best, digits }, i (i)}
								<td>
									{#if best}<strong>{number(value, { minimumFractionDigits: digits })}</strong
										>{:else}{number(value, { minimumFractionDigits: digits })}{/if}
								</td>
							{/each}
						</tr>
					{/each}
				</tbody>
			</table>
		</Scroller>
		<p class="method">
			{t('compare.layouts.method', { title: table.title, licence: table.licence })}
		</p>
	</section>
{/each}

<p class="wrap">
	<a class="more" href={resolve(ROUTES.scoring)}>{t('compare.layouts.how')}</a>
</p>

<section>
	<h2 class="wrap">{t('compare.layouts.facts')}</h2>
	<Catalogue label={t('compare.layouts.facts')} features={[]} entries={data.entries} level={3} />
</section>

<style>
	@layer page {
		h2 {
			font-size: var(--title-small);
			padding-block: 2rem 1rem;
		}

		.method {
			color: var(--muted);
			font-size: var(--text-small);
			margin-block-start: 0.875rem;
		}

		.ours th {
			color: var(--accent);
			font-weight: 700;
		}

		td {
			font-variant-numeric: tabular-nums;
		}
	}
</style>
