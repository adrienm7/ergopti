<!-- apps/site/src/web/routes/(site)/[[lang=language]]/download/+page.svelte -->

<script>
	import Community from '#lib/components/site/Community.svelte';
	import Downloads from '#lib/components/site/Downloads.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import MainDownload from '#lib/components/site/MainDownload.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { DOWNLOAD_PAGES, ROUTES } from '#lib/navigation.js';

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
	<MainDownload {...data.main} address={data.address} />
	<small class="phone" data-for="phone">{t('download.phone')}</small>
</p>

<Section id="app" tone="alt" kicker={t('download.app.kicker')} title={t('products.app')}>
	<Downloads systems={data.systems} />
	<p class="next-page"><a class="more" {...link(ROUTES.phone)}>{t('phone.link')}</a></p>
</Section>

<Section
	id="layout"
	kicker={t('download.layout.kicker')}
	title={t('products.layout')}
	lead={t('download.layout.lead')}
>
	<ul class="platforms">
		{#each data.systems.filter(({ layout }) => layout) as { id, layout, command } (id)}
			<li class="card" {id}>
				<h3>{t(`platforms.${id}`)}</h3>
				<ol>
					{#each list(`download.steps.${id}`) as step (step)}<li>{step}</li>{/each}
				</ol>
				{#if command}
					<pre><code>{command}</code></pre>
					<p class="files">
						<a class="more" href={layout} data-files={layout.split('/').at(-1)}
							>{t('download.files')}</a
						>
					</p>
				{:else}
					<a class="button" href={layout} data-files={layout.split('/').at(-1)}
						>{t('download.file', { system: t(`platforms.${id}`) })}</a
					>
				{/if}
			</li>
		{/each}
	</ul>
	<h3 class="print">{t('download.print.title')}</h3>
	<ul class="actions">
		{#each data.printables as [id, path] (id)}
			<li><a class="more" href={asset(path)} download>{t(`download.print.${id}`)}</a></li>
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

		pre {
			background: var(--raised);
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius-small);
			overflow-wrap: anywhere;
			padding: 0.75rem;
			user-select: all;
			white-space: pre-wrap;
		}

		.print {
			margin-block: var(--gap-large) 0.5rem;
			text-align: center;
		}

		.files {
			margin-block-start: auto;
			text-align: center;
		}

		.button {
			margin-block-start: auto;
			text-align: center;
		}
	}
</style>
