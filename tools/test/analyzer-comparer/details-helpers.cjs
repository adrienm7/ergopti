// tools/test/analyzer-comparer/details-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Shared Ground Of The Details Tests
 * DESCRIPTION:
 * The mounted pages and the readings the figure and keyboard tests of this area
 * have in common.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, read } = require('../lib/comparer-mount.cjs');

const plain = (text) => text.replace(/\u00a0/g, ' ');

/** A layout of the shipped library. */
const libraryLayout = (id) =>
	read('LAYOUT_ANALYSIS')
		.libraryLayouts()
		.find((layout) => layout.id === id);

/** The library's QWERTY rows under another name, the named keys replaced. */
function variant(id, name, changes) {
	return { id, name, origin: 'user', rows: { ...libraryLayout('qwerty').rows, ...changes } };
}

/** The results the page now shows, in its ranking's order. */
function resultsOf(page) {
	let results = null;
	page.comparer.onResults((list) => (results = list));
	return results;
}

/** The layouts a figure's table lists, in its order. */
const names = (table) =>
	table.querySelectorAll('tbody tr th button').map((button) => button.textContent);

const barRows = (table) => table.querySelectorAll('tr.la-chart-row');
// The button's first text is the layout; an incomplete flag may follow it.
const barName = (row) => row.querySelector('.la-chart-name').firstChild.textContent;

/**
 * Five layouts compared, one of them incomplete and the user's own, QWERTY
 * shown in detail against bépo, two heat maps.
 */
async function mountFigures() {
	// The page comes first: the variants below read the library it loads.
	await mount({ saved: { selected: ['qwerty'] } });
	const half = variant('half', 'Half', { KeyE: [null, 'E', null, null] });
	const page = await mount({
		host: { layouts: [half] },
		search: '?details=qwerty&versus=bepo&tab=fingers',
		saved: {
			selected: ['qwerty', 'azerty', 'bepo', 'ergopti', 'half'],
			heats: { count: 2 }
		}
	});
	return { page, results: resultsOf(page) };
}

/**
 * A text typed on one key without moving. QWERTY's cost must stay above zero
 * for the mark to exist, hence the raised penalties.
 */
async function mountStill(tab) {
	const page = await mount({
		host: { corpora: [corpusOf('home', 'aaaa aaaa; aaaa ')] },
		saved: { selected: ['qwerty'], tab, weights: { finger_imbalance: 100, pinky_load: 100 } }
	});
	assert.ok(page.$('la-results'));
	return page;
}

module.exports = {
	plain,
	libraryLayout,
	variant,
	names,
	barRows,
	barName,
	mountFigures,
	mountStill
};
