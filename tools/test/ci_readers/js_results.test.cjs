// tools/test/ci_readers/js_results.test.cjs

/**
 * ==============================================================================
 * MODULE: JS Feature Journals Refusals Tests
 * DESCRIPTION:
 * lib/js-feature-results.cjs grants the verdict of the JavaScript lots from their journals.
 * Each field of a whole set of journals is changed alone, and the set is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { validateFeatureJournals } = require('../lib/js-feature-results.cjs');

const ADVICE =
	'. Re-run the affected feature lot on this source/run, or start a new complete run. Retained success journals require the exact source, run and canonical inventory, with a valid producer attempt no newer than this receiving attempt.';
const CONTEXT = { platform: 'linux', source: 'a'.repeat(40), run_id: '7', run_attempt: '3' };
const check = (id, feature, ordinal, more = {}) => ({
	id,
	feature,
	ordinal,
	name: `check ${id}`,
	repro: `node ${id}.cjs`,
	...more
});
const INVENTORY = {
	digest: 'd'.repeat(64),
	features: ['beta', 'alpha'],
	checks: [
		check('b1', 'beta', 1),
		check('a1', 'alpha', 2),
		check('a2', 'alpha', 3, { platforms: ['linux'] }),
		check('mac', 'alpha', 4, { platforms: ['darwin'] })
	]
};

/** The journal of a lot whose checks last 2, 4, 6… ms, one after another. */
function journal(feature, checks, attempt = '3') {
	const rows = checks.flatMap((each, at) => {
		const row = {
			ordinal: at + 1,
			check_id: each.id,
			global_ordinal: each.ordinal,
			name: each.name
		};
		return [
			{ type: 'start', ...row },
			{
				type: 'result',
				...row,
				reproduce: each.repro,
				status: 'PASS',
				exit_code: 0,
				signal: null,
				error_code: null,
				duration_ms: 2 * (at + 1)
			}
		];
	});
	const total = checks.length * (checks.length + 1);
	const header = {
		type: 'suite',
		schema_version: 1,
		suite: 'js',
		mode: 'feature',
		feature,
		inventory_sha256: INVENTORY.digest,
		planned_count: checks.length,
		jobs: 1,
		platform: 'linux',
		ci_source_sha: CONTEXT.source,
		ci_run_id: CONTEXT.run_id,
		ci_run_attempt: attempt
	};
	const footer = {
		type: 'complete',
		executed_count: checks.length,
		passed: checks.length,
		failed: 0,
		child_duration_ms: total,
		duration_ms: total + 1
	};
	return [header, ...rows, footer];
}
const whole = () => {
	const [b1, a1, a2] = INVENTORY.checks;
	return { beta: journal('beta', [b1], '1'), alpha: journal('alpha', [a1, a2]) };
};
/** Judges the whole set after a change. */
function judge(change = () => {}, { context = {}, inventory = {} } = {}) {
	const lots = whole();
	const journals = change(lots) ?? [lots.beta, lots.alpha];
	return validateFeatureJournals({ ...INVENTORY, ...inventory }, journals, {
		...CONTEXT,
		...context
	});
}
const refuses = (message, change, given) =>
	assert.throws(() => judge(change, given), { message: message + ADVICE });

test('a whole set is granted, each lot with its own time and attempt', () => {
	const granted = {
		features: [
			{ feature: 'alpha', checks: 2, duration_ms: 7, producer_run_attempt: '3' },
			{ feature: 'beta', checks: 1, duration_ms: 3, producer_run_attempt: '1' }
		],
		checks: 3,
		inventory_sha256: INVENTORY.digest,
		source: CONTEXT.source,
		run_id: '7',
		run_attempt: '3'
	};
	assert.deepEqual(judge(), granted);
	assert.deepEqual(
		judge(({ beta, alpha }) => [alpha, beta]),
		granted
	);
});

