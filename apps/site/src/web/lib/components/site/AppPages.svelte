<!-- apps/site/src/web/lib/components/site/AppPages.svelte -->

<!-- The pages about the app, with the current one marked. -->

<script>
	import { resolve } from '$app/paths';
	import { page } from '$app/state';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	const { t } = translator();
	const PAGES = ['expansion', 'ai', 'settings', 'help'];
</script>

<nav class="tabs wrap" aria-label={t('app.subnav.label')}>
	<ul>
		<li><a href={resolve(ROUTES.app)}>{t('products.app')}</a></li>
		{#each PAGES as id (id)}
			<li>
				<a
					href={resolve(ROUTES[id])}
					aria-current={page.url.pathname === ROUTES[id] ? 'page' : undefined}>{t(`${id}.name`)}</a
				>
			</li>
		{/each}
	</ul>
</nav>
