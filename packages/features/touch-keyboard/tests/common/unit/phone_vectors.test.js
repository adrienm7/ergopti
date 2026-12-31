// packages/features/touch-keyboard/tests/common/unit/phone_vectors.test.js

/**
 * ==============================================================================
 * MODULE: Shared Vectors of the Modes, the Block and the Signs over the Letters
 * DESCRIPTION:
 * Checks modes_vectors.json, edit_block_vectors.json and over_vectors.json, which
 * the Android and iOS suites replay: each case names what the catalogue holds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const modes = require('./modes_vectors.json');
const over = require('./over_vectors.json');
const catalogue = require('../../../catalog/common/modes.json');
const block = require('../../../catalog/common/edit_block.json');
const blocks = require('./edit_block_vectors.json');
const gestures = require('../../../catalog/common/gestures.json');
const tuning = require('../../../catalog/common/tuning.json').over;

const ids = (list) => new Set(list.map(({ id }) => id));

test('every case of the modes names a mode, a posture or a handle of the catalogue', () => {
	const [known, postures] = [ids(catalogue.modes), ids(catalogue.postures)];
	for (const { name, posture } of modes.postures) assert.ok(postures.has(posture), name);
	for (const { name, posture, mode } of modes.modes)
		assert.ok(postures.has(posture) && known.has(mode), name);
	assert.deepEqual(new Set(modes.modes.map(({ mode }) => mode)), known, 'each mode has a case');
	for (const { name, from, to } of modes.resizes) assert.equal(from.length, to.length, name);
});

test('each sign stands once, a pair is side by side, and a case names only keys of its board', () => {
	const { digits, home, lower } = tuning;
	const signs = [...digits, ...home, ...lower];
	assert.equal(new Set(signs).size, signs.length);
	assert.equal(digits.join(''), '1234567890');
	assert.ok(home.join('').includes('()') && lower.join('').includes(':;'));
	for (const { name, rows, over: stands } of over.boards) {
		const codes = new Set(rows.flat());
		for (const [code, sign] of Object.entries(stands))
			assert.ok(codes.has(code) && signs.includes(sign), `${name}: ${code}`);
	}
	for (const { name, x, y } of over.rises) assert.equal(x.length, y.length, name);
});

test('the block that edits a text names its own zones, roles, styles and the actions of the phones', () => {
	const [zones, actions] = [ids(block.zones), ids(gestures.actions)];
	for (const { id, zone, role, does, fixed, name } of block.places) {
		assert.ok(zones.has(zone), id);
		assert.ok(block.roles.includes(role), id);
		assert.ok(fixed || (actions.has(does) && name), id);
	}
	for (const does of [...block.named, ...block.needsSelection, block.selecting])
		assert.ok(actions.has(does), does);
	const styles = ids(block.styles);
	for (const { id, grounds } of block.styles) assert.equal(grounds.length, block.roles.length, id);
	for (const { id, style } of block.looks) assert.ok(styles.has(style), id);
});

test('every case of the block names its keys, and each style has one', () => {
	const places = ids(block.places);
	for (const { name, keys, taps } of blocks.cases) {
		for (const id of Object.keys(keys)) assert.ok(places.has(id), name);
		for (const [, , id] of taps) assert.ok(id === '' || id in keys, name);
	}
	const seen = new Set(blocks.cases.map(({ settings }) => settings.style).filter(Boolean));
	for (const { id } of block.styles) assert.ok(id === 'strips' || seen.has(id), id);
	for (const { name, moves, does } of blocks.slides) assert.equal(moves.length, does.length, name);
});
