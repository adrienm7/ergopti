// tools/test/mutation/tools/diagnostics/managed-http-pac.test.js

/**
 * ==============================================================================
 * MODULE: Managed HTTP PAC Evidence Tests
 * DESCRIPTION: The exact PAC/WPAD cohort, its argument observations and serial envelope of
 * managed_http_pac_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { envelope, ROOT, BUNDLE, open, close, start, pass } = require('./lib/envelope.cjs');
const {
	pac,
	WORKERS,
	COHORT,
	NAMES,
	SHAPES,
	PASSING,
	judge,
	errors,
	at
} = require('./lib/managed-pac.cjs');

test('the frozen cohort is exactly the reviewed one', () => {
	assert.deepEqual(pac.METHODS, COHORT);
	assert.deepEqual(pac.NAMES, NAMES);
	assert.equal(NAMES.length, 14);
});

test('one complete cohort with both observations yields the exact verdict', () => {
	assert.deepEqual(judge(PASSING()), {
		schema: 1,
		cohort: 'managed-http-pac-wpad',
		expected: 14,
		argument_observations: { http: 20000, https: 20075 },
		argument_proxy_types: { http: 'https', https: 'http' },
		observed: 14,
		complete: true,
		swift_status: 0,
		capture_status: 0,
		errors: [],
		exit_status: 0
	});
	const spaced = PASSING().flatMap((line) => [line, '', '  ']);
	assert.deepEqual(errors(spaced), []);
	const middle = [...h.run(COHORT)];
	middle.splice(5, 0, SHAPES[1], 'narrative', SHAPES[0]);
	assert.deepEqual(errors(middle), []);
});

test('the argument observations are bounded and unique', () => {
	const with_ = (...shapes) => judge([...shapes, ...h.run(COHORT)]);
	const refused = ['bounded-argument-observations'];
	assert.deepEqual(with_().errors, refused);
	assert.deepEqual(with_().argument_observations, { http: null, https: null });
	assert.deepEqual(with_().argument_proxy_types, { http: null, https: null });
	const one = with_(SHAPES[0]);
	assert.deepEqual(one.errors, refused);
	assert.deepEqual(one.argument_observations, { http: 20000, https: null });
	assert.deepEqual(with_(SHAPES[1]).errors, refused);
	for (const bad of [
		'PAC_ARGUMENT_SHAPE',
		SHAPES[0],
		SHAPES[0].replace('20000', '20001'),
		' ' + SHAPES[0],
		SHAPES[0] + ' '
	])
		assert.deepEqual(with_(...SHAPES, bad).errors, refused, bad);
	for (const [port, ok] of [
		['20000', true],
		['20005', true],
		['20070', true],
		['20075', true],
		['20006', false],
		['20080', false],
		['20100', false],
		['21000', false],
		['2000', false],
		['200000', false]
	]) {
		const result = with_(SHAPES[0].replace('20000', port), SHAPES[1]);
		assert.equal(result.complete, ok, port);
		assert.equal(result.argument_observations.http, ok ? Number(port) : null, port);
	}
});

test('the root must be the one Selected run', () => {
	const all = [...SHAPES, ...h.run(COHORT, { root: 'All tests' })];
	assert.deepEqual(errors(all), ['selected-root', 'serial-native-cohort']);
	for (const line of [open(ROOT), close(ROOT), close(ROOT, 'failed'), open('All tests')])
		assert(errors([...PASSING(), line]).includes('selected-root'), line);
	for (const line of [' ' + open(ROOT), 'x ' + close(ROOT), ' ' + open('All tests')])
		assert(!errors([...PASSING(), line]).includes('selected-root'), line);
});

test('the inventory and suites are exact', () => {
	const short = judge(PASSING({ ...COHORT, ManagedHTTPWorkerTests: WORKERS.slice(1) }));
	assert(short.errors.includes('exact-fourteen-inventory'));
	assert.equal(short.observed, 13);
	const twice = judge(
		PASSING({ ...COHORT, ManagedHTTPWorkerTests: [...WORKERS.slice(1), WORKERS[1]] })
	);
	assert(twice.errors.includes('exact-fourteen-inventory'));
	const extra = judge(PASSING({ ...COHORT, ManagedHTTPWorkerTests: [...WORKERS, 'testNew'] }));
	assert(extra.errors.includes('exact-fourteen-inventory'));
	for (const suite of Object.keys(COHORT)) {
		for (const lines of [
			PASSING().filter((line) => line !== close(suite)),
			[...PASSING(), close(suite)]
		])
			assert(errors(lines).includes('three-complete-native-suites'), suite);
		for (const line of [' ' + close(suite), 'x ' + close(suite)])
			assert(!errors([...PASSING(), line]).includes('three-complete-native-suites'), line);
	}
});

test('pipeline statuses decide the exit status', () => {
	const result = judge(PASSING(), 3, 4);
	assert.deepEqual(result.errors, ['incomplete-failed-or-skipped', 'pipeline-status']);
	assert.deepEqual(
		[result.exit_status, result.swift_status, result.capture_status, result.complete],
		[3, 3, 4, false]
	);
	assert.equal(judge(PASSING(), 0, 4).exit_status, 4);
	assert.equal(judge([]).exit_status, 1);
	assert.equal(judge(PASSING().slice(0, -1)).exit_status, 1);
});

test('the observed count saturates', () => {
	const lines = Array.from({ length: 65536 }, (_, i) => pass('n' + i));
	assert.equal(judge(lines).observed, 65535);
});

test('every dropped, repeated or swapped frame is refused', () => {
	for (const [label, lines] of h.corruptions(h.run(COHORT)))
		assert.equal(judge([...SHAPES, ...lines]).complete, false, label);
});

test('unknown frames and other verdicts break the serial cohort', () => {
	const serial = (lines, why) => assert(errors(lines).includes('serial-native-cohort'), why);
	const insert = (needle, ...added) => {
		const lines = PASSING();
		lines.splice(at(lines, needle), 0, ...added);
		return lines;
	};
	const suite = 'ManagedHTTPWireTests';
	for (const line of [
		'Test Suite nonsense',
		'Test Case nonsense',
		'Executed 1 test',
		'   Executed x',
		open('Other'),
		close('Other'),
		`${start(NAMES[0])} x`,
		`${pass(NAMES[0])} x`
	])
		serial(insert(close(suite), line), line);
	for (const line of ['x Test Case y', 'x Executed 1', ' Test Suite y', 'narrative'])
		assert.deepEqual(errors(insert(close(suite), line)), [], line);
	for (const name of [ROOT, BUNDLE, suite]) {
		const lines = PASSING();
		lines[at(lines, `'${name}' passed`)] = close(name, 'failed');
		serial(lines, name);
	}
	const i = at(PASSING(), "' passed (");
	for (const duration of ['1 second', '12 seconds', '1.25 seconds']) {
		const lines = PASSING();
		lines[i] = lines[i].replace('0.001 seconds', duration);
		assert.deepEqual(errors(lines), [], duration);
	}
});

test('every summary needs its exact count of clean tests', () => {
	const indexes = PASSING().flatMap((line, i) => (line.includes('Executed') ? [i] : []));
	assert.equal(indexes.length, 5);
	for (const i of indexes) {
		const n = Number(/Executed (\d+)/.exec(PASSING()[i])[1]);
		const good = PASSING();
		good[i] = `Executed ${n} test, with 0 failure (0 unexpected) in 1`;
		assert.deepEqual(errors(good), []);
		for (const bad of [
			`Executed ${n + 1} tests, with 0 failures (0 unexpected) in 1`,
			`Executed ${n} tests, with 1 failures (0 unexpected) in 1`,
			`Executed ${n} tests, with 0 failures (1 unexpected) in 1`,
			`x Executed ${n} tests, with 0 failures (0 unexpected) in 1`
		]) {
			const lines = PASSING();
			lines[i] = bad;
			assert(errors(lines).includes('serial-native-cohort'), bad);
		}
	}
});

/** The passing cohort by part, so a test can reorder it. */
function parts() {
	const {
		head: opening,
		blocks: [w, x, y],
		tail
	} = envelope(COHORT);
	const head = [...SHAPES, ...opening];
	const rest = [...x, ...y, ...tail];
	const [a, b] = NAMES;
	const cases = w.slice(1, -2);
	return { suites: Object.keys(COHORT), head, w, x, y, tail, rest, a, b, cases };
}

