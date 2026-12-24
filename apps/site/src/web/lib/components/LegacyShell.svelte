<!-- apps/site/src/web/lib/components/LegacyShell.svelte -->

<!-- The former site frame, kept around the tools and the French pages until each has its new page. -->

<script>
	import Header from '#lib/components/Header.svelte';
	import Footer from '#lib/components/Footer.svelte';

	import SiteKeyboard from '#lib/keyboard/SiteKeyboard.svelte';
	import KeyboardControls from '#lib/keyboard/controls/KeyboardControls.svelte';

	import 'modern-normalize';

	import { afterUpdate, onMount, tick } from 'svelte';
	import { detectDev } from '#lib/js/isDev.js';
	import { page } from '$app/state';
	import { discordLink } from '#lib/stores_infos.js';
	import { asset, resolve } from '$app/paths';
	import { isInSection } from '#lib/js/siteNavigation.js';
	import legacyHead from '#lib/legacy-head.html?raw';
	import { shareImage } from '#lib/js/shareImage.js';
	import products from '#manifest/products.json' with { type: 'json' };
	import { fillProducts, productNames } from '#lib/i18n/core.js';
	import repoPaths from '#manifest/paths.json';
	import { publicRoot } from '#lib/publicRoot.js';

	import AOS from 'aos';
	import 'aos/dist/aos.css';

	import { wrapKbdWithPunctuation } from '#lib/js/wrapKbdWithPunctuation.js';

	import { makeIds } from '#lib/js/make-ids.js';
	import tocbot from 'tocbot';
	import '#lib/css/tocbot.css';

	import '#lib/css/legacy_fonts.css';
	import '#lib/css/global.css';
	import '#lib/css/layout.css';
	import '#lib/css/cards.css';
	import '#lib/css/spacing.css';
	import '#lib/css/titles.css';
	import '#lib/css/typography.css';
	import '#lib/css/ergopti_name.css';
	import '#lib/css/images.css';
	import '#lib/css/buttons.css';
	import '#lib/css/banner.css';
	import '#lib/css/accessibility.css';

	import '#lib/icons/icomoon/style.css';

	/** The names the former pages' head fills in: the products and the share image. */
	const HEAD_NAMES = {
		...productNames(products),
		share_image_path: shareImage.path,
		share_image_type: shareImage.type,
		share_image_width: String(shareImage.width),
		share_image_height: String(shareImage.height),
		share_image_alt: shareImage.alt.replaceAll('&', '&amp;')
	};

	const A11Y_PREFS = `${publicRoot(repoPaths, 'lab.ui')}/a11y_prefs.js`;

	/**
	 * Whether the visitor asked for less motion, in the system or in the site's
	 * accessibility settings ({lab.ui}/a11y_prefs.js,
	 * loaded by app.html before the page).
	 * @returns {boolean}
	 */
	function reducedMotion() {
		return window.ErgoptiA11yPrefs.reducedMotion();
	}

	onMount(() => {
		tocbot.init({
			// Where to render the table of contents.
			tocSelector: '#page-toc',
			// Where to grab the headings to build the table of contents.
			contentSelector: 'main',
			// Which headings to grab inside of the contentSelector element.
			headingSelector: 'h2, h3, h4, h5, h6',
			// For headings inside relative or absolute positioned containers within content.
			hasInnerContainers: true,
			// Prend en compte la hauteur du header pour le scroll
			headingsOffset: 120,
			scrollSmooth: !reducedMotion(),
			scrollSmoothOffset: -120,
			scrollSmoothDuration: 300,
			orderedList: false
		});
		// The section around this frame mounts after it and may then show other
		// content (the visitor's system), which this frame's own updates do not see.
		tick().then(decorate);
		// AOS reads where each section stands when it starts. A page that grows
		// afterwards (late data, images, frames) moved its sections past the
		// points that reveal them, and they stayed invisible however far one
		// scrolled (the benchmarks page grew from 14,800 to 19,800 px).
		const relayout = new ResizeObserver(() => AOS.refresh());
		relayout.observe(document.body);
		return () => relayout.disconnect();
	});

	/** Give the page's headings their ids and effects, and its table of contents their links. */
	function decorate() {
		wrapKbdWithPunctuation(document);

		// Home, overviews and Lab have no table of contents to feed.
		const content = document.getElementById('main-content');
		if (content) makeIds(content);
		document.querySelectorAll('h2').forEach(function (h2) {
			h2.setAttribute('data-aos', 'zoom-out');
		});
		document.querySelectorAll('h3').forEach(function (h3) {
			h3.setAttribute('data-aos', 'fade-right');
		});

		AOS.init({ mirror: true, offset: 0, anchorPlacement: 'top-bottom', disable: reducedMotion });
		tocbot.refresh();
	}

	afterUpdate(decorate);

	let zIndex = -999;
	let affiche = 'none';
	function toggleZIndex() {
		zIndex = zIndex === -999 ? 80 : -999;
		affiche = affiche === 'none' ? 'block' : 'none';
		// document.getElementById('menu-btn').checked = false; /* Si le menu était ouvert, on le ferme */
	}

	/** Escape closes the open reference keyboard and gives the focus back to its button. */
	function closeReferenceOnEscape(event) {
		if (event.key !== 'Escape' || affiche === 'none') return;
		toggleZIndex();
		document.getElementById('afficher-clavier-reference').focus();
	}

	const isDev = detectDev();

	/**
	 * The reference keyboard shows the layout, so it only sits on its pages.
	 * Called from the template, like stableHref, to stay tracked on navigation.
	 * @param {string} pathname - The current URL path.
	 * @returns {boolean}
	 */
	function isLayoutPage(pathname) {
		return isInSection(pathname, resolve('/ergopti'));
	}

	/**
	 * Ergopti Lab is an app-like workspace that fills the screen under the
	 * header (apps/site/src/web/routes/lab/+layout.svelte): the site footer below it made
	 * every Lab page scroll, and a classic scrollbar then narrowed the tool.
	 * Decided by the agent, to review by the maintainer: no footer there.
	 * @param {string} pathname - The current URL path.
	 * @returns {boolean}
	 */
	function isLabPage(pathname) {
		return isInSection(pathname, resolve('/lab'));
	}

	/**
	 * Map the current development path to the same page on the stable site.
	 * The template calls it so that the $app/state read stays tracked on
	 * client navigation in this legacy-mode component.
	 * @param {string} pathname - The current URL path.
	 * @returns {string} The stable-site path.
	 */
	function stableHref(pathname) {
		return pathname.replace(/^\/dev/, '') || '/';
	}
