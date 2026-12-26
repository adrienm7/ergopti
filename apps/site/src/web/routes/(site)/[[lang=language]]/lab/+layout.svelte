<!-- apps/site/src/web/routes/(site)/[[lang=language]]/lab/+layout.svelte -->

<!--
The Lab: under the site's header, a bar with its name, its tools and the theme,
then the chosen tool on the rest of the screen, which scrolls inside itself. When
the bar is narrow for its text (a phone, or a text at 200 %), the tools and the
theme are a menu named after the current one, which the browser opens and closes
(WCAG 1.4.4, 1.4.10). js/lab.js gives the tool its address and its theme.
-->

<script>
	import { asset } from '$app/paths';
	import { page } from '$app/state';
	import ThemeChoice from '#lib/components/site/ThemeChoice.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { LAB_TOOLS, ROUTES, isAt } from '#lib/navigation.js';

	let { children } = $props();
	const { t, link } = pageTranslator();
	/** Where the button of one tool that opens another leads. */
	const hrefs = JSON.stringify(
		Object.fromEntries(
			['lab', 'labCompare', 'labOptimize'].map((name) => [name, link(ROUTES[name]).href])
		)
	);
	/** The tool shown, or the one it is a part of. */
	const isCurrent = ({ name, parts = [] }) =>
		[name, ...parts].some((shown) => isAt(page.route.id, ROUTES[shown]));
	const current = LAB_TOOLS.find(isCurrent);
</script>

<svelte:head><script type="module" src={asset('js/lab.js')}></script></svelte:head>

<header class="lab-bar" data-hrefs={hrefs}>
	<p class="lab-name">
		<img src={asset('img/logo/studio.svg')} alt="" width="24" height="24" />
		{t('products.lab')}
	</p>
	<button
		class="lab-button"
		type="button"
		popovertarget="lab-menu"
		aria-label={t('lab.open_menu', { tool: t(`lab.tools.${current.name}`) })}
	>
		{t(`lab.tools.${current.name}`)}
	</button>
	<nav id="lab-menu" class="lab-menu" popover aria-label={t('lab.menu')}>
		<ul>
			{#each LAB_TOOLS as tool (tool.name)}
				<li>
					<a {...link(ROUTES[tool.name])} aria-current={tool === current ? 'page' : undefined}
						>{t(`lab.tools.${tool.name}`)}</a
					>
				</li>
			{/each}
		</ul>
		<ThemeChoice />
	</nav>
</header>
{@render children()}

<style>
	@layer page {
		.lab-bar {
			align-items: center;
			background: var(--surface);
			border-block-end: var(--hairline) solid var(--line);
			container: lab / inline-size;
			display: flex;
			flex-wrap: wrap;
			font-size: var(--text-small);
			gap: 0 1.5rem;
			justify-content: space-between;
			padding-inline: var(--gutter);
		}

		.lab-name {
			align-items: center;
			display: flex;
			font-weight: 650;
			gap: 0.5rem;
			min-block-size: var(--target);
		}

		.lab-menu {
			align-items: center;
			background: none;
			border: 0;
			color: inherit;
			display: flex;
			flex: 1;
			flex-wrap: wrap;
			gap: 0 1.5rem;
			inset: auto;
			justify-content: space-between;
			overflow: visible;
			padding: 0;
			position: static;
		}

		ul {
			display: flex;
			flex-wrap: wrap;
			gap: 0 0.25rem;
		}

		a {
			align-items: center;
			color: var(--muted);
			display: flex;
			min-block-size: var(--target);
			padding-inline: 0.75rem;
			text-decoration: none;
		}

		a:hover,
		a[aria-current] {
			color: var(--ink);
		}

		a[aria-current] {
			box-shadow: inset 0 -0.1875rem var(--accent);
			font-weight: 600;
		}

		.lab-button {
			display: none;
		}

		/* In em: the size of the text counts as much as the width of the screen. */
		@supports selector(:popover-open) {
			@container lab (max-width: 46em) {
				.lab-button {
					align-items: center;
					background: none;
					border: var(--hairline) solid var(--edge);
					border-radius: var(--round);
					color: var(--ink);
					cursor: pointer;
					display: flex;
					font: inherit;
					font-weight: 600;
					gap: 0.625rem;
					margin-block: 0.25rem;
					min-block-size: var(--target);
					padding-inline: 1rem;
				}

				/* A caret: the button opens a menu. */
				.lab-button::after {
					block-size: 0.5rem;
					border-block-end: 0.125rem solid;
					border-inline-end: 0.125rem solid;
					content: '';
					inline-size: 0.5rem;
					margin-block-end: 0.25rem;
					rotate: 45deg;
				}

				.lab-menu {
					background: var(--raised);
					border: var(--hairline) solid var(--line);
					border-radius: var(--radius);
					box-shadow: 0 1.5rem 4rem color-mix(in srgb, var(--shade) 28%, transparent);
					color: var(--ink);
					inline-size: auto;
					inset: 7rem var(--gutter) auto;
					max-block-size: calc(100dvh - 8rem);
					overflow: auto;
					padding: 0.75rem;
					position: fixed;
				}

				.lab-menu:not(:popover-open) {
					display: none;
				}

				ul {
					flex-direction: column;
				}

				a {
					color: var(--ink);
					font-size: 1.125rem;
				}
			}
		}
	}
</style>
