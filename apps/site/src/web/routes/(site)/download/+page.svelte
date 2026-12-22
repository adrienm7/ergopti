<!-- apps/site/src/web/routes/(site)/download/+page.svelte -->

<script>
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { LATEST_RELEASE } from '#lib/navigation.js';

	let { data } = $props();
	const { t, list, locale } = translator();
	const dates = new Intl.DateTimeFormat(locale, { dateStyle: 'long', timeZone: 'UTC' });
	const released = { version: data.version, date: dates.format(new Date(data.day)) };
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('download.heading')} lead={t('download.lead')} />
<p class="wrap">{t('download.release', released)}</p>

<section class="wrap group" id="app">
	<h2>{t('download.app')}</h2>
	<ul class="platforms">
		{#each data.systems as { id, app, status } (id)}
			<li class="card">
				<h3>
					{t(`platforms.${id}`)}
					{#if status}<span class="badge">{status}</span>{/if}
				</h3>
				<p>{t(`app.download.${id}.detail`)}</p>
				<a class="button" href={app}>{t(`app.download.${id}.action`)}</a>
				<p class="small">{t(`app.download.${id}.note`)}</p>
			</li>
		{/each}
	</ul>
	<p><a class="more" href={LATEST_RELEASE}>{t('app.download.all')}</a></p>
</section>

<section class="wrap group" id="layout">
	<h2>{t('download.layout')}</h2>
	<ul class="platforms">
		{#each data.systems as { id, layout } (id)}
			<li class="card">
				<h3>{t(`platforms.${id}`)}</h3>
				<ol>
					{#each list(`download.steps.${id}`) as step (step)}<li>{step}</li>{/each}
				</ol>
				<a class="button" href={layout}>{t('download.file', { file: layout.split('/').at(-1) })}</a>
			</li>
		{/each}
	</ul>
</section>

<style>
	@layer page {
		.group {
			padding-block: 2.5rem 2rem;
		}

		h2 {
			font-size: var(--title-small);
			margin-block-end: 1.25rem;
		}

		.platforms ol {
			color: var(--muted);
			display: grid;
			gap: 0.5rem;
			list-style: decimal;
			padding-inline-start: 1.25rem;
		}

		.button {
			margin-block-start: auto;
			overflow-wrap: anywhere;
			text-align: center;
		}
	}
</style>
