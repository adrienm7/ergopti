<!-- apps/site/src/web/routes/(site)/docs/[page]/+page.svelte -->

<script>
	import '#lib/design/reading.css';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<article class="wrap documentation" data-pagefind-filter="section:docs">
	<header class="prose">
		<p class="crumb"><a {...link(ROUTES.docs)}>{t('nav.docs')}</a></p>
		<h1>{data.title}</h1>
		{@html data.intro}
	</header>
	{#each data.sections as { id, heading, html } (id)}
		<section class="prose">
			<h2 {id}>{heading}</h2>
			{@html html}
		</section>
	{/each}
	<p><a class="more" href={data.source}>{t('docs.source')}</a></p>
</article>

<style>
	@layer page {
		.documentation {
			display: grid;
			gap: 2.5rem;
			grid-template-columns: minmax(0, 35.5rem);
			justify-content: center;
			padding-block: clamp(2.5rem, 1.5rem + 3vw, 4rem) var(--band);
		}

		/* One column: reading.css puts a text beside its contents, and this page has none. */
		.documentation > .prose {
			grid-column: auto;
		}

		/* The paths these texts name are too long for justified lines. */
		.documentation :global(:is(p, li)) {
			text-align: start;
		}

		h1 {
			font-size: clamp(1.75rem, 1.2rem + 2.4vw, 3rem);
			margin-block-start: 0;
			overflow-wrap: anywhere;
		}

		h2 {
			font-size: 1.75rem;
			margin-block: 0;
		}
	}
</style>
