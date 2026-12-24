// packages/analysis/optimizer/tests/web/unit/page_result_boards.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Result Boards Tests
 * DESCRIPTION:
 * Holds the two boards of the result view, the start's and the best layout's,
 * with the keys that changed, and the table that says the same in words. The
 * test answers for the worker, so the best layout is the one it chose.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, plain, said } = require('../support/optimizer_page.js');

const NO_CHANGE = { share: 0, count: 0, units: [] };

// ============================
// ======= 1/ A run ===========
// ============================

const page = openPage({ workers: true, threads: 2, library: ['azerty', 'qwerty'] });

/** Picks a value in a field that does not hold it yet. */
function choose(id, value) {
	if (page.$(id).value !== value) change(page.$(id), value);
}

/** Starts a one-worker run, whose messages the test sends; one still going fails first. */
async function startRun({ start = 'qwerty', keyboard = 'iso' } = {}) {
	if (page.fail) page.fail();
	choose('lo-start', start);
	choose('lo-keyboard', keyboard);
	page.$('lo-run').click();
	await page.clock.advance(0);
	const worker = page.workers.at(-1);
	const { request } = worker.sent[0];
	page.start = request.start;
	const { reference } = page.E.analyse(request.start, request.tables, request.analysis).score;
	/** The engine's total that reads as a mark, QWERTY's total reading 100. */
	const total = (mark) => reference * (2 - mark / 100);
	const send = (data) => worker.onmessage({ data });
	page.fail = () => send({ type: 'error', code: '', message: 'the next test starts' });
	page.progress = (mark, layout, moved = NO_CHANGE) =>
		send({
			type: 'progress',
			progress: {
				restart: 0,
				iteration: 1,
				evaluations: 10,
				best: total(mark),
				bestEngine: total(mark),
				startScore: total(100)
			},
			layout,
			change: moved
		});
	return page;
}

/** A copy of a layout with other rows, under the name a run gives its result. */
const withRows = (layout, rows, id = `${layout.id}_optimized`) => ({
	...plain(layout),
	id,
	name: 'Best',
	rows: { ...plain(layout.rows), ...plain(rows) }
});

/** The start with the characters of Q and W traded. */
const tradedQW = ({ start }) => withRows(start, { KeyQ: start.rows.KeyW, KeyW: start.rows.KeyQ });

// ============================
// ======= 2/ The boards ======
// ============================

/** The keys a board outlines as changed. */
const outlined = (page, id) =>
	page
		.$(id)
		.querySelectorAll('.lo-changed')
		.map((key) => key.dataset.code);
/** What a drawn key is named. */
const keyName = (page, id, code) =>
	page.$(id).querySelector(`[data-code="${code}"] [role="button"]`).getAttribute('aria-label');
const place = (row, column) => said('layout_analysis.heat.position', { row, column });

test('before a run the result view opens without boards', () => {
	page.$('lo-step-result').click();
	assert.equal(page.$('lo-view_result').hidden, false);
	assert.equal(page.$('lo-start-board').children.length, 0);
	assert.equal(page.$('lo-result-board').children.length, 0);
});

test('both boards outline the keys that changed, and their number is said', async () => {
	await startRun();
	const said0 = said('layout_optimizer.result.changed', { count: '0' });
	assert.equal(page.$('lo-changed').textContent, said0);
	assert.deepEqual(outlined(page, 'lo-start-board'), []);
	page.progress(110, tradedQW(page));
	assert.deepEqual(outlined(page, 'lo-start-board'), ['KeyQ', 'KeyW']);
	assert.deepEqual(outlined(page, 'lo-result-board'), ['KeyQ', 'KeyW']);
	assert.equal(keyName(page, 'lo-start-board', 'KeyQ'), `q, ${place(2, 1)}`);
	assert.equal(keyName(page, 'lo-result-board', 'KeyQ'), `w, ${place(2, 1)}`);
	assert.equal(
		page.$('lo-changed').textContent,
		said('layout_optimizer.result.changed', { count: '2' })
	);
});

/** The table's rows: [key, where, on the start, on the best, changed]. */
const tableRows = ({ $ }) =>
	$('lo-board-rows').children.map((row) => {
		const [where, start, best, mark] = row.children;
		assert.equal(`${where.localName} ${where.scope}`, 'th row');
		assert.deepEqual(
			[start, best, mark].map((cell) => `${cell.localName} ${cell.className}`),
			['td lo-board-char', 'td lo-board-char', 'td lo-board-mark']
		);
		const glyph = mark.firstChild;
		assert.equal(glyph.className, 'lo-board-mark-glyph');
		assert.equal(glyph.getAttribute('aria-hidden'), 'true');
		const moved = row.classList.contains('lo-board-row-changed');
		assert.equal(row.className, moved ? 'lo-board-row-changed' : '');
		assert.equal(
			mark.textContent,
			moved
				? `⇄ ${said('layout_optimizer.result.table_yes')}`
				: `· ${said('layout_optimizer.result.table_no')}`
		);
		return [row.dataset.code, where.textContent, start.textContent, best.textContent, moved];
	});

test('the table gives every key in reading order, with what it types on both', async () => {
	await startRun({ keyboard: 'ansi' });
	page.progress(110, tradedQW(page));
	const rows = tableRows(page);
	const typed = [
		['`', ...'1234567890-='],
		[...'qwertyuiop[]\\'],
		[..."asdfghjkl;'"],
		[...'zxcvbnm,./'],
		[said('key_name.space')]
	];
	assert.deepEqual(
		rows.map(([, where, start]) => [where, start]),
		typed.flatMap((keys, r) => keys.map((key, c) => [place(r + 1, c + 1), key]))
	);
	assert.deepEqual(
		rows.filter(([, , start, best, moved]) => moved || start !== best),
		[
			['KeyQ', place(2, 1), 'q', 'w', true],
			['KeyW', place(2, 2), 'w', 'q', true]
		]
	);
});

test('a dead key and a key that types nothing are said in words in the table', async () => {
	await startRun({ start: 'azerty' });
	const best = withRows(page.start, { KeyP: page.start.rows.BracketLeft });
	delete best.rows.KeyO;
	page.progress(110, best);
	const of = (code) => tableRows(page).find((row) => row[0] === code);
	const dead = said('layout_editor.board.dead_key', { name: '^' });
	assert.deepEqual(of('KeyP'), ['KeyP', place(2, 10), 'p', dead, true]);
	assert.deepEqual(of('KeyO'), ['KeyO', place(2, 9), 'o', '', true]);
	assert.deepEqual(of('BracketLeft'), ['BracketLeft', place(2, 11), dead, dead, false]);
});

test('the space bar never counts as a changed key', async () => {
	await startRun({ start: 'azerty' });
	page.progress(110, withRows(page.start, { Space: page.start.rows.BracketLeft }));
	assert.equal(
		page.$('lo-changed').textContent,
		said('layout_optimizer.result.changed', { count: '0' })
	);
	assert.deepEqual(outlined(page, 'lo-result-board'), []);
	const space = tableRows(page).at(-1);
	assert.deepEqual(space, [
		'Space',
		place(5, 1),
		said('key_name.space'),
		said('key_name.space'),
		false
	]);
});
