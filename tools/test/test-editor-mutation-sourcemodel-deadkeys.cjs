// tools/test/test-editor-mutation-sourcemodel-deadkeys.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Model Behaviour Tests, Dead Keys and Magic
 * DESCRIPTION:
 * Checks how LayoutSource validates the dead keys and the magic tables of a
 * layout source, each refusal with its code and path.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { S, clone, accepts, refuses } = require('./lib/editor-mutation-sourcemodel.cjs');

// ===================================
// ======= 1/ Dead keys ==============
// ===================================

refuses((d) => (d.dead_keys = 'x'), 'dead_keys');
refuses((d) => (d.dead_keys[0].x = 1), 'dead_keys[0].x', 'source_unknown_field');
for (const field of ['terminator', 'rules'])
	refuses((d) => {
		d.dead_keys[0].id = 'X';
		delete d.dead_keys[0][field];
	}, `dead_keys[0].${field}`);
refuses((d) => delete d.dead_keys[0].id, 'dead_keys[0].id');
refuses((d) => (d.dead_keys[0].id = 'Circ'), 'dead_keys[0].id');
refuses((d) => (d.dead_keys[0].name = ''), 'dead_keys[0].name');
refuses((d) => (d.dead_keys[1].id = 'circ'), 'dead_keys[1]', 'source_duplicate');
for (const field of ['state', 'action_id']) {
	refuses((d) => (d.dead_keys[0][field] = ''), `dead_keys[0].${field}`);
	for (const control of ['a\u0000', '\u001f', '\u007f', '\u009f'])
		refuses((d) => (d.dead_keys[0][field] = control), `dead_keys[0].${field}`);
	accepts((d) => (d.dead_keys[0][field] = ' ~\u00a0'));
}
refuses((d) => (d.dead_keys[0].state = 'none'), 'dead_keys[0].state', 'source_duplicate');
refuses((d) => (d.dead_keys[1].state = 'dead 1'), 'dead_keys[1].state', 'source_duplicate');
// Without a state of its own a dead key's id is its state.
refuses((d) => (d.dead_keys[0].state = 'trema'), 'dead_keys[1].state', 'source_duplicate');
refuses((d) => delete d.dead_keys[0].terminator, 'dead_keys[0].terminator');
refuses((d) => (d.dead_keys[0].terminator = 1), 'dead_keys[0].terminator');
refuses((d) => (d.dead_keys[0].rules = {}), 'dead_keys[0].rules');
refuses((d) => (d.dead_keys[1].rules = [1]), 'dead_keys[1].rules[0]');
const rule = (value) => (d) => (d.dead_keys[1].rules = [value]);
refuses(rule({ input: 'a', text: 'b', x: 1 }), 'dead_keys[1].rules[0].x', 'source_unknown_field');
refuses(rule({ text: 'b' }), 'dead_keys[1].rules[0]');
refuses(rule({ input: 'a', input_dead_key: 'circ', text: 'b' }), 'dead_keys[1].rules[0]');
refuses(rule({ input: '', text: 'b' }), 'dead_keys[1].rules[0].input');
refuses(
	rule({ input_dead_key: 'gone', text: 'b' }),
	'dead_keys[1].rules[0].input_dead_key',
	'source_reference'
);
refuses(rule({ input: 'a' }), 'dead_keys[1].rules[0]');
refuses(rule({ input: 'a', text: 2 }), 'dead_keys[1].rules[0].text');
refuses(rule({ input: 'a', next: 'gone' }), 'dead_keys[1].rules[0].next', 'source_reference');
accepts(rule({ input: 'a', next: 'trema' }));
refuses(
	(d) =>
		(d.dead_keys[1].rules = [
			{ input: 'a', text: 'b' },
			{ input: 'a', text: 'c' }
		]),
	'dead_keys[1].rules[1]',
	'source_duplicate'
);
refuses(
	(d) =>
		(d.dead_keys[1].rules = [
			{ input_dead_key: 'circ', text: 'b' },
			{ input_dead_key: 'circ', text: 'c' }
		]),
	'dead_keys[1].rules[1]',
	'source_duplicate'
);
// The typed text "circ" and the dead key circ are different inputs.
accepts(
	(d) =>
		(d.dead_keys[1].rules = [
			{ input: 'circ', text: 'b' },
			{ input_dead_key: 'circ', text: 'c' }
		])
);
accepts((d) => {
	d.dead_keys[1].rules = [
		{ input: 'a', text: 'b' },
		{ input: 'b', text: 'c' },
		{ input_dead_key: 'circ', text: 'b' },
		{ input_dead_key: 'trema', text: 'c' }
	];
});

// =====================================
// ======= 2/ Magic tables =============
// =====================================

refuses((d) => (d.magic = 'x'), 'magic');
refuses((d) => (d.magic[0].x = 1), 'magic[0].x', 'source_unknown_field');
refuses((d) => delete d.magic[0].id, 'magic[0].id');
refuses((d) => {
	d.magic[0].id = 'X';
	delete d.magic[0].rules;
}, 'magic[0].rules');
refuses((d) => (d.magic[0].id = 'Star'), 'magic[0].id');
refuses((d) => (d.magic[1].id = 'star'), 'magic[1]', 'source_duplicate');
refuses((d) => (d.magic[0].rules = 1), 'magic[0].rules');
const magic = (value) => (d) => (d.magic[0].rules = [value]);
refuses(magic({ after: 'a', types: 'b', x: 1 }), 'magic[0].rules[0].x', 'source_unknown_field');
refuses(magic({ types: 'b' }), 'magic[0].rules[0].after');
refuses(magic({ after: '', types: 1 }), 'magic[0].rules[0].after');
refuses(magic({ after: 1 }), 'magic[0].rules[0].types');
refuses(magic({ after: '', types: 'b' }), 'magic[0].rules[0].after');
refuses(magic({ after: 'abc', types: 'b' }), 'magic[0].rules[0].after', 'source_magic_context');
refuses(magic({ after: 'a\n', types: 'b' }), 'magic[0].rules[0].after', 'source_magic_context');
accepts(magic({ after: '😀😀', types: 'b' }), 'a context counts characters');
refuses(magic({ after: 'a', types: '' }), 'magic[0].rules[0].types');
refuses(magic({ after: 'a', types: 'x\t' }), 'magic[0].rules[0].types', 'source_magic_types');
accepts(magic({ after: 'a', types: '😀'.repeat(256) }), '256 characters');
refuses(
	magic({ after: 'a', types: 'x'.repeat(257) }),
	'magic[0].rules[0].types',
	'source_magic_types'
);
refuses(
	(d) =>
		(d.magic[0].rules = [
			{ after: 'a', types: 'b' },
			{ after: 'a', types: 'c' }
		]),
	'magic[0].rules[1]',
	'source_duplicate'
);
accepts((d) => (d.magic[0].fallback = ''));
accepts((d) => delete d.magic[0].fallback);
refuses((d) => (d.magic[0].fallback = 1), 'magic[0].fallback');
refuses((d) => (d.magic[0].fallback = 'a\r'), 'magic[0].fallback', 'source_magic_types');
refuses((d) => (d.magic[0].fallback = 'x'.repeat(257)), 'magic[0].fallback', 'source_magic_types');
assert.deepEqual(clone(S.CONTEXT_KEYS), { repeat_depths: [1, 2], context_max: 2, types_max: 256 });

console.log('[OK] editor mutation: source model, dead keys and magic');
