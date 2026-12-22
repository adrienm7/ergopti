<!-- apps/site/src/web/routes/(site)/ergopti/+page.svelte -->

<script>
	import Community from '#lib/components/site/Community.svelte';
	import { resolve } from '$app/paths';
	import LayeredBoard from '#lib/components/site/LayeredBoard.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES, TRY_LAYOUT } from '#lib/navigation.js';

	let { data } = $props();
	const { t, number } = translator();
	const FACTS = ['digits', 'french', 'symbols', 'keyboards'];
	const measure = (value, { unit, digits }) =>
		`${number(value, { minimumFractionDigits: digits })}${unit === '%' ? '%' : ` ${unit}`}`;
</script>

<svelte:head>{@html data.head}</svelte:head>

<div class="hero wrap">
	<h1>{t('products.layout')}</h1>
	<p class="tag">{t('layout.tag')}</p>
	<p class="lead">{t('layout.lead')}</p>
	<div class="actions">
		<a class="button" href="{resolve(ROUTES.download)}#layout">{t('layout.download')}</a>
		<a class="more" href={resolve(TRY_LAYOUT)}>{t('layout.try')}</a>
	</div>
	<LayeredBoard
		stage
		board={data.board}
		label={t('layout.board')}
		version={t('layout.version', { version: data.version })}
		route={ROUTES.layout}
	/>
</div>

<section class="band alt">
	<div class="wrap">
		<div class="intro">
			<h2>{t('layout.numbers.title')}</h2>
			<p class="lead">{t('layout.numbers.lead')}</p>
		</div>
		<ul class="numbers">
			{#each data.measures as row (row.id)}
				<li>
					<strong>{measure(row.ours, row)}</strong>
					{t(`layout.numbers.${row.id}`)}
					<small>{t('layout.numbers.against', { value: measure(row.theirs, row) })}</small>
				</li>
			{/each}
		</ul>
	</div>
</section>

<section class="band">
	<div class="wrap">
		<h2 class="wide">{t('layout.facts.title')}</h2>
		<ul class="features">
			{#each FACTS as id (id)}
				<li>
					<h3>{t(`layout.facts.${id}.title`)}</h3>
					<p>{t(`layout.facts.${id}.text`)}</p>
				</li>
			{/each}
		</ul>
	</div>
</section>

<section class="band night">
	<div class="wrap">
		<div class="intro">
			<h2>{t('layout.honest.title')}</h2>
			<p class="lead">{t('layout.honest.text')}</p>
			<div class="actions">
				<a class="more" href={resolve(ROUTES.compromises)}>{t('layout.honest.compromises')}</a>
				<a class="more" href={resolve(ROUTES.notFor)}>{t('layout.honest.not_for')}</a>
			</div>
		</div>
	</div>
</section>

<section class="band">
	<div class="wrap intro">
		<h2>{t('layout.next.title')}</h2>
		<p class="lead">{t('layout.next.text')}</p>
		<a class="more" href={resolve(ROUTES.compare)}>{t('layout.next.link')}</a>
	</div>
</section>

<Community />

<style>
	@layer page {
		.numbers {
			display: grid;
			gap: 2rem;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 14rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.numbers li {
			color: var(--muted);
		}

		.numbers strong {
			color: var(--ink);
			display: block;
			font-family: var(--display);
			font-size: var(--title);
			letter-spacing: -0.03em;
			line-height: 1.1;
		}

		.numbers small {
			display: block;
			font-size: var(--text-small);
			margin-block-start: 0.375rem;
		}
	}
</style>
