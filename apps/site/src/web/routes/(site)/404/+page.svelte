<!-- apps/site/src/web/routes/(site)/404/+page.svelte -->

<!--
Written as 404.html, the one page GitHub Pages answers any unknown address with,
under /fr too: it says the same thing in every language of the site.
-->

<script>
	import { resolve } from '$app/paths';
	import { translator } from '#lib/i18n/index.js';
	import { LANGUAGES, inLanguage } from '#lib/i18n/languages.js';
	import { ROUTES } from '#lib/navigation.js';

	const versions = LANGUAGES.map((language) => ({
		language,
		...translator(language),
		href: (route) => resolve(inLanguage(language, route).path)
	}));
</script>

<svelte:head>
	<title>{versions.map(({ t }) => t('notfound.title')).join(' · ')}</title>
	<meta name="robots" content="noindex" />
</svelte:head>

<div class="wrap lost" data-pagefind-ignore="all">
	<kbd class="cap">404</kbd>
	{#each versions as { language, t, href }, i (language)}
		<section lang={language}>
			<svelte:element this={i === 0 ? 'h1' : 'h2'}>{t('notfound.heading')}</svelte:element>
			<p class="lead">{t('notfound.lead')}</p>
			<div class="actions">
				<a class="button" href={href(ROUTES.home)}>{t('notfound.home')}</a>
				<a class="more" href={href(ROUTES.learn)}>{t('notfound.learn')}</a>
			</div>
		</section>
	{/each}
</div>

<style>
	@layer page {
		.lost,
		.lost section {
			display: grid;
			gap: 1.5rem;
			justify-items: center;
		}

		.lost {
			padding-block: var(--band);
			text-align: center;
		}

		.lost section + section {
			border-block-start: var(--hairline) solid var(--line);
			inline-size: 100%;
			margin-block-start: 1.5rem;
			padding-block-start: 3rem;
		}

		.lost :is(h1, h2) {
			font-size: var(--title);
		}

		.lost .cap {
			font-size: 1.75rem;
			min-block-size: 5rem;
			min-inline-size: 7rem;
		}
	}
</style>
