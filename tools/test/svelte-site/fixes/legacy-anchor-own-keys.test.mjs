// tools/test/svelte-site/fixes/legacy-anchor-own-keys.test.mjs

/**
 * ==============================================================================
 * MODULE: Legacy Anchor Own Keys
 * DESCRIPTION:
 * An anchor named like an Object.prototype member is not a moved anchor: it
 * follows the former page's default target.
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

test('an anchor named like an object member follows the default target', () => {
	const legacy = site.LEGACY_PAGES['/utilisation'];
	for (const name of ['constructor', 'toString', '__proto__', 'hasOwnProperty']) {
		const expected = `${legacy.target.split('#')[0]}#${name}`;
		assert.equal(site.legacyTarget(legacy, `#${name}`), expected);
		assert.equal(forwarded(`#${name}`), expected);
	}
	assert.equal(forwarded('#input-text'), `${legacy.anchors['input-text']}#input-text`);
});

await run('legacy-anchor-own-keys');
