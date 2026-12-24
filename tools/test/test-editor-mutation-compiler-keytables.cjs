// tools/test/test-editor-mutation-compiler-keytables.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (key tables)
 * DESCRIPTION:
 * Builds the key tables of the package source compiler and compares the code of
 * each key with expectations written by hand from {format}/schema/layout-source-format.md.
 *
 * FEATURES & RATIONALE:
 * 1. Package sources in this realm (lib/layout-editor-package.cjs), so a
 *    mutation run on the compiler reaches these assertions.
 * 2. Tables small enough to hold one conflict each: a refusal names its rule.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Compiler, TABLES, refuses } = require('./lib/editor-mutation-compiler.cjs');

// =============================
// ======= 1/ Key tables =======
// =============================

{
	// Apple numbers the key left of 1 and the ISO key apart on ISO and ANSI boards.
	const iso = Compiler.keyTable(TABLES, 'iso');
	const ansi = Compiler.keyTable(TABLES, 'ansi');
	assert.deepEqual([iso.code('Backquote'), iso.code('IntlBackslash')], [10, 50]);
	assert.deepEqual([ansi.code('Backquote'), ansi.code('IntlBackslash')], [50, 10]);
	assert.equal(iso.code('KeyA'), 0);
	assert.equal(iso.byMac.get(0), 'KeyA');
	assert.equal(iso.byMac.get(36), 'Enter');
	assert.equal(iso.byMac.get(105), 'F13', 'F13 wins over PrintScreen');
	assert.equal(iso.code('PrintScreen'), undefined);
	assert.equal(iso.code('NumpadEqual'), 81);
	assert.equal(iso.character.size, TABLES.macKeycodes.keys.length);
	assert(iso.character.has('KeyA') && !iso.character.has('Enter'));
	assert(!iso.byName.has('NonConvert'), 'a key macOS reports no code for has none');
	assert(!iso.byName.has('MouseMiddle'), 'a mouse button is no key');

	// MacCode<n> names a code no table names, spelled one way, within 0 to 127.
	assert.equal(iso.code('MacCode66'), 66);
	assert.equal(iso.code('MacCode127'), 127);
	for (const name of [
		'MacCode128',
		'MacCode066',
		'MacCode36',
		'MacCode',
		'MacCode1270',
		'MacCode66b',
		'XMacCode66',
		'MacCodeAB'
	])
		assert.equal(iso.code(name), undefined, name);
}

/** Key tables small enough to hold one conflict each. */
const tables = (character, physical, unregistered) => ({
	macKeycodes: { keys: character },
	physicalKeys: { keys: physical },
	hidUsages: { unregistered }
});

{
	const names = (unregistered, physical = {}) => [
		...Compiler.keyTable(
			tables([], physical, Object.fromEntries(unregistered.map(([name, hs]) => [name, { hs }]))),
			'iso'
		).byMac
	];
	// The function key names the code whichever comes first, and only a function key does.
	for (const [other, code] of [
		['PrintScreen', 105],
		['XF13', 105],
		['F13Lock', 105],
		['Fn', 105]
	]) {
		assert.deepEqual(
			names([
				[other, code],
				['F13', code]
			]),
			[[code, 'F13']],
			`${other} first`
		);
		assert.deepEqual(
			names([
				['F13', code],
				[other, code]
			]),
			[[code, 'F13']],
			`${other} last`
		);
		assert.deepEqual(
			names([
				[other, code],
				['Pause', code]
			]),
			[[code, other]],
			'order kept'
		);
		assert.deepEqual(
			names([
				['Pause', code],
				[other, code]
			]),
			[[code, 'Pause']],
			'order kept'
		);
	}
	for (const [first, second] of [
		['F5', 'F13'],
		['F13', 'F14']
	])
		assert.deepEqual(
			names([
				[first, 7],
				[second, 7]
			]),
			[[7, first]],
			'two function keys keep their order'
		);
	assert.deepEqual(
		names([
			['PrintScreen', 105],
			['Pause', 113],
			['F13', 105]
		]),
		[
			[105, 'F13'],
			[113, 'Pause']
		],
		'a function key goes before every other key'
	);
	// A name or a code the registry has is not taken again.
	const physical = { Pause: { kind: 'key', hs: 113 } };
	assert.deepEqual(names([['Pause', 7]], physical), [[113, 'Pause']]);
	assert.deepEqual(names([['Other', 113]], physical), [[113, 'Pause']]);
	// Only a key with a macOS code is one, and a character key keeps its own code.
	const table = Compiler.keyTable(
		tables(
			[{ code: 'KeyA', mac: 0 }],
			{
				KeyA: { kind: 'key', hs: 9 },
				MouseLeft: { kind: 'mouse_button', hs: 5 },
				Convert: { kind: 'key', hs: null }
			},
			{}
		),
		'iso'
	);
	assert.deepEqual([...table.byName], [['KeyA', 0]]);
	// Two names for one code, or two codes for one name, is a broken table.
	refuses(
		() =>
			Compiler.keyTable(
				tables([{ code: 'KeyA', mac: 0 }], { KeyB: { kind: 'key', hs: 0 } }, {}),
				'iso'
			),
		'source_key_table',
		'KeyB:0'
	);
	refuses(
		() =>
			Compiler.keyTable(
				tables(
					[
						{ code: 'KeyA', mac: 0 },
						{ code: 'KeyA', mac: 1 }
					],
					{},
					{}
				),
				'iso'
			),
		'source_key_table',
		'KeyA:1'
	);
}

console.log('layout source compiler key tables: ok');
