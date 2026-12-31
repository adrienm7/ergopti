<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/text-expansion/+page.svelte -->

<script>
	import { resolve } from '$app/paths';
	import AppPages from '#lib/components/site/AppPages.svelte';
	import EntryFinder from '#lib/components/site/EntryFinder.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
	const IDEAS = {
		how: ['correction', 'magic', 'preview'],
		own: ['select', 'files', 'variables'],
		limits: ['passwords', 'games', 'dictionary']
	};
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={t('products.app')}
	title={t('expansion.heading')}
	lead={t('expansion.lead', { count: data.count })}
/>
<AppPages />
<EntryFinder source="{resolve(ROUTES.expansion)}/entries.json" />

<Section
	tone="alt"
	kicker={t('expansion.families.kicker')}
	title={t('expansion.families.title', { count: data.families.length })}
	lead={t('expansion.families.lead')}
>
	<ul class="families">
		{#each data.families as { id, lang, count, example: [typed, written] } (id)}
			<li class="card">
				<h3>{t(`expansion.families.${id}.name`)}</h3>
				<p>{t(`expansion.families.${id}.text`)}</p>
				<p class="example" {lang}>
					<kbd>{typed}</kbd> <span aria-hidden="true">→</span> <samp>{written}</samp>
				</p>
				<a
					class="more"
					{...link(`${ROUTES.expansion}/${id}`)}
					aria-label="{t('expansion.families.see', { count })}: {t(
						`expansion.families.${id}.name`
					)}">{t('expansion.families.see', { count })}</a
				>
			</li>
		{/each}
	</ul>
</Section>

<Section kicker={t('expansion.how.kicker')} title={t('expansion.how.title')}
	><Ideas path="expansion.how.items" ids={IDEAS.how} /></Section
>

<Section
	tone="alt"
	kicker={t('expansion.own.kicker')}
	title={t('expansion.own.title')}
	lead={t('expansion.own.lead')}
>
	<Ideas path="expansion.own.items" ids={IDEAS.own} />
	<p class="next-page">
		<a class="more" {...link(ROUTES.variables)}
			>{t('expansion.own.link', { count: data.variables })}</a
		>
		<a class="more" {...link(ROUTES.extension)}>{t('expansion.own.extension')}</a>
	</p>
</Section>

<Section kicker={t('expansion.limits.kicker')} title={t('expansion.limits.title')}
	><Ideas path="expansion.limits.items" ids={IDEAS.limits} /></Section
>

<style>
	@layer page {
		.families {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 18rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.families li {
			align-content: start;
			display: grid;
			gap: 0.5rem;
		}

		.families .example {
			color: var(--ink);
		}

		kbd {
			font-family: var(--mono);
			font-weight: 600;
		}

		samp {
			font-family: inherit;
		}
	}
</style>
