<script>
	import Ergopti from './Ergopti.svelte';
	import A11ySettings from './A11ySettings.svelte';

	import { page } from '$app/state';
	import { asset, resolve } from '$app/paths';

	import { loadLayoutModels, setLayoutModels } from '#lib/keyboard/siteKeyboard.js';
	import { version, layout, versionsList, layoutsList, discordLink } from '#lib/stores_infos.js';
	import { PRODUCTS, isInSection } from '#lib/js/siteNavigation.js';

	// Whether the narrow-screen menu is open; the menu button's aria-expanded
	// and the CSS that unfolds #menu both read it.
	let menuOpen = $state(false);

	function closeMenu() {
		menuOpen = false;
		const reference = document.getElementById('clavier-ref');
		if (reference) reference.style.zIndex = '-999'; /* Si le clavier était ouvert, on le ferme */
		document.body.style.overflowY = 'visible';
	}

	function toggleMenu() {
		menuOpen = !menuOpen;
		toggleOverflowMenu();
	}

	/** Escape closes the open menu and gives the focus back to its button (WCAG 2.1.2). */
	function closeMenuOnEscape(event) {
		if (event.key !== 'Escape' || !menuOpen) return;
		closeMenu();
		document.getElementById('menu-btn').focus();
	}

	function toggleOverflowMenu() {
		const siteWidth = document.documentElement.clientWidth;
		const toc = document.querySelector('#page-toc');
		const tocPc = document.querySelector('#page-toc-pc');
		const tocMobile = document.querySelector('#page-toc-mobile');

		// Si le menu est ouvert et que la largeur de l'écran est inférieure ou égale à 1280px
		if (menuOpen && siteWidth <= 1280) {
			document.body.style.overflowY = 'hidden';
		} else {
			document.body.style.overflowY = 'visible';
		}

		// Pages without a table of contents (home, overviews, Lab) have nothing to move.
		hasToc = Boolean(toc && tocPc);
		if (!hasToc) return;

		// Changement de l'emplacement du menu de la page selon qu’on soit sur pc ou mobile
		if (siteWidth <= 1280) {
			tocMobile.appendChild(toc);
		} else {
			tocPc.appendChild(toc);
		}
	}

	let hasToc = $state(true);

	/** @type {HTMLElement | undefined} */
	let tocMobile = $state();

	// A link of the moved table of contents closes the menu. The links are
	// tocbot's, so the click is caught on their container: a link activated
	// from the keyboard fires the same click.
	$effect(() => {
		if (!tocMobile) throw new Error('Header: the mobile table of contents is not bound');
		const element = tocMobile;
		const onClick = (event) => {
			if (event.target instanceof Element && event.target.closest('a')) closeMenu();
		};
		element.addEventListener('click', onClick);
		return () => element.removeEventListener('click', onClick);
	});

	// Exécuter la fonction après la mise à jour et au redimensionnement
	$effect(() => {
		page.url.pathname;
		toggleOverflowMenu();
		window.addEventListener('resize', toggleOverflowMenu);

		return () => {
			window.removeEventListener('resize', toggleOverflowMenu);
		};
	});

	/** @type {HTMLElement | undefined} */
	let headerElement = $state();

	// The header is at least --header-height tall and grows with the text
	// (200 % text, wide spacing, a narrow window): what sits under it (the
	// sticky table of contents, the narrow-screen banner, anchored headings)
	// offsets by its measured height, --header-offset, not by that minimum.
	// The new offset is written on the next frame, never inside the observer:
	// it resizes the Lab shell, which shows or hides the page's classic
	// scrollbar (WebKit, desktop Chrome on Windows and Linux) and so changes the
	// header's width in the same rendering step; the browser then reports a
	// « ResizeObserver loop completed with undelivered notifications » error.
	$effect(() => {
		if (!headerElement) throw new Error('Header: the header element is not bound');
		const root = document.documentElement;
		let written = '';
		let frame = 0;
		const observer = new ResizeObserver(([entry]) => {
			const offset = entry.borderBoxSize[0].blockSize + 'px';
			cancelAnimationFrame(frame);
			frame = requestAnimationFrame(() => {
				if (offset === written) return;
				written = offset;
				root.style.setProperty('--header-offset', offset);
			});
		});
		observer.observe(headerElement);
		return () => {
			observer.disconnect();
			cancelAnimationFrame(frame);
			root.style.removeProperty('--header-offset');
		};
	});

	function isCurrent(route) {
		return isInSection(page.url.pathname, resolve(route));
	}

	// The layout version selector belongs to the Disposition Ergopti pages only.
	let onLayoutPages = $derived(isCurrent('/ergopti'));

	$effect(() => {
		loadLayoutModels($version, $layout)
			.then((models) => {
				setLayoutModels(models);
			})
			.catch((error) => {
				console.error('[Header] The layout of the keyboards did not load:', error);
			});
	});
