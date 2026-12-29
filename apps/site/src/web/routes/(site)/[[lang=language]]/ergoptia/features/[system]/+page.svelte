<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/features/[system]/+page.svelte -->

<!-- What the app does on one system, what it lacks there, and what each version brought. -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import FeatureEntry from '#lib/components/site/FeatureEntry.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
	const { system } = $derived(data);
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={t('features.name')}
	title={t('features.system.heading', { system: system.name })}
	lead={data.notice ?? t('features.system.lead', { count: data.count })}
/>
<AppPages />

<header class="wrap start">
	{#if system.stage}<p class="note">{t('download.status', { status: system.stage })}</p>{/if}
	<nav aria-label={t('features.name')}>
		<ul class="chips">
			{#each data.parts as { id, name } (id)}<li><a href="#{id}">{name}</a></li>{/each}
		</ul>
	</nav>
	<p class="actions">
		{#if data.download}
			<a class="button" {...link(data.download)}
				>{t('features.system.download', { system: system.name })}</a
			>
		{/if}
		<a class="more" {...link(ROUTES.features)}>{t('features.system.compare')}</a>
	</p>
</header>

{#each data.parts as { id, name, features } (id)}
	<section class="wrap part">
		<h2 {id}>{name}</h2>
		<ul class="described">
			{#each features as feature (feature.id)}
				<li><FeatureEntry {feature} picture={data.pictures[feature.picture]} /></li>
			{/each}
		</ul>
	</section>
{/each}

<Section tone="alt" kicker={t('features.facts.kicker')} title={t('features.facts.title')}>
	<ul class="column plain">
		{#each data.facts as { id, text } (id)}<li>{text}</li>{/each}
	</ul>
</Section>

{#if data.versions.length > 0}
	<Section
		id="versions"
		kicker={t('features.system.news.kicker')}
		title={t('features.system.news.title')}
	>
		<dl class="column">
			{#each data.versions as { version, features } (version)}
				<dt>{t('features.system.news.version', { version })}</dt>
				<dd>
					<ul class="names">
						{#each features as { id, name } (id)}<li><a href="#{id}">{name}</a></li>{/each}
					</ul>
				</dd>
			{/each}
		</dl>
	</Section>
{/if}

<Section
	id="lacks"
	tone="alt"
	kicker={t('features.system.lacks.kicker')}
	title={t('features.system.lacks.title', { system: system.name })}
>
	<dl class="column">
		{#each data.lacks as { why, features } (why)}
			<dt>{why}</dt>
			<dd>
				<ul class="names">
					{#each features as { id, name } (id)}<li {id}>{name}</li>{/each}
				</ul>
			</dd>
		{/each}
	</dl>
</Section>

<style>
	@layer page {
		.start {
			display: grid;
			gap: var(--gap);
			justify-items: center;
			padding-block: 1rem var(--gap-large);
		}

		.start .note,
		.start .actions {
			margin-block: 0;
		}

		.part {
			padding-block: var(--gap-large);
		}

		/* Inside the frame, not on it: the frame's largest width would count columns that do not fit. */
		.described {
			display: grid;
			gap: var(--gap-large);
			grid-template-columns: repeat(auto-fill, minmax(min(100%, 20rem), 1fr));
			padding-block-start: var(--gap);
		}

		h2 {
			border-block-end: var(--hairline) solid var(--line);
			font-size: var(--title-small);
			padding-block-end: 0.75rem;
		}

		.plain {
			color: var(--muted);
			display: grid;
			gap: 0.5rem;
			max-inline-size: 38rem;
		}

		/* A finger needs room around a link, wherever it stands. */
		a[href^='#'] {
			align-content: center;
			display: inline-block;
			min-block-size: var(--target);
			min-inline-size: var(--target);
			/* In the largest text, a long word breaks instead of leaving the window. */
			overflow-wrap: anywhere;
		}

		.chips {
			text-align: center;
		}

		.names {
			list-style: disc;
			padding-inline-start: 1.25rem;
		}

		dt {
			font-weight: 600;
			margin-block-start: 1.25rem;
		}

		dd {
			color: var(--muted);
			margin-inline-start: 0;
		}
	}
</style>