test('a lot the plan left out is not waited for, and a narrowed one is held to its checks', () => {
	const [b1, a1] = INVENTORY.checks;
	const { features, checks } = judge(() => [journal('alpha', [a1])], {
		context: { selected: { beta: [], alpha: ['a1'] } }
	});
	assert.deepEqual([checks, features.map(({ feature }) => feature)], [1, ['alpha']]);
	refuses('Missing or extra feature journal', ({ alpha }) => [alpha, journal('beta', [b1])], {
		context: { selected: { beta: [] } }
	});
	refuses('alpha: incomplete planned inventory', undefined, {
		context: { selected: { alpha: ['a1'] } }
	});
	assert.equal(judge(undefined, { context: { selected: { alpha: null } } }).checks, 3);
});

test('the receiving run is known before any journal is read', () => {
	const given = (context) => ({ context });
	for (const platform of ['freebsd', undefined])
		refuses('Invalid execution platform', undefined, given({ platform }));
	for (const source of ['a'.repeat(39), 'a'.repeat(41), 'A'.repeat(40), undefined])
		refuses('Invalid CI source identity', undefined, given({ source }));
	for (const key of ['run_id', 'run_attempt'])
		for (const value of ['0', '01', '', '1x', ' 1', undefined])
			refuses(`Invalid CI ${key}`, undefined, given({ [key]: value }));
	refuses('Invalid actual CI producer or receiving attempt', undefined, given({ run_attempt: 3 }));
	refuses(
		'Invalid actual CI producer or receiving attempt',
		undefined,
		given({ run_attempt: '9'.repeat(17) })
	);
	const inventory = (more) => ({ inventory: more });
	for (const digest of ['d'.repeat(63), 'd'.repeat(65), 'D'.repeat(64), undefined])
		refuses('Invalid inventory digest', undefined, inventory({ digest }));
	for (const features of [[], undefined, 'alpha'])
		refuses('Empty feature inventory', undefined, inventory({ features }));
	refuses(
		'Duplicate inventory feature',
		undefined,
		inventory({ features: ['alpha', 'beta', 'alpha'] })
	);
});

test('there is one journal for each lot', () => {
	const message = 'Missing or extra feature journal';
	refuses(message, ({ alpha }) => [alpha]);
	refuses(message, ({ alpha, beta }) => [alpha, beta, beta]);
	refuses(message, () => 'xx');
	refuses('Unknown or repeated feature journal', ({ alpha }) => [alpha, alpha]);
	refuses('Unknown or repeated feature journal', ({ alpha, beta }) => {
		alpha[0].feature = 'gamma';
		return [beta, alpha];
	});
	for (const cut of [[], [{}, {}, {}], 'xxxx', null])
		refuses('Empty or interrupted feature journal', ({ alpha }) => [cut, alpha]);
});

/** Changes one field of one row of the alpha journal. */
const set =
	(at, key, value) =>
	({ alpha }) => {
		alpha.at(at)[key] = value;
	};

test('the header is of this suite, this source and this run', () => {
	for (const [key, value] of [
		['type', 'start'],
		['schema_version', 2],
		['suite', 'lua']
	])
		refuses('Invalid feature journal header', set(0, key, value));
	refuses('Invalid feature journal header', ({ alpha }) => {
		alpha[0] = null;
	});
	refuses('Unknown or repeated feature journal', set(0, 'mode', 'checks'));
	refuses('alpha: wrong execution platform', set(0, 'platform', 'darwin'));
	refuses('alpha: changed inventory', set(0, 'inventory_sha256', 'e'.repeat(64)));
	for (const [key, value] of [
		['ci_source_sha', 'b'.repeat(40)],
		['ci_run_id', '8'],
		['ci_run_attempt', '4']
	])
		refuses('alpha: wrong source, run or attempt', set(0, key, value));
	for (const value of [null, '0', 1, '1.5'])
		refuses('Invalid actual CI producer or receiving attempt', set(0, 'ci_run_attempt', value));
	for (const value of [1, 3, undefined])
		refuses('alpha: incomplete planned inventory', set(0, 'planned_count', value));
	for (const value of [0, -1, 1.5, '1', undefined])
		refuses('alpha: invalid concurrent worker count', set(0, 'jobs', value));
});

