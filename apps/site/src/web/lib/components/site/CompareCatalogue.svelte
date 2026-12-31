<!-- apps/site/src/web/lib/components/site/CompareCatalogue.svelte -->

<!-- A comparison read from other projects' pages: who has what beside ours, then what each does better. -->

<script>
	import Catalogue from '#lib/components/site/Catalogue.svelte';
	import CompareNav from '#lib/components/site/CompareNav.svelte';
	import FeatureTable from '#lib/components/site/FeatureTable.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/**
	 * One table of `features`, or one for each of the `parts` when a line would be too long.
	 * @type {{id: string, features?: string[], parts?: {title: string, features: string[]}[],
	 *   ours: object, entries: object[]}}
	 */
	let { id, features, parts = [{ features }], ours, entries } = $props();
	const { t } = pageTranslator();
</script>

<PageTitle
	kicker={t('compare.subnav.label')}
	title={t(`compare.${id}.heading`)}
	lead={t(`compare.${id}.lead`)}
/>
<CompareNav />

<Section
	tone="alt"
	kicker={t('compare.table.kicker')}
	title={t('compare.table.title')}
	lead={t('compare.table.lead')}
>
	{#each parts as part, i (i)}
		{#if part.title}<h3>{part.title}</h3>{/if}
		<FeatureTable
			label={part.title ?? t(`compare.subnav.${id}`)}
			features={part.features}
			ours={{ ...ours, page: ours.route }}
			{entries}
		/>
	{/each}
</Section>

<Section
	kicker={t('compare.honest.kicker')}
	title={t('compare.honest.title')}
	lead={t('compare.honest.lead')}
>
	<Catalogue {entries} />
</Section>
