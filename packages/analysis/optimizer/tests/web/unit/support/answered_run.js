// packages/analysis/optimizer/tests/web/unit/support/answered_run.js

/**
 * ==============================================================================
 * MODULE: Answered Run
 * DESCRIPTION:
 * Starts a search on an Optimiser page opened with workers, then lets the test
 * answer for them with the messages optimizer_runner.js posts, so every score,
 * evaluation and layout the page is told is one the test chose.
 *
 * FEATURES & RATIONALE:
 * 1. Scores are given as marks, the scale the page shows: QWERTY's total reads
 *    100 on any text, so a mark is turned into the total the message carries.
 * 2. One page serves many runs, since opening it costs more than a run: a run
 *    still going fails before the next one starts.
 * ==============================================================================
 */

'use strict';

const { change, plain } = require('./optimizer_page.js');

const NO_CHANGE = Object.freeze({ share: 0, count: 0, units: [] });
// Longer than the pause between two measures, so a new start's are shown at once.
const PAUSE_MS = 1000;

/**
 * Starts a run and gives the page what answers it:
 * - page.start, the start layout, and page.reference, QWERTY's total;
 * - page.progress(mark, layout, moved), a new best layout and what it moves;
 * - page.report(mark, evaluations, worker, startMark), a progress without one;
 * - page.done(mark, {layout, moved, evaluations}), the first worker's result;
 * - page.fail(), an unexpected failure.
 * @param {object} page - openPage({workers: true})'s answer.
 * @param {object} [fields] - The values the run needs, by field id; the others stay.
 * @returns {Promise<object[]>} The workers of the run.
 */
async function startRun(page, fields = {}) {
	if (page.fail) page.fail();
	await page.clock.advance(PAUSE_MS);
	for (const [id, value] of Object.entries(fields))
		if (page.$(id).value !== value) change(page.$(id), value);
	const before = page.workers.length;
	page.$('lo-run').click();
	await page.clock.advance(0);
	const workers = page.workers.slice(before);
	const { request } = workers[0].sent[0];
	const { reference } = page.E.analyse(request.start, request.tables, request.analysis).score;
	const total = (mark) => reference * (2 - mark / 100);
	const send = (data, worker = 0) => workers[worker].onmessage({ data });
	const progress = (mark, evaluations, worker, startMark, found) =>
		send(
			{
				type: 'progress',
				progress: {
					restart: worker,
					iteration: 1,
					evaluations,
					best: total(mark),
					bestEngine: total(mark),
					startScore: total(startMark)
				},
				...found
			},
			worker
		);
	Object.assign(page, {
		start: request.start,
		reference,
		progress: (mark, layout, moved = NO_CHANGE) =>
			progress(mark, 10, 0, 100, { layout, change: moved }),
		report: (mark, evaluations, worker = 0, startMark = 100) =>
			progress(mark, evaluations, worker, startMark, { layout: null, change: null }),
		done: (mark, { layout = plain(request.start), moved = NO_CHANGE, evaluations = 20 } = {}) =>
			send({
				type: 'done',
				result: {
					method: page.O.DEFAULT_METHOD,
					score: total(mark),
					searchScore: total(mark),
					engineScore: total(mark),
					restart: 0,
					evaluations,
					layout,
					change: moved
				}
			}),
		fail: () => send({ type: 'error', code: '', message: 'the next run starts' })
	});
	return workers;
}

/** A layout with the characters of each pair of keys traded, under the id a run gives. */
function traded(layout, ...pairs) {
	const copy = { ...plain(layout), id: `${layout.id}_optimized`, name: 'Best' };
	for (const [a, b] of pairs) [copy.rows[a], copy.rows[b]] = [copy.rows[b], copy.rows[a]];
	return copy;
}

module.exports = { startRun, traded };