</script>

<svelte:window onkeydown={closeMenuOnEscape} />

<header lang="fr" bind:this={headerElement}>
	<div id="ergopti-header">
		<!-- The logo's text alternative names the link: a link holding only an
		     image is named by its alt (WCAG 1.1.1, 2.4.4, H30). -->
		<a href={resolve('/')}>
			<img src={asset('img/logo/logo.svg')} class="logo" alt="Ergopti, page d’accueil" />
		</a>
		<div id="ergopti-title">
			<strong class="no-gradient text-white">
				<a href={resolve('/')} aria-label="Ergopti, page d’accueil">
					<Ergopti></Ergopti>
				</a>
				<span class="min-width-400">
					{#if onLayoutPages}
						<!-- Each list shows its label: a name read by screen readers
						     only left speech and sighted users without one (WCAG
						     3.3.2, 2.5.3); each name starts with it. -->
						<label class="selection-label" for="layout-selection">Disposition</label>
						<select
							id="layout-selection"
							bind:value={$layout}
							aria-label="Disposition affichée par les claviers"
						>
							{#each layoutsList as l}
								<option value={l.id}>{l.label}</option>
							{/each}
						</select>
						<label class="selection-label" for="version-selection">Version</label>
						<select
							id="version-selection"
							disabled={$layout !== 'ergopti'}
							bind:value={$version}
							aria-label="Version de la Disposition Ergopti"
						>
							{#each versionsList as v}
								<option value={v}>{v}</option>
							{/each}
						</select>
						<a
							href={resolve('/ergopti/informations') + '#changelog'}
							aria-label="Voir l’historique des versions de la Disposition Ergopti"
							style="position:relative; left:-0.1em; top:-0.65em; font-size:0.8em"
						>
							<i class="icon-circle-info" aria-hidden="true"
								><span class="path1"></span><span class="path2"></span></i
							>
						</a>
					{/if}
				</span>
			</strong>
			<!-- A tagline, not a paragraph: the wide spacing setting's 2 em under
			     each paragraph would make the wrapped header taller still. -->
			<div id="ergopti-subtitle">
				<strong class="min-width-300" style="font-size:1.1em"
					>Optimisation de l’ergonomie clavier</strong
				>
			</div>
		</div>
	</div>
	<A11ySettings />
	<button
		class="menu-btn"
		type="button"
		id="menu-btn"
		aria-label="Menu"
		aria-controls="menu"
		aria-expanded={menuOpen}
		onclick={toggleMenu}
	></button>
	<label class="menu-icon" for="menu-btn"><span class="navicon" aria-hidden="true"></span></label>
	<nav id="menu" aria-label="Menu du site">
		<div id="menu-pages">
			{#each PRODUCTS as product (product.id)}
				<a
					href={resolve(product.route)}
					onclick={closeMenu}
					data-product={product.id}
					aria-current={isCurrent(product.route) ? 'page' : undefined}
				>
					<img class="product-icon" src={asset(product.icon)} alt="" width="22" height="22" />
					<span class="title">
						{product.menuLabel}
					</span>
				</a>
			{/each}
		</div>
		<div id="menu-page-content">
			{#if hasToc}
				<p id="menu-page-content-title">Contenu de la page</p>
				<hr />
				<br />
			{/if}
			<div id="page-toc-mobile" bind:this={tocMobile}></div>
			<div class="links">
				<a href="https://github.com/adrienm7/ergopti" target="_blank">
					GitHub <i class="icon-github" aria-hidden="true" style="transform: scale(0.927536)"></i>
				</a>
				<span aria-hidden="true"> — </span>
				<a href={discordLink} target="_blank">
					Discord
					<i class="icon-discord" aria-hidden="true"></i>
				</a>
			</div>
		</div>
	</nav>
	<!-- After the menu, as on the new pages: the same links in the same order (WCAG 3.2.3). -->
	<div class="community">
		<a href="https://github.com/adrienm7/ergopti" target="_blank" aria-label="GitHub">
			<i class="icon-github" aria-hidden="true"></i>
		</a>
		<a href={discordLink} target="_blank" aria-label="Discord">
			<i class="icon-discord" aria-hidden="true"></i>
		</a>
	</div>
</header>
<!-- Room for the banner, fixed under the header on narrow screens. -->
<div style="height: var(--banner-height);"></div>

<style>
	:root {
		--header-color: rgba(0, 0, 0, 0.8);
		--header-color-mobile: rgba(0, 18, 30, 0.975);
		--couleur-liens-header: rgba(255, 255, 255, 0.9);
		--hauteur-element-menu-mobile: 30px;
		--items-menu-spacing: clamp(4px, 0.8vw, 25px);
		--menu-separators-color: rgb(200, 233, 255);
		--marge-fenetre: var(--marge-bords-menu);
		--header-height: clamp(70px, 5.5vw, 120px);
		/* The header's real height, measured once the page runs (the effect
		   above); until then the header is at its minimum height. */
		--header-offset: var(--header-height);
		--couleur-icone-hamburger: white;
		--marge-bords-menu: clamp(15px, 1vw, 50px);
		--longueur-traits-hamburger: 18px;
	}

	/* Sticky in the page's flow and at least --header-height tall, not fixed
	   at that height over a spacer of the same height: with 200 % text or the
	   wide spacing the title wrapped out of a fixed box, above the window and
	   over the page (tools/test/browser/site-reading.cjs).
	   It wraps: with 200 % text on a phone the title alone fills the width, so
	   the accessibility button and the menu icon go to a second row, right
	   aligned by the button's auto margin, instead of past the window's edge
	   where the whole page scrolled sideways (WCAG 1.4.10, the « reflow »
	   check of site-reading.cjs). */
	header {
		align-items: center;
		backdrop-filter: blur(30px);
		background-color: var(--header-color);
		box-shadow: 0px 0px 5px 2px var(--couleur-ombre);
		display: flex;
		flex-wrap: wrap;
		justify-content: space-between;
		margin: 0;
		min-height: var(--header-height);
		padding: 0;
		position: sticky;
		top: 0;
		z-index: 100;
	}
	header a {
		color: var(--couleur-liens-header);
		font-size: 1.1rem;
		text-decoration: none;
	}

	@layer page {
		/* On a narrow screen the folded menu holds them. */
		.community {
			display: none;
		}

		.community a {
			align-items: center;
			display: flex;
			justify-content: center;
			min-block-size: 2.75rem;
			min-inline-size: 2.75rem;
		}

		@media (min-width: 80.0625rem) {
			.community {
				display: flex;
				padding-inline-end: var(--marge-bords-menu);
			}
		}
	}

	.links {
		text-align: center;
	}
	.links a {
		display: inline !important;
		font-size: 1em !important;
	}

	/*
=============================
======= Ergopti title =======
=============================
*/

	/* Alone on its row, the title may still be wider than the window (the
	   logo and one long word at 200 % text): it shrinks and breaks that word
	   rather than overflow, as a flex item's min-content would make it. */
	#ergopti-header {
		align-items: center;
		display: flex;
		margin-left: calc(0.125 * var(--header-height));
		min-width: 0;
	}

	#ergopti-header .logo {
		height: calc(0.85 * var(--header-height));
		margin-top: calc(0.05 * var(--header-height));
	}

	#ergopti-header #ergopti-title {
		margin-left: calc(0.1 * var(--header-height));
		margin-top: 1px; /* Looks better as the (i) takes vertical space */
		min-width: 0;
		overflow-wrap: break-word;
	}

	/* Below the 44 px selects of the title row: at no margin its glyphs ran
	   6 px into their bottom borders (measured by the site gate's pixel
	   contrast check, WCAG 1.4.6). */
	#ergopti-header #ergopti-subtitle {
		font-size: 0.85em;
		margin: 0.45em 0 0;
	}

	.min-width-300,
	.min-width-400 {
		display: none;
	}
	@media (min-width: 300px) {
		.min-width-300 {
			display: inline;
		}
	}
	@media (min-width: 400px) {
		.min-width-400 {
			display: inline;
		}
	}

	.selection-label {
		font-size: 0.7em;
		font-weight: normal;
		margin-left: 0.3em;
	}

	#layout-selection,
	#version-selection {
		border: 1px solid rgb(0, 76, 139);
		border-radius: 5px;
		color: white;
		margin: 0;
		margin-bottom: -4px;
		padding: 4px;
		padding-bottom: 2px;
		padding-top: 1px;
	}

	#layout-selection option,
	#version-selection option {
		background-color: black;
		color: white;
		font-style: normal;
		font-weight: normal;
	}

	/*
==========================
======= Menu style =======
==========================
*/

	/* Hidden from sight but not from the keyboard: on a narrow screen it is the
	   only way to open the menu, and its focus ring is drawn on the hamburger. */
	header .menu-btn {
		height: 1px;
		margin: -1px;
		opacity: 0;
		overflow: hidden;
		position: absolute;
		width: 1px;
	}

	/* The wide-screen menu is always shown: no button to reach there. */
	@media (min-width: 1281px) {
		header .menu-btn {
			display: none;
		}
	}

	header .menu-btn:focus-visible + .menu-icon {
		outline: 3px solid #ffd60a;
		outline-offset: -3px;
	}

	#menu-pages {
		display: flex;
	}

	#menu-pages a {
		align-items: center;
		display: flex;
	}

	#menu-pages a .title {
		display: inline-flex;
		font-size: 0.95em;
	}

	#menu-pages .product-icon {
		flex: none;
		height: 22px;
		margin-right: 7px;
		width: 22px;
	}

	#menu-pages a:not([aria-current='page']) .title:hover {
		-webkit-background-clip: text;
		background-clip: text;
		-webkit-text-fill-color: transparent;
		background-image: linear-gradient(var(--gradient-blue));
		-webkit-box-decoration-break: clone;
		box-decoration-break: clone;
		color: transparent;
	}

	#menu-pages a .title {
		/* Otherwise, the gradient is cut */
		padding: 0.08em 0;
	}

	#menu-pages a[aria-current='page'] .title {
		-webkit-background-clip: text;
		background-clip: text;
		-webkit-text-fill-color: transparent;
		background-image: linear-gradient(var(--gradient-purple));
		-webkit-box-decoration-break: clone;
		box-decoration-break: clone;
		color: transparent;
	}

	/* Menu mobile */
	@media (max-width: 1280px) {
		#menu {
			background-color: var(--header-color-mobile);
			border-top: 1px solid rgba(255, 255, 255, 0.2);
			left: 0;
			margin: 0;
			overflow: hidden;
			padding: 0;
			/* Under the header whatever its height (the header is its containing block). */
			position: absolute;
			top: 100%;
			transition: height 0.15s ease-out; /* Effet de déroulement du menu vers le bas si passage de height 0 à 100 */
			width: 100%;
			z-index: 98;
		}

		#menu-pages {
			flex-direction: column;
		}

		#menu-pages a {
			border-bottom: 1px solid rgba(255, 255, 255, 0.2);
			padding: var(--hauteur-element-menu-mobile) 0;
			padding-left: var(--marge-fenetre);
		}

		/* menu icon */

		header .menu-icon {
			cursor: pointer;
			display: inline-block;
			padding: var(--marge-bords-menu);
			user-select: none;
		}

		header .menu-icon .navicon {
			background: var(--couleur-icone-hamburger);
			border-radius: 5px;
			display: block;
			height: 1.7px;
			position: relative;
			transition: background 0.1s ease-out;
			width: var(--longueur-traits-hamburger);
		}

		header .menu-icon .navicon:before,
		header .menu-icon .navicon:after {
			background: var(--couleur-icone-hamburger);
			border-radius: 5px;
			content: '';
			display: block;
			height: 1.5px;
			position: absolute;
			transition: all 0.1s ease-out;
			width: var(--longueur-traits-hamburger);
		}

		header .menu-icon .navicon:before {
			top: 6px; /* Écartement des barres du hamburger */
		}

		header .menu-icon .navicon:after {
			top: -5px; /* Écartement des barres du hamburger */
		}

		/* menu btn */

		/* A closed menu is hidden, not only flattened: its links must not
		   take the keyboard focus while nobody can see them. */
		header #menu,
		header .menu-btn:not([aria-expanded='true']) ~ #menu {
			height: 0;
			visibility: hidden;
		}

		header .menu-btn[aria-expanded='true'] ~ #menu {
			height: calc(100vh - var(--header-offset));
			overflow: scroll;
			visibility: visible;
		}

		header .menu-btn[aria-expanded='true'] ~ .menu-icon .navicon {
			background: transparent;
		}

		header .menu-btn[aria-expanded='true'] ~ .menu-icon .navicon:before {
			transform: rotate(-45deg);
		}

		header .menu-btn[aria-expanded='true'] ~ .menu-icon .navicon:after {
			transform: rotate(45deg);
		}

		header .menu-btn[aria-expanded='true'] ~ .menu-icon:not(.steps) .navicon:before,
		header .menu-btn[aria-expanded='true'] ~ .menu-icon:not(.steps) .navicon:after {
			top: 0;
		}
	}

	/* Menu on large screens */
	@media (min-width: 1281px) {
		#menu-pages {
			flex-direction: row;
			padding-right: var(--marge-bords-menu);
		}

		#menu-pages a {
			margin: 0 var(--items-menu-spacing);
		}

		#menu-pages a:not(:last-child)::after {
			background-color: #5b5b5b;
			border-radius: 3px;
			content: '';
			display: inline-block;
			height: calc(0.5 * var(--header-height));
			position: relative;
			right: calc(-1 * var(--items-menu-spacing));
			width: 3px;
		}

		/* Underline selected page */
		/* #menu-pages a[aria-current='page'] a::after {
			background-image: linear-gradient(var(--gradient-purple));
			border-radius: 5px;
			bottom: -5px;
			content: '';
			display: block;
			height: 3px;
			position: relative;
			width: 100%;
		} */

		/* #menu-pages a:not([aria-current='page']) .title:hover::after {
		content: '';
		display: block;
		position: relative;
		bottom: -5px;
		width: 100%;
		height: 3px;
		border-radius: 5px;
		background-image: linear-gradient(to right, var(--gradient-purple));
	} */
	}

	/* The room the two 70 px spacers used to hold, above and below the links. */
	#menu-page-content .links {
		padding: 70px 0;
	}

	#menu-page-content-title {
		font-weight: bold;
		line-height: inherit;
		margin: 0;
		padding-bottom: 5px;
		padding-top: 30px;
		text-align: center;
	}
</style>
