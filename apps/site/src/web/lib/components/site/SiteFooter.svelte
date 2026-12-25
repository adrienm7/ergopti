<!-- apps/site/src/web/lib/components/site/SiteFooter.svelte -->

<!-- The footer: every section, the community, the legal pages and the theme. -->

<script>
	import CommunityLinks from '#lib/components/site/CommunityLinks.svelte';
	import ThemeChoice from '#lib/components/site/ThemeChoice.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { FOOTER, LEGAL, ROUTES } from '#lib/navigation.js';

	/** @type {{counted: boolean}} Whether visits are counted. */
	let { counted } = $props();
	const { t, link } = pageTranslator();
</script>

<footer class="foot">
	<div class="wrap foot-row">
		<nav aria-label={t('site.footer.title')}>
			<ul>
				{#each FOOTER as name (name)}
					<li><a {...link(ROUTES[name])}>{t(`nav.${name}`)}</a></li>
				{/each}
			</ul>
			<CommunityLinks />
			<ul>
				{#each LEGAL as name (name)}
					<li><a {...link(ROUTES[name])}>{t(`nav.${name}`)}</a></li>
				{/each}
			</ul>
		</nav>
		<ThemeChoice />
		<p>
			{t('site.footer.licence')}
			{t('site.footer.privacy')}
			{#if counted}{t('site.footer.counted')}{/if}
		</p>
	</div>
</footer>
