// packages/layout/generator/tests/common/unit/generator.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Generator Tests
 * DESCRIPTION:
 * Checks the package alone:
 * 1. the public entry loads every module with no repository file;
 * 2. the source converter refuses a call without the physical-key registry;
 * 3. the KLC generator requires only the DLL writer's shortcut keys, the one
 *    helper the layout editor page bundles with it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const generator = require('../../../src/common/index.js');

const COMMON = path.resolve(__dirname, '..', '..', '..', 'src', 'common');

test('the public entry loads every module', () => {
	assert.equal(typeof generator.windowsKeyboardLayout.generate, 'function');
	assert.equal(typeof generator.kbdDll.klc.fromKlc, 'function');
	assert.equal(typeof generator.kbdDll.peWriter.writeDlls, 'function');
	assert.ok(Object.keys(generator.kbdDll.peWriter.IMAGES).includes('x64'));
});

test('the source converter needs the physical-key registry', () => {
	const { fromSource } = generator.kbdDll.source;
	const source = { layers: [], exports: { windows: {} }, windows: {} };
	assert.throws(() => fromSource(source, {}), /pass the physical-key registry/);
});

test('the KLC generator requires only the bundled shortcut keys', () => {
	const text = fs.readFileSync(path.join(COMMON, 'windows-keyboard-layout.cjs'), 'utf8');
	const required = [...text.matchAll(/\brequire\(\s*'([^']+)'\s*\)/g)].map((m) => m[1]);
	assert.deepEqual(required, ['./kbd-dll/shortcut-keys.cjs']);
});
