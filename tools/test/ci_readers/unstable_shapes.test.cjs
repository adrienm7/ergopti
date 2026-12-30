// tools/test/ci_readers/unstable_shapes.test.cjs

/**
 * ==============================================================================
 * MODULE: Shapes Of An Unstable Test Tests
 * DESCRIPTION:
 * Where each shape find-unstable-tests.cjs looks for begins and ends: the shortest and the
 * longest wait it refuses, how far below a wait a receipt is read, and what excuses a line.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { rel } = require('../../lib/repo-paths.cjs');
const { SHAPES, countsIn, findingsOf } = require('../find-unstable-tests.cjs');

const shapes = (text, language) => findingsOf(text, language).map(({ shape }) => shape);
/** Asserts that a shape is found in each of some lines, and in none of others. */
function bounds(language, shape, found, left) {
	for (const line of found) assert.deepEqual(shapes(line, language), [shape], line);
	for (const line of left) assert.deepEqual(shapes(line, language), [], line);
}

test('a wait of AutoHotkey is short from 200 ms to a minute', () => {
	const wait = (bound) => `	while !Done && TickElapsed(Started) < ${bound} {`;
	bounds(
		'ahk',
		'short-deadline',
		[wait(200), wait(59999), '	WinWait("a", , 1.5)'],
		[wait(199), wait(60000), '	WinWait("a", , 0)', '	if TickElapsed(Started) < 5000 && Done']
	);
});

test('a wait of Lua is short from a second to a minute, counted in nanoseconds', () => {
	const wait = (bound) => `	local deadline = uv.hrtime() + ${bound}`;
	bounds(
		'lua',
		'short-deadline',
		[wait('1000000000'), wait('1e9'), wait('30e9'), wait('59 * 1e9'), wait('59999999999')],
		[wait('999999999'), wait('60e9'), wait('60 * 1e9'), wait('BOUND'), '	local now = uv.hrtime()']
	);
});

test('a wait of JavaScript is short from 200 ms to a minute', () => {
	const wait = (bound) => `	run({ timeout: ${bound} });`;
	bounds(
		'js',
		'short-deadline',
		[wait(200), wait('59_999')],
		[wait(199), wait('60_000'), wait('5 * 60')]
	);
});

test('a receipt is read in the ten lines below its wait, by either reader', () => {
	const wait = '	While !FileExist(Path)\n';
	for (const read of [
		'FileRead(Path)',
		'FileRead(Path, "UTF-8")',
		'FSReadUtf8Exact(Path)',
		'FSReadUtf8Exact(Path, 5)'
	]) {
		const below = (lines) => `${wait}${'	Other()\n'.repeat(lines)}	Text := ${read}`;
		assert.deepEqual(shapes(below(0), 'ahk'), ['receipt-by-name'], read);
		assert.deepEqual(shapes(below(9), 'ahk'), ['receipt-by-name'], read);
		assert.deepEqual(shapes(below(10), 'ahk'), [], read);
		assert.deepEqual(shapes(`	Text := ${read}\n${wait}`, 'ahk'), [], 'read before the wait');
	}
	assert.deepEqual(shapes('	while !FileExist(Path) { Text := FileRead(Path)', 'ahk'), []);
	assert.deepEqual(shapes('	Other()\n	Text := FileRead(undefined)', 'ahk'), [], 'no wait at all');
});

test('a sleep, a port and a budget are found from their first refused value', () => {
	bounds('ahk', 'fixed-sleep', ['	Sleep(20)', '	Sleep(100)'], ['	Sleep(19)']);
	bounds('lua', 'fixed-port', [`	s:bind("::1", ${1})`], [`	s:bind("::1", ${0})`]);
	bounds(
		'js',
		'fixed-sleep',
		['	await new Promise((done) => setTimeout(done, 10));'],
		['	await new Promise((done) => setTimeout(done, 9));']
	);
	bounds(
		'js',
		'wall-clock-budget',
		['	assert.ok(performance.now() - before < LIMIT);'],
		['	const spent = performance.now() - before < LIMIT;']
	);
	bounds('ahk', 'wall-clock-budget', ['	Assert(Took <= 9)'], ['	Fast := Took <= 9']);
	bounds('lua', 'wall-clock-budget', ['	assert(took < 9)'], ['	local fast = took < 9']);
});

test('a comment is no test, in each language', () => {
	for (const [language, comments] of [
		['ahk', ['; Assert(Took <= 9)']],
		['lua', ['-- os.execute("sleep 1")']],
		['js', ['// Math.random()', '* Math.random()', '/* Math.random() */']]
	])
		for (const comment of comments) assert.deepEqual(shapes(`	${comment}`, language), []);
	assert.deepEqual(shapes('	Sleep(150) ; why', 'ahk'), ['fixed-sleep']);
});

test('a reason excuses its own line and the next one only', () => {
	const why = '; host-bound: the protocol';
	assert.deepEqual(findingsOf(`	Sleep(150) ${why}`, 'ahk'), []);
	assert.deepEqual(findingsOf(`${why}\n	Sleep(150)`, 'ahk'), []);
	assert.deepEqual(findingsOf(`${why}\n	Other()\n	Sleep(150)\n	Sleep(30)\n${why}`, 'ahk'), [
		{ shape: 'fixed-sleep', line: 3, text: 'Sleep(150)' },
		{ shape: 'fixed-sleep', line: 4, text: 'Sleep(30)' }
	]);
});

test('each shape says what to write instead', () => {
	for (const [shape, words] of Object.entries({
		'receipt-by-name': /TestReadPublished/,
		'short-deadline': /TEST_NATIVE_SETTLE_TIMEOUT_MS.*HANG_BOUND_MS/,
		'wall-clock-budget': /TestCostRatio/,
		'fixed-sleep': /wait for the event/,
		'fixed-port': /port 0/,
		'checkout-write': /private temporary folder/,
		'unseeded-random': /seed/
	}))
		assert.match(SHAPES[shape].instead, words);
});

test('the tests of the tools count by folder, and those that touch the host everywhere', () => {
	const tool = (name) => rel('tools.test', name);
	for (const [file, counted] of [
		[tool('test-a.cjs'), true],
		[tool('lib/a.cjs'), true],
		[tool('browser/a.mjs'), true],
		[tool('test-a.js'), false],
		[tool('lib/deep/a.cjs'), false],
		[tool('other/a.cjs'), false],
		[rel('packages', 'a/b/tests/linux/unit/test_a.lua'), true]
	]) {
		assert.equal(countsIn(file, 'fixed-sleep'), counted, file);
		for (const shape of ['checkout-write', 'fixed-port']) assert.ok(countsIn(file, shape), file);
	}
});
