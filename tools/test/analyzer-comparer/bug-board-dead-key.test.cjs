// tools/test/analyzer-comparer/bug-board-dead-key.test.cjs

/**
 * ==============================================================================
 * MODULE: A Board Left on a Dead Key
 * DESCRIPTION:
 * A reader presses a dead key of the heat map, then shows another layout. A
 * layout without that dead key once threw and left the view half drawn
 * (« keyviz: the layout has no dead key »): the board now goes back to the
 * layout. A layout that has the dead key keeps showing it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { MINI, run } = require('./heatmap-fixtures.cjs');

// The same keys, the dead key `x` replaced by a letter.
const PLAIN = {
	id: 'plain',
	name: 'Plain',
	rows: { ...MINI.rows, KeyD: ['d', 'D', null, null], KeyF: ['f', 'F', null, null] },
	dead: {}
};
const TWIN = { ...MINI, id: 'twin', name: 'Twin' };

async function openDeadKeyAcrossLayouts({ page, keyOf }) {
	const box = page.$('la-heatmap');
	const letters = () => keyOf(box, 'KeyA').legends.map((legend) => legend.text);
	await page.openView('details');
	page.comparer.compare([MINI, TWIN, PLAIN]);
	await page.settle();
	await page.choose('la-frame-main', 'mini');
	box.querySelector('[data-key-id="KeyF"] .keyviz-button').click();
	await page.settle();
	assert.deepEqual(letters(), ['ä']);

	await page.choose('la-frame-main', 'twin');
	assert.deepEqual(letters(), ['ä'], 'a layout with the dead key keeps it open');

	await page.choose('la-frame-main', 'plain');
	assert.deepEqual(
		keyOf(box, 'KeyF').legends.map((legend) => legend.text),
		['f'],
		'the layout itself is drawn'
	);
	assert.equal(box.querySelector('.keyviz-dead-panel').hidden, true, 'no dead-key panel is left');
}

run('a board left on a dead key', {}, [openDeadKeyAcrossLayouts]).catch((error) => {
	console.error(error);
	process.exit(1);
});
