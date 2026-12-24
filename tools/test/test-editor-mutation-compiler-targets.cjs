// tools/test/test-editor-mutation-compiler-targets.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (targets and selectors)
 * DESCRIPTION:
 * Compiles small structured sources for each target and variant and compares
 * refusals, modifier selectors, remaps and platform keys.
 *
 * FEATURES & RATIONALE:
 * 1. Package sources in this realm (lib/layout-editor-package.cjs), so a
 *    mutation run on the compiler reaches these assertions.
 * 2. One small source per rule: a wrong row, reason or refusal names its rule.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Compiler,
	TABLES,
	UNUSED,
	layer,
	document,
	compile,
	refuses,
	rows,
	selectors
} = require('./lib/editor-mutation-compiler.cjs');

// ===========================
// ======= 1/ Refusals =======
// ===========================

{
	const plain = document([layer('base', [], { KeyA: { text: 'a' } })]);
	refuses(() => compile(plain, { variant: 'jis' }), 'source_variant', 'jis');
	refuses(() => compile(plain, { platform: 'bsd' }), 'source_platform', 'bsd');
	refuses(() => compile(plain, { platform: 'toString' }), 'source_platform', 'toString');
	refuses(() => compile({ ...plain, format: 'other' }), 'source_format', 'format');
	const preserved = {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'demo', name: 'Demo' },
		physical: { base: 'iso' },
		imported_keylayout: { text: compile(plain).text, convention: 'iso' }
	};
	refuses(() => compile(preserved), 'source_imported_preserved', 'imported_keylayout');
	// A converter target reads the preserved file unchanged, and a structured one compiled.
	assert.deepEqual(Compiler.targetKeylayout(preserved, TABLES, 'linux'), {
		text: preserved.imported_keylayout.text,
		convention: 'iso',
		omitted: []
	});
	const nav = layer('nav', ['shift_left'], { KeyA: { text: 'n' } });
	const structured = document([plain.layers[0], nav]);
	const target = Compiler.targetKeylayout(structured, TABLES, 'linux');
	assert.deepEqual(rows(target.text), [{ 0: 'a' }]);
	assert.deepEqual(target, {
		text: compile(structured, { platform: 'linux' }).text,
		convention: 'iso',
		omitted: [{ path: 'layers.nav', reason: 'sided_modifier_not_in_linux' }]
	});
	refuses(
		() => Compiler.targetKeylayout({ ...preserved, version: 2 }, TABLES, 'linux'),
		'source_version',
		'version'
	);
}

// =====================================
// ======= 2/ Modifier selectors =======
// =====================================

const TOKEN_CASES = {
	shift: ['anyShift', 'anyShift'],
	shift_left: ['shift', null],
	shift_right: ['rightShift', null],
	alt: ['anyOption', 'anyOption'],
	alt_left: ['option', null],
	alt_right: ['rightOption', 'anyOption'],
	control: ['anyControl', 'anyControl'],
	control_left: ['control', null],
	control_right: ['rightControl', null],
	meta: ['command', 'command'],
	caps_lock: ['caps', 'caps'],
	kana: ['anyOption', 'anyOption']
};
for (const [id, [macos, converter]] of Object.entries(TOKEN_CASES)) {
	const source = document([layer('base', []), layer('level', [id], { KeyA: { text: 'x' } })]);
	assert.deepEqual(selectors(compile(source).text), [[''], [macos]], `macOS ${id}`);
	for (const platform of ['linux', 'windows']) {
		const { text, omitted } = compile(source, { platform });
		assert.deepEqual(
			selectors(text),
			converter === null ? [['']] : [[''], [converter]],
			`${platform} ${id}`
		);
		assert.deepEqual(
			omitted,
			converter === null
				? [{ path: 'layers.level', reason: `sided_modifier_not_in_${platform}` }]
				: []
		);
	}
}

