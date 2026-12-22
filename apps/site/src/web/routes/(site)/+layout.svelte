<!-- apps/site/src/web/routes/(site)/+layout.svelte -->

<script>
	import '#lib/design/_generated/tokens.css';
	import interTight from '@fontsource-variable/inter-tight/files/inter-tight-latin-wght-normal.woff2?url';
	import '#lib/design/base.css';
	import '#lib/design/components.css';
	import SiteHeader from '#lib/components/site/SiteHeader.svelte';
	import SiteFooter from '#lib/components/site/SiteFooter.svelte';
	import { translator } from '#lib/i18n/index.js';

	let { children } = $props();
	const { t } = translator();
</script>

<svelte:head>
	<link rel="preload" href={interTight} as="font" type="font/woff2" crossorigin="anonymous" />
</svelte:head>

<a class="skip" href="#content">{t('site.skip')}</a>
<SiteHeader />
<main id="content" tabindex="-1" data-pagefind-body>
	{@render children()}
</main>
<SiteFooter />
