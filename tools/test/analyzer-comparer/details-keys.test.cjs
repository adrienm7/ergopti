// tools/test/analyzer-comparer/details-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Bars And Per-Key Values Of One Layout
 * DESCRIPTION:
 * The signed and load bars of « One layout », and its keyboard: what each key
 * is called on each level, what its tooltip says for every heat choice and
 * difference, where it is, and the table listing the same numbers.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, read, strings } = require('../lib/comparer-mount.cjs');
const { plain, libraryLayout, mountStill } = require('./details-helpers.cjs');

const EN = strings('en');
const word = (key) => EN[`layout_analysis.${key}`];
const TEXT =
	'ededed dcdc frfr juju sfdsfdsfd dsfdsf sdsd lkj AB CD the quick brown fox jumps over a lazy dog. ';

/**
 * QWERTY with a fifth level and keys of every kind: two dead keys (one typing
 * its accent alone, one with none, named by its state), a repeat key, a key with no base
 * character and a key with no character at all.
 */
function probe() {
	const qwerty = libraryLayout('qwerty');
	const rows = Object.fromEntries(
		Object.entries(qwerty.rows).map(([code, cells]) => [code, [...cells, null]])
	);
	Object.assign(rows, {
		KeyQ: [{ dead: 'grave' }, 'Q', null, null, null],
		KeyW: [{ dead: 'mystery' }, 'W', null, null, null],
		KeyE: [null, 'E', null, null, null],
		KeyZ: [null, 'Z', null, null, null],
		KeyX: [null, null, null, null, null],
		KeyA: ['a', 'A', 'æ', 'Æ', '{'],
		Space: [' ', '_', null, null, null]
	});
	return {
		id: 'probe',
		name: 'Probe',
		origin: 'user',
		rows,
		dead: { grave: { ' ': '\u0300', a: 'à' }, mystery: { a: 'ä' } },
		context: { KeyE: [{ repeat: 1 }, null, null, null, null] },
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'altgr', hold: ['altgr'] },
			{ id: 'shift_altgr', shift: true, hold: ['altgr'] },
			{ id: 'mod3', hold: ['mod3'] }
		],
		modifiers: {
			altgr: { label: 'Alt II', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
			mod3: { label: 'Trois', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] }
		}
	};
}

const layoutOf = (id) => (id === 'probe' ? probe() : libraryLayout(id));

/** The engine's own analysis, the source of every number expected. */
const analyse = (id) =>
	read('LAYOUT_ANALYSIS').analyse(layoutOf(id), corpusOf('mix', TEXT).tables, {
		keyboard: 'iso',
		keyGroups: true
	});

const key = (page, box, code) => page.$(box).querySelector(`[data-code="${code}"] .keyviz-button`);
const named = (page, box, code) => key(page, box, code).getAttribute('aria-label');
const described = (page, box, code) => key(page, box, code).getAttribute('aria-description');
const value = (v, unit) => `${v.toFixed(2)}${unit === '%' ? '%' : ` ${unit}`}`;

/** The heat table's rows as [key, position, finger, value]. */
const heatRows = (page) =>
	page
		.$('la-heat-table')
		.querySelectorAll('tbody tr')
		.map((tr) => tr.children.map((cell) => plain(cell.textContent)));

/** A percentage style, to a rounding error. */
function near(style, expected) {
	assert.match(style, /^\d+(\.\d+)?%$/);
	assert.ok(Math.abs(parseFloat(style) - expected) < 1e-9, `${style} is not ${expected}%`);
}

function checkSignedBars(page, results) {
	const INFO = read('LAYOUT_ANALYSIS_INFO');
	const result = results.find((r) => r.layout.id === page.$('la-frame-main').value);
	const entries = Object.entries(result.score.contributions)
		.filter(([, v]) => v !== 0)
		.sort((a, b) => Math.abs(b[1]) - Math.abs(a[1]));
	assert.ok(entries.some(([, v]) => v > 0) && entries.some(([, v]) => v < 0));
	const extent = Math.abs(entries[0][1]);
	const rows = page.$('la-contributions').querySelectorAll('tr');
	assert.equal(rows.length, entries.length);
	rows.forEach((row, at) => {
		const [id, points] = entries[at];
		const label = word(`metric.${id}`);
		const text = `${points > 0 ? '+' : ''}${INFO.format(points, 1)} points`;
		assert.equal(row.querySelector('th').textContent, label);
		assert.equal(row.querySelector('button'), null);
		assert.equal(row.classList.contains('la-clickable'), false);
		assert.equal(plain(row.querySelector('.la-chart-value').textContent), plain(text));
		assert.equal(plain(row.title), plain(`${label}: ${text}`));
		const track = row.querySelector('.la-chart-track');
		assert.equal(track.className, 'la-chart-track la-signed');
		const bar = track.firstElementChild;
		const width = (Math.abs(points) / extent) * 50;
		assert.equal(bar.className, points > 0 ? 'la-bar la-bar-gain' : 'la-bar la-bar-loss');
		assert.equal(bar.style.left, points > 0 ? '50%' : `${50 - width}%`);
		assert.equal(bar.style.width, `${width}%`);
	});
}

