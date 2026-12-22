<!-- apps/site/src/web/routes/(site)/compare/apps/+page.svelte -->

<script>
	import Catalogue from '#lib/components/site/Catalogue.svelte';
	import CompareNav from '#lib/components/site/CompareNav.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { translator } from '#lib/i18n/index.js';

	let { data } = $props();
	const { t } = translator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('compare.apps.heading')} lead={t('compare.apps.lead')} />
<CompareNav />
<Catalogue label={t('compare.subnav.apps')} features={data.features} entries={data.entries} />
