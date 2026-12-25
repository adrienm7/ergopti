// tools/test/analyzer-comparer/state-defaults.test.cjs

/**
 * ==============================================================================
 * MODULE: A First Visit to the Comparer
 * DESCRIPTION:
 * With nothing saved or nothing readable: the example metrics, the Pareto
 * values and the layouts ticked for each keyboard.
 * ==============================================================================
 */

'use strict';

require('./state-fast-ids.cjs');
const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');
const { ticked, boxOf, resave, nameOf, IDLE, twins } = require('./state-helpers.cjs');

/** Nothing saved, or nothing readable: the examples, the registry’s choices. */
async function savedAbsent() {
	// A first visit on a link naming one layout, so only that one would be scored.
	const p = await mount({
		saved: null,
		search: '?layouts=qwerty',
		before: (page) => {
			page.localStorage.full = true;
		}
	});
	assert.deepEqual(ticked(p), [nameOf('qwerty')]);
	p.localStorage.full = false;
	await resave(p);
	const now = p.saved();
	assert.deepEqual(
		now.userMetrics.map((m) => [m.id, m.name, m.example, m.window]),
		[
			['m1', '', 'pinky_sfb', 'bigram'],
			['m2', '', 'pinky_redirect', 'trigram'],
			['m3', '', 'top_row_sfs', 'skipgram']
		]
	);
	assert.deepEqual(
		now.userMetrics.map((m) => m.query),
		[
			'same_finger & !same_key & finger1 = 4',
			'redirect & (finger1 = 4 | finger2 = 4 | finger3 = 4)',
			'same_finger & !same_key & (row1 = -1 | row2 = -1)'
		]
	);
	assert.equal(now.corpus, 'sample', 'a host’s first corpus');
	assert.equal(now.keyboard, 'iso');
	assert.ok(!now.selectionChosen, 'a link’s layouts are not the visitor’s choice');
	assert.equal('selected' in now, false);
	assert.deepEqual(now.pareto, { x: 'sfb', y: 'lsb', frontOnly: false });
	assert.deepEqual(now.table.columns.length, 15);
	assert.equal(now.tab, 'overview');

	const blocked = await mount({
		saved: null,
		search: '?layouts=qwerty',
		before: (page) => {
			page.localStorage.closed = true;
		}
	});
	assert.match(
		blocked.text('la-status'),
		/^1\s+layouts\s+compared/,
		'a browser that refuses storage still compares'
	);
}

/** An unknown first Pareto value, a second one equal to the first. */
async function paretoRepaired() {
	for (const [pareto, expected] of [
		[
			{ x: 'repeat_none', y: 'sfb' },
			{ x: 'sfb', y: 'lsb' }
		],
		[
			{ x: 'mark', y: 'nothing' },
			{ x: 'mark', y: 'lsb' }
		]
	]) {
		const p = await mount({ saved: { ...IDLE, pareto } });
		await resave(p);
		assert.deepEqual(p.saved().pareto, { ...expected, frontOnly: false });
	}
}

async function defaultTicks() {
	const p = await mount({ saved: { corpus: 'custom', selectionChosen: false } });
	const E = read('LAYOUT_ANALYSIS');
	const all = E.libraryLayouts();
	const [iso, ansi] = twins().map((layout) => layout.name);
	const bare = all.filter((l) => l.geometry === '').length;
	const check = (keyboard, isoTicked, ansiTicked) => {
		assert.equal(boxOf(p, iso).checked, isoTicked, `${keyboard}: ${iso}`);
		assert.equal(boxOf(p, ansi).checked, ansiTicked, `${keyboard}: ${ansi}`);
	};
	check('iso', true, false);
	const isoCount = ticked(p).length;
	assert.ok(isoCount > bare && isoCount < all.length, 'the other board’s twins stay unticked');
	for (const [keyboard, isoTicked] of [
		['ansi', false],
		['jis', true],
		['abnt', true],
		['corne', true],
		// An ortholinear board has a geometry of its own, which no layout is made for.
		['ortho', true],
		['iso_angle', true]
	]) {
		await p.choose('la-keyboard', keyboard);
		check(keyboard, isoTicked, !isoTicked);
	}
	// Ticking one makes the selection the visitor's: the keyboard no longer moves it.
	const box = boxOf(p, nameOf('qwerty'));
	await p.press(box);
	await p.choose('la-keyboard', 'ansi');
	check('ansi after a tick', true, false);
	assert.equal(p.saved().selectionChosen, true);

	const chosen = await mount({
		saved: { corpus: 'custom', selectionChosen: true, selected: 'qwerty', keyboard: 'ansi' }
	});
	assert.equal(boxOf(chosen, ansi).checked, true, 'no saved list: the defaults');
	assert.equal(boxOf(chosen, iso).checked, false);
}

async function main() {
	await savedAbsent();
	await paretoRepaired();
	await defaultTicks();
	console.log('[OK] the Comparer’s first visit');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
