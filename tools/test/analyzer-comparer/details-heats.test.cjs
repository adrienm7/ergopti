// tools/test/analyzer-comparer/details-heats.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Travel Table And Heat Maps
 * DESCRIPTION:
 * The travel table and the side-by-side heat maps: what they draw for the
 * results shown, what their controls change, and what a click opens.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf } = require('../lib/comparer-mount.cjs');
const {
	plain,
	barRows,
	barName,
	names,
	mountFigures,
	mountStill
} = require('./details-helpers.cjs');

const mm = (value) => `${value.toFixed(2)} mm`;

async function checkTravel(page, results) {
	const table = () => page.$('la-travel-table');
	const fingers = Object.keys(results[0].fingerDistance);
	const labels = fingers.map(
		(id) => page.$('la-travel-table').querySelector(`button[data-sort="${id}"]`).textContent
	);
	assert.equal(labels[0], 'Left pinky');
	assert.equal(labels.length, 10);
	assert.deepEqual(
		table()
			.querySelectorAll('thead button')
			.map((b) => b.textContent)
			.filter((label) => !labels.includes(label)),
		['Layout', 'Distance per character', 'Rank']
	);
	const extent = Math.max(...results.flatMap((r) => Object.values(r.fingerDistance)));
	table()
		.querySelectorAll('tbody tr')
		.forEach((tr, at) => {
			const r = results[at];
			const cells = tr.querySelectorAll('td');
			fingers.forEach((id, i) => {
				const value = r.fingerDistance[id];
				assert.equal(cells[i].className, 'la-cell la-cell-count');
				assert.equal(plain(cells[i].textContent), mm(value));
				assert.equal(
					cells[i].style.getPropertyValue('--la-share'),
					`${Math.round((value / extent) * 100)}%`
				);
				assert.equal(plain(cells[i].title), `${labels[i]}: ${mm(value)}`);
			});
			assert.equal(cells.length, 12);
			assert.equal(plain(cells[10].textContent), `${r.metrics.distance.toFixed(1)} mm`);
			assert.deepEqual([cells[11].textContent, cells[11].className], [String(r.rank), 'la-rank']);
		});
	const legend = page.$('la-travel-legend');
	const [low, ramp, high] = legend.childNodes;
	assert.equal(plain(low.textContent), '0.00 mm');
	assert.equal(ramp.className, 'la-heat-ramp');
	assert.equal(ramp.getAttribute('aria-hidden'), 'true');
	assert.equal(plain(high.textContent), mm(extent));
	const sortBy = async (key) => page.press(table().querySelector(`button[data-sort="${key}"]`));
	const expected = (value) =>
		[...results].sort((a, b) => value(b) - value(a)).map((r) => r.layout.name);
	await sortBy('li');
	assert.deepEqual(
		names(table()),
		expected((r) => r.fingerDistance.li)
	);
	await sortBy('distance');
	assert.deepEqual(
		names(table()),
		expected((r) => r.metrics.distance)
	);
	await sortBy('name');
	assert.deepEqual(
		names(table()),
		results.map((r) => r.layout.name).sort((a, b) => a.localeCompare(b))
	);
}

/** A card of the heat maps: the values its table lists, by the key's text. */
const cardValues = (card) =>
	card.querySelectorAll('tbody tr').map((tr) => {
		const cells = tr.querySelectorAll('td');
		return [tr.querySelector('th').textContent, parseFloat(cells[2].textContent)];
	});
const maxWithoutSpace = (card) =>
	Math.max(
		...cardValues(card)
			.filter(([key]) => key !== '␣')
			.map(([, v]) => v)
	);

/** Opens the heat maps and returns what each card asked its image buttons for. */
async function openHeats(page) {
	const imageSpecs = [];
	const images = window.LAYOUT_BOARD_IMAGE;
	window.LAYOUT_BOARD_IMAGE = {
		...images,
		buttons: (spec) => {
			imageSpecs.push(spec);
			return images.buttons(spec);
		}
	};
	await page.openView('heatmaps');
	window.LAYOUT_BOARD_IMAGE = images;
	const grid = () => page.$('la-heats');
	const cards = () => grid().children;
	return imageSpecs;
}

