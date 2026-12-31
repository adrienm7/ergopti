<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/features/[feature=feature]/+page.svelte -->

<!--
How one feature is used. Systems that do the same thing share their steps, and every way is on
the page without a script: the visitor's own only comes first.
-->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import PhonePictures from '#lib/components/site/PhonePictures.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import ThemedPictures from '#lib/components/site/ThemedPictures.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
	const stateOf = ({ word, since }) =>
		since ? t('features.guide.where.since', { word, version: since }) : word;
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle kicker={t('features.name')} title={data.name} lead={data.summary} />
<AppPages />

{#snippet notes(title, lines)}
	{#if lines.length > 0}
		<h3>{title}</h3>
		<ul>
			{#each lines as { systems, text } (`${systems}${text}`)}
				<li>
					{#if systems}<strong>{systems}</strong>{' – '}{/if}{text}
				</li>
			{/each}
		</ul>
	{/if}
{/snippet}

<Section kicker={t('features.guide.kicker')} title={t('features.guide.steps')}>
	<ul class="ways">
		{#each data.ways as { systems, title, steps } (title)}
			<li data-systems={systems.join(' ')}>
				<h3>{title}</h3>
				<ol>
					{#each steps as step (step)}<li>{step}</li>{/each}
				</ol>
			</li>
		{/each}
	</ul>
	<section class="column about">
		{@render notes(t('features.guide.tips'), data.tips)}
		{@render notes(t('features.guide.limits'), data.limits)}
		{#if data.details}<p>{data.details}</p>{/if}
		{#if data.example}<p>{t('features.system.example')} {data.example}</p>{/if}
	</section>
	{#if data.windows.length > 0}<ThemedPictures pictures={data.windows} wide />{/if}
	{#if data.pictures.length > 0}<PhonePictures pictures={data.pictures} />{/if}
</Section>

<Section
	tone="alt"
	kicker={t('features.guide.where.kicker')}
	title={t('features.guide.where.title')}
>
	<dl class="column">
		{#each data.states as state (state.id)}
			<dt>{state.name}</dt>
			<dd>
				{stateOf(state)}
				{#if state.why}<p>{state.why}</p>{/if}
			</dd>
		{/each}
	</dl>
	<p class="actions">
		<a class="more" {...link(ROUTES.features)}>{t('features.guide.all')}</a>
	</p>
</Section>

{#if data.related.length > 0}
	<Section kicker={t('features.guide.related.kicker')} title={t('features.guide.related.title')}>
		<ul class="chips">
			{#each data.related as { id, name, route } (id)}
				<li><a class="title-link" {...link(route)}>{name}</a></li>
			{/each}
		</ul>
	</Section>
{/if}

<style>
	@layer page {
		.ways {
			display: grid;
			gap: var(--gap-large);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 20rem), 1fr));
			justify-content: center;
			margin-block-start: var(--gap);
			margin-inline: auto;
			max-inline-size: 64rem;
		}

		/* The way of the visitor's system, known before the first paint, comes first. */
		:global([data-system='windows']) [data-systems~='windows'],
		:global([data-system='macos']) [data-systems~='macos'],
		:global([data-system='linux']) [data-systems~='linux'],
		:global([data-system='arm']) [data-systems~='linux'],
		:global([data-system='android']) [data-systems~='android'],
		:global([data-system='ios']) [data-systems~='ios'] {
			order: -1;
		}

		.ways > li {
			align-content: start;
			display: grid;
			gap: 0.75rem;
			inline-size: 100%;
			justify-self: center;
			max-inline-size: 39rem;
			text-align: start;
		}

		h3 {
			color: var(--ink);
			font-size: 1.1875rem;
			text-align: start;
		}

		ol,
		.about ul {
			display: grid;
			gap: 0.75rem;
			padding-inline-start: 1.5rem;
		}

		ol {
			list-style: decimal;
		}

		.about ul {
			color: var(--muted);
			list-style: disc;
		}

		li,
		p {
			text-align: start;
		}

		.about {
			color: var(--muted);
			display: grid;
			gap: 0.75rem;
			margin-block-start: var(--gap-large);
			max-inline-size: 39rem;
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
