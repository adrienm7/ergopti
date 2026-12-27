<!-- apps/site/src/web/lib/components/site/Problems.svelte -->

<!-- The known problems of one system, folded: each with its answer, and what to type where it helps. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{ids: readonly string[], commands: Record<string, string>, values?: Record<string, string>}} */
	let { ids, commands, values } = $props();
	const { t } = pageTranslator();
</script>

<ul class="column">
	{#each ids as id (id)}
		<li>
			<details class="fold">
				<summary><h3>{t(`download.problems.items.${id}.question`)}</h3></summary>
				<p>{t(`download.problems.items.${id}.answer`, values)}</p>
				{#if commands[id]}<pre><code>{commands[id]}</code></pre>{/if}
			</details>
		</li>
	{/each}
</ul>

<style>
	@layer components {
		.fold h3 {
			font-size: 1.1875rem;
			/* A question that takes two lines is a title, not running text to justify. */
			text-align: start;
		}

		.fold p {
			color: var(--muted);
			padding-block-end: 1.25rem;
		}

		pre {
			background: var(--raised);
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius-small);
			margin-block-end: 1.25rem;
			overflow-wrap: anywhere;
			padding: 1rem;
			user-select: all;
			white-space: pre-wrap;
		}
	}
</style>
