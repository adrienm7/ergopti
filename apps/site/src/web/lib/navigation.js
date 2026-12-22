// apps/site/src/web/lib/navigation.js

/**
 * ==============================================================================
 * MODULE: Site Navigation
 * DESCRIPTION:
 * The pages of the header and of the footer, once: a route and the catalogue
 * key of its label. A link inside a page names its route through ROUTES.
 * ==============================================================================
 */

import products from '#manifest/products.json' with { type: 'json' };

/** The section of the app's pages. */
const APP = `/${products.products.app.current.route}`;

/** The route of every page another page links to. */
export const ROUTES = Object.freeze({
	home: '/',
	layout: '/ergopti',
	app: APP,
	expansion: `${APP}/text-expansion`,
	variables: `${APP}/text-expansion/variables`,
	ai: `${APP}/ai`,
	settings: `${APP}/settings`,
	help: `${APP}/help`,
	playground: '/playground',
	lab: '/lab',
	trainer: '/lab/ergotype',
	learn: '/learn',
	glossary: '/learn/glossary',
	blog: '/learn/blog',
	compare: '/compare',
	compareApps: '/compare/apps',
	compareTrainers: '/compare/trainers',
	download: '/download',
	developers: '/developers',
	accessibility: '/accessibility',
	notice: '/legal/notice',
	privacy: '/legal/privacy',
	licences: '/legal/licences',
	search: '/search',
	changelog: '/changelog',
	compromises: '/learn/blog/ergopti-known-compromises-in-key-placement',
	notFor: '/learn/blog/what-ergopti-is-not-built-for',
	scoring: '/learn/blog/how-ergopti-scores-a-layout'
});

/** The folder of the pages that share the site's frame: a route's file has it, its address does not. */
const GROUP = '/(site)';

/**
 * Whether a page is at a route. The route's file says so whatever the base path of the build.
 * @param {string|null} id The page's `route.id`.
 * @param {string} route A route of ROUTES.
 * @returns {boolean} True on that page alone, not under it.
 */
export function isAt(id, route) {
	return id === GROUP + route;
}

/**
 * Whether a page is below a route.
 * @param {string|null} id The page's `route.id`.
 * @param {string} route A route of ROUTES.
 * @returns {boolean} True on the pages below it, not on its own.
 */
export function isUnder(id, route) {
	return id?.startsWith(`${GROUP}${route}/`) ?? false;
}

/** The header's pages, in order. */
export const HEADER = Object.freeze(['layout', 'app', 'lab', 'learn', 'compare', 'search']);

/** The footer's pages, in order. */
export const FOOTER = Object.freeze([
	...HEADER.slice(0, 3),
	'trainer',
	'playground',
	'download',
	...HEADER.slice(3),
	'developers',
	'changelog'
]);

/** The footer's legal pages, in order. */
export const LEGAL = Object.freeze(['notice', 'privacy', 'licences', 'accessibility']);

/** The former Lab tab where a layout is tried without installing it. */
export const TRY_LAYOUT = '/lab/essayer?layout=ergopti';

/** The repository, and the release page that lists every published file. */
export const REPOSITORY = 'https://github.com/adrienm7/ergopti';
export const ISSUES = `${REPOSITORY}/issues`;
export const LATEST_RELEASE = `${REPOSITORY}/releases/latest`;
/** The same release as data: its files and their sizes. */
export const RELEASE_API = 'https://api.github.com/repos/adrienm7/ergopti/releases/latest';

/** The Discord server « bépo | ergodis », shared by several layouts; ours is its « ergopti » channel. */
export const DISCORD = 'https://discord.gg/ptxRzBqcQP';

/** Where the project lives outside the site, in the order every page shows them. */
export const COMMUNITY = Object.freeze({ github: REPOSITORY, discord: DISCORD });