/** Asserts that the serial cohort refuses every labelled transcript. */
function serialRefuses(variants) {
	for (const [label, lines] of Object.entries(variants))
		assert(errors(lines).includes('serial-native-cohort'), label);
}

test('the envelope refuses reordered or foreign structure', () => {
	const { suites, head, w, x, y, tail, rest, a, b, cases } = parts();
	assert.deepEqual(errors([...head, ...w, ...rest]), []);
	const around = (list) => [...head, w[0], ...list, ...w.slice(-2), ...rest];
	const variants = {
		'bundle before root': [...SHAPES, open(BUNDLE), open(ROOT), ...w, ...rest],
		'suite before bundle': [...SHAPES, open(ROOT), w[0], open(BUNDLE), ...w.slice(1), ...rest],
		'suite before root': [...SHAPES, w[0], open(ROOT), open(BUNDLE), ...w.slice(1), ...rest],
		'root opened twice': [open(ROOT), ...head, ...w, ...rest],
		'root reopened inside': [...head, open(ROOT), ...w, ...rest],
		'bundle reopened': [...head, open(BUNDLE), ...w, ...rest],
		'suite reopened': [...head, ...w, ...w, ...rest],
		'suite opened inside suite': [...head, w[0], x[0], ...w.slice(1), ...x.slice(1), ...y, ...tail],
		'empty extra suite': [
			...head,
			...w,
			open(suites[0]),
			close(suites[0]),
			h.COUNT_LINE(12),
			...rest
		],
		'suite during a case': around([...cases.slice(0, 1), x[0], ...cases.slice(1)]),
		'two running': around([start(a), start(b), pass(a), pass(b), ...cases.slice(4)]),
		'finish of another': around([start(a), pass(b), start(b), pass(a), ...cases.slice(4)]),
		'case twice': around([...cases.slice(0, 2), ...cases]),
		'foreign case': around([...cases, start(h.caseName(suites[0], 'testNew'))]),
		'case in another suite': [
			...head,
			...w.slice(0, -4),
			...w.slice(-2),
			x[0],
			...w.slice(-4, -2),
			...x.slice(1),
			...y,
			...tail
		],
		'case outside the root': [
			...cases.slice(0, 2),
			...head,
			w[0],
			...cases.slice(2),
			...w.slice(-2),
			...rest
		]
	};
	serialRefuses(variants);
});

