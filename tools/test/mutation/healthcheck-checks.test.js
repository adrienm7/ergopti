// tools/test/mutation/healthcheck-checks.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Page Checks Behaviour Tests
 * DESCRIPTION:
 * The bounded checks the diagnostics page runs on its own model: what each one
 * accepts, how a run is scheduled, published and cancelled, the lines the
 * report gains, and the progress the page counts.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadChecks, plain, t } from './lib/healthcheck-scripts.js';

const calls = [];
const page = loadChecks({
	ErgoptiDiagnostics: {
		formatMarkdown: (...args) => {
			calls.push(args);
			return 'REPORT';
		}
	}
});
const checks = page.ErgoptiDiagnosticChecks;

const MODEL_REASON = 'invalid_diagnostic_model';
const ALL = [
	{ id: 'schema_fields', scope: 'model' },
	{ id: 'suites', scope: 'ci', reason: 'not_embedded' },
	{ id: 'redaction', scope: 'export' },
	{ id: 'install', scope: 'ci', reason: 'isolated' }
];

/**
 * Starts the checks over a hand-driven schedule.
 * @param {object} snapshot
 * @param {object} schema Its checks default to ALL.
 * @param {object} [options] redact, rules, host window, and onPublish(id).
 * @returns {object} The run, its queue and what it published.
 */
function start(snapshot, schema, { redact, rules, host = checks, onPublish = () => {} } = {}) {
	const queue = [];
	const published = [];
	const unscheduled = [];
	const run = host.start(
		{ driver: 'linux', extensive: true, ...snapshot },
		{ diagnostic_checks: { items: ALL, redaction_vector: {} }, ...schema },
		rules,
		redact,
		(id, result) => {
			published.push([id, plain(result)]);
			assert.equal(run.results[id], result, 'a published result is already recorded');
			onPublish(id, run);
		},
		(step) => queue.push(step),
		(timer) => unscheduled.push(timer)
	);
	return { run, queue, published, unscheduled };
}

/** The outcome of one check run alone. */
function outcome(id, snapshot, schema, options) {
	const items = [{ id, scope: 's' }];
	const vector = (schema.diagnostic_checks || {}).redaction_vector;
	const { run, queue } = start(
		snapshot,
		{ ...schema, diagnostic_checks: { items, redaction_vector: vector } },
		options
	);
	assert.equal(queue.length, 1);
	queue[0]();
	assert.equal(queue.length, 1, 'the last check schedules nothing');
	const { state, reason } = run.results[id];
	return reason ? `${state}: ${reason}` : state;
}

// ================================
// ================================
// ======= 1/ Schema Fields =======
// ================================
// ================================

const SCHEMA = {
	sections: [
		{ id: 'summary', kind: 'summary' },
		{ id: 'free', kind: 'items' },
		{ id: 'typed', platforms: ['linux', 'macos'], fields: [{ id: 'a' }, { id: 'b' }] },
		{ id: 'mac', platforms: ['macos'], fields: [] }
	]
};

const SECTION_CASES = [
	['every declared section', { free: { any: 1 }, typed: { a: 1, b: 2 } }, 'ok'],
	['a field left out', { free: {}, typed: {} }, 'ok'],
	['a declared section missing', { free: {} }, 'error'],
	['a null section', { free: null, typed: {} }, 'error'],
	['a section that is text', { free: 'x', typed: {} }, 'error'],
	['no section at all', undefined, 'error'],
	['an undeclared section', { free: {}, typed: {}, extra: {} }, 'error'],
	['the section of another driver', { free: {}, typed: {}, mac: {} }, 'error'],
	['a summary the page computes itself', { free: {}, typed: {}, summary: {} }, 'error'],
	['an undeclared field', { free: {}, typed: { a: 1, c: 2 } }, 'error'],
	['a field named like an object member', { free: {}, typed: { toString: 1 } }, 'error']
];

for (const [name, sections, expected] of SECTION_CASES)
	test(`a snapshot with ${name} is ${expected}`, () => {
		assert.equal(outcome('schema_fields', { sections }, SCHEMA), expected);
	});

test('a schema without sections admits none', () => {
	assert.equal(outcome('schema_fields', {}, {}), 'ok');
	assert.equal(outcome('schema_fields', { sections: {} }, {}), 'ok');
	assert.equal(outcome('schema_fields', { sections: { free: {} } }, {}), 'error');
});

