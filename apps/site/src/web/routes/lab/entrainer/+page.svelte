<!-- apps/site/src/web/routes/lab/entrainer/+page.svelte -->

<!--
==============================================================================
MODULE: Ergopti Lab — S'entraîner
DESCRIPTION:
The typing trainer tab of Ergopti Lab (maintainer, 2026-12-20): practise
typing with any layout the Lab knows, emulated from the physical keys. It
frames the shared page served as-is from {lab.ui}/layout_train/, in French,
handing on the visited address's ?layout= (Ergopti when it names none).
==============================================================================
-->

<script>
	import { asset } from '$app/paths';
	import { browser } from '$app/environment';
	import SiteFrame from '#lib/components/SiteFrame.svelte';

	/** The frame's address: French, and the layout the visited address names. */
	function trainSrc(page, search) {
		const query = new URLSearchParams({ lang: 'fr' });
		const layout = new URLSearchParams(search).get('layout');
		if (layout !== null && layout !== '') query.set('layout', layout);
		return page + '?' + query.toString();
	}

	// SiteFrame sets the address on the client only, so the visited query is known there.
	const frameSrc = trainSrc(
		asset('ergopti_plus/_shared/ui/layout_train/index.html'),
		browser ? location.search : ''
	);
</script>

<svelte:head>
	<title>S’entraîner à taper — Ergopti Lab</title>
	<meta
		name="description"
		content="Ergopti Lab : s’entraîner à taper avec Ergopti ou une autre disposition, même non installée, sur la rangée de repos, les mots fréquents ou des textes entiers"
	/>
</svelte:head>

<h1 class="studio-title">S’entraîner à taper</h1>
<SiteFrame class="studio-frame" title="Ergopti Lab — S’entraîner" src={frameSrc} />
