<!-- apps/site/src/web/lib/components/site/SiteHeader.svelte -->

<!--
The header. On a narrow screen its menu is a popover the browser opens, closes
and announces without a script, and the three bars of its button turn into a
cross while it is open; where popovers are unknown the menu is simply
shown. The search is a link to its page, which js/site.js turns into a dialog.
-->

<script>
	import { asset } from '$app/paths';
	import { page } from '$app/state';
	import CommunityIcons from '#lib/components/site/CommunityIcons.svelte';
	import CommunityLinks from '#lib/components/site/CommunityLinks.svelte';
	import LanguageChoice from '#lib/components/site/LanguageChoice.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { HEADER, ROUTES, isAt, isUnder } from '#lib/navigation.js';

	const { t, link } = pageTranslator();
	/** The keys that open the search, as each computer writes them. */
	const SEARCH_KEYS = { windows: 'Ctrl K', linux: 'Ctrl K', macos: '⌘ K' };
	const isCurrent = (route) => isAt(page.route.id, route) || isUnder(page.route.id, route);
</script>

<CommunityIcons />
<header class="top">
	<div class="wrap top-row">
		<a class="brand" {...link(ROUTES.home)} aria-label={t('site.home')}>
			<img src={asset('img/logo/logo_simple.svg')} alt="" width="24" height="24" />
			{t('site.name')}
		</a>
		<LanguageChoice />
		<button
			class="settings-button"
			type="button"
			aria-haspopup="dialog"
			aria-label={t('reading.title')}
			title={t('reading.title')}
		>
			<svg viewBox="0 0 24 24" width="24" height="24" aria-hidden="true">
				<g fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round">
					<circle cx="12" cy="12" r="10.75" />
					<path d="M6.5 9.25 12 10.5l5.5-1.25M12 10.5v4m-2.6 4.5 2.6-4.5 2.6 4.5" />
				</g>
				<circle cx="12" cy="6.75" r="1.5" fill="currentColor" />
			</svg>
		</button>
		<a
			class="search-button"
			{...link(ROUTES.search)}
			aria-current={isCurrent(ROUTES.search) ? 'page' : undefined}
			title={t('nav.search')}
		>
			<svg viewBox="0 0 24 24" width="24" height="24" role="img" aria-label={t('nav.search')}>
				<g fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round">
					<circle cx="10.5" cy="10.5" r="7" />
					<path d="m15.75 15.75 5.5 5.5" />
				</g>
			</svg>
			{#each Object.entries(SEARCH_KEYS) as [system, keys] (system)}
				<kbd data-for={system} aria-hidden="true">{keys}</kbd>
			{/each}
		</a>
		<button class="menu-button" type="button" popovertarget="site-menu">
			<svg class="bars" aria-hidden="true"></svg>
			{t('site.menu')}
		</button>
		<nav id="site-menu" class="menu" popover aria-label={t('nav.label')}>
			<button class="menu-close" type="button" popovertarget="site-menu" popovertargetaction="hide">
				{t('site.close_menu')}
				<svg viewBox="0 0 24 24" width="24" height="24" aria-hidden="true">
					<path
						d="m6 6 12 12M18 6 6 18"
						fill="none"
						stroke="currentColor"
						stroke-width="2"
						stroke-linecap="round"
					/>
				</svg>
			</button>
			<ul>
				{#each HEADER as name (name)}
					<li>
						<a {...link(ROUTES[name])} aria-current={isCurrent(ROUTES[name]) ? 'page' : undefined}
							>{t(`nav.${name}`)}</a
						>
					</li>
				{/each}
			</ul>
			<CommunityLinks />
			<p><a class="button" {...link(ROUTES.download)}>{t('nav.download')}</a></p>
		</nav>
	</div>
</header>
