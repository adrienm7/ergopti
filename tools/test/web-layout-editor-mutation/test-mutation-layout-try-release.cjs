// tools/test/web-layout-editor-mutation/test-mutation-layout-try-release.cjs

/**
 * ==============================================================================
 * MODULE: Layout Trial Modifier Release
 * DESCRIPTION:
 * Which modifiers the « Essayer » page (try_page.js) forgets when a key is
 * released or the text area is left.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadTryPage } = require('../ui-pages/support/mutation-layout-try-page.cjs');

test('releasing another key leaves Right Alt held', () => {
	const page = loadTryPage();
	page.down('AltRight');
	page.down('KeyQ');
	page.up('KeyQ');
	page.down('KeyQ');
	assert.equal(page.field().value, '““');
});

test('leaving the field leaves no modifier held, so an idle one redraws nothing', () => {
	const page = loadTryPage();
	page.down('ShiftLeft', { shiftKey: true });
	page.field().dispatch('blur');
	const before = page.drawings.length;
	page.down('ControlLeft');
	assert.equal(page.drawings.length, before);
});
