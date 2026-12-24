// tools/test/test-lab-page-turns.cjs

/**
 * ==============================================================================
 * TEST: Lab Page Turns
 * DESCRIPTION:
 * The Lab's long computations run on the page's thread in short slices
 * (_shared/ui/page_turn.js), and the editor's analysis panel ranks the
 * layout library through them.
 *
 * ROOT CAUSE:
 * The panel scored the whole library (819 layouts) in one task when the editor
 * opened: 3 s without an answer on a laptop, 13 s on a phone (2026-12-22).
 *
 * WHAT IT PROVES, on a fake clock where each item has a known cost:
 * 1. a slice ends at its time budget, whatever an item costs, and the page
 *    gets a turn between two slices;
 * 2. work no longer wanted stops at the next turn and can go on later from
 *    where it was, each item done once and in order;
 * 3. the panel ranks in slices, never with a loop of its own, and scores the
 *    other analysers the same way, one at a time;
 * 4. the « Other analysers » tab scores one analyser and fingering at a time,
 *    into what a whole layout scored at once gives.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const PAGE_DIR = shared('ui', 'layout_analysis');

/** Loads page_turn.js on a clock the work itself advances. */
function load() {
	const clock = { now: 0 };
	const sandbox = { performance: { now: () => clock.now }, MessageChannel, Promise };
	vm.createContext(sandbox);
	vm.runInContext(fs.readFileSync(shared('ui', 'page_turn.js'), 'utf8'), sandbox);
	return { clock, turn: vm.runInContext('ERGOPTI_PAGE_TURN', sandbox) };
}

/** Runs count items of a cost in ms; the slices hold the items done in each. */
async function slices(count, cost) {
	const { clock, turn } = load();
	const seen = [[]];
	const finished = await turn.inSlices(
		count,
		(i) => {
			clock.now += cost;
			seen[seen.length - 1].push(i);
		},
		{
			wanted() {
				seen.push([]);
				return true;
			}
		}
	);
	assert.equal(finished, true);
	assert.deepEqual(
		seen.flat(),
		Array.from({ length: count }, (_, i) => i),
		'each item once, in order'
	);
	return { seen, budget: turn.SLICE_MS };
}

/** 1/ A slice ends at its budget, whatever its items cost. */
async function boundedSlices() {
	for (const cost of [1, 5, 24, 120]) {
		const { seen, budget } = await slices(60, cost);
		assert.ok(budget < 50, 'a slice stays under the 50 ms of a long task');
		for (const slice of seen)
			assert.ok(
				(slice.length - 1) * cost < budget,
				`a slice of ${slice.length} items of ${cost} ms starts one after its ${budget} ms`
			);
		if (cost >= budget) assert.equal(seen.length, 60, 'a turn after each expensive item');
	}
}

/** 2/ Work stops when it is no longer wanted, and goes on later. */
async function resumableWork() {
	const { clock, turn } = load();
	const done = [];
	const work = (i) => {
		clock.now += turn.SLICE_MS;
		done.push(i);
	};
	assert.equal(await turn.inSlices(10, work, { wanted: () => done.length < 4 }), false);
	assert.deepEqual(done, [0, 1, 2, 3], 'work no longer wanted stops at the next turn');
	assert.equal(await turn.inSlices(10, work, { from: done.length, wanted: () => true }), true);
	assert.deepEqual(done, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], 'it goes on from where it was');
	assert.equal(await turn.inSlices(0, work, { wanted: () => true }), true, 'nothing to do');
	assert.equal(done.length, 10);
	const failing = turn.inSlices(
		3,
		() => {
			throw new Error('refused');
		},
		{ wanted: () => true }
	);
	await assert.rejects(failing, /refused/, 'an item that fails ends the run with its error');
	// The error is one of the script's own realm.
	await assert.rejects(turn.inSlices(3, work, {}), { name: 'TypeError' });
	await assert.rejects(turn.inSlices(-1, work, { wanted: () => true }), { name: 'TypeError' });
}

/** 3/ The editor's panel ranks and scores in slices. */
function panelSlices() {
	const panel = fs.readFileSync(path.join(PAGE_DIR, 'analysis_panel.js'), 'utf8');
	const ranking = panel.match(/function scoreRanking\([^)]*\) \{[\s\S]*?\n\t\t\}/);
	assert.ok(ranking, 'analysis_panel.js lost scoreRanking');
	assert.match(ranking[0], /return TURN\.inSlices\(/, 'the panel ranks in slices');
	assert.equal(
		(panel.match(/RANKING\.scoreOf\(/g) || []).length,
		1,
		'the ranked layouts are scored in one place'
	);
	const analysers = panel.match(/function drawAnalysers\([^)]*\) \{[\s\S]*?\n\t\t\}/);
	assert.ok(analysers, 'analysis_panel.js lost drawAnalysers');
	assert.match(analysers[0], /TURN\.inSlices\(\s*scores\.length,/, 'one analyser per item');
	assert.equal(
		(panel.match(/SCORES\.score\(/g) || []).length,
		1,
		'the other analysers are scored in one place'
	);
}

/** 4/ The other analysers' tab scores one analyser at a time, with the same scores. */
function analyserTab() {
	const tab = fs.readFileSync(path.join(PAGE_DIR, 'comparer/analyser_tab.js'), 'utf8');
	assert.ok(!tab.includes('scoreAll('), 'the tab never scores a whole layout in one go');
	const page = {};
	page.window = page;
	vm.createContext(page);
	for (const file of ['_generated/analysis_data.js', 'analysis_engine.js', 'analyser_scores.js'])
		vm.runInContext(fs.readFileSync(path.join(PAGE_DIR, file), 'utf8'), page);
	const same = vm.runInContext(
		`(() => {
			const S = LAYOUT_ANALYSER_SCORES;
			const E = LAYOUT_ANALYSIS;
			const table = E.prepareNgrams(E.ngramsFromText('the quick brown fox jumps over the lazy dog'));
			const [layout] = E.libraryLayouts();
			const parts = {};
			for (const { id } of S.analysers()) {
				parts[id] = {};
				for (const fingering of ['official', 'custom'])
					parts[id][fingering] = S.score(id, layout, table, { keyboard: 'iso', fingering });
			}
			const whole = JSON.stringify(S.scoreAll(layout, table, { keyboard: 'iso' }));
			return JSON.stringify(parts) === whole;
		})()`,
		page
	);
	assert.ok(same, 'the analysers scored one by one give the scores of a whole layout');
}

async function main() {
	await boundedSlices();
	await resumableWork();
	panelSlices();
	analyserTab();
	console.log('test-lab-page-turns: slices bounded by time, resumable, used by the panel.');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
