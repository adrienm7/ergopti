<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/statistics/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import Dashboards from '#lib/components/site/Dashboards.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { LEGAL_PUBLISHED, ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
	const MEASURES = ['speed', 'errors', 'fingers', 'saved', 'sequences', 'apps'];
	const PRIVACY = ['off', 'local', 'skipped', 'encrypted'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle kicker={t('products.app')} title={t('statistics.heading')} lead={t('statistics.lead')} />
<AppPages />

<Section
	id="try"
	kicker={t('statistics.live.kicker')}
	title={t('statistics.live.title')}
	lead={t('statistics.live.lead')}
>
	<Dashboards />
</Section>

<Section tone="alt" kicker={t('statistics.measures.kicker')} title={t('statistics.measures.title')}>
	<Ideas path="statistics.measures.items" ids={MEASURES} cards pairs />
	<p class="note">{t('statistics.measures.widget')}</p>
</Section>

<Section id="privacy" kicker={t('statistics.privacy.kicker')} title={t('statistics.privacy.title')}>
	<Ideas path="statistics.privacy.items" ids={PRIVACY} pairs />
	{#if LEGAL_PUBLISHED}
		<p class="next-page">
			<a class="more" {...link(ROUTES.privacy)}>{t('app.privacy.link')}</a>
		</p>
	{/if}
</Section>
