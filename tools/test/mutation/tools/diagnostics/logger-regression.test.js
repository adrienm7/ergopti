// tools/test/mutation/tools/diagnostics/logger-regression.test.js

/**
 * ==============================================================================
 * MODULE: Original Logger Regression Evidence Tests
 * DESCRIPTION: The two-suite logger envelope of
 * native_logger_regression_xctest_evidence.cjs on literal serial transcripts.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const {
	sharedEnvelopeTests,
	open,
	close,
	start,
	pass,
	ROOT,
	BUNDLE
} = require('./lib/envelope.cjs');
const h = require('./lib/harness.cjs');
const { REGRESSION, INPUTS } = require('./lib/scopes.cjs');
const logger = h.fresh('macos/xctest/native_logger_regression_xctest_evidence.cjs');

const [WORKER, DIRECTORY] = Object.keys(REGRESSION);
const NAMES = Object.entries(REGRESSION).flatMap(([s, m]) => m.map((x) => h.caseName(s, x)));
const TOTAL = 36;
const PASSING = () => h.run(REGRESSION);
const judge = (lines, swift = 0, capture = 0) => logger.evaluate(h.text(lines), swift, capture);
const refused = (lines, why) => assert.equal(judge(lines).complete, false, why);
const count = (n) => `Executed ${n} tests, with 0 failures (0 unexpected) in 1 seconds`;

test('the frozen identities are exact', () => {
	assert.deepEqual(logger.METHODS, REGRESSION);
	assert.deepEqual(logger.NAMES, NAMES);
	assert.equal(NAMES.length, TOTAL);
	assert.deepEqual(logger.INPUTS, INPUTS.regression);
	assert.equal(
		logger.FILTER,
		"--filter '(^|[.])(LoggerDatagramWorkerTests|OwnedLogDirectoryTests)([/.]|$)'"
	);
});

sharedEnvelopeTests({
	prefix: '',
	scope: 'native-logger-original-forty-two',
	total: TOTAL,
	suites: REGRESSION,
	judge,
	refused
});

test('summaries state the exact count of clean tests', () => {
	const at = PASSING().flatMap((line, i) => (line.includes('Executed') ? [i] : []));
	assert.equal(at.length, 4);
	for (const i of at) {
		const n = Number(/Executed (\d+)/.exec(PASSING()[i])[1]);
		for (const good of ['1', '1.5', '1 (2)', '12 (13.5)']) {
			const lines = PASSING();
			lines[i] = count(n).replace('in 1', 'in ' + good);
			assert.equal(judge(lines).complete, true, good);
		}
		for (const bad of [
			count(n + 1),
			count('0' + n),
			count(n).replace('0 failures', '1 failures'),
			count(n).replace('0 unexpected', '1 unexpected'),
			count(n) + ' x',
			'x ' + count(n),
			count(n).replace('in 1', 'in x')
		]) {
			const lines = PASSING();
			lines[i] = bad;
			// The shared reader ignores these; only this envelope refuses them.
			refused(lines, bad);
		}
	}
});

test('extra frames are refused', () => {
	for (const line of [
		open(WORKER),
		open(BUNDLE),
		open(ROOT),
		open('Other'),
		close(WORKER),
		close(ROOT),
		close(BUNDLE),
		close('Other'),
		start(NAMES[0]),
		start('other'),
		pass(NAMES[0]),
		'Executed 1',
		'  Executed x',
		'Test Case nonsense',
		'Test Suite nonsense',
		`${start(NAMES[0])} x`
	]) {
		refused([...PASSING(), line], 'after ' + line);
		const lines = PASSING();
		lines.splice(3, 0, line);
		refused(lines, 'inside ' + line);
	}
	refused([...PASSING(), start('x'), pass('x')], 'foreign pair');
	refused([...PASSING(), open('Other'), close('Other'), count(0)], 'foreign suite');
	refused([...PASSING(), open(WORKER)], 'suite left open');
	refused([...PASSING(), start(NAMES[0])], 'case left running');
	refused([...PASSING(), close(ROOT)], 'summary pending');
});

test('the envelope refuses reordered structure', () => {
	const head = [open(ROOT), open(BUNDLE)];
	const suite = (name) => [
		open(name),
		...REGRESSION[name].flatMap((m) => [start(h.caseName(name, m)), pass(h.caseName(name, m))]),
		close(name),
		count(REGRESSION[name].length)
	];
	const tail = [close(BUNDLE), count(TOTAL), close(ROOT), count(TOTAL)];
	const w = suite(WORKER);
	const d = suite(DIRECTORY);
	assert.equal(judge([...head, ...w, ...d, ...tail]).complete, true);
	const [a, b] = NAMES;
	const cases = w.slice(1, -2);
	const around = (list) => [...head, w[0], ...list, ...w.slice(-2), ...d, ...tail];
	for (const [label, lines] of Object.entries({
		'bundle first': [head[1], head[0], ...w, ...d, ...tail],
		'suite before bundle': [head[0], w[0], head[1], ...w.slice(1), ...d, ...tail],
		'suite before root': [w[0], ...head, ...w.slice(1), ...d, ...tail],
		'nested suite': [...head, ...w.slice(0, -2), d[0], ...w.slice(-2), ...d.slice(1), ...tail],
		'suite run twice': [...head, ...w, ...w, ...d, ...tail],
		'one suite only': [...head, ...w, ...tail],
		'two running': around([start(a), start(b), pass(a), pass(b), ...cases.slice(4)]),
		'finish of another': around([start(a), pass(b), start(b), pass(a), ...cases.slice(4)]),
		'case of the other suite': [
			...head,
			w[0],
			...d.slice(1, -2),
			...w.slice(-2),
			d[0],
			...cases,
			...d.slice(-2),
			...tail
		],
		'suite closed during a case': [
			...head,
			...w.slice(0, -3),
			...w.slice(-2),
			w.at(-3),
			...d,
			...tail
		],
		'closing another suite': [
			...head,
			...w.slice(0, -2),
			close(DIRECTORY),
			w.at(-1),
			...d,
			...tail
		],
		'case outside suites': [...head, ...w, ...cases.slice(0, 2), ...d, ...tail],
		'root before bundle closes': [...head, ...w, ...d, ...tail.slice(2), ...tail.slice(0, 2)],
		'bundle closed before suite': [
			...head,
			...w,
			...d.slice(0, -2),
			...tail.slice(0, 2),
			...d.slice(-2),
			...tail.slice(2)
		],
		'no final summary': [...head, ...w, ...d, ...tail.slice(0, -1)]
	}))
		refused(lines, label);
});

test('what only this envelope refuses', () => {
	const suites = Object.keys(REGRESSION).flatMap((name) => [
		open(name),
		...REGRESSION[name].flatMap((m) => [start(h.caseName(name, m)), pass(h.caseName(name, m))]),
		close(name),
		count(REGRESSION[name].length)
	]);
	const head = [open(ROOT), open(BUNDLE)];
	const tail = [close(BUNDLE), count(TOTAL), close(ROOT), count(TOTAL)];
	for (const line of ['error: compiler', '/a/b.swift:1: error: boom'])
		refused([...head, ...suites, ...tail, line], line);
	const [a] = NAMES;
	for (const line of [open('Other'), close('Other'), start(a), pass(a)])
		assert.equal(judge([...head, ...suites, 'x ' + line, ...tail]).complete, true, 'x ' + line);
	// A case started before its suite opened is invisible to the shared reader.
	refused([...head, suites[1], suites[0], ...suites.slice(2), ...tail], 'start before suite');
});

test('a suite left open, closed early or restarted is refused', () => {
	const suite = (name) => [
		open(name),
		...REGRESSION[name].flatMap((m) => [start(h.caseName(name, m)), pass(h.caseName(name, m))]),
		close(name),
		count(REGRESSION[name].length)
	];
	const head = [open(ROOT), open(BUNDLE)];
	const tail = [close(BUNDLE), count(TOTAL), close(ROOT), count(TOTAL)];
	const [w, d] = Object.keys(REGRESSION).map(suite);
	refused([...head, ...w.slice(0, -2), ...d, ...tail], 'first suite never closed');
	refused(
		[...head, ...w.slice(0, -4), ...w.slice(-2), ...w.slice(-4, -2), ...d, ...tail],
		'suite closed before its last case'
	);
	refused([...head, ...w, d[0], d[1], ...d.slice(1), ...tail], 'case started twice in a row');
	refused([...w, ...d, ...tail, ...head], 'envelope after the run');
});

test('indented or prefixed frames are narrative', () => {
	const [a] = NAMES;
	for (const line of [open(ROOT), close(ROOT), start(a), pass(a)])
		for (const prefix of [' ', 'x ']) {
			const middle = PASSING();
			middle.splice(3, 0, prefix + line);
			assert.equal(judge(middle).complete, true, prefix + line);
			assert.equal(judge([...PASSING(), prefix + line]).complete, true, prefix + line);
		}
});
