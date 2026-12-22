<!-- apps/site/src/web/routes/(site)/learn/+page.svelte -->

<script>
	import { resolve } from '$app/paths';
	import Opening from '#lib/components/site/Opening.svelte';
	import Stories from '#lib/components/site/Stories.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t } = translator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening title={t('learn.heading')} lead={t('learn.lead')} />

<section class="shelf wrap">
	<h2>{t('learn.articles')}</h2>
	<Stories pages={data.articles} />
</section>

<section class="shelf wrap">
	<h2>{t('learn.posts')}</h2>
	<Stories pages={data.posts} />
	<a class="more" href={resolve(ROUTES.blog)}>{t('learn.all_posts')}</a>
</section>

<section class="shelf wrap">
	<h2>{t('learn.glossary')}</h2>
	<p class="lead">{t('learn.glossary_lead')}</p>
	<a class="more" href={resolve(ROUTES.glossary)}>{t('learn.all_terms', { count: data.terms })}</a>
</section>
