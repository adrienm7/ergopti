<!-- apps/site/src/web/lib/components/site/Expansions.svelte -->

<!-- A few abbreviations: the keys to press, then the text they become. -->

<script>
	import Keys from '#lib/components/site/Keys.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{entries: {keys: string[], output: string}[]}} */
	let { entries } = $props();
	const { t } = pageTranslator();
</script>

<ul class="expansions">
	{#each entries as { keys, output } (output)}
		<li>
			<Keys {keys} />
			<span class="arrow" role="img" aria-label={t('app.expansion.becomes')}>→</span>
			<samp>{output}</samp>
		</li>
	{/each}
</ul>

<style>
	@layer components {
		.expansions {
			display: grid;
			gap: 0.75rem;
			inline-size: 100%;
			margin: var(--gap-large) auto 0;
			max-inline-size: 42rem;
		}

		.expansions li {
			align-items: center;
			background: var(--raised);
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius);
			display: grid;
			gap: 0.5rem clamp(0.625rem, 3vw, 1.25rem);
			grid-template-columns: minmax(0, 1.35fr) auto minmax(0, 1fr);
			padding: 1rem clamp(1rem, 4vw, 1.5rem);
		}

		.expansions samp {
			font-family: inherit;
			font-size: 1.1875rem;
			font-weight: 600;
		}

		.arrow {
			color: var(--accent);
			font-size: 1.25rem;
			position: relative;
		}
	}
</style>
