<!-- apps/site/src/web/routes/(site)/[[lang=language]]/download/+page.svelte -->

<script>
	import Community from '#lib/components/site/Community.svelte';
	import Downloads from '#lib/components/site/Downloads.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t, list, locale } = pageTranslator();
	const dates = new Intl.DateTimeFormat(locale, { dateStyle: 'long', timeZone: 'UTC' });
	const released = { version: data.version, date: dates.format(new Date(data.day)) };
	/** The problems each system meets: the app's first, then the layout's. */
	const PROBLEMS = {
		windows: ['blocked', 'missing_windows', 'excel'],
		macos: ['unverified', 'permissions', 'missing_macos', 'variant'],
		linux: ['appimage', 'keyboard', 'missing_linux', 'command', 'diagnose', 'deadkeys']
	};
	const LIMITS = ['signature', 'phone'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={t('download.release', released)}
	title={t('download.heading')}
	lead={t('download.lead')}
/>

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
	title={t('download.problems.title')}
	lead={t('download.problems.lead')}
>
	{#each Object.entries(PROBLEMS) as [system, ids] (system)}
		<section class="column" id="problems-{system}">
			<h3>{t(`platforms.${system}`)}</h3>
			{#each ids as id (id)}
				<details class="fold">
					<summary><h4>{t(`download.problems.items.${id}.question`)}</h4></summary>
					<p>{t(`download.problems.items.${id}.answer`)}</p>
					{#if data.commands[id]}<pre><code>{data.commands[id]}</code></pre>{/if}
				</details>
			{/each}
		</section>
	{/each}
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

		section h3 {
			font-size: var(--title-small);
			margin-block: var(--gap-large) 0.75rem;
		}

		.fold h4 {
			font-size: 1.1875rem;
		}

		.fold p {
			color: var(--muted);
			padding-block-end: 1.25rem;
		}

		pre {
			background: var(--raised);
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius-small);
			margin-block-end: 1.25rem;
			overflow-wrap: anywhere;
			padding: 1rem;
			user-select: all;
			white-space: pre-wrap;
		}

		.button {
			margin-block-start: auto;
			text-align: center;
		}
	}
</style>