function checkBarRow(row, label) {
	assert.equal(row.className, 'la-chart-row');
	assert.equal(row.getAttribute('role'), 'row');
	const [head, track, cell] = row.children;
	assert.equal(head.tagName, 'TH');
	assert.equal(head.className, 'la-chart-label');
	assert.equal(head.scope, 'row');
	assert.equal(head.getAttribute('role'), 'rowheader');
	assert.equal(head.textContent, label);
	assert.equal(head.firstElementChild, null);
	assert.equal(track.getAttribute('aria-hidden'), 'true');
	assert.equal(cell.className, 'la-chart-value');
	assert.equal(cell.getAttribute('role'), 'cell');
}

/** The bars of « Load »: travel, fingers against their ideal, hands and rows. */
async function checkLoadBars(page, results) {
	await page.openView('load');
	const result = results.find((r) => r.layout.id === page.$('la-frame-main').value);
	const rowsOf = (id) => page.$(id).querySelectorAll('tr');
	const check = (row, label, text, width) => {
		checkBarRow(row, label);
		assert.equal(row.querySelector('.la-chart-track').className, 'la-chart-track');
		const bar = row.querySelector('.la-bar');
		assert.equal(bar.className, 'la-bar la-bar-load');
		assert.equal(bar.style.left, '0');
		near(bar.style.width, width);
		assert.equal(plain(row.querySelector('.la-chart-value').firstChild.textContent), text);
	};
	const travel = Object.entries(result.fingerDistance);
	const far = Math.max(...travel.map(([, mm]) => mm));
	assert.equal(rowsOf('la-travel').length, 10);
	rowsOf('la-travel').forEach((row, at) => {
		const [id, mm] = travel[at];
		const label = word(`finger.${id}`);
		check(row, label, `${mm.toFixed(2)} mm`, (mm / far) * 100);
		assert.equal(row.querySelector('.la-sr-only'), null);
		assert.equal(row.querySelector('.la-target'), null);
		assert.equal(plain(row.title), `${label}: ${mm.toFixed(2)} mm`);
	});
	const shares = Object.entries(result.fingerShares);
	const scale = Math.max(...shares.map(([id, v]) => Math.max(v, result.idealLoad[id])));
	rowsOf('la-fingers').forEach((row, at) => {
		const [id, share] = shares[at];
		const label = word(`finger.${id}`);
		const ideal = result.idealLoad[id];
		check(row, label, `${share.toFixed(1)}%`, Math.min(100, (share / scale) * 100));
		const target = row.querySelector('.la-target');
		assert.equal(target.style.left, `${Math.min(100, (ideal / scale) * 100)}%`);
		const said = ` (Ideal load: ${ideal.toFixed(1)}%)`;
		assert.equal(row.querySelector('.la-sr-only').textContent, said);
		assert.equal(row.title, `${label}: ${share.toFixed(1)}%${said}`);
	});
	const hands = rowsOf('la-hands-rows');
	assert.equal(hands.length, 6);
	check(hands[0], 'Left hand', `${result.hands.left.toFixed(1)}%`, result.hands.left);
	// A share of the layouts beaten is written as words, not as the bar's value.
	const standing = read('LAYOUT_ANALYSIS').standing(results, result.layout.id);
	const entries = Object.values(standing);
	rowsOf('la-standing').forEach((row, at) => {
		const { beats, others } = entries[at];
		assert.equal(row.querySelector('.la-bar').style.width, `${(beats / others) * 100}%`);
		const text = word('standing.value').replace('{beats}', beats).replace('{others}', others);
		assert.equal(plain(row.querySelector('.la-chart-value').textContent), plain(text));
	});
	await page.openView('details');
}