{
	const level = (id, required, extra) => layer(id, required, { KeyA: { text: 'x' } }, extra);
	const omitted = (layers, options, extra) =>
		compile(document([layer('base', []), ...layers], extra), options).omitted;
	const roya = { modifiers: [{ id: 'roya', mode: 'held', keys: ['KeyR'] }] };

	// Alt of any side takes the Option level: a Kana layer is then left out everywhere.
	for (const alt of ['alt', 'alt_left', 'alt_right'])
		assert.deepEqual(
			omitted([level('kana', ['kana']), level('altgr', [alt])]),
			[{ path: 'layers.kana', reason: 'kana_level_taken_by_alt' }],
			alt
		);
	assert.equal(Compiler.usesAlt({}), false);
	assert.equal(Compiler.usesAlt({ layers: [level('a', ['shift'])] }), false);
	assert.equal(Compiler.usesAlt({ layers: [level('a', ['shift', 'alt'])] }), true);
	assert.equal(Compiler.usesAlt({ layers: [level('a', []), level('b', ['alt'])] }), true);
	assert.equal(Compiler.usesAlt({ layers: [level('a', [], { optional: ['alt_right'] })] }), true);
	const alternatives = [
		{ required: ['shift'], optional: [] },
		{ required: ['alt_left'], optional: [] }
	];
	assert.equal(Compiler.usesAlt({ layers: [level('a', [], { alternatives })] }), true);

	// The reason names what is missing: a custom or unnamed modifier, or a side.
	assert.deepEqual(omitted([level('nav', ['roya'])], {}, roya), [
		{ path: 'modifiers.roya', reason: 'custom_modifier_not_in_keylayout' },
		{ path: 'layers.nav', reason: 'modifier_not_in_keylayout' }
	]);
	assert.deepEqual(omitted([level('num', ['num_lock'])]), [
		{ path: 'layers.num', reason: 'modifier_not_in_keylayout' }
	]);
	assert.deepEqual(omitted([level('side', ['meta_right', 'shift'])]), [
		{ path: 'layers.side', reason: 'modifier_not_in_keylayout' }
	]);
	assert.deepEqual(omitted([level('both', ['kana', 'shift_left'])], { platform: 'linux' }), [
		{ path: 'layers.both', reason: 'sided_modifier_not_in_linux' }
	]);
	assert.deepEqual(
		omitted([level('left', ['shift_left']), level('altgr', ['alt'])], { platform: 'windows' }),
		[{ path: 'layers.left', reason: 'sided_modifier_not_in_windows' }]
	);
	// One selector no target token holds leaves the layer out, optional or alternative.
	assert.deepEqual(omitted([level('opt', ['shift'], { optional: ['num_lock'] })]), [
		{ path: 'layers.opt', reason: 'modifier_not_in_keylayout' }
	]);
	const alternative = { alternatives: [{ required: ['scroll_lock'], optional: [] }] };
	assert.deepEqual(omitted([level('alt', ['shift'], alternative)]), [
		{ path: 'layers.alt', reason: 'modifier_not_in_keylayout' }
	]);
	assert.deepEqual(
		selectors(
			compile(
				document([
					layer('base', []),
					level('alt', ['shift'], alternative),
					level('caps', ['caps_lock'])
				])
			).text
		),
		[[''], ['caps']]
	);
}

// ==============================================
// ======= 3/ Remaps, platforms, variants =======
// ==============================================

{
	const keys = {
		KeyA: { text: 'a' },
		KeyB: { text: 'b' },
		KeyC: { text: 'c' },
		KeyD: { text: 'd' }
	};
	const source = document([layer('base', [], keys)], {
		remap: {
			KeyA: 'KeyB',
			KeyB: 'KeyA',
			KeyC: '',
			KeyD: 'KeyZ',
			Enter: 'KeyA',
			KeyE: 'Enter',
			CapsLock: ''
		}
	});
	const compiled = compile(source);
	assert.deepEqual(rows(compiled.text), [{ 0: 'b', 8: UNUSED, 11: 'a' }]);
	assert.deepEqual(compiled.omitted, [
		{ path: 'remap.Enter', reason: 'system_or_modifier_key_remap' },
		{ path: 'remap.KeyE', reason: 'system_or_modifier_key_remap' },
		{ path: 'remap.CapsLock', reason: 'system_or_modifier_key_remap' }
	]);
}

{
	const base = layer(
		'base',
		[],
		{ KeyA: { text: 'a' }, KeyB: { text: 'b' } },
		{ platform_keys: { linux: { KeyA: { text: 'L' } }, windows: { KeyB: { text: 'W' } } } }
	);
	const source = document([base]);
	assert.deepEqual(rows(compile(source).text), [{ 0: 'a', 11: 'b' }]);
	assert.deepEqual(rows(compile(source, { platform: 'linux' }).text), [{ 0: 'L', 11: 'b' }]);
	assert.deepEqual(rows(compile(source, { platform: 'windows' }).text), [{ 0: 'a', 11: 'W' }]);
}

{
	// ANSI: the ISO key left of Z moves onto Backquote (or the declared key), each
	// declared pair swaps, an absence moves too, then the ANSI variant's own keys apply.
	const keys = {
		Backquote: { text: '$' },
		IntlBackslash: { text: 'ê' },
		Backslash: { text: '|' },
		KeyA: { text: 'a' }
	};
	const swaps = { base: 'iso', ansi_swaps: [['Backslash', 'BracketRight']] };
	const ansiKeys = { ansi_keys: { KeyA: { text: 'A' } } };
	const source = document([layer('base', [], keys, ansiKeys)], { physical: swaps });
	assert.deepEqual(rows(compile(source).text), [{ 0: 'a', 10: '$', 42: '|', 50: 'ê' }]);
	assert.deepEqual(rows(compile(source, { variant: 'ansi' }).text), [
		{ 0: 'A', 10: 'ê', 30: '|', 50: '$' }
	]);
	assert.deepEqual(Compiler.ansiPairs(source), [
		['IntlBackslash', 'Backquote'],
		['Backslash', 'BracketRight']
	]);
	const moved = document([layer('base', [], keys)], {
		physical: { base: 'iso', ansi_extra_key: 'KeyA' }
	});
	assert.deepEqual(Compiler.ansiPairs(moved), [['IntlBackslash', 'KeyA']]);
	assert.deepEqual(rows(compile(moved, { variant: 'ansi' }).text), [
		{ 0: 'ê', 10: '$', 42: '|', 50: 'a' }
	]);
	const absent = document([layer('base', [], { Backquote: { text: '$' } })]);
	assert.deepEqual(rows(compile(absent, { variant: 'ansi' }).text), [{ 50: '$' }]);
}

console.log('layout source compiler targets: ok');
