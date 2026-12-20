<!-- apps/site/src/web/routes/lab/ergotype/+page.svelte -->

<!--
==============================================================================
MODULE: Typing Trainer Tab
DESCRIPTION:
The typing trainer, a product of its own shown beside the Lab's tabs
(maintainer, 2026-12-20): practise typing with any layout the Lab knows,
emulated from the physical keys. It frames the trainer app's page served
as-is from {lab.ui}/ergotype/ (the trainer app and its engine package), in
French, handing on the visited address's ?layout= (Ergopti when it names
none). Its name comes from manifest/products.json.
==============================================================================
-->

<script>
	import { asset } from '$app/paths';
	import { browser } from '$app/environment';
	import SiteFrame from '#lib/components/SiteFrame.svelte';
	import productsManifest from '#manifest/products.json';
	import repoPaths from '#manifest/paths.json';
	import { publicRoot } from '#lib/publicRoot.js';

	const name = productsManifest.products.trainer.current.display;
	const lab = productsManifest.products.lab.current.display;

	/** The frame's address: French, and the layout the visited address names. */
	function trainSrc(page, search) {
		const query = new URLSearchParams({ lang: 'fr' });
		const layout = new URLSearchParams(search).get('layout');
		if (layout !== null && layout !== '') query.set('layout', layout);
		return page + '?' + query.toString();
	}

	// SiteFrame sets the address on the client only, so the visited query is known there.
	const frameSrc = trainSrc(
		asset(`${publicRoot(repoPaths, 'lab.ui')}/ergotype/index.html`),
		browser ? location.search : ''
	);
</script>

<svelte:head>
	<title>{name} — s’entraîner à taper — {lab}</title>
	<meta
		name="description"
		content="{name} : s’entraîner à taper avec Ergopti ou une autre disposition, même non installée, sur la rangée de repos, les mots fréquents ou des textes entiers"
	/>
</svelte:head>

<h1 class="studio-title">{name} — s’entraîner à taper</h1>
<SiteFrame class="studio-frame" title="{lab} — {name}" src={frameSrc} />
