<!-- apps/site/src/web/routes/(site)/ergoptia/text-expansion/+page.svelte -->

<script>
	import { resolve } from '$app/paths';
	import AppPages from '#lib/components/site/AppPages.svelte';
	import EntryFinder from '#lib/components/site/EntryFinder.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t } = translator();
	const IDEAS = {
		how: ['correction', 'magic', 'preview'],
		own: ['select', 'files', 'variables'],
		limits: ['passwords', 'games', 'dictionary']
	};
</script>

<svelte:head>{@html data.head}</svelte:head>

{#snippet ideas(section)}
	<ul class="features">
		{#each IDEAS[section] as id (id)}
			<li>
				<h3>{t(`expansion.${section}.items.${id}.title`)}</h3>
				<p>{t(`expansion.${section}.items.${id}.text`)}</p>
			</li>
		{/each}
	</ul>
{/snippet}

<PageTitle title={t('expansion.heading')} lead={t('expansion.lead', { count: data.count })} />
<AppPages />
<EntryFinder source="{resolve(ROUTES.expansion)}/entries.json" />

<Section
	tone="alt"
	kicker={t('expansion.families.kicker')}
	title={t('expansion.families.title')}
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
					href={resolve(`${ROUTES.expansion}/${id}`)}
					aria-label="{t('expansion.families.see', { count })}: {t(
						`expansion.families.${id}.name`
					)}">{t('expansion.families.see', { count })}</a
				>
			</li>
		{/each}
	</ul>
</Section>

<Section kicker={t('expansion.how.kicker')} title={t('expansion.how.title')}
	>{@render ideas('how')}</Section
>

<Section
	tone="alt"
	kicker={t('expansion.own.kicker')}
	title={t('expansion.own.title')}
	lead={t('expansion.own.lead')}
>
	{@render ideas('own')}
	<p class="next-page">
		<a class="more" href={resolve(ROUTES.variables)}
			>{t('expansion.own.link', { count: data.variables })}</a
		>
	</p>
</Section>

<Section kicker={t('expansion.limits.kicker')} title={t('expansion.limits.title')}
	>{@render ideas('limits')}</Section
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

		.next-page {
			margin-block-start: 2.5rem;
			text-align: center;
		}
	}
</style>
