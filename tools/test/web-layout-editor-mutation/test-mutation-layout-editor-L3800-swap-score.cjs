// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-L3800-swap-score.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — The Score Names a Swap
 * DESCRIPTION:
 * After « Swap », the score of the live analysis says which two characters
 * changed places.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { onKey } = require('../lib/mutation-layout-editor-keys.cjs');

test('the score names the swap that changed it', async () => {
	const page = await onKey('KeyB', { analysis: true });
	await page.advance(2000);
	page.choose('#le-swap-target', 'KeyC');
	page.click('#le-swap');
	await page.advance(5000);
	assert.match(page.text('#le-score-chip .le-score-change'), /after k ↔ j · /);
});
