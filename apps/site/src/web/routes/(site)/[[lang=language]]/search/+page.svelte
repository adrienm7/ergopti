<!-- apps/site/src/web/routes/(site)/[[lang=language]]/search/+page.svelte -->

<!--
The search as a page: where its button leads without a script, and where an
address that holds a query opens. With a script, the button opens the same box over the
page (SearchDialog).
-->

<script>
	import { asset } from '$app/paths';
	import Finder from '#lib/components/site/Finder.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t } = pageTranslator();
</script>

<svelte:head>
	{@html data.head}
	<script type="module" src={asset('js/search.js')}></script>
</svelte:head>

<PageTitle title={t('search.heading')} />

<Finder framed />
