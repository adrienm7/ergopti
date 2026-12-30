// tools/test/web-layout-editor-mutation/test-mutation-home-row-fields.cjs

/**
 * ==============================================================================
 * MODULE: Home Row Window Fields
 * DESCRIPTION:
 * The fields the home row window builds for its times.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadHomeRow } = require('../ui-pages/support/mutation-home-row-page.cjs');

test('each time is typed in an input its label names', () => {
	const page = loadHomeRow();
	page.open();
	for (const name of ['hold_ms', 'prior_idle_ms', 'quick_tap_ms']) {
		const field = page.el(name);
		assert.equal(field.tagName, 'INPUT', name);
		assert.equal(field.type, 'number', name);
	}
});
