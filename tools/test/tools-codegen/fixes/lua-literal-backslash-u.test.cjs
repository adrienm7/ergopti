// tools/test/tools-codegen/fixes/lua-literal-backslash-u.test.cjs

/**
 * ==============================================================================
 * MODULE: Literal Backslash-u Regression
 * DESCRIPTION:
 * A catalogue text holding a backslash followed by « u » and four hex digits is
 * text, not a JSON escape. It was rewritten as one, so Lua read other characters.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');
const { quoteLua, rewriteJsonUnicodeEscapes } = require('../../../lib/text/text-escape.cjs');

const TEXT = 'C:\\u0041';
const WRITTEN = '"C:\\\\u0041"';

test('a literal backslash-u stays text beside a real escape', () => {
	assert.equal(quoteLua(TEXT), WRITTEN);
	assert.equal(quoteLua(`\\\u0001`), '"\\\\\\001"');
	const spelled = rewriteJsonUnicodeEscapes(JSON.stringify(`${TEXT}\u0001`), (hex) => `<${hex}>`);
	assert.equal(spelled, '"C:\\\\u0041<0001>"');
});

test('the brightness data keeps a literal backslash-u', () => {
	const source = shared('shortcuts', 'data', 'actions', 'brightness.json');
	const run = load('actions/codegen-brightness-actions.cjs', {
		files: { [source]: JSON.stringify({ path: TEXT }) }
	});
	const [written] = [...run.writes.values()];
	assert.ok(written.includes(`["path"] = ${WRITTEN},`), written);
});

for (const [tool, serialiser] of [
	['app/codegen-secure-apps.cjs', 'literal'],
	['menu/codegen-menu-section-header.cjs', 'literal'],
	['layouts/codegen-studio-ngrams-contract.cjs', 'lua']
]) {
	test(`${tool} keeps a literal backslash-u`, () => {
		const { internals } = load(tool, { expose: [serialiser] });
		assert.equal(internals[serialiser](TEXT, ''), WRITTEN);
	});
}