/** Every level of the probe: what its keys show and say. */
async function checkLevels(page) {
	await page.choose('la-frame-main', 'probe');
	const options = page.$('la-heat-level').querySelectorAll('option');
	assert.deepEqual(
		options.map((o) => [o.value, o.textContent]),
		[
			['base', 'Base'],
			['shift', 'Shift'],
			['altgr', 'Alt II'],
			['shift+altgr', 'Shift + Alt II'],
			['mod3', 'Trois']
		]
	);
	const box = 'la-heatmap';
	const nothing = 'nothing on this level';
	const levelsOf = (code) => described(page, box, code).split('; its levels: ')[1];
	// Base: the dead keys' accents, the repeat key's mark, a code for no character.
	assert.equal(named(page, box, 'KeyQ'), '` (row 2, key 1)');
	assert.equal(named(page, box, 'KeyW'), 'mystery (row 2, key 2)');
	assert.equal(named(page, box, 'KeyE'), '↻ (row 2, key 3)');
	assert.equal(named(page, box, 'KeyZ'), 'KeyZ (row 4, key 2)');
	assert.equal(named(page, box, 'Space'), '␣ (row 5, key 1)');
	assert.equal(levelsOf('KeyQ'), 'Base `, Shift Q');
	assert.equal(levelsOf('KeyE'), 'Base ↻, Shift E');
	assert.equal(levelsOf('KeyZ'), 'Shift Z');
	assert.equal(levelsOf('Space'), 'Base ␣, Shift _');
	assert.equal(levelsOf('KeyA'), 'Base a, Shift A, Alt II æ, Shift + Alt II Æ, Trois {');
	assert.match(described(page, box, 'KeyX'), /^KeyX · Key presses: 0\.00%$/);
	await page.choose('la-heat-level', 'shift');
	assert.equal(named(page, box, 'KeyQ'), 'Q (row 2, key 1)');
	assert.equal(named(page, box, 'Space'), '_ (row 5, key 1)');
	assert.equal(named(page, box, 'KeyX'), `${nothing} (row 4, key 3)`);
	await page.choose('la-heat-level', 'mod3');
	assert.equal(named(page, box, 'KeyA'), '{ (row 3, key 1)');
	assert.equal(named(page, box, 'KeyQ'), `${nothing} (row 2, key 1)`);
	await page.choose('la-heat-level', 'base');
}

/** The tooltip and the table of each heat choice on one layout. */
async function checkHeatChoices(page) {
	await page.choose('la-frame-main', 'qwerty');
	const result = analyse('qwerty');
	const E = read('LAYOUT_ANALYSIS');
	const box = 'la-heatmap';
	const letter = (code) => (code === 'Space' ? '␣' : layoutOf('qwerty').rows[code][0]);
	const start = (code, name, unit, values) =>
		`${letter(code)} · ${name}: ${value(values[code], unit)}`;
	const said = (code) => plain(described(page, box, code)).split('; its levels: ')[0];
	const codes = ['KeyD', 'KeyE', 'KeyF', 'KeyS', 'KeyJ', 'KeyL', 'Space', 'Backquote'];
	// A bad event: the value, then the key groups that cause it, this key first.
	for (const metric of ['sfb', 'redirect']) {
		await page.choose('la-heat-metric', metric);
		const values = E.keyValues(result, metric);
		let most = 0;
		for (const code of codes) {
			const groups = result.keys[code].worst[metric].map(
				([others, share]) => `${[code, ...others].map(letter).join(' ')} ${share.toFixed(2)}%`
			);
			most = Math.max(most, groups.length);
			const tail = groups.length ? ` — worst: ${groups.join(', ')}` : '';
			assert.equal(said(code), start(code, word(`metric.${metric}`), '%', values) + tail, code);
		}
		assert.ok(most > 1, `the data must give a key two groups of ${metric}`);
	}
	await page.choose('la-heat-metric', 'sfb');
	assert.match(said('KeyD'), / — worst: d [ec] \d+\.\d\d%, d [ec] \d+\.\d\d%$/);
	// A value that is no bad event has no groups, and its own unit.
	await page.choose('la-heat-metric', 'distance');
	const travel = E.keyValues(result, 'distance');
	for (const code of codes)
		assert.equal(said(code), start(code, word('metric.distance'), 'mm', travel), code);
	// The score: the points, then the metrics costing this key the most.
	await page.choose('la-heat-metric', 'score');
	const weights = { ...E.defaultWeights(), distance: 0 };
	const points = E.keyScoreCost(result, weights);
	const counts = new Set();
	for (const code of codes) {
		const parts = E.KEY_COST_METRICS.map((id) => [
			id,
			(weights[id] || 0) * result.keys[code].cost[id]
		])
			.filter(([, part]) => part > 0)
			.sort((a, b) => b[1] - a[1]);
		counts.add(Math.min(parts.length, 4));
		const listed = parts
			.slice(0, 3)
			.map(([id, part]) => `${word(`metric.${id}`)} ${part.toFixed(2)}`);
		const tail = listed.length ? ` (${listed.join(' · ')})` : '';
		assert.equal(
			said(code),
			start(code, 'Global score (points lost)', 'points', points) + tail,
			code
		);
	}
	assert.ok(counts.has(0) && counts.has(4), 'the data must give none and more than three');
}

