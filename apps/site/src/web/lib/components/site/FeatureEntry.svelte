<!-- apps/site/src/web/lib/components/site/FeatureEntry.svelte -->

<!-- One feature on one system: what it does, an example, how it starts and its settings. -->

<script>
	import PhonePictures from '#lib/components/site/PhonePictures.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	/** @type {{feature: object, picture?: {scene: string, width: number, height: number}}} */
	let { feature, picture } = $props();
	const { t, link } = pageTranslator();
	const settings = $derived(feature.settings.length + feature.repeated);
	const facts = $derived(
		[
			feature.on === true && t('features.system.on'),
			feature.on === false && t('features.system.off'),
			feature.since && t('features.system.since', { version: feature.since })
		].filter(Boolean)
	);
	/** The name of a page: the app's own sections have one, the others go by their product. */
	const PRODUCTS = {
		lab: 'products.lab',
		layout: 'products.layout',
		layoutPlus: 'features.system.plus',
		trainer: 'products.trainer'
	};
	const pageName = (page) => t(PRODUCTS[page] ?? `${page}.name`);
</script>

<article id={feature.id}>
	<h3>{feature.name}</h3>
	<p>{feature.summary}</p>
	{#if feature.note}<p>{feature.note}</p>{/if}
	{#if feature.details}<p>{feature.details}</p>{/if}
	{#if feature.example}
		<p class="example">{t('features.system.example')} {feature.example}</p>
	{/if}
	{#if picture}<PhonePictures pictures={[picture]} />{/if}
	{#if facts.length > 0}<p class="facts">{facts.join(' · ')}</p>{/if}
	{#if feature.guide}
		<p>
			<a class="more" {...link(feature.guide)}>{t('features.guide.how', { name: feature.name })}</a>
		</p>
	{/if}
	{#if feature.page}
		<p>
			<a class="more" {...link(ROUTES[feature.page])}
				>{t('features.system.more', { page: pageName(feature.page) })}</a
			>
		</p>
	{/if}
	{#if settings > 0}
		<details class="options">
			<summary>{t('features.system.settings', { count: settings })}</summary>
			<ul>
				{#each feature.settings as { id, name } (id)}<li>{name}</li>{/each}
				{#if feature.repeated > 0}
					<li>{t('features.system.repeated', { count: feature.repeated })}</li>
				{/if}
			</ul>
		</details>
	{/if}
</article>

<style>
	@layer components {
		article {
			align-content: start;
			display: grid;
			gap: 0.625rem;
			/* Narrow columns: spread words would leave holes. */
			text-align: start;
		}

		h3 {
			font-size: 1.1875rem;
			text-align: start;
		}

		p {
			color: var(--muted);
			text-align: start;
		}

		p:first-of-type {
			color: var(--ink);
		}

		.example {
			background: var(--tint);
			border-radius: var(--radius);
			color: var(--ink);
			padding: 0.625rem 0.875rem;
		}

		.facts,
		.options {
			font-size: var(--text-small);
		}

		summary {
			align-content: center;
			color: var(--accent);
			cursor: pointer;
			min-block-size: var(--target);
		}

		ul {
			color: var(--muted);
			display: grid;
			gap: 0.375rem;
			list-style: disc;
			padding-inline-start: 1.25rem;
		}
	}
</style>