test('a lot with no check of this system is not granted', () => {
	const checks = [INVENTORY.checks[0], INVENTORY.checks[3]];
	refuses(
		'alpha: incomplete planned inventory',
		({ alpha }) => {
			alpha[0].planned_count = 0;
		},
		{ inventory: { checks } }
	);
});

test('every check started and ended once, and passed', () => {
	const rows = 'alpha: missing, repeated or unfinished results';
	refuses(rows, ({ alpha }) => {
		alpha.splice(3, 2);
	});
	refuses(rows, ({ alpha }) => {
		alpha.splice(3, 0, alpha[1]);
	});
	for (const [at, key, value] of [
		[1, 'type', 'result'],
		[2, 'type', 'start'],
		[2, 'type', 'other'],
		[2, 'ordinal', 2],
		[1, 'ordinal', 3],
		[1, 'ordinal', 0]
	])
		refuses(rows, set(at, key, value));
	refuses(rows, ({ alpha }) => {
		alpha[2] = null;
	});
	refuses(rows, ({ alpha }) => {
		[alpha[1], alpha[2]] = [alpha[2], alpha[1]];
	});
	// Two run at once where the run declared one worker.
	refuses(rows, ({ alpha }) => {
		[alpha[2], alpha[3]] = [alpha[3], alpha[2]];
	});
	assert.equal(
		judge(({ alpha }) => {
			alpha[0].jobs = 2;
			[alpha[2], alpha[3]] = [alpha[3], alpha[2]];
		}).checks,
		3
	);
});

test('each row is of the planned check', () => {
	for (const [at, type] of [
		[1, 'start'],
		[2, 'result']
	])
		for (const [key, value] of [
			['check_id', 'b1'],
			['global_ordinal', 1],
			['name', 'other']
		])
			refuses(`alpha: wrong ${type} identity at 1`, set(at, key, value));
	refuses('alpha: wrong result identity at 2', set(4, 'name', 'other'));
	refuses('alpha: changed reproduction command for a1', set(2, 'reproduce', 'other'));
	for (const [key, value] of [
		['status', 'FAIL'],
		['exit_code', 1],
		['exit_code', null],
		['signal', 'SIGTERM'],
		['signal', undefined],
		['error_code', 'ENOENT']
	])
		refuses('alpha: failed or unexecuted check a1', set(2, key, value));
	const [b1, a1] = INVENTORY.checks;
	refuses('alpha: duplicate check a1', ({ beta }) => [beta, journal('alpha', [a1, a1])], {
		inventory: { checks: [b1, a1, a1] }
	});
	for (const value of [-1, NaN, Infinity, '2', null, undefined])
		refuses('alpha: invalid duration for a1', set(2, 'duration_ms', value));
});

test('the last row counts what the journal holds', () => {
	const summary = 'alpha: incomplete or failed terminal summary';
	for (const [key, value] of [
		['type', 'result'],
		['executed_count', 1],
		['passed', 1],
		['failed', 1]
	])
		refuses(summary, set(-1, key, value));
	for (const value of [6.002, 5.998, -6, '6', undefined])
		refuses('alpha: child duration total disagrees', set(-1, 'child_duration_ms', value));
	assert.equal(judge(set(-1, 'child_duration_ms', 6.0005)).checks, 3);
	assert.equal(judge(set(-1, 'child_duration_ms', 5.9995)).checks, 3);
	for (const value of [5.99, -1, '7', undefined])
		refuses('alpha: invalid suite duration', set(-1, 'duration_ms', value));
	assert.equal(judge(set(-1, 'duration_ms', 6)).checks, 3);
	assert.equal(judge(set(-1, 'duration_ms', 5.9995)).checks, 3);
});

test('several workers share the time, but no run is shorter than its longest check', () => {
	const shared =
		(duration) =>
		({ alpha }) => {
			alpha[0].jobs = 2;
			alpha.at(-1).duration_ms = duration;
		};
	assert.equal(judge(shared(4)).checks, 3);
	refuses('alpha: invalid suite duration', shared(3.5));
});

test('a check of a feature the inventory does not list is not lost', () => {
	refuses('Feature union does not cover the inventory', undefined, {
		inventory: { checks: [...INVENTORY.checks, check('c1', 'gamma', 5)] }
	});
});
