// tools/test/svelte-site/support/legacy-forward.mjs

/**
 * ==============================================================================
 * MODULE: Former Page Forward
 * DESCRIPTION:
 * Runs the inline script of a former page as a browser does and returns where it
 * sends the visit.
 * ==============================================================================
 */

import vm from 'node:vm';

import { load } from './site-lib-loader.mjs';

export const site = await load('js/siteNavigation.js');

/** Where a former page's inline script sends a visit with this anchor. */
export function forwarded(hash) {
	const element = site.legacyForwardScript('/utilisation');
	let replaced;
	vm.runInNewContext(element.slice('<script>'.length, -'</script>'.length), {
		location: { pathname: '/utilisation', hash, search: '', replace: (to) => (replaced = to) },
		window: {},
		decodeURIComponent
	});
	return replaced;
}
