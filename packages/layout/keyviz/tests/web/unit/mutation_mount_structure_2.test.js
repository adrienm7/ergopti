// packages/layout/keyviz/tests/web/unit/mutation_mount_structure_2.test.js

/**
 * What mountKeyviz puts in a page and takes away: the elements and their
 * roles, the options each part follows, the toolbar's selectors and export
 * buttons, the legend's remembered state, and one lifecycle per container.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildViewModel, mountKeyviz } from '../../../src/web/index.js';
import { AZERTY, keyOf, openPage } from './mutation_dom.js';
import { ISO, mounted } from './mutation_mount_structure_helpers.js';

test('a browser that tells nothing of its fonts still shows and frees a board', (t) => {
	const document = openPage(t);
	document.fonts = undefined;
	const container = document.createElement('div');
	const board = mountKeyviz(container, { model: AZERTY, geometry: ISO });
	assert.ok(keyOf(board.element, 'KeyQ'));
	board.destroy();
	assert.equal(container.childElementCount, 0);
});

test('the view is the one the options build', (t) => {
	const { board } = mounted(t, { layerState: { layer: 'shift', deadKey: null } });
	const expected = buildViewModel(AZERTY, ISO, { single: 'shift' });
	assert.deepEqual(
		board.view().keys.map((key) => key.legends),
		expected.keys.map((key) => key.legends)
	);
});
