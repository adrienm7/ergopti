// tools/test/svelte-site/fixes/early-distribution-damaged-settings.test.mjs

/**
 * ==============================================================================
 * MODULE: Early Distribution With Damaged Settings
 * DESCRIPTION:
 * Damaged reading settings must not drop the Linux distribution the visitor kept.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import vm from 'node:vm';

import { load, run, test } from '../support/site-lib-loader.mjs';

const early = await load('js/earlyPreferences.js');

test('a damaged reading entry keeps the kept theme and distribution', () => {
	const stored = {
		'ergopti-a11y-preferences': '{',
		'ergopti.studio.theme': 'dark',
		'ergopti-distribution': 'fedora'
	};
	const root = { dataset: {}, setAttribute: () => {} };
	const element = early.earlyPreferencesScript();
	vm.runInNewContext(element.slice('<script>'.length, -'</script>'.length), {
		document: { documentElement: root },
		navigator: { userAgent: 'Mozilla/5.0 (X11; Ubuntu; Linux x86_64) Firefox/130.0' },
		localStorage: { getItem: (key) => stored[key] ?? null }
	});
	assert.equal(root.dataset.distribution, 'fedora');
	assert.equal(root.dataset.theme, 'dark');
});

await run('early-distribution-damaged-settings');