/** The table: every drawn key with its place, finger and value, largest first. */
async function checkHeatTable(page) {
	await page.choose('la-heat-metric', 'presses');
	const table = page.$('la-heat-table');
	assert.equal(table.getAttribute('data-words'), '2 3');
	const heads = table.querySelectorAll('thead th');
	assert.deepEqual(
		heads.map((th) => [th.textContent, th.scope]),
		['Key', 'Position', 'Finger', 'Key presses'].map((label) => [label, 'col'])
	);
	const head = table.querySelector('tbody th');
	assert.equal(head.className, 'la-keys');
	assert.equal(head.scope, 'row');
	const values = read('LAYOUT_ANALYSIS').keyValues(analyse('qwerty'), 'presses');
	const rows = heatRows(page);
	const byKey = new Map(rows.map((row) => [row[0], row]));
	assert.deepEqual(byKey.get('␣'), ['␣', 'row 5, key 1', 'Left thumb', value(values.Space, '%')]);
	assert.deepEqual(byKey.get('a'), ['a', 'row 3, key 1', 'Left pinky', value(values.KeyA, '%')]);
	assert.deepEqual(byKey.get('`').slice(1, 3), ['row 1, key 1', 'Left pinky']);
	const numbers = rows.map((row) => parseFloat(row[3]));
	assert.deepEqual(
		numbers,
		[...numbers].sort((a, b) => b - a)
	);
}

/** Against another layout: each value is this one minus the other, signed. */
async function checkDifference(page) {
	await page.choose('la-frame-comp', 'probe');
	await page.press('la-heat-diff');
	const E = read('LAYOUT_ANALYSIS');
	const [mine, theirs] = [analyse('qwerty'), analyse('probe')];
	const signed = (v, unit) => `${v > 0 ? '+' : ''}${value(v, unit)}`;
	const difference = (of) => {
		const [a, b] = [of(mine), of(theirs)];
		return Object.fromEntries(Object.keys(a).map((code) => [code, a[code] - b[code]]));
	};
	for (const [metric, name, unit, of] of [
		['presses', 'Key presses', '%', (r) => E.keyValues(r, 'presses')],
		['score', 'Global score (points lost)', 'points', (r) => E.keyScoreCost(r, { distance: 0 })]
	]) {
		await page.choose('la-heat-metric', metric);
		const values = difference(of);
		const codes = Object.keys(layoutOf('qwerty').rows).filter((code) => code !== 'IntlBackslash');
		assert.ok(codes.some((c) => values[c] > 0) && codes.some((c) => values[c] < 0), metric);
		if (metric === 'presses') assert.ok(codes.some((c) => values[c] === 0));
		for (const code of codes) {
			const letter = code === 'Space' ? '␣' : layoutOf('qwerty').rows[code][0];
			assert.equal(
				plain(described(page, 'la-heatmap', code)).split('; its levels: ')[0],
				`${letter} · ${name}: ${signed(values[code], unit)}`,
				`${metric} ${code}`
			);
		}
		const rows = heatRows(page);
		assert.equal(rows.find((row) => row[0] === 'e')[3], signed(values.KeyE, unit));
		assert.equal(rows.find((row) => row[0] === 'x')[3], signed(values.KeyX, unit));
		const sizes = rows.map((row) => Math.abs(parseFloat(row[3])));
		assert.deepEqual(
			sizes,
			[...sizes].sort((a, b) => b - a)
		);
	}
	await page.press('la-heat-diff');
}

