<!-- apps/site/src/web/routes/(site)/[[lang=language]]/learn/+page.svelte -->

<script>
	import Opening from '#lib/components/site/Opening.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import Stories from '#lib/components/site/Stories.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening title={t('learn.heading')} lead={t('learn.lead')} />

<Section
	tone="alt"
	kicker={t('learn.start.kicker')}
	title={t('learn.articles')}
	lead={t('learn.start.lead')}
>
	<Stories pages={data.articles} />
</Section>

<Section kicker={t('learn.blog')} title={t('learn.posts')} lead={t('learn.blog_lead')}>
	<Stories pages={data.posts} />
	<p class="next-page"><a class="more" {...link(ROUTES.blog)}>{t('learn.all_posts')}</a></p>
</Section>

<Section
	kicker={t('learn.layouts.name')}
	title={t('learn.layouts.heading')}
	lead={t('learn.layouts.lead')}
>
	<p class="next-page">
		<a class="more" {...link(ROUTES.layouts)}>{t('learn.layouts.all', { count: data.layouts })}</a>
	</p>
</Section>

<Section
	tone="alt"
	kicker={t('learn.glossary')}
	title={t('learn.glossary_title')}
	lead={t('learn.glossary_lead')}
>
	<p class="next-page">
		<a class="more" {...link(ROUTES.glossary)}>{t('learn.all_terms', { count: data.terms })}</a>
	</p>
</Section>
