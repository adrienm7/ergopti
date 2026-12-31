// tools/test/mutation/tools/diagnostics/logger-envelope-order.test.js

/**
 * ==============================================================================
 * MODULE: Logger Envelope Order Tests
 * DESCRIPTION: Transcripts whose cases all pass but whose suite or case frames
 * are misplaced, repeated or missing. The shared XCTest reader accepts them, so
 * only each logger scope's own envelope can refuse them.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { open, close, start, pass, ROOT, BUNDLE } = require('./lib/envelope.cjs');
const h = require('./lib/harness.cjs');
const { SCOPES, REGRESSION } = require('./lib/scopes.cjs');

/**
 * The parts of a passing run, one block of frames per suite.
 * @param {object} suites Suite name to method names.
 */
function parts(suites) {
	const total = Object.values(suites).reduce((sum, list) => sum + list.length, 0);
	const blocks = Object.entries(suites).map(([suite, methods]) => {
		const cases = methods.flatMap((method) => {
			const name = h.caseName(suite, method);
			return [start(name), pass(name)];
		});
		return {
			head: open(suite),
			cases,
			foot: [close(suite), h.COUNT_LINE(methods.length)]
		};
	});
	const flat = blocks.flatMap((block) => [block.head, ...block.cases, ...block.foot]);
	const bundleEnd = [close(BUNDLE), h.COUNT_LINE(total)];
	const rootEnd = [close(ROOT), h.COUNT_LINE(total)];
	return { blocks, flat, bundleEnd, rootEnd };
}

/** Judges each labeled transcript and requires a refusal with a non-zero exit. */
function assertRefused(module, transcripts) {
	for (const [label, lines] of Object.entries(transcripts)) {
		const result = module.evaluate(h.text(lines), 0, 0);
		assert.equal(result.complete, false, label);
		assert.equal(result.exit_status, 1, label);
	}
}

test('the regression envelope refuses misplaced frames around passing cases', () => {
	const module = require(
		h.diagnostics('macos/xctest/native_logger_regression_xctest_evidence.cjs')
	);
	const { blocks, flat, bundleEnd, rootEnd } = parts(REGRESSION);
	const head = [open(ROOT), open(BUNDLE)];
	const tail = [...bundleEnd, ...rootEnd];
	const [first, second] = blocks;
	const block = (b) => [b.head, ...b.cases, ...b.foot];
	assert.equal(module.evaluate(h.text([...head, ...flat, ...tail]), 0, 0).complete, true);
	assertRefused(module, {
		'bundle announced twice': [open(ROOT), open(BUNDLE), open(BUNDLE), ...flat, ...tail],
		'bundle never announced': [open(ROOT), ...flat, ...tail],
		'bundle closed twice': [...head, ...flat, ...bundleEnd, ...tail],
		'root announced after the bundle closed': [...flat, ...bundleEnd, open(ROOT), ...rootEnd],
		'a suite reported twice, the second time empty': [
			...head,
			...flat,
			first.head,
			...first.foot,
			...tail
		],
		'suite closed while its last case runs': [
			...head,
			first.head,
			...first.cases.slice(0, -1),
			...first.foot,
			first.cases.at(-1),
			...block(second),
			...tail
		],
		'suites closed after the bundle closed': [
			...head,
			first.head,
			...first.cases,
			...bundleEnd,
			...first.foot,
			...block(second),
			...rootEnd
		],
		'case run after its suite closed': [
			...head,
			...block(first),
			second.head,
			...second.cases.slice(2),
			...second.foot,
			...second.cases.slice(0, 2),
			...tail
		]
	});
});

for (const [key, file] of [
	['daemon', 'native_daemon_log_xctest_evidence.cjs'],
	['numeric', 'native_logger_numeric_xctest_evidence.cjs']
]) {
	test(`the ${key} envelope refuses misplaced frames around passing cases`, () => {
		const module = require(h.diagnostics(`macos/xctest/${file}`));
		const { cls, methods } = SCOPES[key];
		const { blocks, flat, bundleEnd, rootEnd } = parts({ [cls]: methods });
		const head = [open(ROOT), open(BUNDLE)];
		const tail = [...bundleEnd, ...rootEnd];
		const [{ head: suite, cases, foot }] = blocks;
		const [firstStart, firstPass, secondStart, secondPass] = cases;
		assert.equal(module.evaluate(h.text([...head, ...flat, ...tail]), 0, 0).complete, true);
		assertRefused(module, {
			'bundle announced before the root': [open(BUNDLE), open(ROOT), ...flat, ...tail],
			'bundle announced after the run': [open(ROOT), ...flat, ...tail, open(BUNDLE)],
			'a case started ahead of its turn and again': [
				...head,
				suite,
				secondStart,
				...cases,
				...foot,
				...tail
			],
			'two cases finishing under each other': [
				...head,
				suite,
				firstStart,
				secondPass,
				secondStart,
				firstPass,
				...cases.slice(4),
				...foot,
				...tail
			],
			'a case finishing twice': [...head, suite, ...cases, firstPass, ...foot, ...tail]
		});
	});
}
