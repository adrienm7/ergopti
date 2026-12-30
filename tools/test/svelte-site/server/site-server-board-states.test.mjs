// tools/test/svelte-site/server/site-server-board-states.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Board States
 * DESCRIPTION:
 * Where a press on each drawn key leads, on the layouts themselves: the rules
 * are keyviz's and the layers the file's, so nothing here names a character.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { test } from 'node:test';
import { parseKeylayout } from '@ergopti/keyviz';
import repoPaths from '../../../lib/repo-paths.cjs';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const states = await loadServerModule('board-states.server.js');
const layoutOf = (id) =>
	parseKeylayout(
		fs.readFileSync(repoPaths.abs('layouts.registry', id, `${id}.keylayout`), 'utf8'),
		{
			convention: 'iso'
		}
	);
const LAYOUTS = ['ergopti', 'bepo', 'optimot', 'ergol'];
const ERGOPTI = layoutOf('ergopti');
const BASE = { layer: 'base', deadKey: null };
const CIRCUMFLEX = 's1_circumflex';

/** What a drawing says of itself. */
const carried = (svg) => {
	const [, text] = /^<svg data-board="([^"]*)"/.exec(svg);
	return JSON.parse(
		text.replaceAll('&quot;', '"').replaceAll('&lt;', '<').replaceAll('&amp;', '&')
	);
};
const drawn = (state, model = ERGOPTI) => states.stateDrawing({ model }, state, 'x');
const movesAt = (state, model) => carried(drawn(state, model)).moves;

test('a state is a file name, of the layer and of the dead key before it', () => {
	const id = (layer, deadKey, name) => states.stateId({ layer, deadKey }, name);
	assert.equal(id('caps_shift_option', null), 'caps-shift-option');
	assert.equal(
		id('all', 's1_Grave', () => 'grave'),
		'dead-grave'
	);
	assert.equal(id('base', 'Dead Key: É 1'), 'dead-dead-key-1-base');
	assert.equal(
		id('shift', 's1', () => 'grave'),
		'dead-grave-shift'
	);
});

test('Shift, AltGr and both lead to one another, and the same key goes back', () => {
	const start = movesAt(BASE);
	assert.equal(start.shift, 'shift');
	assert.equal(start.option, 'option');
	const shift = movesAt({ layer: 'shift', deadKey: null });
	assert.deepEqual([shift.shift, shift.option], ['', 'shift-option']);
	const both = movesAt({ layer: 'shift_option', deadKey: null });
	assert.deepEqual([both.shift, both.option], ['option', 'shift']);
});

test('a dead key shows what follows it, keeps Shift, and closes on itself', () => {
	assert.equal(movesAt(BASE)[CIRCUMFLEX], 'dead-s1-circumflex-base');
	const after = carried(drawn({ layer: 'base', deadKey: CIRCUMFLEX }));
	assert.deepEqual([after.layer, after.dead], ['base', CIRCUMFLEX]);
	assert.ok(after.sign, 'its sign, for a layout whose dead keys have no name');
	assert.equal(after.moves[CIRCUMFLEX], '');
	assert.equal(after.moves.shift, 'dead-s1-circumflex-shift');
	assert.equal(after.moves.option, 'option', 'AltGr closes it');
	assert.equal(movesAt({ layer: 'shift', deadKey: CIRCUMFLEX }).shift, 'dead-s1-circumflex-base');
});

test('the drawing of all the layers leads where the plain one does', () => {
	const all = movesAt({ layer: 'all', deadKey: null });
	const base = movesAt(BASE);
	for (const press of Object.keys(base)) assert.equal(all[press], base[press], press);
});

test('every state of every layout is drawn, and each move leads to one of them', () => {
	for (const id of LAYOUTS) {
		const model = layoutOf(id);
		const reached = states.reachedStates({ model });
		const names = new Set(reached.map((state) => states.stateId(state)));
		assert.deepEqual(reached[0], BASE);
		assert.equal(names.size, reached.length, `${id}: two states never share a file`);
		assert.ok(names.has('shift') && names.has('option'), id);
		const buttons = states.startButtons(
			model,
			states.boardWords((key) => key)
		);
		assert.ok(buttons.length >= 3, `${id}: ${buttons.length} button(s)`);
		for (const mark of ['modifier', 'dead-state'])
			assert.match(drawn(BASE, model), new RegExp(`data-${mark}="`), `${id}: ${mark}`);
		for (const state of reached) {
			const svg = drawn(state, model);
			const { moves } = carried(svg);
			for (const [press, to] of Object.entries(moves))
				assert.ok(to === '' || names.has(to), `${id}: ${press} leads to ${to}`);
			for (const { press } of buttons)
				if (!states.stateId(state).includes('command'))
					assert.ok(press in moves, `${id}, ${states.stateId(state)}: the button ${press} answers`);
		}
	}
});

test('both keys of a modifier are drawn held', () => {
	const held = drawn({ layer: 'shift', deadKey: null }).match(
		/<g class="[^"]*keyviz-pressed[^"]*"[^>]*data-modifier="shift"/g
	);
	assert.equal(held?.length, 2);
	assert.doesNotMatch(drawn(BASE), /keyviz-pressed/);
});

test('the words of the keys: a name for each layer, a place for that of a dead key', () => {
	const t = (key, values) => (values ? `${key} ${values.name}` : key);
	const words = states.boardWords(t, { [CIRCUMFLEX]: 'Circumflex' });
	assert.deepEqual(words.layers.shift, {
		name: 'board.layers.shift.name',
		caption: 'board.layers.shift.caption'
	});
	assert.equal(words.dead, 'board.dead_key {name}');
	assert.equal(words.after.shift, 'board.after.shift {name}');
	const buttons = states.startButtons(ERGOPTI, words);
	assert.deepEqual(
		buttons.slice(0, 2).map(({ press }) => press),
		['shift', 'option'],
		'the modifiers first'
	);
	assert.deepEqual(
		buttons.find(({ press }) => press === CIRCUMFLEX),
		{ press: CIRCUMFLEX, name: 'Circumflex' }
	);
	const unnamed = states.startButtons(ERGOPTI, states.boardWords(t));
	const { name, label } = unnamed.find(({ press }) => press === CIRCUMFLEX);
	assert.equal(label, `board.dead_key ${name}`, 'a dead key without a name is said by its sign');
});