</script>

<svelte:head>
	<!-- Accessibility settings, applied before the tools draw. -->
	<script src={asset(A11Y_PREFS)}></script>
	{@html fillProducts(legacyHead, HEAD_NAMES)}
	<!-- A build under a base path is a copy of the site: its HTML says so before any script runs. -->
	{#if isDev || resolve('/') !== '/'}
		<meta name="robots" content="noindex, nofollow" />
	{/if}
	{#if isDev}
		<!-- Point canonical to production root to avoid duplicate content SEO issues -->
		<link rel="canonical" href={resolve('/')} />
	{/if}
</svelte:head>

<!--
  The site's own chrome (this link, the header, the footer and the banner) is
  French on every page, while the Ergoptia pages read in English set
  lang="en" on the document: each part says lang="fr" so a screen reader
  reads it as French there too (WCAG 3.1.2, tools/test/test-site-languages.cjs).
-->
<svelte:window onkeydown={closeReferenceOnEscape} />

<a class="skip-link" href="#contenu" lang="fr">Aller au contenu</a>

<div id="page" class="bg-blue" lang="fr">
	<!-- A direct child of the page, so its sticky position holds down to the footer. -->
	<Header />
	<div style="flex-grow:1">
		<div id="contenu" tabindex="-1"></div>
		<slot />
	</div>
	{#if !isLabPage(page.url.pathname)}
		<Footer />
	{/if}
</div>

{#if isLayoutPage(page.url.pathname)}
	<aside class="keyboard-reference" aria-label="Clavier de référence">
		<button
			id="afficher-clavier-reference"
			class="reference-toggle"
			onclick={toggleZIndex}
			aria-label="Afficher la référence clavier"
			aria-controls="clavier-ref"
			aria-expanded={affiche !== 'none'}
		>
			<i
				class="icon-keyboard-duotone"
				style="width:100%; display:{affiche === 'none' ? 'block' : 'none'}"
				aria-hidden="true"><span class="path1"></span><span class="path2"></span></i
			>
			<i class="icon-square-xmark" aria-hidden="true" style="width:100%; display:{affiche}"
				><span class="path1"></span><span class="path2"></span></i
			>
		</button>

		<div
			id="clavier-ref"
			class="clavier-reference bg-blue"
			style="z-index: {zIndex}; display:{affiche}"
		>
			<div class="conteneur">
				<SiteKeyboard id="reference" />
				<KeyboardControls id="reference" />
			</div>
		</div>
	</aside>
{/if}

<aside class="banner" lang="fr" aria-label="Annonce">
	{#if isDev}
		<a href={stableHref(page.url.pathname)}>
			<div class="dev-banner-content">
				<!-- The signs are decoration, outside the label: a colour emoji keeps
				     its own paint under any text colour, so inside the label it read
				     as the background of the white text (2.69:1 on its grey). -->
				<span class="banner-line"
					><span class="banner-sign" aria-hidden="true">🚧</span>
					<span class="banner-label">VERSION DE DEV</span>
					<span class="banner-sign" aria-hidden="true">🚧</span></span
				>
				<span class="banner-line subtitle">
					<span class="banner-link">➜ aller sur la version stable</span>
				</span>
			</div>
		</a>
	{:else}
		<a href={resolve('/ergopti/informations') + '#changelog'}>
			<span class="banner-line">NOUVEAU : Ergopti v2.2.1</span>
			<span class="banner-line subtitle">découvrez les nouveautés</span>
		</a>
	{/if}
</aside>

<style>
	/* The former sheets are unlayered and would win: buttons.css leaves this button to these rules. */
	@layer page {
		.reference-toggle {
			animation: glowing 3s infinite alternate ease-in-out;
			background-color: oklch(from var(--couleur-ombre) 0.11 0.02 h / 90%);
			border: 0.0625rem solid color-mix(in srgb, var(--couleur-ombre) 50%, transparent);
			border-radius: 0.3125rem;
			bottom: 1rem;
			box-shadow: 0 0 0.4375rem 0.1875rem var(--glow);
			cursor: pointer;
			font-size: 1.5rem;
			height: 3rem;
			margin: 0 auto;
			padding: 0.5rem;
			position: fixed;
			right: 1rem;
			width: 3rem;
			z-index: 99;
			--glow: color-mix(in srgb, var(--couleur-bleue) 70%, transparent);
		}

		@keyframes glowing {
			0%,
			70% {
				box-shadow: 0 0 0.0625rem 0.0625rem var(--glow);
			}
			100% {
				box-shadow: 0 0 1.25rem 0.4375rem var(--glow);
			}
		}

		.reference-toggle i {
			color: var(--couleur-bleue);
		}

		.reference-toggle i::before {
			-webkit-background-clip: text;
			background-clip: text;
			-webkit-text-fill-color: transparent;
			background-image: linear-gradient(to right, var(--gradient-blue));
			-webkit-box-decoration-break: clone;
			box-decoration-break: clone;
		}

		.clavier-reference {
			--couleur: 60;
			bottom: 0;
			height: 100vh;
			left: 0;
			overflow: scroll;
			/* The page behind the open keyboard keeps its place. */
			overscroll-behavior: contain;
			padding-top: calc(var(--header-offset) + var(--banner-height));
			position: fixed;
			transition: all 0.2s ease-in-out;
			width: 100vw;
		}

		/* A box that does not scroll what lies under it. */
		.clavier-reference .conteneur {
			--marge: 10vh;
			align-items: center;
			display: flex;
			flex-direction: column;
			justify-content: center;
			margin: var(--marge) 0;
			min-height: calc(
				100vh - var(--header-offset) - var(--banner-height) - 2 * var(--marge) + 0.0625rem
			);
		}

		.banner-link {
			/* Darker than the banner: a lighter ground takes the white text below 7:1. */
			background: oklch(from var(--couleur-ombre) 0.11 0.02 h / 25%);
			border: 0.0625rem solid color-mix(in srgb, currentcolor 6%, transparent);
			border-radius: 0.1875rem;
			padding: 0.15em 0.3em;
			text-decoration: none;
		}

		.banner-link:hover {
			background: oklch(from var(--couleur-ombre) 0.11 0.02 h / 45%);
		}
	}
</style>
