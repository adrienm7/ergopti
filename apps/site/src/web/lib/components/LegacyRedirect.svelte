<!-- apps/site/src/web/lib/components/LegacyRedirect.svelte -->

<!--
==============================================================================
MODULE: Former Address
DESCRIPTION:
Prerendered page that forwards a former address of the site to its new home.
GitHub Pages serves the site without a server, so the redirect runs in the
page: an inline script (siteNavigation.js legacyForwardScript, written first
in the head by hooks.server.js so no download delays it) replaces the
location before anything renders and carries the anchor along. A meta
refresh covers visitors without JavaScript, and a link anyone else. Each route
that renders it sets csr = false: nothing writes history or loads modules while
the replacement is pending. A target may carry a query
(/lab/essayer?layout=ergopti), the visited address's own query added after it.
==============================================================================
-->

<script>
	import { resolve } from '$app/paths';
	import { LEGACY_PAGES, resolveWithQuery } from '#lib/js/siteNavigation.js';

	/** @type {{ from: keyof typeof LEGACY_PAGES }} */
	let { from } = $props();
	const legacy = LEGACY_PAGES[from];
	if (!legacy) throw new Error('LegacyRedirect: unknown former page ' + from);
	const target = resolveWithQuery(legacy.target, resolve);

	// The meta refresh is for visitors without JavaScript only, so it sits in
	// a noscript: parsed after the script's location.replace, it also fired
	// once the small redirect page had loaded and started a second navigation
	// that cancelled the first (WebKit then failed the redirect outright).
	const noScriptRefresh =
		'<noscript><meta http-equiv="refresh" content="0;url=' +
		target.replaceAll('&', '&amp;').replaceAll('"', '&quot;') +
		'" /></noscript>';
</script>

<svelte:head>
	<title>Page déplacée</title>
	<meta name="robots" content="noindex" />
	{@html noScriptRefresh}
</svelte:head>

<main lang="fr">
	<p>Cette page a déménagé : <a href={target}>suivre le lien</a>.</p>
</main>
