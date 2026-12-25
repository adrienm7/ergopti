// tools/test/analyzer-comparer/table-ranking.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Ranking Rows
 * DESCRIPTION:
 * Drives the overview's ranking table of the mounted Comparer: the percentiles
 * against the library, each row's buttons and the pinned rows. Expected numbers
 * come from the engine's public API and the results the page hands its listeners.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read } = require('../lib/comparer-mount.cjs');
const {
	S,
	names,
	rowOf,
	rankingHeaders,
	cellOf,
	hostLayouts,
	mountRanking
} = require('./table-helpers.cjs');

/** Percentiles: against the complete library layouts, the person's own left out. */
async function percentiles({ page, seen, byName, all }) {
	const E = read('LAYOUT_ANALYSIS');
	const results = () => seen.results;
	assert.deepEqual(names(page), all, 'the rows are in the ranking order');

	// Percentiles: against the complete library layouts, the person's own left out.
	const personal = new Set(hostLayouts().map((l) => l.name));
	const references = results().filter((r) => !r.incomplete && !personal.has(r.layout.name));
	assert.equal(references.length, 22);
	assert.equal(byName('Hole').incomplete, true);
	const standing = E.percentiles(
		'sfb',
		references.map((r) => r.metrics.sfb)
	);
	for (const name of [all[0], all[10], '=Mine', 'Hole']) {
		const chip = cellOf(page, rowOf(page, name), 'sfb').querySelector('.la-pct');
		const { percent, count } = standing(byName(name).metrics.sfb);
		assert.equal(count, 22);
		assert.equal(chip.textContent, S('layout_analysis.percentile.chip', { percent }), name);
		assert.match(chip.dataset.note, /\s22\s/);
		assert.ok(chip.dataset.note.includes(S('layout_analysis.metric.sfb')), chip.dataset.note);
	}
}

/** Each row has its pin and its edit button, named and drawn. */
function rowButtons({ page, all }) {
	// The row's buttons: pin and edit, with their names and pictures.
	const first = all[0];
	const buttons = rowOf(page, first).querySelectorAll('.la-row-button');
	assert.equal(buttons.length, 2);
	const [pin, edit] = buttons;
	for (const button of buttons) {
		assert.equal(button.type, 'button');
		assert.equal(button.title, button.getAttribute('aria-label'));
		const svg = button.firstChild;
		assert.equal(svg.namespaceURI, 'http://www.w3.org/2000/svg');
		assert.equal(svg.getAttribute('viewBox'), '0 0 24 24');
		assert.equal(svg.getAttribute('class'), 'la-row-icon');
		assert.equal(svg.getAttribute('aria-hidden'), 'true');
		assert.equal(svg.getAttribute('focusable'), 'false');
		assert.equal(svg.firstChild.namespaceURI, 'http://www.w3.org/2000/svg');
	}
	const shape = (button) => button.querySelector('path').getAttribute('d');
	assert.equal(pin.className, 'la-row-button la-pin');
	assert.equal(edit.className, 'la-row-button la-edit');
	assert.equal(pin.getAttribute('aria-label'), S('layout_analysis.table.pin', { name: first }));
	assert.equal(edit.getAttribute('aria-label'), S('layout_analysis.table.edit', { name: first }));
	assert.equal(pin.getAttribute('aria-pressed'), 'false');
	assert.equal(edit.dataset.edit, pin.dataset.pin);
	// A layout already open in the editor has no « edit a copy ».
	assert.equal(rowOf(page, 'In editor').querySelector('.la-edit'), null);
}

/** What a row button hears stays on it; « Edit » hands a copy to the editor. */
async function buttonEvents({ page, all }) {
	const first = all[0];
	const [pin, edit] = rowOf(page, first).querySelectorAll('.la-row-button');
	// A key pressed on a row button stays there: the row does not hear it.
	const heard = [];
	const listen = (row) => {
		for (const type of ['keydown', 'click'])
			row.addEventListener(type, (event) => heard.push(event.type));
	};
	const press = async (button) => {
		await page.fire(button, 'keydown', { key: 'Enter' });
	};
	listen(rowOf(page, first));
	await press(pin);
	await press(edit);
	assert.deepEqual(heard, []);

	// « Edit » hands a copy to the editor and does not open the row's details.
	const opened = [];
	globalThis.LAYOUT_ANALYSIS_HOST.openEditor = (layout) => opened.push(layout);
	await page.press(edit);
	assert.equal(opened.length, 1);
	assert.equal(opened[0].id, `${edit.dataset.edit}_copy`);
	assert.deepEqual(heard, []);
	assert.equal(page.one('#view_table').hidden, false);
}

/** Pinned rows come first, in the order they were pinned, under any sort. */
async function pinning({ page, byName, all }) {
	const first = all[0];
	const heard = [];
	rowOf(page, all[5]).addEventListener('click', () => heard.push('click'));
	// Pinned rows come first, in the order they were pinned, under any sort.
	const pinButton = (name) => rowOf(page, name).querySelector('.la-pin');
	const second = all[5];
	const third = all[3];
	await page.press(pinButton(second));
	assert.deepEqual(heard, []);
	assert.equal(page.one('#view_table').hidden, false);
	await page.press(pinButton(third));
	assert.deepEqual(names(page).slice(0, 3), [second, third, first]);
	assert.equal(names(page).length, 32);
	const pinned = pinButton(second);
	assert.equal(pinned.getAttribute('aria-pressed'), 'true');
	assert.equal(
		pinned.getAttribute('aria-label'),
		S('layout_analysis.table.unpin', { name: second })
	);
	assert.ok(rowOf(page, second).classList.contains('la-row-pinned'));
	assert.ok(!rowOf(page, first).classList.contains('la-row-pinned'));
	assert.deepEqual(page.saved().table.pins, [byName(second).layout.id, byName(third).layout.id]);
	assert.equal(page.document.activeElement, pinButton(third), 'the focus stays on the pin');
	const sortByName = () => page.press(rankingHeaders(page)[1].querySelector('.la-sort'));
	await sortByName();
	const alphabetical = all
		.filter((n) => n !== second && n !== third)
		.sort((a, b) => a.localeCompare(b));
	assert.deepEqual(names(page), [second, third, ...alphabetical]);
	await sortByName();
	assert.deepEqual(names(page), [second, third, ...alphabetical.slice().reverse()]);
	await page.press(pinButton(second));
	assert.deepEqual(page.saved().table.pins, [byName(third).layout.id]);
	assert.equal(names(page)[0], third);
	await page.press(pinButton(third));
	await page.press(rankingHeaders(page)[0].querySelector('.la-sort'));
	assert.deepEqual(names(page), all);
}

async function ranking() {
	const state = await mountRanking();
	await percentiles(state);
	rowButtons(state);
	await buttonEvents(state);
	await pinning(state);
}

async function main() {
	await ranking();
	console.log('OK analyzer-comparer/table-ranking');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
