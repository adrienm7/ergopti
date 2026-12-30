<!-- apps/site/src/web/routes/(site)/[[lang=language]]/learn/+page.svelte -->

<script>
	import Opening from '#lib/components/site/Opening.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import Stories from '#lib/components/site/Stories.svelte';
	import SubjectLinks from '#lib/components/site/SubjectLinks.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
	// Their counts tell them from the subjects, one of which is « Layouts » too.
	const more = $derived([
		{ id: 'layouts', name: t('learn.layouts.all', { count: data.layouts }) },
		{ id: 'glossary', name: t('learn.all_terms', { count: data.terms }) }
	]);
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening title={t('learn.heading')} lead={t('learn.lead')} />

<SubjectLinks subjects={data.subjects} label={t('learn.subjects')} {more} />

{#each data.subjects as { id, pages } (id)}
	<section class="shelf wrap" id="category-{id}">
		<h2>{t(`learn.category.${id}`)}</h2>
		<Stories {pages} />
	</section>
{/each}

<Section
	id="layouts"
	tone="alt"
	kicker={t('learn.layouts.name')}
	title={t('learn.layouts.heading')}
	lead={t('learn.layouts.lead')}
>
	<p class="next-page">
		<a class="more" {...link(ROUTES.layouts)}>{t('learn.layouts.all', { count: data.layouts })}</a>
	</p>
</Section>

<Section
	id="glossary"
	kicker={t('learn.glossary')}
	title={t('learn.glossary_title')}
	lead={t('learn.glossary_lead')}
>
	<p class="next-page">
		<a class="more" {...link(ROUTES.glossary)}>{t('learn.all_terms', { count: data.terms })}</a>
	</p>
</Section>
