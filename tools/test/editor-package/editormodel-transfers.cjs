// tools/test/editor-package/editormodel-transfers.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Model Transfer and Case Tests
 * DESCRIPTION:
 * Edits small documents through the package's own editor_model.js and checks
 * the moves of mappings, the other case of a letter and the layer the held
 * modifiers reach.
 *
 * FEATURES & RATIONALE:
 * 1. Whole documents are compared: a leftover empty table or a lost neighbour
 *    is a wrong result, not only a wrong cell.
 * 2. Every edit goes through `edit`, which also proves that the document given
 *    and the caller's own arrays are left as they were (undo keeps them).
 * 3. The package source, not a mount: {tools.test}/lib/layout-editor-package.cjs
 *    says why a mutation run needs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	M,
	letter,
	layer,
	source,
	layerless,
	edit,
	refused,
	magicTable
} = require('../lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor model transfer tests');

// ============================
// ============================
// ======= 1/ Transfers =======
// ============================
// ============================

test('two keys swap, or the first is copied, within the shared mappings', () => {
	const doc = source({ layers: [layer('base', [], { KeyA: letter('a'), KeyB: letter('b') })] });
	const keys = (value) => source({ layers: [layer('base', [], value)] });
	assert.deepEqual(
		edit('transferMapping', doc, 'base', 'KeyA', 'KeyB', null, false),
		keys({ KeyA: letter('b'), KeyB: letter('a') })
	);
	assert.deepEqual(
		edit('transferMapping', doc, 'base', 'KeyA', 'KeyB', null, true),
		keys({ KeyA: letter('a'), KeyB: letter('a') })
	);
	assert.deepEqual(
		edit('transferMapping', doc, 'base', 'KeyA', 'KeyC', null, false),
		keys({ KeyB: letter('b'), KeyC: letter('a') }),
		'an empty key takes it'
	);
	assert.equal(M.transferMapping(doc, 'base', 'KeyA', 'KeyA', null, false), doc, 'no edit at all');
});

test('the overrides of one OS swap without touching the shared mappings', () => {
	const shared = { KeyA: letter('a'), KeyB: letter('b') };
	const linux = (value) =>
		source({ layers: [layer('base', [], shared, { platform_keys: { linux: value } })] });
	const doc = linux({ KeyA: letter('1'), KeyB: letter('2') });
	assert.deepEqual(
		edit('transferMapping', doc, 'base', 'KeyA', 'KeyB', 'linux', false),
		linux({ KeyA: letter('2'), KeyB: letter('1') })
	);
	// A key without an override gives the shared mapping it types there.
	assert.deepEqual(
		edit('transferMapping', linux({ KeyA: letter('1') }), 'base', 'KeyA', 'KeyB', 'linux', false),
		linux({ KeyA: letter('b'), KeyB: letter('1') })
	);
});

test('swapping two magic keys keeps both tables', () => {
	const doc = source({
		layers: [layer('base', [], { KeyA: { magic: 'star' }, KeyB: { magic: 'moon' } })],
		magic: [magicTable('star', [{ after: 'a', types: 'b' }]), magicTable('moon', [], 'm')]
	});
	const swapped = edit('transferMapping', doc, 'base', 'KeyA', 'KeyB', null, false);
	assert.deepEqual(swapped.magic, doc.magic);
	assert.deepEqual(swapped.layers[0].keys, { KeyA: { magic: 'moon' }, KeyB: { magic: 'star' } });
});

test('a whole layer moves or copies over another', () => {
	const doc = source({
		layers: [
			layer('base', [], { KeyA: letter('a'), KeyB: letter('b') }),
			layer('up', ['shift'], { KeyB: letter('B'), KeyC: letter('C') })
		]
	});
	const merged = { KeyA: letter('a'), KeyB: letter('b'), KeyC: letter('C') };
	assert.deepEqual(
		edit('transferLayer', doc, 'base', 'up', false),
		source({ layers: [layer('base', []), layer('up', ['shift'], merged)] })
	);
	assert.deepEqual(
		edit('transferLayer', doc, 'base', 'up', true),
		source({ layers: [doc.layers[0], layer('up', ['shift'], merged)] })
	);
	assert.equal(M.transferLayer(doc, 'up', 'up', false), doc, 'no edit at all');
	refused(() => M.transferLayer(doc, 'nowhere', 'up', false), 'layer_unknown', 'layers.nowhere');
});

// =======================
// =======================
// ======= 2/ Case =======
// =======================
// =======================

const CASED = source({
	layers: [
		{ ...layer('base', []), optional: ['shift'] },
		layer('caps_shift', ['shift', 'caps_lock']),
		{ ...layer('shift_locked', ['shift']), optional: ['caps_lock'] },
		layer('up', ['shift']),
		{ ...layer('altgr', ['alt_right', 'control']), optional: ['caps_lock'] },
		{ ...layer('altgr_up', ['control', 'shift', 'alt_right']), optional: ['caps_lock'] },
		layer('meta', ['meta'])
	]
});

