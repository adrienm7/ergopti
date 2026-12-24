// apps/site/src/web/hooks.server.js

/**
 * ==============================================================================
 * MODULE: Site Server Hooks
 * DESCRIPTION:
 * Runs while the static site is prerendered. A former address's page gets its
 * forwarding script as the first element after the charset, ahead of the
 * template's parser-blocking accessibility script and of every stylesheet:
 * written through svelte:head it came after them, so the visitor stayed on the
 * former address for as long as one of those downloads took (the site test
 * stayed on /studio/ for its whole wait on a CI runner, 2026-12-16). A
 * translated page says its language on the document. The page for an unknown
 * address is served at any depth, so it names its files from the site's root.
 * ==============================================================================
 */

import { LEGACY_PAGES, legacyForwardScript } from '#lib/js/siteNavigation.js';

// The template's first head element (the site's app.html): the charset declaration
// stays in the document's first bytes, and the forward comes right after it.
const CHARSET = '<meta charset="utf-8" />';
// The template is in English; the pages under another language's code are not.
const LANGUAGE = '<html lang="en">';

/** The page GitHub Pages answers an unknown address with. */
const NOT_FOUND = '/404';
/** An address relative to the page, in an attribute, a script or a stylesheet. */
const RELATIVE = /(["'(])\.\//g;

/** @type {import('@sveltejs/kit').Handle} */
export async function handle({ event, resolve }) {
	const from = event.route.id;
	if (from?.endsWith(NOT_FOUND)) {
		const root = event.url.pathname.slice(0, -NOT_FOUND.length);
		return resolve(event, {
			transformPageChunk: ({ html }) => html.replace(RELATIVE, `$1${root}/`)
		});
	}
	const lang = event.params?.lang;
	if (lang)
		return resolve(event, {
			transformPageChunk: ({ html }) => html.replace(LANGUAGE, `<html lang="${lang}">`)
		});
	if (from === null || !Object.hasOwn(LEGACY_PAGES, from)) return resolve(event);
	const forward = legacyForwardScript(from);
	let injected = false;
	return resolve(event, {
		transformPageChunk: ({ html, done }) => {
			if (!injected && html.includes(CHARSET)) {
				injected = true;
				html = html.replace(CHARSET, CHARSET + forward);
			}
			if (done && !injected)
				throw new Error('Former page ' + from + ' has no ' + CHARSET + ' to forward after');
			return html;
		}
	});
}
