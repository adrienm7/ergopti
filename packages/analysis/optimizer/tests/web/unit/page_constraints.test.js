// packages/analysis/optimizer/tests/web/unit/page_constraints.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Constraints Tests
 * DESCRIPTION:
 * Holds what the reader asks of a search to what the search is given: the
 * whole `options` and `analysis` of the start
 * request a worker receives, from the switches, the fixed keys, the held
 * letters, the limit of changes, the keyboard and the Comparer's settings.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, plain } = require('../support/optimizer_page.js');

const SAVED = 'ergopti.layout_optimizer.v1';
const COMPARER_SETTINGS = 'ergopti.layout_analysis.v1';
const KEYBOARD_FORMAT = 'ergopti.studio.keyboard_format.v1';
const LAYOUTS = ['azerty', 'qwerty'];
// One worker: the page starts one fewer than the threads.
const THREADS = 2;

/** What a search is given when the reader asked for nothing. */
const NOTHING_ASKED = Object.freeze({
	pinnedCodes: [],
	qwertyPins: [],
	qwertyShortcuts: [],
	zones: {},
	moveDigits: false,
	digitsOutsideNumberRow: false,
	lettersOnNumberRow: false,
	movePunctuation: false,
	moveSymbols: false,
	altgr: false,
	deadKeyLayer: false,
	maxChanges: null,
	thumbKeys: null
});

/** Starts a search (again after one that failed) and gives the request its worker got. */
async function search(page) {
	const before = page.workers.length;
	page.$(page.$('lo-run').hidden ? 'lo-retry' : 'lo-run').click();
	await page.clock.advance(1);
	assert.equal(page.workers.length, before + 1, page.$('lo-status').textContent);
	const worker = page.workers.at(-1);
	const [{ type, request }] = worker.sent;
	assert.equal(type, 'start');
	// The search fails there, so the page offers another one.
	worker.onmessage({ data: { type: 'error', code: 'failed', message: 'enough' } });
	return request;
}

const asked = openPage({
	library: LAYOUTS,
	workers: true,
	threads: THREADS,
	local: { [KEYBOARD_FORMAT]: 'typewriter' }
});

test('a search nothing was asked of has every constraint off and the usual score settings', async () => {
	const request = await search(asked);
	assert.deepEqual(request.options, NOTHING_ASKED);
	const { E } = asked;
	assert.deepEqual(
		request.analysis,
		plain({
			weights: E.defaultWeights(),
			floors: E.defaultFloors(),
			grades: E.defaultGrades(),
			idealLoad: E.defaultIdealLoad(),
			shortcuts: E.defaultShortcuts(),
			formWeights: E.defaultFormFactorWeights(),
			keyboard: 'iso',
			// The Studio's saved format is none the engine knows: its default one.
			format: 'tkl'
		})
	);
});

test('the limit of changes is a whole number the page can hold, or its default', async () => {
	const limit = asked.$('lo-change-max');
	change(asked.$('lo-change-limit'), true);
	for (const [typed, given, shown] of [
		['0', 0, '0'],
		['200', 200, '200'],
		['7.9', 7, '7.9'],
		['201', 6, '6'],
		['-1', 6, '6']
	]) {
		change(limit, typed);
		const { options } = await search(asked);
		assert.deepEqual(options, { ...NOTHING_ASKED, maxChanges: given }, typed);
		assert.equal(limit.value, shown, typed);
	}
	change(asked.$('lo-change-limit'), false);
	assert.equal((await search(asked)).options.maxChanges, null);
});

test('the thumb keys are the chosen keyboard\u2019s, when it has some', async () => {
	const thumbs = asked.$('lo-switch-thumbKeys');
	change(asked.$('lo-keyboard'), 'corne');
	assert.equal((await search(asked)).options.thumbKeys, null);
	change(thumbs, true);
	const { options, analysis } = await search(asked);
	assert.deepEqual(options, { ...NOTHING_ASKED, thumbKeys: 'corne' });
	assert.equal(analysis.keyboard, 'corne');
	change(asked.$('lo-keyboard'), 'iso');
	assert.equal(thumbs.checked, true);
	assert.deepEqual((await search(asked)).options, NOTHING_ASKED);
});

test('fixed keys, held letters and zones of the last visit reach the search in order', async () => {
	const kept = openPage({
		library: LAYOUTS,
		workers: true,
		threads: THREADS,
		local: {
			[KEYBOARD_FORMAT]: '60',
			[COMPARER_SETTINGS]: JSON.stringify({ weights: { sfb: 9 } }),
			[SAVED]: JSON.stringify({
				pinnedCodes: ['KeyT', 'KeyB', 'KeyG'],
				qwertyPins: ['x', 'c'],
				zones: { r: ['KeyJ', 'KeyF'], e: ['KeyK', 'KeyD'], i: ['KeyL'] },
				switches: { moveDigits: true, moveSymbols: true, altgr: true }
			})
		}
	});
	const expected = {
		...NOTHING_ASKED,
		pinnedCodes: ['KeyB', 'KeyG', 'KeyT'],
		zones: { e: ['KeyD', 'KeyK'], i: ['KeyL'], r: ['KeyF', 'KeyJ'] },
		moveDigits: true,
		moveSymbols: true,
		altgr: true
	};
	const held = await search(kept);
	assert.deepEqual(held.options, { ...expected, qwertyPins: ['c', 'x'] });
	assert.deepEqual(Object.keys(held.options.zones), ['e', 'i', 'r']);
	assert.equal(held.analysis.format, '60');
	assert.deepEqual(held.analysis.weights, plain({ ...kept.E.defaultWeights(), sfb: 9 }));

	// Only the shortcuts of those letters: the letters move.
	change(kept.$('lo-shortcut-mode-shortcut'), true);
	assert.deepEqual((await search(kept)).options, { ...expected, qwertyShortcuts: ['c', 'x'] });
});
