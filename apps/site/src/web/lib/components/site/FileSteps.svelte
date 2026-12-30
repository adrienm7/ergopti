<!-- apps/site/src/web/lib/components/site/FileSteps.svelte -->

<!-- The app's file for one system, then what to do with it, in order. js/downloads.js adds its size. -->

<script>
	import { asset } from '$app/paths';
	import AppFile from './AppFile.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { RELEASE_API } from '#lib/navigation.js';

	/** @type {{file: {id: string, href: string, files: string[], optional?: boolean, stage?: string|null}, steps: string[]}} */
	let { file, steps } = $props();
	const { locale } = pageTranslator();
</script>

<svelte:head><script type="module" src={asset('js/downloads.js')}></script></svelte:head>

<p class="actions stacked" data-release={RELEASE_API} data-locale={locale}>
	<AppFile {...file} />
</p>
<ol class="column">
	{#each steps as step (step)}<li>{step}</li>{/each}
</ol>

<style>
	@layer components {
		.actions > :global(.button) {
			min-inline-size: min(100%, 18rem);
		}

		ol {
			display: grid;
			gap: 0.75rem;
			list-style: decimal;
			margin-block-start: var(--gap);
			/* Eighty characters a line at the most, for narrow letters too. */
			max-inline-size: 39rem;
			padding-inline-start: 1.5rem;
		}
	}
</style>