// ==================================
// ==================================
// ======= 2/ Probe Inventory =======
// ==================================
// ==================================

const PROBES = {
	probes: { net: {}, disk: { platforms: ['linux'] }, mac: { platforms: ['macos'] } }
};
const STATES = [
	'pending',
	'ok',
	'error',
	'timeout',
	'disabled',
	'unsupported',
	'not_run',
	'cancelled'
];

test('every declared probe answers with a known state', () => {
	const inventory = (probes, schema = PROBES) => outcome('probe_inventory', { probes }, schema);
	const ok = { state: 'ok' };
	for (const state of STATES) assert.equal(inventory({ net: { state }, disk: ok }), 'ok', state);
	assert.equal(inventory({ net: { state: 'odd' }, disk: ok }), 'error');
	assert.equal(inventory({ net: null, disk: ok }), 'error');
	assert.equal(inventory({ net: ok }), 'error');
	assert.equal(inventory({ net: ok, other: ok }), 'error');
	assert.equal(inventory({ net: ok, disk: ok, mac: ok }), 'error');
	assert.equal(inventory(undefined), 'error');
	assert.equal(inventory(undefined, {}), 'ok');
	assert.equal(inventory({ net: ok }, {}), 'error');
});

// ============================
// ============================
// ======= 3/ Redaction =======
// ============================
// ============================

test('the redaction check redacts the synthetic vector with the real rules', () => {
	const vector = { input: 'in', context: { user: 'u' }, expected: 'out' };
	const schema = { diagnostic_checks: { redaction_vector: vector } };
	const rules = ['rule'];
	const asked = [];
	const redact = (answer) => ({
		rules,
		redact: (...args) => {
			asked.push(args);
			return answer;
		}
	});
	assert.equal(outcome('redaction', {}, schema, redact('out')), 'ok');
	assert.deepEqual(asked, [['in', rules, { user: 'u' }]]);
	assert.equal(outcome('redaction', {}, schema, redact('in')), 'error');
	assert.equal(outcome('redaction', {}, schema, { rules }), 'error');
});

// ==========================
// ==========================
// ======= 4/ The Run =======
// ==========================
// ==========================

/** The recorded results before any check ran. */
function initial(state) {
	return {
		schema_fields: { state, reason: 'opt_in_required', scope: 'model' },
		suites: { state: 'not_run', reason: 'not_embedded', scope: 'ci' },
		redaction: { state, reason: 'opt_in_required', scope: 'export' },
		install: { state: 'not_run', reason: 'isolated', scope: 'ci' }
	};
}

test('nothing runs until the user asks for the extensive checks', () => {
	for (const extensive of [false, undefined, 'yes', 0]) {
		const { run, queue, published, unscheduled } = start({ extensive }, {});
		assert.deepEqual(plain(run.results), initial('not_run'));
		assert.equal(run.cancel(), true);
		assert.deepEqual([queue, published, unscheduled], [[], [], []]);
		assert.deepEqual(plain(run.results), initial('not_run'));
	}
});

test('the checks run one per step, the ones the page cannot run stay as they are', () => {
	for (const extensive of [true, 1]) {
		const { run, queue, published, unscheduled } = start({ extensive }, {});
		assert.deepEqual(plain(run.results), initial('pending'));
		assert.equal(queue.length, 1);
		queue[0]();
		const first = { state: 'ok', scope: 'model', ms: 0 };
		assert.deepEqual(published, [['schema_fields', first]]);
		assert.equal(queue.length, 2);
		queue[1]();
		const second = { state: 'error', scope: 'export', ms: 0 };
		assert.deepEqual(published[1], ['redaction', second]);
		assert.equal(queue.length, 3, 'a check remains, though not one the page runs');
		queue[2]();
		assert.equal(queue.length, 3);
		assert.equal(published.length, 2);
		assert.deepEqual(plain(run.results), {
			...initial('pending'),
			schema_fields: first,
			redaction: second
		});
		assert.deepEqual(unscheduled, []);
	}
});

test('a check that throws failed on an invalid model', () => {
	const schema = { sections: [null] };
	assert.equal(outcome('schema_fields', {}, schema), `error: ${MODEL_REASON}`);
});

