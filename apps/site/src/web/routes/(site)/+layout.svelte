<!-- apps/site/src/web/routes/(site)/+layout.svelte -->

<script>
	import '#lib/design/_generated/tokens.css';
	import interTight from '@fontsource-variable/inter-tight/files/inter-tight-latin-wght-normal.woff2?url';
	import '#lib/design/base.css';
	import '#lib/design/components.css';
	import '#lib/design/settings.css';
	import { asset } from '$app/paths';
	import SiteHeader from '#lib/components/site/SiteHeader.svelte';
	import ReadingSettings from '#lib/components/site/ReadingSettings.svelte';
	import SiteFooter from '#lib/components/site/SiteFooter.svelte';
	import { translator } from '#lib/i18n/index.js';

	let { children, data } = $props();
	const { t } = translator();
</script>

<svelte:head>
	{@html data.early}
	<link rel="preload" href={interTight} as="font" type="font/woff2" crossorigin="anonymous" />
	<script type="module" src={asset('js/site.js')}></script>
</svelte:head>

<a class="skip" href="#content">{t('site.skip')}</a>
<SiteHeader />
<main id="content" tabindex="-1" data-pagefind-body>
	{@render children()}
</main>
<SiteFooter counted={data.counter !== null} />
<ReadingSettings />
