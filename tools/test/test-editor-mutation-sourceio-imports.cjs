// tools/test/test-editor-mutation-sourceio-imports.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Import Conversions
 * DESCRIPTION:
 * Checks how {editor}/src/common/layout_editor/source_io.js turns a preserved
 * .keylayout import into an editable source, exactly or approximately. Every
 * conversion's list of losses is checked: it is what the page tells the user
 * before they lose anything.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');
const { test, runChecks, refuses, clone } = require('./lib/editor-mutation-sourceio.cjs');
const {
	MAC,
	CHAINED,
	CHAINED_LAYERS,
	CHAINED_DEAD_KEYS,
	AMBIGUOUS,
	PLAIN,
	preserved,
	layer
} = require('./lib/editor-mutation-sourceio-keylayouts.cjs');

const { IO } = loadEditorPackage();

// ==============================
// ======= 1/ Conversions =======
// ==============================

test('a converted import types what its .keylayout typed', () => {
	const { doc, lost } = IO.convertImport(preserved(PLAIN));
	assert.deepEqual(lost, ['keylayout_original_xml']);
	assert.equal(IO.isPreserved(doc), false);
	assert.equal(doc.layout.id, 'fixture');
	assert.deepEqual(layer(doc, 'base').keys, { KeyA: { text: 'a' }, Backquote: { text: '@' } });
	assert.deepEqual(layer(doc, 'shift').keys, { KeyA: { text: 'A' } });
	// Code 10 is the key left of 1 on an ISO keyboard, and left of Z in ANSI numbering.
	const ansi = IO.convertImport(preserved(PLAIN, 'ansi')).doc;
	assert.deepEqual(layer(ansi, 'base').keys, {
		KeyA: { text: 'a' },
		IntlBackslash: { text: '@' }
	});
});

test('only a preserved import converts, and an inexact one is refused', () => {
	const doc = IO.create('demo', 'Demo');
	refuses(() => IO.convertImport(doc), 'source_not_imported', 'imported_keylayout');
	refuses(() => IO.approximateImport(doc), 'source_not_imported', 'imported_keylayout');
	assert.throws(() => IO.convertImport(preserved(CHAINED)), {
		name: 'SourceError',
		code: 'source_import_dead_key_conflict'
	});
});

test('an approximate conversion keeps five levels and every dead key they reach', () => {
	const { doc, lost } = IO.approximateImport(preserved(CHAINED));
	assert.deepEqual(clone(doc), {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'fixture', name: 'Fixture' },
		physical: { base: 'iso' },
		layers: CHAINED_LAYERS,
		dead_keys: CHAINED_DEAD_KEYS
	});
	assert.deepEqual(lost, ['keylayout_original_xml', 'keylayout_sided_modifiers']);
	assert.deepEqual(clone(IO.check(doc)), { ok: true });
});

test('dead keys that chain into each other convert once each', () => {
	const parts = {
		levels: [['', { [MAC.B]: { action: 'dead_one' }, [MAC.S]: { action: 'dead_two' } }]],
		actions: {
			dead_one: { none: { next: 'one' } },
			dead_two: { none: { next: 'two' } },
			x: { none: { output: 'x' }, one: { next: 'two' }, two: { next: 'two' } }
		},
		terminators: { one: '1', two: '2' }
	};
	const { doc } = IO.approximateImport(preserved(parts));
	const { KeyB, KeyS } = layer(doc, 'base').keys;
	assert.deepEqual(
		new Map(doc.dead_keys.map((entry) => [entry.id, clone(entry.rules)])),
		new Map([
			[KeyS.dead_key, [{ input: 'x', next: KeyS.dead_key }]],
			[KeyB.dead_key, [{ input: 'x', next: KeyS.dead_key }]]
		])
	);
});

test('a conversion shares nothing with the one before it', () => {
	const first = IO.approximateImport(preserved(CHAINED)).doc;
	for (const entry of first.layers) entry.required.push('control');
	assert.deepEqual(clone(IO.approximateImport(preserved(CHAINED)).doc.layers), CHAINED_LAYERS);
});

test('an approximate conversion lists what this file loses', () => {
	const losses = (parts, convention) => IO.approximateImport(preserved(parts, convention)).lost;
	const always = ['keylayout_original_xml', 'keylayout_sided_modifiers'];
	assert.deepEqual(losses(PLAIN, 'ansi'), [...always, 'keylayout_ansi_projected_iso']);
	assert.deepEqual(losses(AMBIGUOUS, 'iso'), [...always, 'keylayout_ambiguous_compositions']);
	assert.deepEqual(losses(AMBIGUOUS, 'ansi'), [
		...always,
		'keylayout_ansi_projected_iso',
		'keylayout_ambiguous_compositions'
	]);
	const ansi = IO.approximateImport(preserved(PLAIN, 'ansi')).doc;
	assert.deepEqual(clone(ansi.physical), { base: 'iso' });
	assert.deepEqual(layer(ansi, 'base').keys.IntlBackslash, { text: '@' });
	assert.ok(!('dead_keys' in ansi), 'no dead key, no record of them');
});

test('an approximate conversion keeps the records added to the import', () => {
	const doc = preserved(PLAIN);
	const records = {
		modifiers: [{ id: 'nav', mode: 'held', keys: ['F13'] }],
		keys: { KeyA: { name: 'A' } },
		remap: { KeyB: 'KeyC' },
		shortcuts: [
			{ key: 'KeyA', modifiers: ['control'], send_key: 'KeyB', send_modifiers: ['control'] }
		],
		windows: { flags: ['altgr'] },
		exports: { linux: { name: 'fixture' } }
	};
	Object.assign(doc, clone(records));
	doc.layout.author = 'Someone';
	const converted = IO.approximateImport(doc).doc;
	for (const [field, record] of Object.entries(records))
		assert.deepEqual(clone(converted[field]), record, field);
	assert.deepEqual(clone(converted.layout), {
		id: 'fixture',
		name: 'Fixture',
		author: 'Someone'
	});
	converted.modifiers[0].keys.push('F14');
	converted.layout.name = 'Changed';
	assert.deepEqual(clone(doc.modifiers), records.modifiers, 'the import itself is not changed');
	assert.equal(doc.layout.name, 'Fixture');
});

test('only the dead-key states a key reaches come along, whatever their names', () => {
	const parts = {
		levels: [['', { [MAC.E]: { action: 'e' } }]],
		actions: {
			e: { none: { output: 'e' }, undefined: { next: 'lost' } },
			dead_lost: { none: { next: 'undefined' } }
		},
		terminators: { undefined: 'u', lost: 'l' }
	};
	const { doc } = IO.approximateImport(preserved(parts));
	assert.deepEqual(layer(doc, 'base').keys, { KeyE: { text: 'e' } });
	assert.ok(!('dead_keys' in doc));
	parts.levels[0][1][MAC.B] = { action: 'dead_one' };
	parts.actions.dead_one = { none: { next: 'one' } };
	const reached = IO.approximateImport(preserved(parts)).doc.dead_keys;
	assert.deepEqual(
		reached.map((entry) => entry.name),
		['one']
	);
});

runChecks('import conversions');
