<!-- apps/site/src/web/lib/components/site/AppPages.svelte -->

<!-- The pages about the app, with the current one marked. -->

<script>
	import { page } from '$app/state';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES, isAt } from '#lib/navigation.js';

	const { t, link } = pageTranslator();
	const PAGES = [
		'app',
		'features',
		'expansion',
		'keys',
		'actions',
		'ai',
		'statistics',
		'phone',
		'settings',
		'help'
	];
	const name = (id) => t(id === 'app' ? 'products.app' : `${id}.name`);
</script>

<nav class="tabs wrap" aria-label={t('app.subnav.label')}>
	<ul>
		{#each PAGES as id (id)}
			<li>
				<a {...link(ROUTES[id])} aria-current={isAt(page.route.id, ROUTES[id]) ? 'page' : undefined}
					>{name(id)}</a
				>
			</li>
		{/each}
	</ul>
</nav>
