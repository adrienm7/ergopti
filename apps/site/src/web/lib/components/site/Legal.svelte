<!-- apps/site/src/web/lib/components/site/Legal.svelte -->

<!-- A legal page in one language, with the way to its other version and the date of its last change. -->

<script>
	import '#lib/design/reading.css';
	import { resolve } from '$app/paths';
	import { translator } from '#lib/i18n/index.js';

	/** @type {{title: string, html: string, updated: string|null, draft: boolean, language: string, other: {language: string, route: string}}} */
	let { title, html, updated, draft, language, other } = $props();
	const { t } = translator();
	const day = (iso) =>
		new Intl.DateTimeFormat(language === 'en' ? 'en-GB' : language, {
			dateStyle: 'long',
			timeZone: 'Europe/Paris'
		}).format(new Date(iso));
</script>

<article class="wrap legal" lang={language}>
	<h1>{title}</h1>
	<p class="meta">
		{#if updated}
			{t(`legal.updated.${language}`)} <time datetime={updated}>{day(updated)}</time> ·
		{/if}
		<a href={resolve(other.route)} hreflang={other.language} lang={other.language}
			>{t(`legal.languages.${other.language}`)}</a
		>
	</p>
	{#if draft}<p class="draft"><strong>{t(`legal.draft.${language}`)}</strong></p>{/if}
	<section class="prose">{@html html}</section>
</article>

<style>
	@layer page {
		.legal {
			padding-block: clamp(2.5rem, 1.5rem + 3vw, 4.5rem) var(--band);
		}

		h1 {
			font-size: var(--title);
		}

		.meta {
			margin-block: 1rem 2.5rem;
		}

		.meta a {
			align-items: center;
			display: inline-flex;
			min-block-size: var(--target);
		}

		.draft {
			background: var(--tint);
			border-inline-start: 0.25rem solid var(--accent);
			margin-block-end: 2rem;
			max-inline-size: 38rem;
			padding: 1rem 1.25rem;
		}

		.legal :global(.prose h2) {
			font-size: var(--title-small);
		}
	}
</style>
