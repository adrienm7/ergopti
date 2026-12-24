// tools/test/analyzer-comparer/heatmap-boards.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Heat Maps
 * DESCRIPTION:
 * The boards the Comparer colours, as a reader meets them: each key's colour,
 * name and description, the table and legend beside the board, the difference
 * between two layouts, the boards side by side and the keys without a
 * character. Numbers come from the engine's public API.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { dom, read } = require('../lib/comparer-mount.cjs');
const { say, run } = require('./heatmap-fixtures.cjs');

// The widest a key unit is drawn, in pixels.
const UNIT_PX = 51;

// A layout of four letter keys and two dead keys, one of them typing nothing alone.
const MINI = {
	id: 'mini',
	name: 'Mini',
	rows: {
		KeyA: ['a', 'A', null, null],
		KeyS: ['s', 'S', null, null],
		KeyD: [{ dead: 'x' }, null, null, null],
		KeyF: [{ dead: 'y' }, null, null, null],
		AltRight: ['é', 'É', null, null]
	},
	dead: { x: { a: 'á' }, y: { ' ': '¨', a: 'ä' } }
};

/** The reader's own fingering, saved by another tab of the site. */
async function ownFingering({ page }) {
	const key = 'ergopti.layout_analysis.profiles.v2';
	page.localStorage.setItem(
		key,
		JSON.stringify({ version: 2, profiles: { iso: { fingers: { KeyQ: 'lr' } } } })
	);
	const change = new dom.Event('storage');
	change.key = key;
	window.dispatchEvent(change);
	await page.settle();
}

/** One layout's board: its size, its keys' colours and words. */
async function oneBoard(t) {
	const { page, E, INFO, KEYS, result } = t;
	const $ = page.$;
	const measure = (value, digits, unit) => INFO.measure(value, digits, unit);
	const view = (node) => KEYS.controllerOf(node).view();
	const keyOf = (node, code) => view(node).keys.find((k) => k.id === code);
	// =================================
	// ======= One layout's board ======
	// =================================

	const box = $('la-heatmap');
	// The ISO board is 13.75 units wide, each unit at most 51 px.
	assert.equal(box.style.maxWidth, `${13.75 * UNIT_PX}px`);
	assert.equal(box.dataset.level, 'base');
	assert.equal(box.classList.contains('la-heatmap-diff'), false);
	assert.equal(box.querySelector('svg').getAttribute('aria-label'), 'Keyboard QWERTY (US)');

	const presses = E.keyValues(result('qwerty'), 'presses');
	const largest = Math.max(...view(box).keys.map((k) => presses[k.id]));
	for (const key of view(box).keys) {
		const paint = KEYS.heat(presses[key.id] / largest);
		assert.deepEqual(key.style, paint.style, `heat of ${key.id}`);
		assert.ok(key.classes.includes('la-heat'), key.id);
		assert.deepEqual(
			key.legends.map((l) => l.slot),
			['single'],
			`one legend on ${key.id}`
		);
	}
	const q = keyOf(box, 'KeyQ');
	assert.equal(q.name, 'q (row 2, key 1)');
	assert.equal(
		q.description,
		`q · ${say('layout_analysis.heat.presses')}: ${measure(presses.KeyQ, 2, '%')}; ` +
			say('layout_analysis.heat.key_levels', { levels: 'Base q, Shift Q' })
	);
	// The magnifier shows a key's words on hover and focus.
	assert.equal(box.querySelectorAll('.keyviz-magnifier').length, 1);
}

