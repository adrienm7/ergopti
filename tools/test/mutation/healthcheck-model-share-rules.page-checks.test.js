// tools/test/mutation/healthcheck-model-share-rules.page-checks.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Model Page Check Records Behaviour Tests
 * DESCRIPTION:
 * The page-check records the model rebuilds under the sharing policy, or
 * refuses.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadModel, plain } from './lib/healthcheck-scripts.js';

const model = loadModel();

// ==============================
// ==============================
// ======= 1/ Page Checks =======
// ==============================
// ==============================

/** The sharing rule of one page check. */
function checkRule(state = {}) {
	return {
		kind: 'object',
		fields: {
			scope: { kind: 'enum', values: ['model'] },
			state: {
				kind: 'enum',
				values: ['pending', 'ok', 'error', 'not_run', 'cancelled'],
				...state
			},
			reason: {
				kind: 'enum',
				values: ['opt_in_required', 'invalid_diagnostic_model', 'not_embedded']
			},
			ms: { kind: 'integer', minimum: 0 }
		}
	};
}

const CHECK_FIELDS = {
	fields: checkRule(),
	suites: checkRule(),
	lenient: checkRule({ default: 'ok' })
};

/** The schema of the page checks: one the page runs, one only CI does. */
function checkSchema(items) {
	return {
		diagnostic_checks: { items },
		share_policy: {
			projection: {
				fields: { page_check_observations: { fields: { results: { fields: CHECK_FIELDS } } } }
			}
		}
	};
}

const RUN = { id: 'fields', scope: 'model' };
const CI_ONLY = { id: 'suites', scope: 'model', reason: 'not_embedded' };
const NOT_EMBEDDED = { state: 'not_run', scope: 'model', reason: 'not_embedded' };

/** The rebuilt record of one check. */
function observed(row, spec = RUN) {
	return plain(model.pageCheckObservations({ [spec.id]: row }, checkSchema([spec])));
}

/** A record of the check, in its declared scope. */
function record(state, rest = {}) {
	return { state, scope: 'model', ...rest };
}

test('the records of a finished run are rebuilt and stay unqualified', () => {
	const results = { fields: record('ok', { ms: 4 }), suites: NOT_EMBEDDED };
	const rebuilt = model.pageCheckObservations(results, checkSchema([RUN, CI_ONLY]));
	assert.deepEqual(plain(rebuilt), {
		source: 'installed_page_reported',
		qualification: 'unqualified',
		results
	});
	assert.notEqual(rebuilt.results.fields, results.fields, 'the record is a copy');
});

test('every outcome the page can record is accepted', () => {
	const invalid = { reason: 'invalid_diagnostic_model', ms: 0 };
	const rows = [
		record('ok', { ms: 0 }),
		record('ok', invalid),
		record('error', { ms: 3 }),
		record('error', invalid),
		record('pending', { reason: 'opt_in_required' }),
		record('not_run', { reason: 'opt_in_required' }),
		record('cancelled')
	];
	for (const row of rows) assert.deepEqual(observed(row).results, { fields: row });
});

test('records that are no map are refused', () => {
	const rows = { fields: record('ok', { ms: 1 }) };
	for (const results of [
		undefined,
		null,
		'x',
		Object.assign([], rows),
		Object.assign(() => {}, rows)
	])
		assert.throws(() => model.pageCheckObservations(results, checkSchema([RUN])), {
			message: 'Invalid page check records'
		});
});

test('a record of another shape or scope is refused', () => {
	const row = record('ok', { ms: 1 });
	const refused = [
		undefined,
		null,
		'x',
		Object.assign([], row),
		Object.assign(() => {}, row),
		{ ...row, scope: 'other' },
		{ ...row, path: '/home/x' }
	];
	for (const bad of refused)
		assert.throws(() => observed(bad), { message: 'Invalid page check record' });
});

test('a record with a value outside the sharing policy is refused', () => {
	const refused = [
		{ scope: 'model', reason: 'opt_in_required' },
		record('odd', { reason: 'opt_in_required' }),
		record('ok', { ms: -1 }),
		record('ok', { ms: 1, reason: '/home/x' })
	];
	for (const bad of refused)
		assert.throws(() => observed(bad), { message: 'Invalid page check value' });
	const lenient = { id: 'lenient', scope: 'model' };
	assert.throws(() => observed(record('odd', { ms: 1 }), lenient), {
		message: 'Invalid page check value'
	});
	const elsewhere = { id: 'fields', scope: 'undeclared' };
	assert.throws(() => observed({ state: 'ok', scope: 'undeclared', ms: 1 }, elsewhere), {
		message: 'Invalid page check value'
	});
});

test('a record that contradicts itself is refused', () => {
	const refused = [
		record('ok'),
		record('error'),
		record('ok', { ms: 1, reason: 'opt_in_required' }),
		record('error', { ms: 1, reason: 'not_embedded' }),
		record('pending', { reason: 'opt_in_required', ms: 1 }),
		record('pending'),
		record('not_run', { reason: 'not_embedded' }),
		record('cancelled', { ms: 1 }),
		record('cancelled', { reason: 'opt_in_required' })
	];
	for (const bad of refused)
		assert.throws(() => observed(bad), { message: 'Invalid page check outcome' });
	const suites = [
		record('ok', { reason: 'not_embedded' }),
		record('not_run', { reason: 'opt_in_required' }),
		record('not_run'),
		{ ...NOT_EMBEDDED, ms: 1 }
	];
	for (const bad of suites)
		assert.throws(() => observed(bad, CI_ONLY), { message: 'Invalid page check outcome' });
});

test('a record of a check the schema does not declare is refused', () => {
	const results = { fields: record('ok', { ms: 1 }), extra: record('ok', { ms: 1 }) };
	assert.throws(() => model.pageCheckObservations(results, checkSchema([RUN])), {
		message: 'Unknown page check'
	});
});
