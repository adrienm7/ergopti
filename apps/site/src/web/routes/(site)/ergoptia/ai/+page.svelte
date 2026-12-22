<!-- apps/site/src/web/routes/(site)/ergoptia/ai/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Scroller from '#lib/components/site/Scroller.svelte';
	import { translator } from '#lib/i18n/index.js';

	let { data } = $props();
	const { t, list } = translator();
	const DOES = ['continue', 'correct', 'rewrite'];
	const ENGINES = ['ollama', 'mlx', 'server'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('ai.heading')} lead={t('ai.lead')} />
<AppPages />

<section class="band wrap">
	<h2>{t('ai.does.title')}</h2>
	<ul class="features">
		{#each DOES as id (id)}
			<li>
				<h3>{t(`ai.does.items.${id}.title`)}</h3>
				<p>
					{t(`ai.does.items.${id}.text`, {
						ms: data.defaults.debounceMs,
						suggestions: data.defaults.numPredictions
					})}
				</p>
			</li>
		{/each}
	</ul>
</section>

<section class="band night">
	<div class="wrap">
		<h2>{t('ai.privacy.title')}</h2>
		<ul class="points">
			{#each list('ai.privacy.items') as item (item)}<li>{item}</li>{/each}
		</ul>
	</div>
</section>

<section class="band wrap">
	<h2>{t('ai.engines.title')}</h2>
	<h3>{t('ai.engines.local')}</h3>
	<ul class="features engines">
		{#each ENGINES as id (id)}
			<li class="card">
				<h4>{t(`ai.engines.${id}.name`)}</h4>
				<p>{t(`ai.engines.${id}.text`)}</p>
			</li>
		{/each}
	</ul>
	<section class="text">
		<h3>{t('ai.engines.remote')}</h3>

		<p>{t('ai.engines.remote_text', { count: data.providers.length })}</p>
		<p>
			<strong>{t('ai.engines.remote_warning', { characters: data.defaults.contextLength })}</strong>
		</p>
		<p>{t('ai.engines.keys')}</p>
		<details class="providers">
			<summary>{t('ai.engines.list')}</summary>
			<ul>
				{#each data.providers as name (name)}<li>{name}</li>{/each}
			</ul>
		</details>
	</section>
</section>

<section class="band alt">
	<div class="wrap">
		<h2>{t('ai.models.title')}</h2>
		<p class="text">
			{t('ai.models.lead', {
				models: data.models,
				makers: data.makers.length,
				smallest: data.range.min,
				largest: data.range.max
			})}
		</p>
		<Scroller label={t('ai.models.caption')}>
			<table class="matrix">
				<caption class="spoken">{t('ai.models.caption')}</caption>
				<thead>
					<tr>
						<th scope="col">{t('ai.models.maker')}</th>
						<th scope="col">{t('ai.models.families')}</th>
						<th scope="col">{t('ai.models.count')}</th>
						<th scope="col">{t('ai.models.sizes')}</th>
					</tr>
				</thead>
				<tbody>
					{#each data.makers as { name, families, models, range } (name)}
						<tr>
							<th scope="row">{name}</th>
							<td>{families}</td>
							<td>{models}</td>
							<td>{range ?? '–'}</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</Scroller>
	</div>
</section>

<section class="band wrap">
	<h2>{t('ai.profiles.title')}</h2>
	<p class="text">{t('ai.profiles.lead')}</p>
	<ul class="points">
		{#each data.profiles as label (label)}<li>{label}</li>{/each}
	</ul>
</section>

<style>
	@layer page {
		h2 {
			font-size: var(--title);
		}

		h3 {
			font-size: var(--title-small);
			margin-block-start: 2rem;
		}

		.features h3 {
			margin-block-start: 0;
		}

		h4 {
			font-size: 1.1875rem;
		}

		.engines {
			gap: var(--gap);
			margin-block-start: 1rem;
		}

		.text {
			margin-block-start: 1rem;
			max-inline-size: 38rem;
		}

		.text > p {
			margin-block-start: 0.75rem;
		}

		.points {
			display: grid;
			gap: 0.75rem;
			list-style: disc;
			margin-block-start: 1.5rem;
			max-inline-size: 38rem;
			padding-inline-start: 1.25rem;
		}

		details ul {
			columns: 12rem;
			padding-block-end: 1rem;
		}

		summary {
			align-content: center;
			cursor: pointer;
			min-block-size: var(--target);
		}
	}
</style>
