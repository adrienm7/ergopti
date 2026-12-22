<!-- apps/site/src/web/lib/components/site/Opening.svelte -->

<!-- The top of a page of the reading part: where it sits, its title and its lead. -->

<script>
	import serif from '@fontsource/instrument-serif/files/instrument-serif-latin-400-normal.woff2?url';
	import '#lib/design/reading.css';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{title: string, lead: string, parent?: {route: string, label: string}}} */
	let { title, lead, parent } = $props();
	const { link } = pageTranslator();
</script>

<svelte:head>
	<link rel="preload" href={serif} as="font" type="font/woff2" crossorigin="anonymous" />
</svelte:head>

<header class="opening wrap">
	{#if parent}
		<p class="crumb"><a {...link(parent.route)}>{parent.label}</a></p>
	{/if}
	<h1>{title}</h1>
	<p class="lead">{lead}</p>
</header>
