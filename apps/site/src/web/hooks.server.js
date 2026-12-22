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
 * stayed on /studio/ for its whole wait on a CI runner, 2026-12-16). Every
 * other page ends with the visit counter's script once the site has a code
 * for it (tools/site-seo/lib/statistics.js).
 * ==============================================================================
 */

import { asset } from '$app/paths';
import { seo } from '#lib/server/head.server.js';
import { statisticsScript } from '#site-seo/lib/statistics.js';
import { LEGACY_PAGES, legacyForwardScript } from '#lib/js/siteNavigation.js';

// The template's first head element (the site's app.html): the charset declaration
// stays in the document's first bytes, and the forward comes right after it.
const CHARSET = '<meta charset="utf-8" />';

/** @type {import('@sveltejs/kit').Handle} */
export async function handle({ event, resolve }) {
	const from = event.route.id;
	if (from === null || !Object.hasOwn(LEGACY_PAGES, from)) {
		const counter = statisticsScript(seo, asset('js/statistics.js'));
		return resolve(event, {
			transformPageChunk: ({ html }) => html.replace('</body>', `${counter}</body>`)
		});
	}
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
