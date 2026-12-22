<!-- apps/site/src/web/lib/components/site/SiteHeader.svelte -->

<!--
The header. On a narrow screen its menu is a popover the browser opens, closes
and announces without a script; where popovers are unknown the menu is simply
shown.
-->

<script>
	import { asset, resolve } from '$app/paths';
	import { page } from '$app/state';
	import { translator } from '#lib/i18n/index.js';
	import { HEADER, ROUTES } from '#lib/navigation.js';

	const { t } = translator();
	const isCurrent = (route) =>
		page.url.pathname === route || page.url.pathname.startsWith(`${route}/`);
</script>

<header class="top">
	<div class="wrap top-row">
		<a class="brand" href={resolve(ROUTES.home)} aria-label={t('site.home')}>
			<img src={asset('img/logo/logo_simple.svg')} alt="" width="24" height="24" />
			{t('site.name')}
		</a>
		<button class="settings-button" type="button" aria-haspopup="dialog" title={t('reading.title')}>
			<svg viewBox="0 0 24 24" width="24" height="24" aria-hidden="true">
				<g fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round">
					<circle cx="12" cy="12" r="10.75" />
					<path d="M6.5 9.25 12 10.5l5.5-1.25M12 10.5v4m-2.6 4.5 2.6-4.5 2.6 4.5" />
				</g>
				<circle cx="12" cy="6.75" r="1.5" fill="currentColor" />
			</svg>
			<span class="spoken">{t('reading.title')}</span>
		</button>
		<button class="menu-button" type="button" popovertarget="site-menu">{t('site.menu')}</button>
		<nav id="site-menu" class="menu" popover aria-label={t('nav.label')}>
			<ul>
				{#each HEADER as name (name)}
					<li>
						<a
							href={resolve(ROUTES[name])}
							aria-current={isCurrent(ROUTES[name]) ? 'page' : undefined}>{t(`nav.${name}`)}</a
						>
					</li>
				{/each}
			</ul>
		</nav>
	</div>
</header>
