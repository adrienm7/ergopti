// tools/test/svelte-site/fixes/legacy-malformed-anchor.test.mjs

/**
 * ==============================================================================
 * MODULE: Legacy Malformed Anchor
 * DESCRIPTION:
 * A badly escaped anchor (« #% ») must not stop the former page's script: the
 * visitor is sent on with it as written.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import vm from 'node:vm';

import { load, run, test } from '../support/site-lib-loader.mjs';

const site = await load('js/siteNavigation.js');

/** Where a former page's inline script sends a visit with this anchor. */
function forwarded(hash) {
	const element = site.legacyForwardScript('/utilisation');
	let replaced;
	vm.runInNewContext(element.slice('<script>'.length, -'</script>'.length), {
		location: { pathname: '/utilisation', hash, search: '', replace: (to) => (replaced = to) },
		window: {},
		decodeURIComponent
	});
	return replaced;
}

test('a badly escaped anchor follows the default target', () => {
	const legacy = site.LEGACY_PAGES['/utilisation'];
	const page = legacy.target.split('#')[0];
	assert.equal(forwarded('#%'), `${page}#%`);
	assert.equal(forwarded('#%E0%A4'), `${page}#%E0%A4`);
});

await run('legacy-malformed-anchor');
