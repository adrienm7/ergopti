<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergopti/history/+page.svelte -->

<script>
	import HistoryStep from '#lib/components/site/HistoryStep.svelte';
	import Opening from '#lib/components/site/Opening.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
	const intro = (id, part) => t(`history.series.${id}.${part}`);
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening
	title={t('history.heading')}
	lead={t('history.lead', { count: data.count })}
	parent={{ route: ROUTES.layout, label: t('products.layout') }}
/>

<Section
	kicker={t('history.reading.kicker')}
	title={t('history.reading.title')}
	lead={t('history.reading.lead')}
>
	<article class="column guide">
		<ul class="signs">
			<li class="changed">{t('history.reading.changed')}</li>
			<li class="layer">{t('history.reading.layer')}</li>
		</ul>
		<p>{t('history.reading.source')}</p>
		<p>{t('history.measured')}</p>
		<nav aria-label={t('history.index')}>
			<ul>
				{#each data.series as { id, steps } (id)}
					<li><a href="#{id}">{intro(id, 'kicker')}</a> ({steps.length})</li>
				{/each}
			</ul>
		</nav>
	</article>
</Section>

{#each data.series as { id, steps }, i (id)}
	<Section
		{id}
		tone={i % 2 ? '' : 'alt'}
		kicker={intro(id, 'kicker')}
		title={intro(id, 'title')}
		lead={intro(id, 'lead')}
	>
		{#if id === 'released'}
			<p class="next-page">
				<a class="more" {...link(ROUTES.layoutChanges)}>{intro(id, 'link')}</a>
			</p>
		{/if}
		<ol class="steps">
			{#each steps as step (step.id)}
				<HistoryStep {step} series={id} />
			{/each}
		</ol>
	</Section>
{/each}

<style>
	@layer page {
		.guide {
			margin-block-start: var(--gap-large);
			max-inline-size: 38rem;
		}

		.signs {
			display: grid;
			gap: 0.75rem;
			list-style: none;
			margin-block-end: 1.5rem;
			padding: 0;
		}

		.signs li {
			align-items: center;
			display: flex;
			gap: 0.75rem;
		}

		.signs li::before {
			block-size: 2rem;
			border: 0.1875rem solid var(--accent);
			border-radius: 0.375rem;
			color: var(--accent);
			content: '•' / '';
			flex: none;
			font-weight: 700;
			inline-size: 2rem;
			line-height: 1;
			padding-inline-start: 0.25rem;
		}

		.signs .layer::before {
			border-style: dashed;
			border-width: 0.125rem;
			content: '';
		}

		nav {
			margin-block-start: 1.5rem;
		}

		nav li {
			padding-block: 0.375rem;
		}

		.steps {
			list-style: none;
			margin-block-start: var(--gap-large);
			padding: 0;
		}
	}
</style>
