<!-- apps/site/src/web/routes/(site)/+layout.svelte -->

<script>
	import '#lib/design/_generated/tokens.css';
	import interTight from '@fontsource-variable/inter-tight/files/inter-tight-latin-wght-normal.woff2?url';
	import '#lib/design/base.css';
	import '#lib/design/components.css';
	import '#lib/design/settings.css';
	import { asset } from '$app/paths';
	import { page } from '$app/state';
	import SiteHeader from '#lib/components/site/SiteHeader.svelte';
	import ReadingSettings from '#lib/components/site/ReadingSettings.svelte';
	import SearchDialog from '#lib/components/site/SearchDialog.svelte';
	import SiteFooter from '#lib/components/site/SiteFooter.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES, isAt } from '#lib/navigation.js';

	let { children, data } = $props();
	const { t } = pageTranslator();
	const searching = $derived(isAt(page.route.id, ROUTES.search));
</script>

<svelte:head>
	{@html data.early}
	<link rel="preload" href={interTight} as="font" type="font/woff2" crossorigin="anonymous" />
	<script type="module" src={asset('js/site.js')}></script>
</svelte:head>

<a class="skip" href="#content">{t('site.skip')}</a>
{#if data.original}
	<p class="copy" data-pagefind-ignore="all">
		{t('site.copy.text')} <a href={data.original}>{t('site.copy.link')}</a>
	</p>
{/if}
<SiteHeader />
{#if page.data.workspace}
	<!-- A tool fills the screen under the header: its page never scrolls, so it has no footer. -->
	<main id="content" class="workspace" tabindex="-1">{@render children()}</main>
{:else}
	<main id="content" tabindex="-1" data-pagefind-body>
		{@render children()}
	</main>
	<SiteFooter counted={data.counter !== null} />
{/if}
<ReadingSettings />
{#if !searching}
	<SearchDialog />
{/if}
