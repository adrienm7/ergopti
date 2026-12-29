<!-- apps/site/src/web/lib/components/site/SystemLinks.svelte -->

<!-- The page of the features of each system, with how many it has. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{systems: {id: string, name: string, stage: string|null, published: boolean, count: number, route: string}[]}} */
	let { systems } = $props();
	const { t, link } = pageTranslator();
</script>

<ul class="systems">
	{#each systems as { id, name, stage, published, count, route } (id)}
		<li>
			<a {...link(route)}>
				<strong>{stage ? t('features.systems.stage', { name, stage }) : name}</strong>
				<small
					>{published
						? t('features.systems.count', { count })
						: t('features.systems.coming')}</small
				>
			</a>
		</li>
	{/each}
</ul>

<style>
	@layer components {
		.systems {
			display: grid;
			gap: 0.75rem;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 11rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		/* The few words of a card are no running text: justified, a label that wraps spreads its words. */
		li {
			text-align: start;
		}

		a {
			background: var(--raised);
			block-size: 100%;
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius);
			color: var(--ink);
			display: grid;
			gap: 0.25rem;
			min-block-size: var(--target);
			padding: 1rem;
			text-decoration: none;
		}

		a:hover strong {
			text-decoration: underline;
		}

		strong {
			color: var(--accent);
		}

		small {
			color: var(--muted);
			font-size: var(--text-small);
		}
	}
</style>