test('the envelope refuses misplaced closings and frames after the run', () => {
	const { suites, head, w, x, y, tail, rest, a } = parts();
	const variants = {
		'closed during a case': [...head, ...w.slice(0, -3), ...w.slice(-2), w.at(-3), ...rest],
		'closing another suite': [...head, ...w.slice(0, -2), close(suites[1]), w.at(-1), ...rest],
		'bundle closed before suite': [
			...head,
			...w,
			...x,
			...y.slice(0, -2),
			...tail.slice(0, 2),
			...y.slice(-2),
			...tail.slice(2)
		],
		'root closed before bundle': [...head, ...w, ...x, ...y, ...tail.slice(2), ...tail.slice(0, 2)],
		'no root close': [...head, ...w, ...x, ...y, ...tail.slice(0, 2)],
		'no root count': [...head, ...w, ...rest.slice(0, -1)],
		'case after the end': [...head, ...w, ...rest, start(a), pass(a)],
		'suite after the end': [...head, ...w, ...rest, open(suites[0])],
		'trailing suite pair': [
			...head,
			...w,
			...rest,
			open(suites[0]),
			close(suites[0]),
			h.COUNT_LINE(12)
		],
		'trailing root close': [...head, ...w, ...rest, close(ROOT)],
		'trailing bundle close': [...head, ...w, ...rest, close(BUNDLE), h.COUNT_LINE(14)],
		'one suite never run': [...head, ...w, ...x, ...tail]
	};
	serialRefuses(variants);
});

