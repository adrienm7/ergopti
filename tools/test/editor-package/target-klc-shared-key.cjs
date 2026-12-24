// tools/test/editor-package/target-klc-shared-key.cjs

/**
 * ==============================================================================
 * MODULE: Layout Target Compiler Tests, One Modifier Bit per Key
 * DESCRIPTION:
 * Checks that the Windows KLC plan of
 * {editor}/src/common/layout_composer/target_compiler.js never puts two
 * modifier bits on one physical key, whose scan code a KLC can name in one
 * LAYOUT row only (klc-one-bit-per-key).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { IO } = loadEditorPackage();
const Target = vm.runInThisContext('LayoutTargetCompiler');
const TABLES = vm.runInThisContext('LAYOUT_SOURCE_TABLES');
const REASON = 'modifier_key_taken_in_klc';

/** The KLC compilation of a source with one layer per named modifier. */
function compile(modifiers, ids, more = {}) {
	const doc = Object.assign(IO.create('demo', 'Demo'), more);
	doc.modifiers = Object.entries(modifiers).map(([id, keys]) => ({ id, mode: 'held', keys }));
	for (const id of ids)
		doc.layers.push({
			id: `layer_${id}`,
			required: [id],
			optional: [],
			keys: { KeyA: { text: id } }
		});
	const { plan, omitted } = Target.compile(doc, TABLES, 'windows');
	const codes = plan.modifier_bits.map((bit) => bit.scan_code);
	assert.equal(new Set(codes).size, codes.length, 'each scan code has one row');
	return {
		bits: plan.modifier_bits.map((bit) => `${bit.modifier}:${bit.bit}:${bit.key}`),
		layers: omitted.filter((entry) => entry.path.startsWith('layers.'))
	};
}
const left = (id) => [{ path: `layers.layer_${id}`, reason: REASON }];

// Two modifiers on the same key: the first takes it, the other's layer is reported.
assert.deepEqual(compile({ one: ['CapsLock'], two: ['CapsLock'] }, ['one', 'two']), {
	bits: ['one:roya:CapsLock'],
	layers: left('two')
});

// The other one moves to its next key when it has one.
assert.deepEqual(compile({ one: ['CapsLock'], two: ['CapsLock', 'F12'] }, ['one', 'two']), {
	bits: ['one:roya:CapsLock', 'two:loya:F12'],
	layers: []
});

// Kana takes its key first, then a custom modifier sharing it is reported.
assert.deepEqual(
	compile({ one: ['CapsLock'] }, ['one', 'kana'], { windows: { kana_key: 'CapsLock' } }),
	{ bits: ['kana:kana:CapsLock'], layers: left('one') }
);

// A sided modifier and a custom one on its key share it as well.
assert.deepEqual(compile({ one: ['ShiftRight'] }, ['shift_right', 'one']), {
	bits: ['shift_right:roya:ShiftRight'],
	layers: left('one')
});

// A key no KLC can move keeps its own reason.
assert.deepEqual(compile({ one: ['CapsLock'], two: ['ControlRight'] }, ['one', 'two']).layers, [
	{ path: 'layers.layer_two', reason: 'modifier_key_not_in_klc' }
]);

console.log('[OK] layout target compiler: one KLC modifier bit per key');
