// apps/ergotype/tests/web/unit/page-results.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Results Tests
 * DESCRIPTION:
 * What the visitor reads of a session: the live measures and their clock, the
 * result and its table of errors, the numbers that count up and the confetti
 * of a text typed without error, drawn frame by frame.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { openPage, plain, say } = require('./page-fixture.cjs');

const COUNT_UP_MS = 600;
const CONFETTI_MS = 1600;
const CONFETTI_PIECES = 120;

/** A 2D context that writes down what is drawn on it, with its colour and opacity. */
function recordedContext() {
	const calls = [];
	const context = { calls, globalAlpha: 1, fillStyle: '' };
	for (const name of [
		'setTransform',
		'clearRect',
		'save',
		'translate',
		'rotate',
		'fillRect',
		'restore'
	])
		context[name] = (...args) =>
			calls.push({ name, args, alpha: context.globalAlpha, colour: context.fillStyle });
	return context;
}

/** The calls of one name. */
const callsTo = (context, name) => context.calls.filter((call) => call.name === name);

/** Compares numbers up to the rounding of their sums. */
function close(actual, expected, what) {
	assert.equal(actual.length, expected.length, what);
	actual.forEach((value, index) =>
		assert.ok(Math.abs(value - expected[index]) < 1e-9, `${what}: ${actual} is not ${expected}`)
	);
}

/**
 * Opens a page that can draw confetti, its text one key from its end.
 * @param {object} [options] - As openPage; context: the canvas's, null for none; ratio;
 *   colours: the theme's.
 */
async function openFestive(options = {}) {
	const context = options.context === undefined ? recordedContext() : options.context;
	const page = await openPage({
		text: 'ab',
		calm: false,
		...options,
		before(window, { root }) {
			window.devicePixelRatio = options.ratio;
			window.getComputedStyle = (node) => ({
				getPropertyValue: (name) => (node === root && (options.colours ?? {})[name]) || ''
			});
		}
	});
	const canvas = page.root.querySelector('.tr-confetti');
	canvas.getContext = (kind) => (kind === '2d' ? context : null);
	page.press('KeyA');
	return { page, canvas, context };
}

// ============================
// ======= 1/ Measures ========
// ============================

test('the measures are a list of terms and values', async () => {
	const page = await openPage({ text: 'ab.' });
	const items = page.$('tr-stats').children;
	assert.deepEqual(
		items.map((item) => [
			item.tagName,
			item.className,
			...item.children.map((node) => `${node.tagName} ${node.textContent}`)
		]),
		[
			['wpm', '0'],
			['raw', '0'],
			['accuracy', '100 %'],
			['errors', '0'],
			['time', '0.0 s']
		].map(([id, value]) => ['DIV', 'tr-stat', `DT ${say(`.stat.${id}`)}`, `DD ${value}`])
	);
});

test('the measures follow each key, and the clock between two keys', async () => {
	const page = await openPage({ text: 'abes.' });
	assert.equal(page.clock.intervals(), 0, 'no clock before the first key');
	page.press('KeyA');
	page.clock.advance(1000);
	page.press('KeyJ', 'KeyQ');
	// 2 right of 3 in one second: 2 / 5 words and 3 / 5 words.
	assert.deepEqual(page.stats(), ['24', '36', '67 %', '1', '1.0 s']);
	assert.equal(page.clock.intervals(), 1);
	page.clock.advance(499);
	assert.equal(page.stats()[4], '1.0 s');
	page.clock.advance(1);
	assert.deepEqual(page.stats(), ['16', '24', '67 %', '1', '1.5 s']);
	page.clock.advance(560);
	assert.equal(page.stats()[4], '2.0 s');
	page.down('Escape');
	assert.equal(page.clock.intervals(), 0, 'a text started again stops the clock');
	assert.deepEqual(page.stats(), ['0', '0', '100 %', '0', '0.0 s']);
	page.press('KeyA');
	assert.equal(page.clock.intervals(), 1);
	page.click('tr-new');
	assert.equal(page.clock.intervals(), 0);
});

// ============================
// ======= 2/ Result ==========
// ============================

