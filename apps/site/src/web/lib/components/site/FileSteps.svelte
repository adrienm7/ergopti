<!-- apps/site/src/web/lib/components/site/FileSteps.svelte -->

<!-- The app's file for one system, then what to do with it, in order. js/downloads.js adds its size. -->

<script>
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { RELEASE_API } from '#lib/navigation.js';

	/** @type {{file: {href: string, names: string[]}, action: string, steps: string[]}} */
	let { file, action, steps } = $props();
	const { locale } = pageTranslator();
</script>

<svelte:head><script type="module" src={asset('js/downloads.js')}></script></svelte:head>

<p class="actions" data-release={RELEASE_API} data-locale={locale}>
	<a class="button" href={file.href} data-files={file.names.join(' ')}>{action}</a>
</p>
<ol class="column">
	{#each steps as step (step)}<li>{step}</li>{/each}
</ol>

<style>
	@layer components {
		.button {
			min-inline-size: min(100%, 18rem);
		}

		ol {
			display: grid;
			gap: 0.75rem;
			list-style: decimal;
			margin-block-start: var(--gap);
			padding-inline-start: 1.5rem;
		}
	}
</style>