/** The board's table, its scale and its image. */
async function tableAndScale(t) {
	const { page, E, INFO, KEYS, result, tableRows } = t;
	const $ = page.$;
	const measure = (value, digits, unit) => INFO.measure(value, digits, unit);
	const box = $('la-heatmap');
	const view = (node) => KEYS.controllerOf(node).view();
	const presses = E.keyValues(result('qwerty'), 'presses');
	const largest = Math.max(...view(box).keys.map((k) => presses[k.id]));
	// The table: every key of the board, its place, the finger the reader's
	// fingering gives it, largest first.
	const rows = tableRows('la-heat-table');
	assert.equal(rows.length, view(box).keys.length);
	assert.deepEqual(rows[0], [
		'␣',
		say('layout_analysis.heat.position', { row: 5, column: 1 }),
		say('layout_analysis.finger.lt'),
		measure(presses.Space, 2, '%')
	]);
	assert.deepEqual(
		rows.find((r) => r[0] === 'q'),
		[
			'q',
			say('layout_analysis.heat.position', { row: 2, column: 1 }),
			say('layout_analysis.finger.lr'),
			measure(presses.KeyQ, 2, '%')
		]
	);
	const scale = [...$('la-heat-legend').childNodes].map((n) => n.textContent);
	assert.deepEqual(scale, [
		measure(0, 2, '%'),
		'',
		measure(largest, 2, '%'),
		say('layout_analysis.heat.scale', { metric: say('layout_analysis.heat.presses') })
	]);
	assert.equal(
		$('la-heat-legend').querySelector('.la-heat-ramp').getAttribute('aria-hidden'),
		'true'
	);
	assert.equal($('la-heat-legend').querySelector('small').className, 'la-muted');

	// The difference with the compared layout is offered, not yet shown.
	assert.equal($('la-heat-diff-field').hidden, false);
	assert.equal(
		$('la-heat-diff-field').textContent,
		say('layout_analysis.heat.diff', { layout: result('azerty').layout.name })
	);
	assert.equal($('la-heat-diff').checked, false);

	// The board as an image, named after its layout and what it shows.
	await page.press('la-heatmap-image-svg');
	for (let turn = 0; turn < 5; turn++) await page.settle();
	assert.deepEqual(
		page.document.downloads.map((d) => d.name),
		['qwerty-us-heatmap-presses.svg']
	);
}

/** The difference with another layout. */
async function difference(t) {
	const { page, E, INFO, KEYS, result } = t;
	const $ = page.$;
	const measure = (value, digits, unit) => INFO.measure(value, digits, unit);
	const box = $('la-heatmap');
	const view = (node) => KEYS.controllerOf(node).view();
	const keyOf = (node, code) => view(node).keys.find((k) => k.id === code);
	// ================================
	// ======= The difference =========
	// ================================

	$('la-heat-diff').checked = true;
	await page.fire('la-heat-diff', 'change');
	assert.equal($('la-heat-diff').checked, true);
	assert.equal(page.saved().heatDiff, true);
	assert.equal(box.classList.contains('la-heatmap-diff'), true);
	const gap = E.keyDiff(result('qwerty'), result('azerty'), 'presses');
	const widest = Math.max(...view(box).keys.map((k) => Math.abs(gap[k.id])));
	const signs = new Set();
	for (const key of view(box).keys) {
		const value = gap[key.id];
		const kind = value > 0 ? 'la-key-more' : value < 0 ? 'la-key-less' : 'la-key-same';
		signs.add(kind);
		assert.deepEqual(
			key.classes.filter((c) => c.startsWith('la-')),
			[kind],
			key.id
		);
		assert.equal(
			key.style['--la-share'],
			`${Math.round((Math.abs(value) / widest) * 100)}%`,
			key.id
		);
	}
	assert.equal(signs.size, 3, 'the two layouts differ both ways and agree somewhere');
	assert.ok(Math.min(...Object.values(gap)) < 0);
	assert.ok(
		keyOf(box, 'KeyQ').description.startsWith(
			`q · ${say('layout_analysis.heat.presses')}: ${gap.KeyQ > 0 ? '+' : ''}${measure(gap.KeyQ, 2, '%')};`
		)
	);
	const other = result('azerty').layout.name;
	const legend = [...$('la-heat-legend').children];
	assert.deepEqual(
		legend.map((n) => n.textContent),
		[
			`+ ${say('layout_analysis.heat.diff_more', { layout: other })}`,
			`− ${say('layout_analysis.heat.diff_less', { layout: other })}`,
			`± ${measure(widest, 2, '%')}`
		]
	);
	assert.deepEqual(
		legend.map((n) => n.className),
		['la-heat-key', 'la-heat-key', 'la-muted']
	);
	for (const [index, kind] of ['more', 'less'].entries()) {
		const swatch = legend[index].querySelector('span');
		assert.equal(swatch.className, `la-swatch la-swatch-${kind}`);
		assert.equal(swatch.getAttribute('aria-hidden'), 'true');
	}
	$('la-heat-diff').checked = false;
	await page.fire('la-heat-diff', 'change');
}

