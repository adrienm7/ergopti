// packages/layout/generator/tests/common/unit/entry.test.cjs

/**
 * ==============================================================================
 * MODULE: Generator Entry Tests
 * DESCRIPTION:
 * The public entry gives every module under its documented name, that module
 * itself and not a copy, and nothing can be replaced on it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const generator = require('../../../src/common/index.js');

// Each name, and an export only the module behind that name has.
const KBD_DLL = {
	build: ['buildDlls', require('../../../src/common/kbd-dll/build.cjs')],
	compare: ['compareLayout', require('../../../src/common/kbd-dll/compare.cjs')],
	constants: ['DEFAULT_SCANCODES', require('../../../src/common/kbd-dll/constants.cjs')],
	emitC: ['emitRc', require('../../../src/common/kbd-dll/emit-c.cjs')],
	installer: ['buildInstaller', require('../../../src/common/kbd-dll/installer.cjs')],
	klc: ['fromKlc', require('../../../src/common/kbd-dll/klc.cjs')],
	layoutIni: ['STUB_MAX_TEXT', require('../../../src/common/kbd-dll/layout-ini.cjs')],
	model: ['scanTable', require('../../../src/common/kbd-dll/model.cjs')],
	peWriter: ['writeDlls', require('../../../src/common/kbd-dll/pe-writer.cjs')],
	reader: ['readDll', require('../../../src/common/kbd-dll/reader.cjs')],
	shortcutKeys: ['shortcutPairs', require('../../../src/common/kbd-dll/shortcut-keys.cjs')],
	source: ['fromSource', require('../../../src/common/kbd-dll/source.cjs')]
};

test('the entry exports the KLC generator and the DLL writer, nothing else', () => {
	assert.deepEqual(Object.keys(generator).sort(), ['kbdDll', 'windowsKeyboardLayout']);
	assert.deepEqual(Object.keys(generator.kbdDll).sort(), Object.keys(KBD_DLL).sort());
});

test('each name holds its own module', () => {
	const klcGenerator = require('../../../src/common/windows-keyboard-layout.cjs');
	assert.equal(generator.windowsKeyboardLayout, klcGenerator);
	assert.ok(Object.hasOwn(generator.windowsKeyboardLayout, 'encodeKlc'));
	for (const [name, [witness, module]] of Object.entries(KBD_DLL)) {
		assert.equal(generator.kbdDll[name], module, name);
		assert.ok(Object.hasOwn(generator.kbdDll[name], witness), `${name}.${witness}`);
	}
});

test('no caller can replace a module of the entry', () => {
	assert.ok(Object.isFrozen(generator));
	assert.ok(Object.isFrozen(generator.kbdDll));
});