test('a text typed without error says its result and praises it', async () => {
	const page = await openPage({ text: 'abesa' });
	page.press('KeyA', 'KeyQ', 'KeyD', 'KeyS');
	page.clock.advance(1600);
	page.press('KeyA');
	assert.equal(page.clock.intervals(), 0, 'nothing ticks once the text is over');
	assert.deepEqual(page.stats(), ['38', '38', '100 %', '0', '1.6 s']);
	assert.deepEqual(page.progress(), ['abesa', '', '', '']);
	assert.equal(page.text('tr-next'), say('.finished'));
	const results = page.$('tr-results');
	assert.equal(results.getAttribute('aria-labelledby'), 'tr-results-title');
	assert.deepEqual(
		results.children.map((node) => [node.tagName, node.id, node.className, node.textContent]),
		[
			['H3', 'tr-results-title', '', say('.results_title')],
			['P', '', 'tr-summary', say('.result', { wpm: 38, raw: 38, accuracy: 100, time: 2 })],
			['P', '', 'tr-perfect', say('.result_perfect')]
		]
	);
	assert.equal(page.clock.pendingFrames(), 1, 'the board only: nothing else moves');
	assert.equal(page.root.querySelector('.tr-confetti').hidden, true);
});

test('the errors are counted in a table by expected character', async () => {
	const page = await openPage({ text: 'a b' });
	page.press('KeyA', 'KeyJ', 'KeyJ', 'Space', 'KeyJ');
	page.clock.advance(2000);
	page.press('KeyQ');
	assert.deepEqual(page.stats(), ['18', '36', '50 %', '3', '2.0 s']);
	const [title, summary, table, ...more] = page.$('tr-results').children;
	assert.equal(title.tagName, 'H3');
	assert.equal(summary.textContent, say('.result', { wpm: 18, raw: 36, accuracy: 50, time: 2 }));
	assert.equal(more.length, 0);
	assert.equal(table.tagName, 'TABLE');
	assert.equal(table.className, 'tr-errors');
	assert.deepEqual(
		table.children.map((row) =>
			row.children.length
				? [row.tagName, ...row.children.map((cell) => `${cell.tagName} ${cell.textContent}`)]
				: [row.tagName, row.textContent]
		),
		[
			['CAPTION', say('.errors_caption')],
			['TR', `TH ${say('.errors_char')}`, `TH ${say('.errors_count')}`],
			['TR', `TD ${say('.space')}`, 'TD 2'],
			['TR', 'TD b', 'TD 1']
		]
	);
	assert.deepEqual(
		table.querySelectorAll('th').map((cell) => cell.scope),
		['col', 'col']
	);
});

// ============================
// ======= 3/ Counting up =====
// ============================

test('the numbers of the result count up to it, slower at the end', async () => {
	const page = await openPage({ text: 'ab', calm: false });
	page.press('KeyA', 'KeyJ');
	page.clock.advance(4000);
	page.press('KeyQ');
	page.clock.advance(0);
	const summary = page.root.querySelector('.tr-summary');
	const final = say('.result', { wpm: 6, raw: 9, accuracy: 67, time: 4 });
	assert.equal(summary.textContent, final, 'the status line says the final sentence first');
	page.clock.frame();
	assert.equal(summary.textContent, say('.result', { wpm: 0, raw: 0, accuracy: 0, time: 0 }));
	page.clock.advance(COUNT_UP_MS / 2);
	page.clock.frame();
	// Half the time, seven eighths of the way.
	assert.equal(summary.textContent, say('.result', { wpm: 5, raw: 8, accuracy: 59, time: 4 }));
	page.clock.advance(COUNT_UP_MS / 2);
	page.clock.frame();
	assert.equal(summary.textContent, final);
	assert.equal(page.clock.pendingFrames(), 0, 'the count is over');
});

test('a result taken away stops counting', async () => {
	const page = await openPage({ text: 'ab', calm: false });
	page.press('KeyA', 'KeyJ', 'KeyQ');
	const summary = page.root.querySelector('.tr-summary');
	const final = summary.textContent;
	page.paint();
	assert.notEqual(summary.textContent, final);
	assert.equal(page.clock.pendingFrames(), 1);
	page.down('Escape');
	page.paint();
	assert.equal(summary.textContent, final);
	page.paint();
	assert.equal(page.clock.pendingFrames(), 0);
});

// ============================
// ======= 4/ Confetti ========
// ============================