test('the case layer has the same modifiers with Shift added or removed', () => {
	assert.deepEqual(M.caseLayer(CASED, 'base'), { id: 'up', upper: true });
	assert.deepEqual(M.caseLayer(CASED, 'up'), { id: 'base', upper: false });
	assert.deepEqual(M.caseLayer(CASED, 'altgr'), { id: 'altgr_up', upper: true });
	assert.deepEqual(M.caseLayer(CASED, 'altgr_up'), { id: 'altgr', upper: false });
	for (const id of ['meta', 'caps_shift', 'shift_locked'])
		assert.equal(M.caseLayer(CASED, id), null, `${id} has no other case`);
	refused(() => M.caseLayer(CASED, 'nowhere'), 'layer_unknown', 'layers.nowhere');
});

test('a layer sharing one modifier only is not the other case', () => {
	const doc = source({
		layers: [
			layer('base', []),
			layer('mix', ['control', 'alt']),
			layer('near', ['shift', 'control', 'meta'])
		]
	});
	assert.equal(M.caseLayer(doc, 'mix'), null);
	assert.equal(M.caseLayer(doc, 'near'), null);
});

test('a letter fills its other case on the case layer', () => {
	const set = (doc, id, text, platform = null, overwrite = false) => {
		const next = edit(
			'setMappingWithCase',
			doc,
			id,
			'KeyA',
			text === null ? null : letter(text),
			platform,
			overwrite
		);
		return ['base', 'up'].map((at) => {
			const found = M.mappingAt(next, at, 'KeyA', platform);
			return found && `${found.scope}:${found.mapping.text}`;
		});
	};
	assert.deepEqual(set(CASED, 'base', 'é'), ['all:é', 'all:É']);
	assert.deepEqual(set(CASED, 'up', 'É'), ['all:é', 'all:É']);
	assert.deepEqual(set(CASED, 'base', '𐐨'), ['all:𐐨', 'all:𐐀'], 'a letter of two code units');
	assert.deepEqual(set(CASED, 'base', 'E'), ['all:E', null], 'a capital has no upper case');
	assert.deepEqual(set(CASED, 'base', '1'), ['all:1', null]);
	assert.deepEqual(set(CASED, 'base', 'ß'), ['all:ß', null], 'its other case is two letters');
	assert.deepEqual(set(CASED, 'base', 'ab'), ['all:ab', null]);
	assert.deepEqual(set(CASED, 'base', ''), ['all:', null]);
	assert.deepEqual(set(CASED, 'base', null), [null, null]);
	const taken = M.setMapping(CASED, 'up', 'KeyA', letter('X'), null);
	assert.deepEqual(set(taken, 'base', 'a'), ['all:a', 'all:X'], 'a filled cell is kept');
	assert.deepEqual(set(taken, 'base', 'a', null, true), ['all:a', 'all:A'], 'unless asked');
	assert.deepEqual(
		set(taken, 'base', 'a', 'linux'),
		['linux:a', 'linux:A'],
		'a shared cell is not an override'
	);
	const own = M.setMapping(taken, 'up', 'KeyA', letter('Y'), 'linux');
	assert.deepEqual(set(own, 'base', 'a', 'linux'), ['linux:a', 'linux:Y']);
	const none = edit('setMappingWithCase', CASED, 'meta', 'KeyA', letter('a'), null, true);
	assert.deepEqual(none, M.setMapping(CASED, 'meta', 'KeyA', letter('a'), null));
	const dead = M.setDeadKey(CASED, 'circ', '', '^');
	assert.deepEqual(
		edit('setMappingWithCase', dead, 'base', 'KeyA', { dead_key: 'circ' }, null, true),
		M.setMapping(dead, 'base', 'KeyA', { dead_key: 'circ' }, null)
	);
});

// ============================
// ============================
// ======= 3/ Selection =======
// ============================
// ============================

test('the held modifiers reach the most specific layer that allows them', () => {
	const doc = source({
		modifiers: [
			{ id: 'a_b', mode: 'held', keys: ['F1'] },
			{ id: 'a_left_b', mode: 'held', keys: ['F2'] }
		],
		layers: [
			{ ...layer('base', []), optional: ['shift', 'caps_lock', 'control'] },
			{
				...layer('up', ['shift']),
				alternatives: [{ required: ['alt_right', 'meta'], optional: [] }]
			},
			layer('up_again', ['shift']),
			layer('left', ['control_left']),
			layer('both', ['shift', 'control']),
			layer('custom', ['a_b'])
		]
	});
	const at = (...held) => M.layerFor(doc, held);
	assert.equal(at(), 'base');
	assert.equal(at('caps_lock'), 'base');
	assert.equal(at('shift'), 'up', 'the first of two equal ones');
	assert.equal(at('shift_left'), 'up');
	assert.equal(at('shift_right'), 'up');
	assert.equal(at('shift_left', 'shift_right'), 'up');
	assert.equal(at('control_left'), 'left');
	assert.equal(at('control_right'), 'base', 'the other side is only optional');
	assert.equal(at('shift', 'control_left'), 'both');
	assert.equal(at('alt_right', 'meta_left'), 'up', 'by its other combination');
	assert.equal(at('alt_right'), null, 'half of a combination');
	assert.equal(at('meta'), null);
	assert.equal(at('caps_lock', 'meta'), null);
	assert.equal(at('a_b'), 'custom');
	assert.equal(at('a_left_b'), null, 'a side is only at the end of a name');
	assert.equal(M.layerFor(layerless(), []), null);
});

run();
