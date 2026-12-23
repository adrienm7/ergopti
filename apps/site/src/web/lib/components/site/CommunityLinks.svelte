<!-- apps/site/src/web/lib/components/site/CommunityLinks.svelte -->

<!-- GitHub and Discord by their marks and their names: plain links, nothing loaded from either. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';
	import { COMMUNITY } from '#lib/navigation.js';

	const { t } = pageTranslator();
</script>

<ul class="community-links">
	{#each Object.entries(COMMUNITY) as [id, href] (id)}
		<li>
			<a {href} rel="external">
				<svg class="mark" aria-hidden="true"><use href="#icon-{id}" /></svg>
				{t(`community.${id}.name`)}
			</a>
		</li>
	{/each}
</ul>
