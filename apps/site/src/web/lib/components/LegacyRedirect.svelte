<!-- apps/site/src/web/lib/components/LegacyRedirect.svelte -->

<!--
==============================================================================
MODULE: Legacy Page Redirect
DESCRIPTION:
Prerendered page that forwards a former address of the site to its new home.
GitHub Pages serves the site without a server, so the redirect runs in the
page: an inline script (siteNavigation.js legacyForwardScript, written first
in the head by hooks.server.js so no download delays it) replaces the
location before anything renders and carries the anchor along; a meta
refresh covers visitors without JavaScript, and a client-side navigation
follows the same map once the page mounts. Each route that renders it sets
csr = false, so the prerendered page boots no client
app: nothing writes history or loads modules while the inline replacement is
pending (WebKit dropped the redirect under SvelteKit's start), and the mount
fallback runs only when the app itself navigates to a former address. A target
may carry a query (/lab/essayer?layout=ergopti), the visited address's own
query added after it.
==============================================================================
-->

<script>
	import { onMount } from 'svelte';
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { LEGACY_PAGES, legacyTarget, resolveWithQuery } from '#lib/js/siteNavigation.js';

	/** @type {{ from: keyof typeof LEGACY_PAGES }} */
	let { from } = $props();

	let legacy = $derived.by(() => {
		const entry = LEGACY_PAGES[from];
		if (!entry) throw new Error('LegacyRedirect: unknown former page ' + from);
		return entry;
	});

	// The meta refresh is for visitors without JavaScript only, so it sits in
	// a noscript: parsed after the script's location.replace, it also fired
	// once the small redirect page had loaded and started a second navigation
	// that cancelled the first (WebKit then failed the redirect outright).
	// Raw HTML, so hydration never walks into it.
	let noScriptRefresh = $derived(
		'<noscript><meta http-equiv="refresh" content="0;url=' +
			resolveWithQuery(legacy.target, resolve).replaceAll('&', '&amp;').replaceAll('"', '&quot;') +
			'" /></noscript>'
	);

	onMount(() => {
		if (window.__ergoptiLegacyRedirect) return;
		const [route, anchor] = legacyTarget(legacy, location.hash).split('#');
		goto(resolveWithQuery(route, resolve) + (anchor ? '#' + anchor : ''), { replaceState: true });
	});
</script>

<svelte:head>
	<title>Page déplacée</title>
	<meta name="robots" content="noindex" />
	{@html noScriptRefresh}
</svelte:head>

<section class="bloc-introduction">
	<p class="legacy-redirect">
		Cette page a déménagé : <a href={resolveWithQuery(legacy.target, resolve)}>suivre le lien</a>.
	</p>
</section>

<style>
	.legacy-redirect {
		text-align: center;
	}
</style>