/** The other measures, and no layout to compare with. */
async function otherMeasures(t) {
	const { page, E, INFO, KEYS, result } = t;
	const $ = page.$;
	const measure = (value, digits, unit) => INFO.measure(value, digits, unit);
	const box = $('la-heatmap');
	const view = (node) => KEYS.controllerOf(node).view();
	const heatChoices = ['presses', 'score'].concat(
		E.KEY_COST_METRICS,
		E.KEY_GAINS,
		E.KEY_INFO_METRICS
	);
	// A score heat map is in points.
	await page.choose('la-heat-metric', 'score');
	const cost = E.keyScoreCost(result('qwerty'));
	assert.equal(
		$('la-heat-legend').childNodes[2].textContent,
		measure(
			Math.max(...view(box).keys.map((k) => Math.abs(cost[k.id]))),
			2,
			say('layout_analysis.unit.points')
		)
	);
	// A value no key takes part in leaves every key at the bottom of the scale.
	const event = heatChoices.slice(2).find((id) => {
		const values = E.keyValues(result('qwerty'), id);
		return Object.values(values).every((v) => v === 0);
	});
	assert.ok(event, 'the small corpus has a metric no key of QWERTY takes part in');
	await page.choose('la-heat-metric', event);
	for (const key of view(box).keys) assert.deepEqual(key.style, KEYS.heat(0).style, key.id);
	await page.choose('la-heat-metric', 'presses');

	// Without a layout to compare with, no difference is offered.
	await page.choose('la-frame-comp', '');
	assert.equal($('la-heat-diff-field').hidden, true);
	assert.equal(box.classList.contains('la-heatmap-diff'), false);
}

/** The boards side by side, on one scale. */
async function sideBySide(t) {
	const { page, E, KEYS, library, result, results, options } = t;
	const $ = page.$;
	const layout = (id) => (id === 'mini' ? MINI : library(id));
	const view = (node) => KEYS.controllerOf(node).view();
	const keyOf = (node, code) => view(node).keys.find((k) => k.id === code);
	// ======================================
	// ======= The boards side by side ======
	// ======================================

	await page.openView('heatmaps');
	const custom = options('la-heats-level').find((key) => key === 'mod3');
	assert.ok(custom, 'the levels of a layout with its own modifiers are offered');
	const cardOf = (id) =>
		[...$('la-heats').children].find((card) =>
			card.querySelector('h3').textContent.includes(result(id).layout.name)
		);
	const boardOf = (id) => cardOf(id).querySelector('.la-heatmap');
	// One scale for all: the largest value of any key but the space bar.
	const common = Math.max(
		...results().flatMap((r) => {
			const held = new Set(E.heldCodesOf(layout(r.layout.id)));
			return Object.entries(E.keyValues(r, 'presses'))
				.filter(([code]) => code !== 'Space' && !held.has(code))
				.map(([, v]) => v);
		})
	);
	const azerty = E.keyValues(result('azerty'), 'presses');
	assert.ok(azerty.Space > common);
	assert.deepEqual(keyOf(boardOf('azerty'), 'Space').style, KEYS.heat(1).style);
	assert.deepEqual(keyOf(boardOf('azerty'), 'KeyQ').style, KEYS.heat(azerty.KeyQ / common).style);
	// A layout's own modifier keys are not drawn: they type nothing.
	for (const code of E.heldCodesOf(layout('bone')))
		assert.equal(keyOf(boardOf('bone'), code), undefined, `${code} is held, not drawn`);
	assert.ok(keyOf(boardOf('qwerty'), 'CapsLock') || !keyOf(boardOf('bone'), 'CapsLock'));
	// A board without the level chosen keeps its keys and shows no character.
	await page.choose('la-heats-level', custom);
	assert.equal(boardOf('qwerty').dataset.level, custom);
	const without = keyOf(boardOf('qwerty'), 'KeyQ');
	assert.equal(without.name, `${say('layout_analysis.level.none')} (row 2, key 1)`);
	assert.deepEqual(without.legends, []);
	assert.equal(boardOf('bone').dataset.level, custom);
}

