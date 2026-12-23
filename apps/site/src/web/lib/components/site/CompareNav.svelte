<!-- apps/site/src/web/lib/components/site/CompareNav.svelte -->

<!-- The three comparisons, with the current one marked. -->

<script>
	import { page } from '$app/state';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES, isAt } from '#lib/navigation.js';

	const { t, link } = pageTranslator();
	const PAGES = [
		{ id: 'layouts', route: ROUTES.compare },
		{ id: 'apps', route: ROUTES.compareApps },
		{ id: 'trainers', route: ROUTES.compareTrainers }
	];
</script>

<nav class="tabs wrap" aria-label={t('compare.subnav.label')}>
	<ul>
		{#each PAGES as { id, route } (id)}
			<li>
				<a {...link(route)} aria-current={isAt(page.route.id, route) ? 'page' : undefined}
					>{t(`compare.subnav.${id}`)}</a
				>
			</li>
		{/each}
	</ul>
</nav>
