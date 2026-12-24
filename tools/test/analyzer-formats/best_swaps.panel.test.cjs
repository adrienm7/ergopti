// tools/test/analyzer-formats/best_swaps.panel.test.cjs

/**
 * ==============================================================================
 * MODULE: Best Swaps Panel Tests
 * DESCRIPTION:
 * The « Best swaps » block of board/best_swaps.js as a user meets it: what it
 * shows and announces, the search in slices, stopping, staleness and « Apply ».
 *
 * FEATURES & RATIONALE:
 * 1. Timers and the clock are the test's own, so each slice is seen alone.
 * 2. A fake optimiser and engine with the real ones' shapes set every gain.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

/** createElement refuses a tag that is no name, as a browser's does. */
function strict(document) {
	const create = document.createElement;
	document.createElement = (tag) => {
		assert.match(tag, /^[a-z][a-z0-9]*$/, 'InvalidCharacterError');
		return create(tag);
	};
	return document;
}

/** A document whose <progress> and <data> reflect value and max, as a browser's do. */
function page() {
	const document = strict(createDocument());
	const create = document.createElement;
	document.createElement = (tag) => {
		const node = create(tag);
		if (tag === 'progress' || tag === 'data')
			for (const name of ['value', 'max'])
				Object.defineProperty(node, name, {
					get: () => node.getAttribute(name),
					set: (value) => node.setAttribute(name, value)
				});
		return node;
	};
	return document;
}

const say = (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key);
const word = (name, values) => say(`layout_analysis.${name}`, values);
const codeOf = (u) => `Key${u}`;

/**
 * A mounted block over one key per character. gainOf receives a move as
 * « a>b,b>a » (a now on b's key); each scoring costs `cost` ms of the clock.
 */
function setup({
	chars = ['a', 'b', 'c', 'd'],
	gainOf = () => -1,
	cost = 0,
	context,
	prefix,
	onFound = true
} = {}) {
	const document = page();
	const timers = [];
	const clock = { now: 1000, reads: 0 };
	const log = { problems: [], analyses: [], applied: [], found: [], asked: 0 };
	const units = chars.map((c) => ({ cells: [c, 'S'], kind: 'letter' }));
	const rows = () =>
		Object.fromEntries(units.map((unit, u) => [codeOf(u), [...unit.cells, null, null]]));
	const before = rows();
	const optimizer = {
		problem(engine, layout) {
			if (optimizer.refusal !== undefined) throw optimizer.refusal;
			log.problems.push({ engine, layout });
			const start = units.map((_, u) => u);
			return {
				units,
				slots: start.map((u) => ({ kind: 'key', code: codeOf(u) })),
				start,
				movable: start
			};
		},
		layoutOf: () => ({ rows: rows() }),
		incrementalObjective() {
			const objective = (layout) => {
				clock.now += cost;
				const moves = Object.keys(before)
					.filter((code) => layout.rows[code][0] !== before[code][0])
					.map((code) => `${layout.rows[code][0]}>${before[code][0]}`)
					.sort();
				return moves.length ? gainOf(moves.join(',')) : 0;
			};
			objective.accept = () => {};
			return objective;
		},
		allowed: () => true
	};
	const engine = {
		analyse(layout, tables, analysis) {
			log.analyses.push({ layout, tables, analysis });
			return { score: { reference: 2 } };
		},
		// A mark linear in the score, offset so that a gain is mark(g) - mark(0).
		markIndex: (total, reference) => 40 + total * reference
	};
	const window = {
		LAYOUT_ANALYSIS_INFO: { t: say, format: (value, digits) => value.toFixed(digits) },
		LAYOUT_OPTIMIZER: optimizer,
		LAYOUT_ANALYSIS: engine
	};
	const swaps = load('board/best_swaps.js', 'LAYOUT_ANALYSIS_SWAPS', {
		window,
		document,
		KEY_LEGEND: load('../_generated/key_legend.js', 'KEY_LEGEND', {}),
		setTimeout: (callback) => timers.push(callback),
		performance: {
			now() {
				// A search that never ends fails here rather than hang the run.
				if (++clock.reads > 10000) throw new Error('the search does not end');
				return clock.now;
			}
		}
	});
	const box = document.createElement('section');
	document.body.append(box);
	box.append('old content');
	const given = { layout: 'layout', tables: 'tables', analysis: 'analysis' };
	const options = {
		context: () => {
			log.asked += 1;
			return context === undefined ? given : context(log.asked);
		},
		onApply: (codes) => log.applied.push(codes)
	};
	if (prefix) options.prefix = prefix;
	if (onFound) options.onFound = (found) => log.found.push(found);
	const block = swaps.mount(box, options);
	const $ = (selector) => box.querySelector(selector);
	const view = {
		run: $('.la-swaps-run'),
		stop: $('.la-swaps-stop'),
		bar: $('progress'),
		status: $('.la-swaps-status'),
		list: box.querySelectorAll('ol')[0],
		cycles: box.querySelectorAll('ol')[1],
		titles: box.querySelectorAll('h4')
	};
	/** Runs the next timer. */
	const tick = async () => {
		assert.ok(timers.length > 0, 'a timer is pending');
		await timers.shift()();
	};
	const flush = async () => {
		for (let n = 0; timers.length > 0; n++) {
			assert.ok(n < 500, 'the search ends');
			await tick();
		}
	};
	return { document, box, block, view, log, timers, tick, flush, optimizer, window, given, $ };
}

