<!-- apps/site/src/web/lib/components/site/CompareNav.svelte -->

<!-- Every comparison, with the current one marked. -->

<script>
	import { page } from '$app/state';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { COMPARISONS, isAt } from '#lib/navigation.js';

	const { t, link } = pageTranslator();
</script>

<nav class="tabs wrap" aria-label={t('compare.subnav.label')}>
	<ul>
		{#each Object.entries(COMPARISONS) as [id, route] (id)}
			<li>
				<a {...link(route)} aria-current={isAt(page.route.id, route) ? 'page' : undefined}
					>{t(`compare.subnav.${id}`)}</a
				>
			</li>
		{/each}
	</ul>
</nav>
