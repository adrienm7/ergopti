<!-- apps/site/src/web/routes/(site)/[[lang=language]]/compare/analyzers/+page.svelte -->

<script>
	import Section from '#lib/components/site/Section.svelte';
	import ToolFamily from '#lib/components/site/ToolFamily.svelte';
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<ToolFamily id="analyzers" features={data.features} tools={data.tools} more={data.more} />

<Section
	id="files"
	tone="alt"
	title={t('compare.analyzers.files.title')}
	lead={t('compare.analyzers.files.lead')}
>
	<ul class="actions">
		{#each data.files as { id, path } (id)}
			<li><a class="more" href={asset(path)} download>{t(`compare.analyzers.files.${id}`)}</a></li>
		{/each}
	</ul>
</Section>
