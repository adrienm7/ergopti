// tools/test/svelte-site/fixes/site-navigation-preset-status.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Navigation Preset Status
 * DESCRIPTION:
 * A navigation preset the server refuses is reported with its HTTP status, not
 * read as if its error page were the preset (site-nav-preset-status).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadKeyboard } from '../support/site-keyboard-loader.mjs';

const PRESET = 'layers.recommended.toml';

for (const status of [404, 503])
	test(`a preset answered with ${status} says so`, async () => {
		const { keyboard, failing } = await loadKeyboard();
		failing.set(PRESET, status);
		await assert.rejects(keyboard.loadNavOverlay('ergodox', {}), {
			message: `The navigation preset: HTTP ${status}`
		});
	});

test('a preset that comes is drawn', async () => {
	const { keyboard } = await loadKeyboard();
	const { plus } = await keyboard.loadLayoutModels('2.2', 'ergopti');
	const overlay = await keyboard.loadNavOverlay('ergodox', plus);
	assert.ok(Object.keys(overlay.keys).length > 0);
});
