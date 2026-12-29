// tools/test/test-mutation-editor-tools-s6-config.cjs

/**
 * ==============================================================================
 * MODULE: Delays and Colors Window — Edge Values of a Host State
 * DESCRIPTION:
 * Runs the real window: two categories whose names run into each other fold on
 * their own, only a number is shown as a priority and a preset without a color
 * stands for no color.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openWindow, state, category } = require('./lib/mutation-editor-tools-config.cjs');

/** A pushed window with its cards. */
function opened(data) {
	const page = openWindow();
	page.push(data);
	page.take();
	return page;
}

// Folding one category leaves alone another whose name and extension, put end to
// end, spell the same.
{
	const twins = state({
		categories: [category({ name: 'ab' }), category({ name: 'a', ext_id: 'b' })]
	});
	const page = opened(twins);
	page.all('[data-role=toggle]')[0].click();
	page.push(twins);
	assert.deepEqual(
		Array.from(page.all('.sections'), (box) => box.hidden),
		[true, false]
	);
}

// A priority that is not a number leaves the field blank.
{
	const page = opened(state({ categories: [category({ priority: '7' })] }));
	assert.equal(page.$('.cat-head .field-priority input').value, '');
}

// A preset without a color is the one chosen while there is no color, and
// choosing it sets nothing.
for (const none of [{ label: 'Aucune', hex: '' }, { label: 'Aucune' }]) {
	const page = opened(
		state({ presets: [{ label: 'Gris', hex: '#808080' }, none], categories: [category()] })
	);
	const chosen = Array.from(page.all('.cat-head select option'), (o) => o.selected);
	assert.deepEqual(chosen, [false, true], JSON.stringify(none));
}

console.log('[OK] the window reads the edge values of a host state.');