/** A held key the layout types on is one of its keys, first of its row. */
async function checkCapsLock(page) {
	await page.choose('la-frame-main', 'typematrix');
	assert.equal(named(page, 'la-heatmap', 'CapsLock'), 'a (row 3, key 1)');
	assert.match(named(page, 'la-heatmap', 'KeyA'), /\(row 3, key 2\)$/);
}

/** Over several boards, a level both have is named as the first one names it. */
async function checkSharedLevels(page, results) {
	await page.openView('heatmaps');
	const expected = new Map();
	const E = read('LAYOUT_ANALYSIS');
	for (const result of results) {
		const id = result.layout.id;
		for (const level of E.levelsOf(layoutOf(id))) {
			const value = [...(level.shift ? ['shift'] : []), ...level.hold].join('+') || 'base';
			const label = level.hold
				.map((name) => (id === 'probe' ? probe().modifiers[name].label : 'AltGr'))
				.join(' + ');
			const words = !label
				? level.shift
					? 'Shift'
					: 'Base'
				: level.shift
					? `Shift + ${label}`
					: label;
			if (!expected.has(value)) expected.set(value, words);
		}
	}
	assert.deepEqual(
		page
			.$('la-heats-level')
			.querySelectorAll('option')
			.map((o) => [o.value, o.textContent]),
		[...expected]
	);
	// A board without the chosen level shows no character on its keys.
	await page.choose('la-heats-level', 'mod3');
	const at = results.findIndex((r) => r.layout.id === 'qwerty');
	const board = page.$('la-heats').children[at].querySelector('.la-heatmap');
	assert.equal(board.getAttribute('data-level'), 'mod3');
	for (const code of ['KeyA', 'Space'])
		assert.match(
			board.querySelector(`[data-code="${code}"] .keyviz-button`).getAttribute('aria-label'),
			/^nothing on this level \(/
		);
}

/** A board of staggered columns: the digits stand at several heights of one row. */
async function checkErgodox() {
	const page = await mount({
		host: { corpora: [corpusOf('mix', TEXT)] },
		saved: { selected: ['qwerty'], keyboard: 'ergodox', tab: 'details' }
	});
	for (const [code, where] of [
		['Digit2', 'row 1, key 3'],
		['Digit3', 'row 1, key 4'],
		['Digit8', 'row 1, key 11'],
		['Digit9', 'row 1, key 12']
	])
		assert.ok(named(page, 'la-heatmap', code).endsWith(`(${where})`), code);
}

/** A text typed without moving: the travel bars are empty, not undefined. */
async function checkNoTravel() {
	const page = await mountStill('load');
	const bars = page.$('la-travel').querySelectorAll('.la-bar');
	assert.equal(bars.length, 10);
	for (const bar of bars) assert.equal(bar.style.width, '0%');
}

/** Each number field of the score settings is one item of its value list. */
function checkValueItems(page) {
	const items = page.$('la-shortcut-letters').children;
	assert.ok(items.length > 0);
	for (const item of items) {
		assert.equal(item.tagName, 'LI');
		assert.equal(item.className, 'la-weight-item');
		assert.equal(item.children.length, 1);
		assert.equal(item.firstElementChild.tagName, 'LABEL');
	}
}

async function main() {
	await mount({ saved: { selected: ['qwerty'] } });
	const page = await mount({
		host: { layouts: [probe()], corpora: [corpusOf('mix', TEXT)] },
		search: '?details=qwerty',
		saved: {
			selected: ['qwerty', 'typematrix', 'bepo', 'probe'],
			weights: { distance: 0 },
			heats: { count: 6 }
		}
	});
	let results;
	page.comparer.onResults((list) => (results = list));
	checkValueItems(page);
	checkSignedBars(page, results);
	await page.choose('la-frame-main', 'bepo');
	checkSignedBars(page, results);
	await page.choose('la-frame-main', 'qwerty');
	await checkLoadBars(page, results);
	await checkLevels(page);
	await checkHeatChoices(page);
	await checkHeatTable(page);
	await checkDifference(page);
	await checkCapsLock(page);
	await checkSharedLevels(page, results);
	await checkErgodox();
	await checkNoTravel();
}

main().catch((e) => {
	console.error(e);
	process.exit(1);
});
