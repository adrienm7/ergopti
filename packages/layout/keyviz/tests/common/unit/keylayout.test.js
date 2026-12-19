// packages/layout/keyviz/tests/common/unit/keylayout.test.js

/**
 * The .keylayout reader: the canonical form of a hand-written AZERTY subset,
 * the view model built from it (layers, Caps Lock base chain, dead keys and a
 * dead key reached from another), the refusals, and a layout another tool
 * wrote (Ergo-L, by Kalamine, ANSI numbering).
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
	KeylayoutError,
	buildLayoutModel,
	parseKeylayout,
	readKeylayout,
	selectIndex
} from '../../../src/common/index.js';

const fixture = (name) => fs.readFileSync(new URL(`./fixtures/${name}`, import.meta.url), 'utf8');
const AZERTY = fixture('azerty_mini.keylayout');

test('the canonical form keeps the file order and decodes references', () => {
	const canonical = readKeylayout(AZERTY);
	assert.equal(canonical.schema, 1);
	assert.equal(canonical.name, 'AZERTY mini');
	assert.equal(canonical.map_set, 'azerty');
	assert.deepEqual(canonical.selects[1], {
		index: 1,
		modifiers: [{ required: ['shift'], optional: ['caps'] }]
	});
	const base = canonical.key_map_sets[0].key_maps[0];
	assert.deepEqual(
		base.keys.find((key) => key.code === 18),
		{ code: 18, output: '&' }
	);
	assert.deepEqual(
		base.keys.find((key) => key.code === 19),
		{ code: 19, output: 'é' }
	);
	assert.deepEqual(canonical.key_map_sets[0].key_maps[2].base, { set: 'azerty', index: 1 });
	assert.deepEqual(canonical.terminators, [
		{ state: 'circumflex', output: '^' },
		{ state: 'diaeresis', output: '¨' }
	]);
});

test('layers are named after the simplest combination that reaches them', () => {
	const model = parseKeylayout(AZERTY, { convention: 'iso' });
	assert.deepEqual(
		model.layers.map((layer) => [layer.id, layer.index]),
		[
			['base', 0],
			['shift', 1],
			['option', 3],
			['caps', 2],
			['command', 4]
		]
	);
	assert.equal(model.combinations.shift_option, 'base');
	assert.equal(model.combinations.caps_shift, 'shift');
	assert.equal(selectIndex(readKeylayout(AZERTY), ['caps', 'option']), 3);
});

test('each key types what its layers say, the Caps Lock layer through its base', () => {
	const model = parseKeylayout(AZERTY, { convention: 'iso' });
	assert.deepEqual(model.keys.KeyQ.base, { kind: 'text', text: 'a' });
	assert.deepEqual(model.keys.KeyQ.shift, { kind: 'text', text: 'A' });
	assert.deepEqual(model.keys.KeyE.option, { kind: 'text', text: '€' });
	assert.deepEqual(model.keys.Digit2.caps, { kind: 'text', text: 'É' });
	assert.deepEqual(model.keys.Digit1.caps, { kind: 'text', text: '&' });
	assert.deepEqual(model.keys.KeyQ.caps, { kind: 'text', text: 'A' }, 'caps falls back to Shift');
	assert.deepEqual(model.keys.KeyQ.command, { kind: 'text', text: 'a' });
	assert.deepEqual(
		model.keys.Backquote.base,
		{ kind: 'text', text: '<' },
		'iso: code 10 left of 1'
	);
	assert.deepEqual(model.keys.Space.base, { kind: 'text', text: ' ' });
	assert.deepEqual(model.unmappedCodes, [36]);
});

test('the convention decides which of the two swapped keys code 10 is', () => {
	const ansi = parseKeylayout(AZERTY);
	assert.equal(ansi.convention, 'ansi');
	assert.deepEqual(ansi.keys.IntlBackslash.base, { kind: 'text', text: '<' });
	assert.equal(ansi.keys.Backquote, undefined);
	assert.throws(() => parseKeylayout(AZERTY, { convention: 'jis' }), /convention/);
});

test('dead keys carry their state, terminator and complete outputs', () => {
	const model = parseKeylayout(AZERTY, { convention: 'iso' });
	assert.deepEqual(model.keys.BracketLeft.base, {
		kind: 'dead',
		state: 'circumflex',
		terminator: '^'
	});
	assert.deepEqual(model.keys.BracketLeft.option, model.keys.BracketLeft.base);
	assert.deepEqual(Object.keys(model.deadKeys), ['circumflex', 'diaeresis']);
	const circumflex = model.deadKeys.circumflex;
	assert.equal(circumflex.terminator, '^');
	assert.deepEqual(circumflex.keys.KeyQ.base, { kind: 'text', text: 'â' });
	assert.deepEqual(circumflex.keys.KeyE.shift, { kind: 'text', text: 'Ê' });
	assert.deepEqual(circumflex.keys.BracketLeft.base, { kind: 'text', text: '^' });
	assert.deepEqual(
		circumflex.keys.BracketLeft.shift,
		{ kind: 'dead', state: 'diaeresis', terminator: '¨' },
		'a dead key reached from another dead key'
	);
	assert.equal(circumflex.keys.KeyW, undefined, 'a plain output has no rule in a dead state');
	assert.deepEqual(model.deadKeys.diaeresis.keys.KeyE.base, { kind: 'text', text: 'ë' });
});

test('a layout written by another tool reads in full', () => {
	const model = parseKeylayout(fixture('ergol.keylayout'), { convention: 'ansi' });
	assert.equal(model.layers[0].id, 'base');
	assert.ok(model.layers.some((layer) => layer.id === 'shift_option'));
	assert.ok(Object.keys(model.keys).length >= 48);
	assert.ok(Object.keys(model.deadKeys).length > 0);
	for (const dead of Object.values(model.deadKeys))
		assert.ok(Object.keys(dead.keys).length > 0, `${dead.state} has outputs`);
});

test('broken files are refused with a stable code', () => {
	const cases = [
		[AZERTY.replace('first="0"', 'first="1"'), 'keylayout_no_layout'],
		[AZERTY.replace('mapSet="azerty"', 'mapSet="nope"'), 'keylayout_no_map_set'],
		[AZERTY.replace('modifiers="mods"', 'modifiers="nope"'), 'keylayout_no_modifier_map'],
		[AZERTY.replace('keys="caps"', 'keys="hyper"'), 'keylayout_modifier_token'],
		[
			AZERTY.replace('<key code="13" output="z"/>', '<key code="13" output="z"'),
			'keylayout_malformed_tag'
		],
		[AZERTY.replace('&#x00E9;', '&#xD800;'), 'keylayout_entity']
	];
	for (const [text, code] of cases)
		assert.throws(
			() => readKeylayout(text),
			(error) => error instanceof KeylayoutError && error.code === code,
			code
		);
	assert.throws(
		() => parseKeylayout(AZERTY.replace('action="a"/>', 'action="ghost"/>')),
		(error) => error.code === 'keylayout_undefined_action'
	);
	const cyclic = readKeylayout(AZERTY);
	cyclic.key_map_sets[0].key_maps[0].base = { set: 'azerty', index: 4 };
	assert.throws(
		() => buildLayoutModel(cyclic),
		(error) => error.code === 'keylayout_base_cycle'
	);
});
