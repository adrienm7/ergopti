// tools/test/lib/mutation-layout-editor-tools.cjs

/**
 * ==============================================================================
 * MODULE: Fixtures of the Layout Editor Tool Tests
 * DESCRIPTION:
 * Helpers shared by the tests of the editor's tools (palette, preview, export,
 * panels): a document written by hand and opened by the page as its host's
 * first text, and the presses of the preview field.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { boot } = require('./mutation-layout-editor-page.cjs');

const HEADER = `format = "ergopti-layout"
version = 1

[layout]
id = "bench"
name = "Bench"

[physical]
base = "iso"
`;

/** A layer of a TOML source; keys is the inline table's content. */
const layer = (id, required, keys) => `
[[layers]]
id = "${id}"
required = ${JSON.stringify(required)}
optional = []
keys = { ${keys} }
`;

/** The page opened on this TOML source (the header, then the given tables). */
async function openSource(tables, options = {}) {
	const { host, ...rest } = options;
	const page = await boot({ ...rest, host: { initial: `${HEADER}${tables}`, ...host } });
	// A refused source would leave another document in place under the test.
	assert.equal(page.doc().layout.id, 'bench', JSON.stringify(page.message()));
	return page;
}

/** One event on the preview field, as the keyboard sends it. */
function key(page, type, code, init = {}) {
	const states = init.states || {};
	return page.fire('#le-preview-input', type, {
		code,
		key: init.key || code,
		timeStamp: page.env.clock.now,
		getModifierState: (name) => Boolean(states[name]),
		...init
	});
}

/** Presses then releases each code on the preview field. */
function strike(page, ...codes) {
	for (const code of codes) {
		key(page, 'keydown', code);
		key(page, 'keyup', code);
	}
}

const output = (page) => page.text('#le-preview-output');

module.exports = { layer, openSource, key, strike, output };