test('the serial cohort alone refuses these envelopes', () => {
	const { suites, head, w, x, y, tail, rest, a, b, cases } = parts();
	const good = [...head, ...w, ...rest];
	for (const [label, lines] of Object.entries({
		'suite closed during its last case': [
			...head,
			...w.slice(0, -3),
			...w.slice(-2),
			w.at(-3),
			...rest
		],
		'second root closing': [...good, close(ROOT), h.COUNT_LINE(14)],
		'suite closing without a suite': [...good, close(suites[0])],
		'start over a running case': [
			...head,
			w[0],
			start(a),
			start(b),
			pass(b),
			...cases.slice(4),
			...w.slice(-2),
			...rest
		],
		'case before its suite': [
			...head,
			...cases.slice(0, 2),
			w[0],
			...cases.slice(2),
			...w.slice(-2),
			...rest
		],
		'a case never run': [...head, w[0], ...cases.slice(2), ...w.slice(-2), ...rest],
		'a start with trailing text': [
			...head,
			w[0],
			`${start(a)} x`,
			...cases.slice(1),
			...w.slice(-2),
			...rest
		],
		'a finish with trailing text': [
			...head,
			w[0],
			start(a),
			`${pass(a)} x`,
			...cases.slice(2),
			...w.slice(-2),
			...rest
		]
	}))
		assert(errors(lines).includes('serial-native-cohort'), label);
	for (const line of [open('Other'), close('Other'), start(a), pass(a)])
		assert.deepEqual(errors([...head, ...w, 'x ' + line, ...rest]), [], line);
});

test('a missing root frame is not a Selected run and either status fails', () => {
	for (const needle of [open(ROOT), close(ROOT)])
		assert(errors(PASSING().filter((line) => line !== needle)).includes('selected-root'));
	for (const [swiftStatus, capture] of [
		[3, 0],
		[0, 3]
	])
		assert(judge(PASSING(), swiftStatus, capture).errors.includes('pipeline-status'));
});

test('admitted observations leave the narrative, only as a complete pair', () => {
	const between = (...shapes) => {
		const lines = h.run(COHORT);
		lines.splice(-1, 0, ...shapes);
		return lines;
	};
	// Printed between the root closing and its count, a complete pair is set aside.
	assert.deepEqual(errors(between(...SHAPES)), []);
	const alone = errors(between(SHAPES[0]));
	assert(alone.includes('incomplete-failed-or-skipped'), String(alone));
});

test('an indented observation is not one', () => {
	const result = judge([' ' + SHAPES[0], SHAPES[1], ...h.run(COHORT)]);
	assert.deepEqual(result.errors, ['bounded-argument-observations']);
});

test('a failed or skipped case also breaks the serial cohort', () => {
	for (const verdict of ['failed', 'skipped']) {
		const lines = PASSING();
		const i = at(lines, "' passed (");
		lines[i] = lines[i].replace(' passed ', ` ${verdict} `);
		assert.deepEqual(errors(lines), ['incomplete-failed-or-skipped', 'serial-native-cohort']);
	}
});

test('a suite or the bundle closes once', () => {
	const transcript = () => [...SHAPES, ...h.run(COHORT)];
	// A closing line with the count line XCTest prints after it.
	const closing = (lines, name) => {
		const at = lines.findIndex((line) => line.startsWith(`Test Suite '${name}' passed`));
		return { at, block: lines.slice(at, at + 2) };
	};
	const reopened = transcript();
	const suite = closing(reopened, 'ManagedHTTPWireTests');
	const opening = reopened.find((line) => line.startsWith("Test Suite 'ManagedHTTPWireTests' s"));
	reopened.splice(suite.at + 2, 0, opening, ...suite.block);
	assert.deepEqual(errors(reopened), ['three-complete-native-suites', 'serial-native-cohort']);
	const twice = transcript();
	const bundle = closing(twice, BUNDLE);
	twice.splice(bundle.at + 2, 0, ...bundle.block);
	assert.deepEqual(errors(twice), ['serial-native-cohort']);
});

test('a suite that opens while another never closed is refused', () => {
	const unclosed = [...SHAPES, ...h.run(COHORT)];
	const at = unclosed.findIndex((line) =>
		line.startsWith("Test Suite 'ManagedHTTPWorkerTests' passed")
	);
	unclosed.splice(at, 2);
	assert(errors(unclosed).includes('serial-native-cohort'));
});
