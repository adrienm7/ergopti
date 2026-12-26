// tools/test/tools-codegen/h-l/hid-key-identity-table.test.cjs

/**
 * ==============================================================================
 * MODULE: HID Key Identity Codegen, Table Shape
 * DESCRIPTION:
 * The order of the usage pages, the single keycode spelling of a registry with
 * one form, and the refusal of a key without a HID usage.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');

const keycodes = (name) => shared('layouts', 'data', 'keycodes', name);

/** Runs the generator on a fixture registry and its usages. */
function generate(keys, usages, forms = ['iso']) {
	return load('layouts/codegen-hid-key-identity-hs.cjs', {
		main: true,
		files: {
			[keycodes('physical_keys.json')]: JSON.stringify({ forms, keys }),
			[keycodes('hid_usages.json')]: JSON.stringify({ keys: usages })
		}
	});
}

test('usage pages are listed in ascending order, whatever order the keys come in', () => {
	const run = generate(
		{ Power: { kind: 'key', hs: 1 }, KeyA: { kind: 'key', hs: 0 } },
		{ Power: { page: 12, usage: 48 }, KeyA: { page: 7, usage: 4 } }
	);
	const [out] = run.writes.values();
	assert.ok(out.indexOf('[7] = {') < out.indexOf('[12] = {'), out);
});

test('a registry with one form states one keycode per usage', () => {
	const run = generate({ KeyA: { kind: 'key', hs: 5 } }, { KeyA: { page: 7, usage: 4 } });
	const [out] = run.writes.values();
	assert.match(out, /\[4\] = \{ code = "KeyA", kc = 5 \},/);
});

test('a key without a macOS keycode still needs a usage object', () => {
	const run = generate(
		{ KeyA: { kind: 'key', hs: 0 }, Fn: { kind: 'key', hs: null } },
		{ KeyA: { page: 7, usage: 4 }, Fn: 'none' }
	);
	assert.equal(run.exit, 1);
	assert.match(run.errors.join('\n'), /Fn has no HID usage/);
	assert.equal(run.writes.size, 0);
});
