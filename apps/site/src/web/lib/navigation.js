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
import legal from '../content/legal/facts.json' with { type: 'json' };

/** The section of the app's pages. */
const APP = `/${products.products.app.current.route}`;

/** The route of every page another page links to. */
export const ROUTES = Object.freeze({
	home: '/',
	layout: '/ergopti',
	layoutPlus: '/ergopti/plus',
	app: APP,
	expansion: `${APP}/text-expansion`,
	variables: `${APP}/text-expansion/variables`,
	keys: `${APP}/keys`,
	actions: `${APP}/actions`,
	ai: `${APP}/ai`,
	statistics: `${APP}/statistics`,
	phone: `${APP}/phone`,
	phoneHelp: `${APP}/phone/help`,
	settings: `${APP}/settings`,
	help: `${APP}/help`,
	features: `${APP}/features`,
	playground: '/playground',
	lab: '/lab',
	labCompare: '/lab/comparer',
	labOptimize: '/lab/optimiser',
	labTry: '/lab/essayer',
	trainer: '/lab/ergotype',
	learn: '/learn',
	glossary: '/learn/glossary',
	layouts: '/learn/layouts',
	compare: '/compare',
	compareApps: '/compare/apps',
	compareTrainers: '/compare/trainers',
	compareAnalyzers: '/compare/analyzers',
	compareOptimizers: '/compare/optimizers',
	compareEditors: '/compare/editors',
	compareExpanders: '/compare/text-expanders',
	compareRemappers: '/compare/remappers',
	comparePhones: '/compare/phone-keyboards',
	download: '/download',
	downloadWindows: '/download/windows',
	downloadMacos: '/download/macos',
	downloadLinux: '/download/linux',
	downloadAndroid: '/download/android',
	downloadIos: '/download/ios',
	developers: '/developers',
	docs: '/docs',
	accessibility: '/accessibility',
	notice: '/legal/notice',
	privacy: '/legal/privacy',
	licences: '/legal/licences',
	search: '/search',
	changelog: '/changelog',
	compromises: '/learn/ergopti-known-compromises-in-key-placement',
	notFor: '/learn/what-ergopti-is-not-built-for',
	scoring: '/learn/how-ergopti-scores-a-layout'
});

/** The tools of the Lab, in order; the optimizer is a tab of the analyzer itself. */
export const LAB_TOOLS = Object.freeze([
	{ name: 'lab' },
	{ name: 'labCompare', parts: ['labOptimize'] },
	{ name: 'labTry' },
	{ name: 'trainer' }
]);

/** The comparisons, in order: the layouts first, then each family of tools. */
export const COMPARISONS = Object.freeze({
	layouts: ROUTES.compare,
	analyzers: ROUTES.compareAnalyzers,
	optimizers: ROUTES.compareOptimizers,
	editors: ROUTES.compareEditors,
	apps: ROUTES.compareApps,
	expanders: ROUTES.compareExpanders,
	remappers: ROUTES.compareRemappers,
	phones: ROUTES.comparePhones,
	trainers: ROUTES.compareTrainers
});

/** The download page of each system. */
export const DOWNLOAD_PAGES = Object.freeze({
	windows: ROUTES.downloadWindows,
	macos: ROUTES.downloadMacos,
	linux: ROUTES.downloadLinux,
	android: ROUTES.downloadAndroid,
	ios: ROUTES.downloadIos
});

/** The page of what the app does on each system, the iOS keyboard in preparation included. */
export const FEATURE_PAGES = Object.freeze(
	Object.fromEntries(
		['windows', 'macos', 'linux', 'android', 'ios'].map((system) => [
			system,
			`${ROUTES.features}/${system}`
		])
	)
);

/** The folders a route's file has and its address does not: the site's frame, then its languages. */
const GROUPS = /^\/\(site\)(?:\/\[\[lang=language\]\])?/;

/**
 * The address of a route's file, without a language.
 * @param {string|null} id The page's `route.id`.
 * @param {Record<string, string>} [params] What stands for each [parameter] or
 *   [parameter=matcher] of the address.
 * @returns {string} Such as « /ergopti ».
 */
export function addressOf(id, params = {}) {
	const address = id?.replace(GROUPS, '') || '/';
	return address.replace(/\[(\w+)(?:=\w+)?\]/g, (parameter, name) => params[name] ?? parameter);
}

/**
 * Whether a page is at a route. The route's file says so whatever the base path of the build.
 * @param {string|null} id The page's `route.id`.
 * @param {string} route A route of ROUTES.
 * @returns {boolean} True on that page alone, not under it.
 */
export function isAt(id, route) {
	return addressOf(id) === route;
}

/**
 * Whether a page is below a route.
 * @param {string|null} id The page's `route.id`.
 * @param {string} route A route of ROUTES.
 * @returns {boolean} True on the pages below it, not on its own.
 */
export function isUnder(id, route) {
	return addressOf(id).startsWith(`${route}/`);
}

/** The header's pages, in order: the app first, which is what most visitors come for. */
export const HEADER = Object.freeze(['app', 'layout', 'lab', 'learn', 'compare']);

/** The footer's pages, in order. */
export const FOOTER = Object.freeze([
	'app',
	'phone',
	'layout',
	'lab',
	'trainer',
	'playground',
	'download',
	...HEADER.slice(3),
	'search',
	'developers',
	'docs',
	'changelog'
]);

/** Whether the publisher has approved the legal pages: until then the site has none. */
export const LEGAL_PUBLISHED = legal.reviewed;

/** The footer's legal pages, in order. */
export const LEGAL = Object.freeze([
	...(LEGAL_PUBLISHED ? ['notice', 'privacy', 'licences'] : []),
	'accessibility'
]);

/** The former Lab tab where a layout is tried without installing it. */
export const TRY_LAYOUT = `${ROUTES.labTry}?layout=ergopti`;

/** The repository, and the release page that lists every published file. */
export const REPOSITORY = 'https://github.com/adrienm7/ergopti';
export const ISSUES = `${REPOSITORY}/issues`;
/** Every release, the prereleases too. */
export const RELEASES = `${REPOSITORY}/releases`;
export const LATEST_RELEASE = `${RELEASES}/latest`;
/** The same release as data: its files and their sizes. */
const RELEASES_API = 'https://api.github.com/repos/adrienm7/ergopti/releases';
export const RELEASE_API = `${RELEASES_API}/latest`;
/** The newest releases, prereleases first among them: enough to find a file each of them carries. */
export const NEWEST_RELEASES_API = `${RELEASES_API}?per_page=5`;

/** The Discord server « bépo | ergodis », shared by several layouts; ours is its « ergopti » channel. */
export const DISCORD = 'https://discord.gg/ptxRzBqcQP';

/** Where the project lives outside the site, in the order every page shows them. */
export const COMMUNITY = Object.freeze({ github: REPOSITORY, discord: DISCORD });