/** Keys that type nothing, dead keys and empty levels. */
async function bareKeys(t) {
	const { page, INFO, KEYS } = t;
	const $ = page.$;
	const measure = (value, digits, unit) => INFO.measure(value, digits, unit);
	const box = $('la-heatmap');
	const view = (node) => KEYS.controllerOf(node).view();
	const keyOf = (node, code) => view(node).keys.find((k) => k.id === code);
	await page.openView('details');
	// ===================================
	// ======= Keys without text =========
	// ===================================

	page.comparer.compare([MINI]);
	await page.settle();
	await page.choose('la-frame-main', 'mini');
	// A key that types nothing is named by its code and speaks no level.
	const bare = keyOf(box, 'KeyG');
	assert.equal(bare.name, 'KeyG (row 3, key 5)');
	assert.equal(
		bare.description,
		`KeyG · ${say('layout_analysis.heat.presses')}: ${measure(0, 2, '%')}`
	);
	assert.deepEqual(
		bare.legends.map((l) => l.text),
		['KeyG']
	);
	// A dead key shows its accent, or a hollow mark when it types nothing alone.
	const deadX = keyOf(box, 'KeyD').legends[0];
	const deadY = keyOf(box, 'KeyF').legends[0];
	assert.deepEqual([deadX.kind, deadX.state, deadX.value], ['dead', 'x', '']);
	assert.deepEqual([deadY.kind, deadY.state, deadY.value], ['dead', 'y', '¨']);
	// Pressing it shows what each key gives after it.
	box.querySelector('[data-key-id="KeyF"] .keyviz-button').click();
	await page.settle();
	assert.deepEqual(
		keyOf(box, 'KeyA').legends.map((l) => l.text),
		['ä']
	);
	// Back to the layout: a board left open on a dead key breaks the next one (reported).
	box.querySelector('.keyviz-dead-panel button').click();
	await page.settle();

	// On a level a key types nothing on, it is named so and left blank.
	await page.choose('la-heat-level', 'shift');
	assert.equal(box.dataset.level, 'shift');
	assert.equal(page.saved().heatLevel, 'shift');
	const blank = keyOf(box, 'KeyG');
	assert.equal(blank.name, `${say('layout_analysis.level.none')} (row 3, key 5)`);
	assert.ok(blank.description.startsWith(`${say('layout_analysis.level.none')} · `));
	assert.deepEqual(blank.legends, []);
	assert.equal(keyOf(box, 'KeyA').name, 'A (row 3, key 1)');
	await page.choose('la-heat-level', 'base');
}

/** A board where one place stands for two keys. */
async function sharedPlaces(t) {
	const { page, E, KEYS, tableRows } = t;
	const $ = page.$;
	const box = $('la-heatmap');
	const view = (node) => KEYS.controllerOf(node).view();
	const keyOf = (node, code) => view(node).keys.find((k) => k.id === code);
	// ============================================
	// ======= A board with shared key places =====
	// ============================================

	await page.choose('la-frame-main', 'mini');
	await page.openView('details');
	await page.choose('la-keyboard', 'ergodox');
	const board = E.layoutKeyboard(MINI, 'ergodox');
	const held = new Set(E.heldCodesOf(MINI));
	const geometry = KEYS.boardGeometry(board, {
		skip: held,
		fingers: read('LAYOUT_ANALYSIS_DATA').model.fingers
	}).geometry;
	const drawn = [...KEYS.drawnCodes(geometry)];
	const all = board.codes.filter((code) => !held.has(code));
	assert.ok(all.includes('AltRight') && !drawn.includes('AltRight'), 'AltRight shares a place');
	assert.deepEqual(
		view(box)
			.keys.map((k) => k.id)
			.sort(),
		drawn.sort()
	);
	// A key another one's place stands for keeps its row in the table.
	assert.equal(tableRows('la-heat-table').length, all.length);
	// Keys keyviz has no code for still show their legend.
	assert.deepEqual(
		keyOf(box, 'LeftOuterNumber').legends.map((l) => l.text),
		['LeftOuterNumber']
	);
}

run(
	'comparer heat map boards',
	{
		search: '?details=qwerty&versus=azerty',
		saved: {
			selected: ['qwerty', 'azerty', 'bone'],
			tab: 'details',
			userMetrics: [],
			heat: 'presses',
			heats: { metric: 'presses', count: 4, shared: true }
		}
	},
	[
		ownFingering,
		oneBoard,
		tableAndScale,
		difference,
		otherMeasures,
		sideBySide,
		bareKeys,
		sharedPlaces
	]
).catch((error) => {
	console.error(error);
	process.exit(1);
});
