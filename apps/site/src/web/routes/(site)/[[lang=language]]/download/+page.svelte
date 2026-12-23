<!-- apps/site/src/web/routes/(site)/[[lang=language]]/download/+page.svelte -->

<script>
	import Community from '#lib/components/site/Community.svelte';
	import Downloads from '#lib/components/site/Downloads.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import MainDownload from '#lib/components/site/MainDownload.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { DOWNLOAD_PAGES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, list, date, link } = pageTranslator();
	const LIMITS = ['signature', 'phone'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={t('download.release', { version: data.version, date: date(data.day) })}
	title={t('download.heading')}
	lead={t('download.lead')}
/>
<p class="actions wrap">
	<MainDownload
		windows={data.systems.find(({ id }) => id === 'windows').app}
		address={data.address}
	/>
	<small class="phone" data-for="phone">{t('download.phone')}</small>
</p>

<Section id="app" tone="alt" kicker={t('download.app.kicker')} title={t('products.app')}>
	<Downloads systems={data.systems} />
</Section>

<Section
	id="layout"
	kicker={t('download.layout.kicker')}
	title={t('products.layout')}
	lead={t('download.layout.lead')}
>
	<ul class="platforms">
		{#each data.systems as { id, layout } (id)}
			<li class="card">
				<h3>{t(`platforms.${id}`)}</h3>
				<ol>
					{#each list(`download.steps.${id}`) as step (step)}<li>{step}</li>{/each}
				</ol>
				<a class="button" href={layout} data-files={layout.split('/').at(-1)}
					>{t('download.file', { system: t(`platforms.${id}`) })}</a
				>
			</li>
		{/each}
	</ul>
</Section>

<Section
	id="problems"
	tone="alt"
	kicker={t('download.problems.kicker')}
	title={t('download.problems.hub')}
	lead={t('download.problems.lead')}
>
	<ul class="actions">
		{#each Object.entries(DOWNLOAD_PAGES) as [system, route] (system)}
			<li>
				<a class="more" {...link(`${route}#problems`)}>{t(`platforms.${system}`)}</a>
			</li>
		{/each}
	</ul>
</Section>

<Community />

<Section tone="night" kicker={t('home.limits.kicker')} title={t('home.limits.title')}>
	<Ideas path="home.limits.items" ids={LIMITS} pairs />
</Section>

<style>
	@layer page {
		ol {
			color: var(--muted);
			display: grid;
			gap: 0.5rem;
			list-style: decimal;
			padding-inline-start: 1.25rem;
		}

		.wrap {
			margin-block-end: var(--band);
		}

		.phone {
			flex-basis: 100%;
			justify-content: center;
			text-align: center;
		}

		.button {
			margin-block-start: auto;
			text-align: center;
		}
	}
</style>
