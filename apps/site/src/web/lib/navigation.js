// apps/site/src/web/lib/navigation.js

/**
 * ==============================================================================
 * MODULE: Site Navigation
 * DESCRIPTION:
 * The pages of the header and of the footer, once: a route and the catalogue
 * key of its label. A link inside a page names its route through ROUTES.
 * ==============================================================================
 */

/** The route of every page another page links to. */
export const ROUTES = Object.freeze({
	home: '/',
	layout: '/ergopti',
	app: '/ergoptia',
	lab: '/lab',
	trainer: '/lab/ergotype',
	learn: '/learn',
	compare: '/compare',
	developers: '/developers',
	accessibility: '/accessibility',
	changelog: '/changelog',
	scoring: '/learn/blog/how-ergopti-scores-a-layout'
});

/** The header's pages, in order. */
export const HEADER = Object.freeze(['layout', 'app', 'lab', 'learn', 'compare', 'developers']);

/** The footer's pages, in order. */
export const FOOTER = Object.freeze([
	...HEADER.slice(0, 3),
	'trainer',
	...HEADER.slice(3),
	'changelog',
	'accessibility'
]);

/** The repository, and the release page that lists every published file. */
export const REPOSITORY = 'https://github.com/adrienm7/ergopti';
export const LATEST_RELEASE = `${REPOSITORY}/releases/latest`;