/** Which of the run button, stop button and bar are shown. */
const controls = ({ view }) => [!view.run.hidden, !view.stop.hidden, !view.bar.hidden];
const IDLE = [true, false, false];
const BUSY = [false, true, true];

// Gains for a, b, c, d: two swaps and two cycles worth listing.
const GAINS = { 'a>b,b>a': 1, 'c>d,d>c': 2, 'a>b,b>c,c>a': 3, 'a>c,b>a,c>b': 0.5 };
const gainOf = (move) => GAINS[move] ?? -1;

module.exports = async () => {
	// =====================================
	// ======= 1/ The block as built =======
	// =====================================

	const fresh = setup();
	const { box, view } = fresh;
	assert.ok(box.classList.contains('la-swaps'));
	assert.equal(box.getAttribute('aria-labelledby'), 'la-swaps-title');
	assert.ok(!box.textContent.includes('old content'));
	const title = fresh.$('h3');
	assert.equal(title.id, 'la-swaps-title');
	assert.equal(title.className, 'la-swaps-title');
	assert.equal(title.textContent, word('swaps.title'));
	assert.equal(box.firstElementChild, title);
	assert.equal(fresh.$('p').textContent, word('swaps.note'));
	assert.equal(fresh.$('p').className, 'la-panel-note');
	assert.equal(view.run.textContent, word('swaps.run'));
	assert.equal(view.run.type, 'button');
	assert.equal(view.run.id, 'la-swaps-run');
	assert.equal(view.stop.textContent, word('swaps.stop'));
	assert.equal(view.stop.type, 'button');
	assert.equal(view.run.parentNode, view.stop.parentNode);
	assert.equal(view.run.parentNode.className, 'la-swaps-actions');
	assert.deepStrictEqual(controls(fresh), IDLE);
	assert.equal(view.bar.id, 'la-swaps-progress');
	assert.equal(view.bar.className, 'la-swaps-progress');
	assert.equal(view.bar.getAttribute('aria-label'), word('swaps.progress'));
	assert.equal(view.status.getAttribute('role'), 'status');
	assert.equal(view.status.className, 'la-panel-note la-swaps-status');
	assert.equal(view.status.textContent, '');
	assert.equal(view.list.id, 'la-swaps-list');
	assert.equal(view.list.className, 'la-swaps-list');
	assert.equal(view.cycles.id, 'la-cycles-list');
	assert.equal(view.cycles.className, 'la-swaps-list la-cycles-list');
	assert.deepStrictEqual(
		view.titles.map((h) => [h.textContent, h.className, h.hidden]),
		[
			[word('swaps.pairs_title'), 'la-swaps-subtitle', true],
			[word('swaps.cycles_title'), 'la-swaps-subtitle', true]
		]
	);
	// Each kind of move under its own heading.
	for (const [at, list] of [view.list, view.cycles].entries()) {
		assert.equal(list.parentNode.className, 'la-swaps-kind');
		assert.equal(list.parentNode.firstElementChild, view.titles[at]);
	}
	// label() writes the words again, in the language of the day.
	title.textContent = '';
	view.run.textContent = '';
	fresh.block.label();
	assert.equal(title.textContent, word('swaps.title'));
	assert.equal(view.run.textContent, word('swaps.run'));
	const named = setup({ prefix: 'ed' });
	assert.equal(named.view.run.id, 'ed-swaps-run');
	assert.equal(named.box.getAttribute('aria-labelledby'), 'ed-swaps-title');
	assert.equal(named.view.bar.id, 'ed-swaps-progress');
	assert.equal(named.view.list.id, 'ed-swaps-list');
	assert.equal(named.view.cycles.id, 'ed-cycles-list');

	// Nothing analysed: a click does nothing; nothing shown: nothing goes stale.
	const empty = setup({ context: () => null });
	empty.view.run.click();
	assert.deepStrictEqual(controls(empty), IDLE);
	assert.equal(empty.timers.length, 0);
	assert.equal(empty.view.status.textContent, '');
	empty.block.stale();
	assert.equal(empty.view.status.textContent, '');

	// ====================================
	// ======= 2/ A whole search ==========
	// ====================================

	// Each scoring costs 1 ms: a slice of 12 ms scores 12 moves, 4 at a time.
	const chars = ['a', 'b', 'c', 'd', 'e', 'f'];
	const long = setup({ chars, cost: 1 });
	long.view.run.click();
	assert.deepStrictEqual(controls(long), BUSY);
	assert.equal(long.view.status.textContent, word('swaps.preparing'));
	assert.equal(long.log.problems.length, 0, 'nothing is scored before the page painted');
	await long.tick();
	assert.deepStrictEqual(long.log.problems, [
		{ engine: long.window.LAYOUT_ANALYSIS, layout: 'layout' }
	]);
	assert.equal(long.view.status.textContent, word('swaps.searching', { total: 15 }));
	assert.equal(long.view.bar.max, '15');
	assert.equal(long.view.bar.value, '0');
	await long.tick();
	assert.equal(long.view.bar.value, '12');
	await long.tick();
	assert.equal(long.view.bar.value, '15');
	assert.equal(long.view.bar.max, String(15 + 40));
	assert.equal(long.view.status.textContent, word('swaps.searching_cycles', { total: 40 }));
	await long.tick();
	assert.equal(long.view.bar.value, String(15 + 12));
	assert.deepStrictEqual(controls(long), BUSY);
	await long.flush();
	assert.equal(long.view.bar.value, '55');
	assert.deepStrictEqual(controls(long), IDLE);
	// Nothing gains: said, no heading, nothing to go stale.
	const none = `${word('swaps.none', { total: 15 })} ${word('swaps.cycles_none', { total: 40 })}`;
	assert.equal(long.view.status.textContent, none);
	assert.deepStrictEqual(
		long.view.titles.map((h) => h.hidden),
		[true, true]
	);
	long.block.stale();
	assert.equal(long.view.status.textContent, none);
	// A new search starts from an indeterminate bar.
	long.view.run.click();
	assert.equal(long.view.bar.getAttribute('value'), null);

	// A layout with a single key: no move, and a bar that still has a length.
	const lone = setup({ chars: ['a'] });
	lone.view.run.click();
	await lone.tick();
	assert.equal(lone.view.bar.max, '1');
	await lone.tick();
	assert.equal(lone.view.bar.max, '1');
	await lone.flush();

	// ====================================
	// ======= 3/ The moves found =========
	// ====================================

	const found = setup({
		gainOf,
		context: () => Promise.resolve({ layout: 'L', tables: 'T', analysis: 'A' })
	});
	found.view.run.click();
	await found.flush();
	assert.deepStrictEqual(found.log.analyses, [
		{ layout: 'L', tables: 'T', analysis: 'A' },
		{ layout: 'L', tables: 'T', analysis: 'A' }
	]);
	assert.equal(
		found.view.status.textContent,
		`${word('swaps.found', { count: 2, total: 6 })} ${word('swaps.cycles_found', { count: 2, total: 8 })}`
	);
	assert.deepStrictEqual(
		found.view.titles.map((h) => h.hidden),
		[false, false]
	);
	// Gains in points of the mark (reference 2), best first.
	assert.deepStrictEqual(found.log.found, [
		{
			swaps: [
				{ keys: ['c', 'd'], gain: 4 },
				{ keys: ['a', 'b'], gain: 2 }
			],
			total: 6
		}
	]);
	const [swap, second] = found.view.list.children;
	assert.equal(found.view.list.children.length, 2);
	assert.equal(found.view.cycles.children.length, 2);
	assert.equal(swap.localName, 'li');
	assert.equal(swap.className, 'la-swap');
	const texts = (node) => node.children.map((c) => [c.localName, c.className, c.textContent]);
	const [keys, score, apply] = swap.children;
	assert.equal(swap.children.length, 3);
	assert.equal(keys.localName, 'p');
	assert.equal(keys.className, 'la-swap-keys');
	assert.equal(keys.getAttribute('aria-hidden'), 'true');
	assert.deepStrictEqual(texts(keys), [
		['kbd', 'la-ngram-chip', 'c'],
		['span', 'la-swap-arrow', '↔'],
		['kbd', 'la-ngram-chip', 'd']
	]);
	const verdict = word('details.verdict_better');
	assert.equal(score.localName, 'data');
	assert.equal(score.className, 'la-swap-gain');
	assert.equal(score.value, '4');
	assert.equal(score.title, verdict);
	assert.equal(score.textContent, `▲ +4.00 ${verdict}`);
	const [mark, spoken] = score.children;
	assert.equal(mark.className, 'la-panel-verdict');
	assert.equal(mark.getAttribute('aria-hidden'), 'true');
	assert.equal(spoken.className, 'la-sr-only');
	assert.equal(spoken.textContent, ` ${verdict}`);
	assert.equal(apply.localName, 'button');
	assert.equal(apply.className, 'la-swap-apply');
	assert.equal(apply.type, 'button');
	assert.equal(apply.textContent, word('swaps.apply'));
	assert.equal(apply.dataset.codes, 'Key2 Key3');
	assert.equal(
		apply.getAttribute('aria-label'),
		word('swaps.apply_named', { a: 'c', b: 'd', gain: '+4.00' })
	);
	assert.equal(second.children[2].dataset.codes, 'Key0 Key1');

	const cycle = found.view.cycles.children[0];
	assert.equal(cycle.className, 'la-swap la-cycle');
	const values = { a: 'a', b: 'b', c: 'c', gain: '+6.00' };
	assert.equal(cycle.children.length, 4);
	assert.equal(cycle.firstElementChild.className, 'la-sr-only');
	assert.equal(cycle.firstElementChild.textContent, word('swaps.cycle_text', values));
	assert.equal(cycle.children[1].getAttribute('aria-hidden'), 'true');
	assert.deepStrictEqual(texts(cycle.children[1]), [
		['kbd', 'la-ngram-chip', 'a'],
		['span', 'la-swap-arrow', '→'],
		['kbd', 'la-ngram-chip', 'b'],
		['span', 'la-swap-arrow', '→'],
		['kbd', 'la-ngram-chip', 'c'],
		['span', 'la-swap-arrow la-cycle-back', '↺']
	]);
	assert.equal(cycle.children[3].getAttribute('aria-label'), word('swaps.cycle_named', values));

	// « Apply » hands the keys over, a copy each time.
	apply.click();
	assert.deepStrictEqual(found.log.applied, [['Key2', 'Key3']]);
	found.log.applied[0].length = 0;
	apply.click();
	cycle.children[3].click();
	assert.deepStrictEqual(found.log.applied.slice(1), [
		['Key2', 'Key3'],
		['Key0', 'Key1', 'Key2']
	]);

	// Another analysis: the list goes and the page says why.
	found.block.stale();
	assert.equal(found.view.status.textContent, word('swaps.stale'));
	assert.equal(found.view.list.children.length, 0);
	assert.equal(found.view.cycles.children.length, 0);
	assert.deepStrictEqual(
		found.view.titles.map((h) => h.hidden),
		[true, true]
	);
	// A new search clears the old one's lists at once.
	found.view.run.click();
	await found.flush();
	found.view.run.click();
	assert.equal(found.view.list.children.length + found.view.cycles.children.length, 0);
	assert.deepStrictEqual(
		found.view.titles.map((h) => h.hidden),
		[true, true]
	);

	// Only swaps, or only cycles: each said and each able to go stale. A page
	// without onFound, and a key without a base character, read « ∅ ».
	for (const [only, expected, list] of [
		[
			'a>b,b>a',
			`${word('swaps.found', { count: 1, total: 3 })} ${word('swaps.cycles_none', { total: 2 })}`,
			0
		],
		[
			'a>b,b>c,c>a',
			`${word('swaps.none', { total: 3 })} ${word('swaps.cycles_found', { count: 1, total: 2 })}`,
			1
		]
	]) {
		const one = setup({
			chars: ['a', 'b', 'c'],
			gainOf: (move) => (move === only ? 1 : -1),
			onFound: false,
			prefix: 'ed'
		});
		one.view.run.click();
		await one.flush();
		assert.equal(one.view.status.textContent, expected);
		assert.deepStrictEqual(
			one.view.titles.map((h) => h.hidden),
			[list !== 0, list !== 1]
		);
		assert.ok(one.box.querySelector('.ed-sr-only'));
		one.block.stale();
		assert.equal(one.view.status.textContent, word('swaps.stale'));
		assert.equal(one.view.list.children.length + one.view.cycles.children.length, 0);
	}
	const blank = setup({ chars: [null, 'b'], gainOf: () => 1 });
	blank.view.run.click();
	await blank.flush();
	assert.equal(blank.view.list.querySelector('kbd').textContent, '∅');

	// ======================================
	// ======= 4/ Stop and staleness ========
	// ======================================

	// Stop mid-search: said, focus back on the search button, nothing more runs.
	for (const slices of [2, 3]) {
		const stopped = setup({ chars, cost: 1, gainOf: () => 1 });
		stopped.view.run.click();
		for (let n = 0; n < slices; n++) await stopped.tick();
		const value = stopped.view.bar.value;
		stopped.view.stop.click();
		assert.equal(stopped.view.status.textContent, word('swaps.stopped'));
		assert.deepStrictEqual(controls(stopped), IDLE);
		assert.equal(stopped.document.activeElement, stopped.view.run);
		await stopped.flush();
		assert.equal(stopped.view.bar.value, value);
		assert.equal(stopped.view.status.textContent, word('swaps.stopped'));
		assert.equal(stopped.view.list.children.length, 0);
	}

	// A search under way goes stale even with nothing listed yet.
	const running = setup({ gainOf });
	running.view.run.click();
	running.block.stale();
	assert.equal(running.view.status.textContent, word('swaps.stale'));
	assert.deepStrictEqual(controls(running), IDLE);
	await running.flush();
	assert.equal(running.log.problems.length, 0);

	// A search given up (stopped or stale) never comes back under the next one.
	for (const giveUp of [(s) => s.view.stop.click(), (s) => s.block.stale()]) {
		const again = setup({ gainOf });
		again.view.run.click();
		giveUp(again);
		again.view.run.click();
		await again.flush();
		assert.equal(again.log.problems.length, 1);
		assert.equal(again.log.found.length, 1);
	}

	// Stopped before the first paint: the context is not waited for at all.
	const lazy = setup({
		context: () => ({ then: (resolve, reject) => reject(new Error('gone')) })
	});
	lazy.view.run.click();
	lazy.view.stop.click();
	await lazy.flush();
	assert.equal(lazy.view.status.textContent, word('swaps.stopped'));

	// Stopped while the context loads: nothing is prepared.
	let give;
	const loading = setup({ context: () => new Promise((resolve) => (give = resolve)) });
	loading.view.run.click();
	const pending = loading.tick();
	loading.view.stop.click();
	give(loading.given);
	await pending;
	assert.equal(loading.log.problems.length, 0);
	assert.equal(loading.view.status.textContent, word('swaps.stopped'));
	assert.equal(loading.timers.length, 0);

	// A given-up search whose context then fails says nothing over the next one.
	const rejects = [];
	const late = setup({ context: () => new Promise((_, reject) => rejects.push(reject)) });
	late.view.run.click();
	const first = late.tick();
	late.view.stop.click();
	late.view.run.click();
	rejects[0](new Error('gone'));
	await first;
	assert.equal(late.view.status.textContent, word('swaps.preparing'));
	assert.equal(late.view.stop.hidden, false);

	// ===============================
	// ======= 5/ Failures ===========
	// ===============================

	for (const [refusal, reason] of [
		[{ code: 'too_small' }, 'too_small'],
		[new Error('broken'), 'error'],
		[null, 'error']
	]) {
		const failing = setup();
		failing.optimizer.refusal = refusal;
		failing.view.run.click();
		await failing.flush();
		assert.equal(failing.view.status.textContent, word('swaps.failed', { reason }));
		assert.deepStrictEqual(controls(failing), IDLE);
	}
};