test('confetti covers the page, falls and goes', async () => {
	const { page, canvas, context } = await openFestive({
		ratio: 2,
		colours: { '--theme-accent': ' teal' }
	});
	assert.equal(canvas.hidden, true);
	page.random = () => 0.75;
	page.press('KeyQ');
	assert.deepEqual([canvas.hidden, canvas.width, canvas.height], [false, 2400, 1800]);
	assert.deepEqual(context.calls, [], 'drawn from the next frame on');

	page.clock.frame();
	assert.deepEqual(
		callsTo(context, 'setTransform').map((call) => call.args),
		[[2, 0, 0, 2, 0, 0]]
	);
	assert.deepEqual(
		callsTo(context, 'clearRect').map((call) => call.args),
		[[0, 0, 1200, 900]]
	);
	for (const name of ['save', 'translate', 'rotate', 'fillRect', 'restore'])
		assert.equal(callsTo(context, name).length, CONFETTI_PIECES, name);
	// From the middle, a third down: 3 to the right, 11.5 up, slowed by 0.35 a frame.
	close(callsTo(context, 'translate')[0].args, [603, 288.85], 'the first move');
	close(callsTo(context, 'rotate')[0].args, [Math.PI * 0.75 + 0.2], 'the first turn');
	close(callsTo(context, 'fillRect')[0].args, [-3.875, -1.9375, 7.75, 3.875], 'a piece');
	assert.equal(callsTo(context, 'fillRect')[0].alpha, 1);
	assert.equal(callsTo(context, 'fillRect')[0].colour, 'teal');

	context.calls.length = 0;
	page.clock.advance(CONFETTI_MS / 4);
	page.clock.frame();
	close(callsTo(context, 'translate')[0].args, [606, 278.05], 'the second move');
	close(callsTo(context, 'rotate')[0].args, [Math.PI * 0.75 + 0.4], 'the second turn');
	assert.equal(callsTo(context, 'fillRect')[0].alpha, 0.75, 'it fades with its age');

	page.clock.advance((CONFETTI_MS * 3) / 4);
	context.calls.length = 0;
	page.clock.frame();
	assert.equal(callsTo(context, 'fillRect')[0].alpha, 0, 'still drawn at its last instant');
	assert.equal(canvas.hidden, false);
	page.clock.advance(1);
	context.calls.length = 0;
	page.clock.frame();
	assert.equal(canvas.hidden, true);
	assert.deepEqual(
		callsTo(context, 'clearRect').map((call) => call.args),
		[[0, 0, 1200, 900]]
	);
	assert.deepEqual(callsTo(context, 'fillRect'), []);
	assert.equal(page.clock.pendingFrames(), 0);
});

test('confetti flies both ways, in the colours the theme has', async () => {
	const draw = async (colours, random) => {
		const { page, context } = await openFestive({ colours });
		page.random = random;
		page.press('KeyQ');
		page.clock.frame();
		return context;
	};
	// Each piece asks five numbers, its colour last.
	const cycling = () => {
		let asked = 0;
		return () => {
			const index = asked++;
			return index % 5 === 4 ? ((Math.floor(index / 5) % 4) + 0.5) / 4 : 0;
		};
	};
	const colours = {
		'--theme-accent': 'red',
		'--theme-good-text': ' green ',
		'--theme-chart-cat-3': 'blue',
		'--theme-chart-cat-5': 'gold'
	};
	const full = await draw(colours, cycling());
	assert.deepEqual(
		callsTo(full, 'fillRect')
			.slice(0, 5)
			.map((call) => call.colour),
		['red', 'green', 'blue', 'gold', 'red']
	);
	close(callsTo(full, 'translate')[0].args, [594, 296.35], 'to the left and up');
	close(callsTo(full, 'fillRect')[0].args, [-2, -1, 4, 2], 'the smallest piece');
	assert.deepEqual(callsTo(full, 'setTransform')[0].args, [1, 0, 0, 1, 0, 0], 'a plain screen');
	const partial = await draw({ '--theme-accent': '  ', '--theme-chart-cat-5': 'gold' }, () => 0);
	assert.equal(callsTo(partial, 'fillRect')[0].colour, 'gold', 'a missing colour is left out');
});

test('no confetti without a canvas to draw on, for an error, or under less motion', async () => {
	const without = await openFestive({ context: null });
	without.page.press('KeyQ');
	assert.equal(without.canvas.hidden, true);
	const faulty = await openFestive();
	faulty.page.press('KeyJ', 'KeyQ');
	assert.equal(faulty.canvas.hidden, true);
	assert.equal(faulty.page.root.querySelector('.tr-perfect'), null);
	const calm = await openFestive({ calm: true });
	calm.page.press('KeyQ');
	calm.page.paint();
	assert.equal(calm.canvas.hidden, true);
	assert.deepEqual(plain(calm.context.calls), []);
	assert.equal(calm.page.clock.pendingFrames(), 0);
});