test('a check named like an object member is not one the page runs', () => {
	const items = [{ id: 'toString', scope: 's', reason: 'r' }];
	const { run } = start({}, { diagnostic_checks: { items } });
	assert.deepEqual(plain(run.results), { toString: { state: 'not_run', reason: 'r', scope: 's' } });
});

test('a check is timed, and a clock set back never gives a negative time', () => {
	const timed = (...clock) => {
		const host = loadChecks({ ErgoptiDiagnostics: { formatMarkdown: () => '' } }, () =>
			clock.shift()
		).ErgoptiDiagnosticChecks;
		const { run, queue } = start({}, {}, { host });
		queue[0]();
		return run.results.schema_fields.ms;
	};
	assert.equal(timed(100, 107), 7);
	assert.equal(timed(100, 90), 0);
});

// ===============================
// ===============================
// ======= 5/ Cancellation =======
// ===============================
// ===============================

test('a cancelled run unschedules its step and records what did not run', () => {
	const { run, queue, published, unscheduled } = start({}, {});
	queue[0]();
	assert.equal(run.cancel(), true);
	assert.deepEqual(unscheduled, [2]);
	const cancelled = { state: 'cancelled', scope: 'export' };
	assert.deepEqual(published.slice(1), [['redaction', cancelled]]);
	const expected = {
		...initial('pending'),
		schema_fields: { state: 'ok', scope: 'model', ms: 0 },
		redaction: cancelled
	};
	assert.deepEqual(plain(run.results), expected);
	assert.equal(run.cancel(), false, 'a run is cancelled once');
	queue[1]();
	assert.deepEqual(plain(run.results), expected, 'a step that still fires does nothing');
	assert.deepEqual([queue.length, published.length, unscheduled.length], [2, 2, 1]);
});

test('a run cancelled by its own result schedules nothing more', () => {
	const cancelOn = (id, run) => id === 'schema_fields' && run.cancel();
	const { queue, published, unscheduled } = start({}, {}, { onPublish: cancelOn });
	queue[0]();
	assert.equal(queue.length, 1);
	assert.deepEqual(
		published.map(([id, result]) => [id, result.state]),
		[
			['schema_fields', 'ok'],
			['redaction', 'cancelled']
		]
	);
	assert.deepEqual(unscheduled, [], 'no step was waiting');
});

// =============================
// =============================
// ======= 6/ The Report =======
// =============================
// =============================

const TITLE = '## healthcheck.deep_tests.title\n\n';
const NO_CHECKS = { diagnostic_checks: {} };

test('the report lists each check with its verdict', () => {
	const item = (id) => ({ id, label: `label.${id}`, scope: 's' });
	const schema = {
		diagnostic_checks: { items: ['ok', 'bad', 'off', 'bare', 'stopped', 'odd', 'none'].map(item) }
	};
	const snapshot = {
		diagnostic_checks: {
			ok: { state: 'ok', reason: 'unused' },
			bad: { state: 'error', reason: 'unused' },
			off: { state: 'not_run', reason: 'not_embedded' },
			bare: { state: 'not_run' },
			stopped: { state: 'cancelled' },
			odd: {}
		}
	};
	const reason = 'healthcheck.deep_tests.reason.';
	const none = `- label.none (none, s): NOT_RUN — ${reason}opt_in_required\n`;
	assert.equal(
		checks.report(snapshot, schema, t),
		`${TITLE}- label.ok (ok, s): PASS\n- label.bad (bad, s): FAIL\n` +
			`- label.off (off, s): NOT_RUN — ${reason}not_embedded\n- label.bare (bare, s): NOT_RUN\n` +
			`- label.stopped (stopped, s): CANCELLED\n- label.odd (odd, s): UNKNOWN\n${none}`
	);
	const only = { diagnostic_checks: { items: [item('none')] } };
	assert.equal(checks.report({}, only, t), TITLE + none);
});

/** The report line of one probe result. */
function probeLine(result) {
	const report = checks.report({ probes: { net: result } }, NO_CHECKS, t);
	const start = `${TITLE}- net (host-probe): `;
	assert.ok(report.startsWith(start) && report.endsWith('\n'), report);
	return report.slice(start.length, -1);
}

