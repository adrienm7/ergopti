// tools/test/web-layout-editor-mutation/home_row_model.test.cjs

/**
 * ==============================================================================
 * MODULE: Home Row Model Test
 * DESCRIPTION:
 * What the window of the home row modifiers stores and reads without a page: a
 * key that holds nothing is the same said or left out, and the hands come from
 * the first fingering that has fingers.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { test } = require('node:test');
const { shared } = require('../../lib/paths.cjs');
const { BOARD, HANDS, keysOf } = require('../ui-pages/support/mutation-home-row-page.cjs');

const file = shared('ui', 'home_row', 'model.js');
const Model = vm.runInNewContext(
	`${fs.readFileSync(file, 'utf8')};HomeRowModel`,
	{},
	{ filename: file }
);
const plain = (value) => JSON.parse(JSON.stringify(value));
const handsOf = (profiles) => Model.handsOfProfile(JSON.stringify({ profiles }), BOARD);

test('a key that holds nothing is the same, said or left out', () => {
	assert.equal(Model.same({ KeyA: '', KeyS: 'ctrl' }, { KeyS: 'ctrl' }), true);
	assert.equal(Model.same({ KeyS: 'ctrl' }, { KeyA: '', KeyS: 'ctrl' }), true);
	assert.equal(Model.same({ KeyA: 'alt' }, {}), false);
	assert.equal(Model.orderOf(BOARD, { ...keysOf('gacs'), KeyQ: '' }), 'gacs');
});

test('the hands come from the first fingering that has fingers', () => {
	const fingers = { KeyQ: 'ri', KeyY: 'lp', Space: 'lt', KeyE: 'thumb' };
	assert.deepEqual(plain(handsOf({ none: null, bare: { name: 'x' }, mine: { fingers } })), {
		...HANDS,
		KeyQ: 'right',
		KeyY: 'left'
	});
});

test('a store without a fingering gives no hands', () => {
	assert.equal(handsOf({ bare: { name: 'x' } }), null);
	assert.equal(handsOf({}), null);
	for (const text of ['', 'null', '{}', 'not JSON'])
		assert.equal(Model.handsOfProfile(text, BOARD), null, text);
});
