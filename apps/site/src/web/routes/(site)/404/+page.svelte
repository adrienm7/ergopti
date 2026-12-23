<!-- apps/site/src/web/routes/(site)/404/+page.svelte -->

<!-- Written as 404.html, the page GitHub Pages answers any unknown address with. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	const { t, link } = pageTranslator();
</script>

<svelte:head>
	<title>{t('notfound.title')}</title>
	<meta name="robots" content="noindex" />
</svelte:head>

<div class="wrap lost" data-pagefind-ignore="all">
	<kbd class="cap">404</kbd>
	<h1>{t('notfound.heading')}</h1>
	<p class="lead">{t('notfound.lead')}</p>
	<div class="actions">
		<a class="button" {...link(ROUTES.home)}>{t('notfound.home')}</a>
		<a class="more" {...link(ROUTES.learn)}>{t('notfound.learn')}</a>
	</div>
</div>

<style>
	@layer page {
		.lost {
			display: grid;
			gap: 1.5rem;
			justify-items: center;
			padding-block: var(--band);
			text-align: center;
		}

		.lost h1 {
			font-size: var(--title);
		}

		.lost .cap {
			font-size: 1.75rem;
			min-block-size: 5rem;
			min-inline-size: 7rem;
		}
	}
</style>
