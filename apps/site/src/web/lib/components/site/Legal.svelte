<!-- apps/site/src/web/lib/components/site/Legal.svelte -->

<!-- A legal page in one language, with the way to its other version and the date of its last change. -->

<script>
	import '#lib/design/reading.css';
	import { resolve } from '$app/paths';
	import { translator } from '#lib/i18n/index.js';

	/** @type {{title: string, html: string, updated: string|null, language: string, other: {language: string, route: string}}} */
	let { title, html, updated, language, other } = $props();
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

		.legal :global(.prose h2) {
			font-size: var(--title-small);
		}
	}
</style>
