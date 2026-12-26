<!-- apps/site/src/web/lib/components/site/Legal.svelte -->

<!-- A legal page, with the date of its last change. -->

<script>
	import '#lib/design/reading.css';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{title: string, html: string, updated: string|null}} */
	let { title, html, updated } = $props();
	const { t, locale } = pageTranslator();
	const day = (iso) =>
		new Intl.DateTimeFormat(locale, { dateStyle: 'long', timeZone: 'Europe/Paris' }).format(
			new Date(iso)
		);
</script>

<article class="wrap legal">
	<h1>{title}</h1>
	{#if updated}
		<p class="meta">{t('legal.updated')} <time datetime={updated}>{day(updated)}</time></p>
	{/if}
	<section class="prose">{@html html}</section>
</article>

<style>
	@layer page {
		.legal {
			display: grid;
			grid-template-columns: minmax(0, 35.5rem);
			justify-content: center;
			padding-block: clamp(2.5rem, 1.5rem + 3vw, 4.5rem) var(--band);
		}

		h1 {
			font-size: var(--title);
		}

		.meta {
			margin-block: 1rem 2.5rem;
		}

		/* One column: reading.css puts a text beside its contents, and this page has none. */
		.legal > .prose {
			grid-column: auto;
		}

		.legal :global(.prose h2) {
			font-size: var(--title-small);
		}
	}
</style>
