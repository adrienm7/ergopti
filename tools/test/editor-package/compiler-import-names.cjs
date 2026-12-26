// tools/test/editor-package/compiler-import-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (names an import keeps)
 * DESCRIPTION:
 * Imports .keylayout files whose keyboard or dead-key names are unusual and
 * compiles them back, against {format}/schema/layout-source-format.md: an
 * internal_name or action_id is written only when it differs from the default,
 * and the compiled file names every action as the imported one did.
 *
 * FEATURES & RATIONALE:
 * 1. The round trip is the contract: a dropped action_id is only wrong, and a
 *    kept one only redundant, against the name the compiler derives.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { act, action, key, map, read } = require('../lib/editor-mutation-compiler-keylayout.cjs');
const { compile, Composer } = require('../lib/editor-mutation-compiler.cjs');

// =================================
// ======= 1/ Nameless files =======
// =================================

for (const attributes of ['', 'name=""', 'id="-5"']) {
	const source = read({ attributes });
	assert.equal(source.layout.name, 'kb', 'a file without a name takes the source id');
	assert(!('internal_name' in source.exports.macos), attributes);
	assert.equal(Composer.parseModel(compile(source).text).name, 'kb');
}

// =================================
// ======= 2/ Dead-key names =======
// =================================

/** The action ids a compiled variant of a source writes, in file order. */
const actionIds = (source, variant = 'iso') => [
	...Composer.parseModel(compile(source, { variant }).text).actions.keys()
];
/** One dead key on C, with its action id and terminator, beside other keys. */
const dead = (id, terminator, keys = [], actions = [], extra = {}) =>
	read({
		maps: [map(0, [act(8, id), ...keys])],
		actions: [action(id, 'state="none" next="circ"'), ...actions],
		terminators: { circ: terminator },
		...extra
	});

{
	// A key typing the terminator outside every rule does not take its name: the
	// compiler derives "^", so "dead_circ" must be written and "^" need not.
	const plain = [key(0, '^')];
	const named = dead('dead_circ', '^', plain);
	assert.equal(named.dead_keys[0].action_id, 'dead_circ');
	assert.deepEqual(actionIds(named), ['dead_circ']);
	const derived = dead('^', '^', plain);
	assert(!('action_id' in derived.dead_keys[0]));
	assert.deepEqual(actionIds(derived), ['^']);
}
{
	// The ANSI map replaces the only key composing as "^": the compiler derives
	// "dead_circ" for ISO and "^" for ANSI, so only a written id names both alike.
	const source = dead('dead_circ', '^', [act(0, '^')], [action('^', 'state="none" output="★"')], {
		layouts:
			'<layout first="0" last="0" mapSet="ISO" modifiers="m"/>' +
			'<layout first="1" last="30" mapSet="ANSI" modifiers="m"/>',
		ansi: [map(0, [act(8, 'dead_circ'), key(0, 'a')])]
	});
	assert.equal(source.dead_keys[0].action_id, 'dead_circ');
	assert(actionIds(source).includes('dead_circ'));
	assert.deepEqual(actionIds(source, 'ansi'), ['dead_circ']);
}

// ===================================
// ======= 3/ Names in conflict ======
// ===================================

{
	// A text action may hold the very name a dead key would be given by default.
	const text = action('dead_circ', 'state="none" output="x"', 'state="circ" output="y"');
	const source = dead('mine', '^^', [act(0, 'dead_circ')], [text]);
	assert.equal(source.dead_keys[0].action_id, 'mine');
	assert.deepEqual(actionIds(source), ['dead_circ', 'mine']);
}
{
	// The states only another dead key enters have no action in the file, but the
	// source names them: "dead_s" and "dead_s_2" are texts, "^" is a dead key.
	const taken = ['dead_s', 'dead_s_2'];
	const source = dead(
		'^',
		'´',
		taken.map((id, index) => act(index, id)),
		[
			action('a', 'state="none" output="a"', 'state="circ" next="s"', 'state="s" next="t"'),
			...taken.map((id) => action(id, 'state="none" output="x"', 'state="s" output="y"'))
		],
		{ terminators: { s: '', t: '^', circ: '´' } }
	);
	assert.deepEqual(
		source.dead_keys.map((record) => [record.id, record.action_id]),
		[
			['s', 'dead_s_3'],
			['t', 'dead_t'],
			['circ', '^']
		]
	);
	for (const variant of ['iso', 'ansi'])
		assert.deepEqual(actionIds(source, variant).sort(), ['^', 'a', ...taken].sort());
}

console.log('layout source compiler import names: ok');
