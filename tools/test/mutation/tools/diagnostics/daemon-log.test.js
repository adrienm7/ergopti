// tools/test/mutation/tools/diagnostics/daemon-log.test.js

/**
 * ==============================================================================
 * MODULE: Daemon And Numeric Logger Evidence Tests
 * DESCRIPTION: The seven-case daemon log and three-case numeric logger scopes,
 * which share one strict envelope, judged on literal serial transcripts.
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
const { SCOPES } = require('./lib/scopes.cjs');
const daemon = h.fresh('macos/xctest/native_daemon_log_xctest_evidence.cjs');
const numeric = require(h.diagnostics('macos/xctest/native_logger_numeric_xctest_evidence.cjs'));

for (const [key, module] of [
	['daemon', daemon],
	['numeric', numeric]
]) {
	const { cls, methods, scope, count: total } = SCOPES[key];
	const names = methods.map((method) => h.caseName(cls, method));
	const PASSING = () => h.run({ [cls]: methods });
	const judge = (lines, swift = 0, capture = 0) => module.evaluate(h.text(lines), swift, capture);
	const refused = (lines, why) => assert.equal(judge(lines).complete, false, `${key} ${why}`);
	const sum = `Executed ${total} tests, with 0 failures (0 unexpected) in 1 seconds`;

	test(`${key}: the frozen identities are exact`, () => {
		assert.equal(total, methods.length);
		assert.equal(module.CLASS, cls);
		assert.deepEqual(module.METHODS, methods);
		assert.deepEqual(module.NAMES, names);
		assert.equal(module.FILTER, `--filter '(^|[.])${cls}([/.]|$)'`);
	});

	sharedEnvelopeTests({
		prefix: `${key}: `,
		scope,
		total,
		suites: { [cls]: methods },
		judge,
		refused
	});

	test(`${key}: the summary spellings`, () => {
		for (const seconds of ['1', '1.5', '1 (2)', '1.5 (2.5)', '12 (13)']) {
			const lines = PASSING().map((line) =>
				line.includes('Executed') ? sum.replace('in 1', 'in ' + seconds) : line
			);
			assert.equal(judge(lines).complete, true, seconds);
		}
		const at = PASSING().flatMap((line, i) => (line.includes('Executed') ? [i] : []));
		assert.equal(at.length, 3);
		for (const i of at) {
			for (const bad of [
				sum.replace(`${total} tests`, `${total + 1} tests`),
				sum.replace('0 failures', '1 failures'),
				sum.replace('0 unexpected', '1 unexpected'),
				sum + ' x',
				sum.replace('in 1', 'in x'),
				sum.replace('seconds', '(x) seconds'),
				sum.replace('tests', 'test')
			]) {
				const lines = PASSING();
				lines[i] = bad;
				refused(lines, bad);
			}
		}
	});

	test(`${key}: extra frames are refused`, () => {
		for (const line of [
			open(cls),
			open('Other'),
			close(cls),
			close(ROOT),
			start(names[0]),
			start('other'),
			pass(names[0]),
			sum,
			'Test Case nonsense',
			'Test Suite nonsense',
			`${start(names[0])} x`
		]) {
			refused([...PASSING(), line], 'after ' + line);
			const lines = PASSING();
			lines.splice(3, 0, line);
			refused(lines, 'inside ' + line);
		}
		// A frame after the envelope is refused even when its counts are consistent.
		refused([...PASSING(), start('x'), pass('x')], 'foreign pair');
	});

	test(`${key}: the case inventory is exact and serial`, () => {
		refused(h.run({ [cls]: methods.slice(1) }), 'one missing');
		refused(h.run({ [cls]: [...methods.slice(1), methods[1]] }), 'one repeated');
		const head = [open(ROOT), open(BUNDLE), open(cls)];
		const tail = [close(cls), sum, close(BUNDLE), sum, close(ROOT), sum];
		const cases = names.flatMap((name) => [start(name), pass(name)]);
		assert.equal(judge([...head, ...cases, ...tail]).complete, true);
		const [a, b] = names;
		for (const [label, lines] of Object.entries({
			'two running': [...head, start(a), start(b), pass(a), pass(b), ...cases.slice(4), ...tail],
			'finish of another': [
				...head,
				start(a),
				pass(b),
				start(b),
				pass(a),
				...cases.slice(4),
				...tail
			],
			'case before the class': [
				...head.slice(0, 2),
				...cases.slice(0, 2),
				head[2],
				...cases.slice(2),
				...tail
			],
			'case after the class': [
				...head,
				...cases.slice(2),
				tail[0],
				...cases.slice(0, 2),
				...tail.slice(1)
			],
			'closed during a case': [
				...head,
				...cases.slice(0, -1),
				tail[0],
				pass(names.at(-1)),
				...tail.slice(1)
			],
			'wrong closing order': [
				...head,
				...cases,
				...tail.slice(2, 4),
				...tail.slice(0, 2),
				...tail.slice(4)
			],
			'no final summary': [...head, ...cases, ...tail.slice(0, -1)],
			'summary before closing': [...head, ...cases, sum, ...tail]
		}))
			refused(lines, label);
	});

	test(`${key}: what only this envelope refuses`, () => {
		const head = [open(ROOT), open(BUNDLE), open(cls)];
		const tail = [close(cls), sum, close(BUNDLE), sum, close(ROOT), sum];
		const cases = names.flatMap((name) => [start(name), pass(name)]);
		// The shared reader accepts both: only the envelope sees these defects.
		refused(
			[head[0], head[1], start(names[0]), head[2], ...cases.slice(1), ...tail],
			'case started before its suite'
		);
		refused([head[0], head[1], close(cls), ...cases, ...tail], 'suite closed without being opened');
		for (const line of ['error: compiler', '/a/b.swift:1: error: boom'])
			refused([...head, ...cases, ...tail, line], line);
		for (const line of [open('Other'), close('Other'), start(names[0]), pass(names[0])]) {
			const lines = [...head, ...cases, 'x ' + line, ...tail];
			assert.equal(judge(lines).complete, true, 'x ' + line);
		}
	});
}