/** One board's card: its title, its drawing, its table and its image. */
function checkCard(page, card, r, at, spec) {
	const mine = r.layout.id === 'half';
	assert.equal(card.tagName, 'SECTION');
	assert.equal(
		card.className,
		mine ? 'la-figure la-heat-card la-heat-mine' : 'la-figure la-heat-card'
	);
	assert.equal(card.getAttribute('aria-labelledby'), `la-heats-${at}`);
	const title = card.querySelector('h3');
	assert.equal(title.id, `la-heats-${at}`);
	const open = title.querySelector('button');
	assert.equal(open.className, 'la-link-button');
	assert.equal(open.type, 'button');
	assert.equal(open.textContent, `${r.layout.name} — rank ${r.rank}`);
	assert.equal(title.textContent, open.textContent);
	const board = card.querySelector('.la-heatmap');
	assert.equal(board.className, 'la-heatmap la-heatmap-small');
	assert.equal(board.getAttribute('data-level'), 'base');
	const space = board.querySelector('[data-code="Space"] .keyviz-button');
	assert.match(
		space.getAttribute('aria-description'),
		new RegExp(`^␣ · Key presses: \\d+\\.\\d\\d%`)
	);
	assert.equal(card.querySelector('.la-heat-legend'), null);
	const fold = card.querySelector('details');
	assert.equal(fold.className, 'la-section');
	const summary = fold.querySelector('summary');
	assert.equal(summary.textContent, 'The values as a table');
	assert.equal(summary.id, `la-heats-${at}-table`);
	const wrap = fold.querySelector('section');
	assert.equal(wrap.className, 'la-table-wrap');
	assert.equal(wrap.getAttribute('tabindex'), '0');
	assert.equal(wrap.getAttribute('aria-labelledby'), `la-heats-${at} la-heats-${at}-table`);
	assert.equal(wrap.firstElementChild.className, 'la-table');
	assert.equal(wrap.querySelectorAll('thead th').at(-1).textContent, 'Key presses');
	assert.equal(spec.id, `la-heat-image-la-heats-${at}`);
	assert.ok(page.$(`la-heat-image-la-heats-${at}-png`));
	assert.ok(board.contains(spec.keyboard().element));
	assert.deepEqual(spec.options(), { words: [r.layout.name, 'heatmap', 'presses'] });
}

/** Two boards, the ranking's first two, each on one shared scale. */
async function checkSharedScale(page, results) {
	const imageSpecs = await openHeats(page);
	const cards = () => page.$('la-heats').children;
	// Two boards, the ranking's first two, each on one shared scale.
	assert.equal(cards().length, 2);
	const common = Math.max(...cards().map(maxWithoutSpace));
	const spaceValue = cardValues(cards()[0]).find(([key]) => key === '␣')[1];
	assert.ok(spaceValue > common, 'the data must make the space bar the largest');
	const top = page.$('la-heats-legend');
	assert.equal(top.childNodes[0].textContent, '0.00%');
	assert.equal(top.childNodes[1].className, 'la-heat-ramp');
	assert.equal(top.childNodes[2].textContent, `≥ ${common.toFixed(2)}%`);
	const scale = top.childNodes[3];
	assert.equal(scale.className, 'la-muted');
	assert.equal(
		scale.textContent,
		'Key presses: the colour of each key on this scale, from least to most.'
	);
	cards().forEach((card, at) => checkCard(page, card, results[at], at, imageSpecs[at]));
}

/** Each board on its own scale, then the other controls of the grid. */
async function checkOwnScale(page) {
	const cards = () => page.$('la-heats').children;
	// Each board on its own scale: a legend under each, none above.
	await page.press('la-heats-shared');
	assert.equal(page.$('la-heats-legend').childNodes.length, 0);
	assert.equal(page.saved().heats.shared, false);
	const own = cards().map(maxWithoutSpace);
	assert.notEqual(own[0], own[1], 'the data must tell the two scales apart');
	cards().forEach((card, at) => {
		const legend = card.querySelector('.la-heat-legend');
		assert.deepEqual(
			legend.childNodes.map((n) => n.textContent),
			['0.00%', '', `≥ ${own[at].toFixed(2)}%`]
		);
	});
	await checkHeatControls(page);
}

/** The count, the metric and the level chosen redraw the grid and are kept. */
async function checkHeatControls(page) {
	const cards = () => page.$('la-heats').children;
	await page.choose('la-heats-count', '4');
	assert.equal(cards().length, 4);
	await page.choose('la-heats-metric', 'score');
	assert.equal(page.saved().heats.metric, 'score');
	assert.equal(
		cards()[0].querySelectorAll('thead th').at(-1).textContent,
		'Global score (points lost)'
	);
	await page.choose('la-heats-metric', 'sfb');
	assert.equal(
		cards()[0].querySelectorAll('thead th').at(-1).textContent,
		'Same finger twice (SFB)'
	);
	await page.choose('la-heats-level', 'shift');
	for (const card of cards()) {
		assert.equal(card.querySelector('.la-heatmap').getAttribute('data-level'), 'shift');
	}
	const qwerty = cards().find((card) =>
		card.querySelector('button').textContent.startsWith('QWERTY')
	);
	const one = qwerty.querySelector('[data-code="Digit1"] .keyviz-button');
	assert.equal(one.getAttribute('aria-label'), '! (row 1, key 2)');
	assert.equal(page.saved().heats.level, 'shift');
}