test('a probe line carries its facts in one order', () => {
	const result = {
		state: 'timeout',
		ms: 0,
		native_status: -1,
		runtime_pid: 1,
		sender_context: 'driver_spawned',
		qualification_scope: 'local_nonce',
		detail: 'deadline_expired',
		cleanup: 'pending'
	};
	assert.equal(
		probeLine(result),
		'TIMEOUT, 0 ms, native_status=-1, runtime_pid=1, sender_context=driver_spawned, ' +
			'qualification_scope=local_nonce, detail=deadline_expired, cleanup=pending — ' +
			'healthcheck.probe.cleanup_pending'
	);
	assert.equal(probeLine({ state: 'ok', cleanup: 'settled' }), 'OK, cleanup=settled');
	assert.equal(probeLine({ cleanup: 'unknown' }), 'UNKNOWN, cleanup=unknown');
	assert.equal(probeLine({ state: 'ok', cleanup: '/x' }), 'OK, cleanup=unknown');
	assert.equal(probeLine(null), 'ERROR, cleanup=unknown');
});

test('a probe fact outside its grammar is left out', () => {
	const fact = (key, value) => probeLine({ state: 'ok', [key]: value }) !== 'OK, cleanup=unknown';
	const kept = [
		['native_status', -2147483648],
		['native_status', 2147483647],
		['runtime_pid', 1]
	];
	for (const [key, value] of kept)
		assert.equal(probeLine({ state: 'ok', [key]: value }), `OK, ${key}=${value}, cleanup=unknown`);
	for (const value of [-2147483649, 2147483648, 1.5, '5', null])
		assert.equal(fact('native_status', value), false, `native_status ${value}`);
	for (const value of [0, -1, 1.5, '5']) assert.equal(fact('runtime_pid', value), false);
	assert.equal(fact('ms', '5'), false);
	for (const key of ['sender_context', 'qualification_scope', 'detail']) {
		assert.equal(fact(key, 'a_b'), true);
		for (const value of ['', 'A_b', 'a b', 'a_B', '/home/x', ['a_b']])
			assert.equal(fact(key, value), false, `${key} ${value}`);
	}
});

test('the probes of earlier runs follow the current ones', () => {
	const ok = { state: 'ok', cleanup: 'settled' };
	const snapshot = {
		probes: { a: ok },
		retired_probes: [{ probes: { b: ok } }, {}, { probes: { c: ok } }]
	};
	assert.equal(
		checks.report(snapshot, NO_CHECKS, t),
		`${TITLE}- a (host-probe): OK, cleanup=settled\n` +
			'- b (retired-host-probe): OK, cleanup=settled\n- c (retired-host-probe): OK, cleanup=settled\n'
	);
	assert.equal(checks.report({}, NO_CHECKS, t), TITLE);
});

test('the complete report ends with the checks', () => {
	const snapshot = {};
	calls.length = 0;
	const report = page.ErgoptiDiagnostics.formatMarkdown(snapshot, NO_CHECKS, t);
	assert.equal(report, `REPORT\n${TITLE}`);
	assert.deepEqual(calls, [[snapshot, NO_CHECKS, t]]);
});

test('the checks refuse a page without the report model', () => {
	for (const model of [undefined, {}, { formatMarkdown: 'text' }])
		assert.throws(() => loadChecks({ ErgoptiDiagnostics: model }), {
			message: 'Diagnostic checks require the actual report model'
		});
});

// ===============================
// ===============================
// ======= 7/ The Progress =======
// ===============================
// ===============================

test('the progress counts the diagnostics that run and those that ended', () => {
	const snapshot = {
		probes: {
			a: { state: 'pending' },
			b: { state: 'ok' },
			c: { state: 'unsupported' },
			d: null
		},
		diagnostic_checks: {
			e: { state: 'not_run' },
			f: { state: 'error' },
			g: { state: 'pending' },
			h: { state: 'cancelled' }
		}
	};
	assert.deepEqual(plain(checks.progress(snapshot)), { total: 5, completed: 3 });
	assert.deepEqual(plain(checks.progress({ probes: snapshot.probes })), { total: 2, completed: 1 });
	assert.deepEqual(plain(checks.progress({ diagnostic_checks: { f: { state: 'ok' } } })), {
		total: 1,
		completed: 1
	});
	assert.deepEqual(plain(checks.progress({})), { total: 0, completed: 0 });
});
