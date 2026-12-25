// tools/test/svelte-site/fixes/legacy-malformed-anchor.test.mjs

/**
 * ==============================================================================
 * MODULE: Legacy Malformed Anchor
 * DESCRIPTION:
 * A badly escaped anchor (« #% ») must not throw: the mount fallback keeps it as
 * written, like the inline script does.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';

const site = await load('js/siteNavigation.js');

test('a badly escaped anchor follows the default target', () => {
	const legacy = site.LEGACY_PAGES['/utilisation'];
	assert.equal(site.legacyTarget(legacy, '#%'), `${legacy.target.split('#')[0]}#%25`);
	assert.equal(site.legacyTarget(legacy, '#%E0%A4'), `${legacy.target.split('#')[0]}#%25E0%25A4`);
});

await run('legacy-malformed-anchor');
