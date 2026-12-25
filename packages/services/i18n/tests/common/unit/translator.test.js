// packages/services/i18n/tests/common/unit/translator.test.js

/**
 * ==============================================================================
 * MODULE: Translator Tests
 * DESCRIPTION:
 * The entry npm receives follows the drivers' cascade on the shipped languages.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { createTranslator, listLocales } = require('../../../src/node/index.js');

test('every language reads a string of its own', () => {
	const seen = new Set();
	for (const { code, name, flag } of listLocales()) {
		assert.ok(name && flag, code);
		const text = createTranslator(code).get('button.cancel');
		assert.notEqual(text, 'button.cancel', code);
		seen.add(text);
	}
	assert.ok(seen.size > 10, 'the languages say it differently');
});

test('a key no language has stays visible, and has() says so', () => {
	const translator = createTranslator('de');
	assert.equal(translator.has('zz.none'), false);
	assert.equal(translator.get('zz.none'), 'zz.none');
});

test("a product name is the caller's, and a missing one is refused", () => {
	assert.equal(
		createTranslator('en', { names: { app: 'Mine' } }).get('accessibility.tray_tip'),
		'Mine'
	);
	assert.throws(() => createTranslator('en').get('accessibility.tray_tip'), /no name for \{@app\}/);
	assert.throws(() => createTranslator('xx'), /unknown language/);
});
