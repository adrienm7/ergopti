<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/features/+page.svelte -->

<!-- Every feature of the app against the systems: the lists are complete without a script. -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import EntryFinder from '#lib/components/site/EntryFinder.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import SystemLinks from '#lib/components/site/SystemLinks.svelte';
	import FeatureMatrix from '#lib/components/site/FeatureMatrix.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={t('products.app')}
	title={t('features.heading')}
	lead={t('features.lead', { count: data.count })}
/>
<AppPages />

<Section kicker={t('features.systems.kicker')} title={t('features.systems.title')}>
	<SystemLinks systems={data.systems} />
</Section>

<EntryFinder
	words="features.find"
	columns={['features.columns.feature', 'features.columns.does']}
	plain
/>

{#each data.parts as part (part.id)}
	<FeatureMatrix {...part} systems={data.systems} />
{/each}

<Section tone="alt" kicker={t('features.facts.kicker')} title={t('features.facts.title')}>
	<ul class="chips">
		{#each data.facts as { id, text } (id)}<li>{text}</li>{/each}
	</ul>
</Section>
