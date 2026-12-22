<!-- apps/site/src/web/routes/ergoptia/+layout.svelte -->

<!--
==============================================================================
MODULE: Ergoptia Section Layout
DESCRIPTION:
Shell shared by the Ergoptia overview and its sub-pages: language selector,
the Ergoptia version, the local navigation between sub-pages and the sticky
download button. It bootstraps the shared page state once (language, OS
chrome style, GitHub release and repository signals), so moving between
sub-pages does not refetch them. Each sub-page renders only its own sections.
==============================================================================
-->

<script>
	import LegacyShell from '#lib/components/LegacyShell.svelte';
	import { onMount } from 'svelte';
	import { page } from '$app/state';
	import { resolve } from '$app/paths';
	import { getRelease } from '#lib/js/getGitHubRelease.js';
	import SubNav from '#lib/components/SubNav.svelte';
	import { ERGOPTIA_PAGES } from '#lib/js/siteNavigation.js';

	import './ergoptia.css';
	import { ui, restoreOS } from './state.svelte.js';
	import { i18n, t, restoreLang } from './i18n.svelte.js';
	import LangToggle from './LangToggle.svelte';
	import StickyCta from './StickyCta.svelte';

	let { children } = $props();

	let pathname = $derived(page.url.pathname.replace(/\/$/, ''));
	let items = $derived(
		ERGOPTIA_PAGES.map((entry) => ({
			href: resolve(entry.route),
			label: t(entry.label),
			current: pathname === resolve(entry.route)
		}))
	);
	// The installation page holds the real download section.
	let onInstallation = $derived(pathname === resolve('/ergoptia/installation'));

	// The page's language is the one it is read in (WCAG 3.1.1): a screen
	// reader reads the English page with English rules. The rest of the site is
	// French, so leaving these pages gives the document its French back.
	$effect(() => {
		document.documentElement.lang = i18n.lang;
		return () => {
			document.documentElement.lang = 'fr';
		};
	});

	onMount(async () => {
		restoreLang();
		restoreOS();
		ui.release = await getRelease();

		// Live GitHub trust signals (stars + licence). Best-effort: if the
		// unauthenticated API is rate-limited or offline, the badges stay hidden.
		try {
			const r = await fetch('https://api.github.com/repos/adrienm7/ergopti');
			if (r.ok) {
				const d = await r.json();
				ui.repo = { stars: d.stargazers_count ?? 0, license: d.license?.spdx_id || '' };
			}
		} catch (_) {
			/* ignore — trust badges are optional */
		}
	});
</script>

<svelte:head>
	<!-- The GitHub star badge fetches on mount — warm the connection up front -->
	<link rel="preconnect" href="https://api.github.com" crossorigin="anonymous" />
</svelte:head>

<LegacyShell>
	<!--
  The site-wide layout scans #main-content for heading ids, and tocbot looks
  for #page-toc; the Ergoptia pages have no table of contents, so hidden
  stubs keep those owners satisfied.
-->
	<div id="main-content" class="ep-shell">
		<div id="page-toc-pc" style="display: none">
			<div id="page-toc"></div>
		</div>

		<main class="ep-main">
			<div class="ep-root">
				<header class="ep-topbar">
					<LangToggle />
					<p class="ep-version" aria-live="polite">
						{#if ui.release}Ergoptia {ui.release.tag}{/if}
					</p>
				</header>
				<SubNav label={t('Pages d’Ergoptia')} {items} />

				{@render children()}

				<div class="ep-endspace"></div>
			</div>
		</main>

		{#if !onInstallation}<StickyCta />{/if}
	</div>
</LegacyShell>

<style>
	.ep-topbar {
		align-items: center;
		display: flex;
		flex-wrap: wrap;
		gap: 14px;
		justify-content: space-between;
		margin: 10px auto 0;
		max-width: 1140px;
		padding-inline: clamp(16px, 4vw, 48px);
	}

	/* The page's faint ink, 7:1 on its lightest blue (WCAG 1.4.6): 0.7 read
	   7.1:1 on its pixels here and below 7:1 on the Linux runner. */
	.ep-version {
		color: var(--ink-faint);
		font-size: 0.85rem;
		margin: 0;
	}

	.ep-endspace {
		height: clamp(56px, 8vw, 110px);
	}
</style>