/** Opening a board's layout shows its details without changing the saved view. */
async function checkOpen(page, results) {
	const scrolls = [];
	page.$('la-frame').scrollIntoView = (options) => scrolls.push(options);
	const open = () => page.$('la-heats').querySelectorAll('.la-link-button');
	const viewSaved = page.saved().tab;
	assert.equal(viewSaved, 'heatmaps');
	const other = results.findIndex((r, at) => at < 4 && !['qwerty', 'bepo'].includes(r.layout.id));
	await page.press(open()[other]);
	assert.equal(page.$('la-frame-main').value, results[other].layout.id);
	assert.equal(page.$('la-frame-comp').value, 'bepo');
	assert.equal(
		page.$('la-details-title').textContent,
		`${results[other].layout.name} — rank ${other + 1}`
	);
	assert.equal(page.saved().tab, viewSaved);
	assert.deepEqual(scrolls, [{ block: 'nearest' }]);
	// Opening the layout compared with: nothing is left to compare it with.
	await page.openView('heatmaps');
	const bepo = results.findIndex((r) => r.layout.id === 'bepo');
	assert.ok(bepo < 4, 'the data must draw the compared layout');
	await page.press(open()[bepo]);
	assert.equal(page.$('la-frame-main').value, 'bepo');
	assert.equal(page.$('la-frame-comp').value, '');
}

/** A click anywhere on a figure's row opens its layout. */
async function checkRowOpens(page, results) {
	await page.openView('fingers');
	const row = barRows(page.$('la-hands')).find((r) => barName(r) === results[0].layout.name);
	await page.press(row.querySelector('.la-chart-value'));
	assert.equal(page.$('la-frame-main').value, results[0].layout.id);
	assert.equal(page.$('la-details-title').textContent, `${results[0].layout.name} — rank 1`);
}

/** A filter that keeps nothing empties every figure. */
async function checkNothingShown(page) {
	await page.openView('fingers');
	await page.choose('la-row-name', 'no such layout');
	assert.equal(page.$('la-hands').children.length, 0);
	for (const [view, ids] of [
		['trigrams', ['la-trigram-mix']],
		['rows', ['la-row-mix', 'la-travel-table', 'la-travel-legend']],
		['heatmaps', ['la-heats', 'la-heats-legend']]
	]) {
		await page.openView(view);
		for (const id of ids) assert.equal(page.$(id).childNodes.length, 0, id);
	}
}

/** A text typed without leaving the home keys: no travel, and no share of it. */
async function checkNoTravel() {
	const page = await mountStill('rows');
	const cells = page.$('la-travel-table').querySelectorAll('td.la-cell');
	assert.equal(cells.length, 10);
	for (const cell of cells) {
		assert.equal(plain(cell.textContent), '0.00 mm');
		assert.equal(cell.style.getPropertyValue('--la-share'), '0%');
	}
}

/** The one board of the user's own layout says so, and what it lacks. */
async function checkOwnCard(page, results) {
	await page.openView('heatmaps');
	await page.choose('la-heats-count', '6');
	const at = results.findIndex((r) => r.layout.id === 'half');
	const card = page.$('la-heats').children[at];
	assert.equal(card.className, 'la-figure la-heat-card la-heat-mine');
	assert.equal(card.querySelector('h3').textContent, `Half — rank ${at + 1} incomplete: lacks e`);
}

/**
 * Capitals only, so Shift is pressed more than any letter: a held key is not
 * one of the layout's keys and does not set the scale.
 */
async function checkHeldKeysLeftOut() {
	const page = await mount({
		host: { corpora: [corpusOf('caps', 'AB CD EF GH IJ KL ')] },
		saved: { selected: ['qwerty'], tab: 'heatmaps' }
	});
	let result;
	page.comparer.onResults(([first]) => (result = first));
	const card = page.$('la-heats').children[0];
	const letters = cardValues(card).filter(([key]) => key !== '␣');
	const largest = Math.max(...letters.map(([, value]) => value));
	const shift = Math.max(result.keys.ShiftLeft.presses, result.keys.ShiftRight.presses);
	assert.ok(shift > largest + 0.01, 'the data must make Shift the most pressed');
	assert.equal(page.$('la-heats-legend').childNodes[2].textContent, `≥ ${largest.toFixed(2)}%`);
}

async function main() {
	const { page, results } = await mountFigures();
	await page.openView('rows');
	await checkTravel(page, results);
	await checkSharedScale(page, results);
	await checkOwnScale(page);
	await checkOwnCard(page, results);
	await checkOpen(page, results);
	await checkRowOpens(page, results);
	await checkNothingShown(page);
	await checkNoTravel();
	await checkHeldKeysLeftOut();
}

main().catch((e) => {
	console.error(e);
	process.exit(1);
});
