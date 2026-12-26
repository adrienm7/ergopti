// tools/test/mutation/healthcheck-model-values.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Model Values Behaviour Tests
 * DESCRIPTION:
 * What the diagnostics model reads before it renders: the sections and probes
 * of one driver, the text of every field type, the state of a field its probe
 * fills, the opt-in values it drops, and the report's identity and file name.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadModel, plain, t } from './lib/healthcheck-scripts.js';

const model = loadModel();

// ======================================
// ======================================
// ======= 1/ Sections And Probes =======
// ======================================
// ======================================

test('a driver gets its own sections and fields, with their kind filled in', () => {
	const schema = {
		sections: [
			{ id: 'all' },
			{
				id: 'first',
				platforms: ['linux', 'macos'],
				kind: 'items',
				probe: 'p',
				fields: [{ id: 'a' }, { id: 'b', platforms: ['macos'] }, { id: 'c', platforms: ['linux'] }]
			},
			{ id: 'mac', platforms: ['macos'] }
		]
	};
	const before = plain(schema);
	assert.deepEqual(plain(model.sectionsFor(schema, 'linux')), [
		{ id: 'all', kind: 'fields', fields: [] },
		{
			id: 'first',
			platforms: ['linux', 'macos'],
			kind: 'items',
			probe: 'p',
			fields: [{ id: 'a' }, { id: 'c', platforms: ['linux'] }]
		}
	]);
	assert.deepEqual(schema, before, 'the schema itself is untouched');
});

test('a schema without a list of sections is refused', () => {
	for (const schema of [undefined, null, {}, { sections: {} }])
		assert.throws(() => model.sectionsFor(schema, 'linux'), {
			message: 'diagnostics: the schema has no sections'
		});
});

test('a field names one probe for every driver, or one per driver', () => {
	assert.equal(model.probeFor({ probe: 'net' }, 'linux'), 'net');
	assert.equal(model.probeFor({ probe: { linux: 'a', macos: 'b' } }, 'macos'), 'b');
	assert.equal(model.probeFor({ probe: { linux: 'a' } }, 'macos'), null);
	assert.equal(model.probeFor({ probe: null }, 'linux'), null);
	assert.equal(model.probeFor({}, 'linux'), null);
	const neither = Object.assign(() => {}, { linux: 'a' });
	assert.equal(model.probeFor({ probe: neither }, 'linux'), null);
});

// ===============================
// ===============================
// ======= 2/ Field Values =======
// ===============================
// ===============================

const YES = 'healthcheck.value.yes';
const NO = 'healthcheck.value.no';

const VALUES = [
	['bool', true, YES],
	['bool', 1, YES],
	['bool', false, NO],
	['bool', 0, NO],
	['bool', 'true', NO],
	['bytes', 1073741824, '1.0 GB'],
	['bytes', 1073741823, '1024 MB'],
	['bytes', 16642998272, '15.5 GB'],
	['bytes', 3670016, '4 MB'],
	['bytes', 3565158, '3 MB'],
	['bytes', '12 GB', '12 GB'],
	['seconds', 0, '0s'],
	['seconds', 45.9, '45s'],
	['seconds', 59, '59s'],
	['seconds', 60, '1m 00s'],
	['seconds', 185, '3m 05s'],
	['seconds', 3599, '59m 59s'],
	['seconds', 3600, '1h 00m 00s'],
	['seconds', 7477, '2h 04m 37s'],
	['seconds', 36610, '10h 10m 10s'],
	['seconds', '61', '1m 01s'],
	['seconds', 'soon', '0s'],
	['ms', 12.6, '13 ms'],
	['ms', '7.2', '7 ms'],
	['percent', 12.34, '12.3%'],
	['percent', '12.36', '12.4%'],
	['percent', 80, '80%'],
	['list', ['a', null, 2], 'a, null, 2'],
	['list', ['a'], 'a'],
	['list', [], 'healthcheck.value.none'],
	['list', 'one', 'one'],
	['log', ['first', null], 'first\nnull'],
	['log', [], null],
	['log', 'one line', 'one line'],
	['text', 0, '0'],
	['text', false, 'false'],
	[undefined, 'free', 'free']
];

for (const [type, value, text] of VALUES)
	test(`a ${type} field shows ${JSON.stringify(value)} as ${JSON.stringify(text)}`, () => {
		assert.equal(model.formatValue({ type }, value, t), text);
	});

test('an enum field shows the label of its value', () => {
	const field = { type: 'enum', enum_key: 'healthcheck.engine.' };
	assert.equal(model.formatValue(field, 'kanata', t), 'healthcheck.engine.kanata');
});

test('a missing value has no text, whatever its type', () => {
	for (const type of ['bool', 'seconds', 'list', 'text'])
		for (const value of [undefined, null, ''])
			assert.equal(model.formatValue({ type }, value, t), null);
});

// ================================
// ================================
// ======= 3/ Probed Fields =======
// ================================
// ================================

/** What a probed text field shows for a probe result, with or without a value. */
function shown(result, { value, field = {}, probes = { net: result } } = {}) {
	const snapshot = { driver: 'linux', probes };
	return plain(
		model.fieldDisplay({ id: 'f', type: 'text', probe: 'net', ...field }, { f: value }, snapshot, t)
	);
}

const REASON = 'healthcheck.deep_tests.reason.';
const PROBE_STATES = [
	[undefined, 'healthcheck.probe.pending', 'pending'],
	[null, 'healthcheck.probe.pending', 'pending'],
	[{}, 'healthcheck.probe.pending', 'pending'],
	[{ state: 'pending' }, 'healthcheck.probe.pending', 'pending'],
	[{ state: 'timeout', ms: 1999.6 }, 'healthcheck.probe.timeout(2000)', 'fail'],
	[{ state: 'timeout' }, 'healthcheck.probe.timeout(0)', 'fail'],
	[{ state: 'error', detail: 'refused' }, 'healthcheck.probe.error(refused)', 'fail'],
	[{ state: 'error' }, 'healthcheck.probe.error()', 'fail'],
	[
		{ state: 'not_run', reason: 'not_embedded' },
		`healthcheck.probe.not_run(${REASON}not_embedded)`,
		'muted'
	],
	[{ state: 'not_run' }, `healthcheck.probe.not_run(${REASON}opt_in_required)`, 'muted'],
	[{ state: 'cancelled' }, 'healthcheck.probe.cancelled', 'muted'],
	[{ state: 'disabled' }, 'healthcheck.probe.disabled', 'muted'],
	[{ state: 'unsupported' }, 'healthcheck.probe.unsupported', 'muted'],
	[{ state: 'odd' }, 'healthcheck.value.unknown', 'muted'],
	[{ state: 'ok' }, 'healthcheck.value.unknown', 'muted']
];

for (const [result, text, state] of PROBE_STATES)
	test(`a field without a value says its probe is ${JSON.stringify(result)}`, () => {
		assert.deepEqual(shown(result), { text, state });
	});

test('a snapshot without probes leaves a probed field pending', () => {
	assert.deepEqual(shown(null, { probes: undefined }), {
		text: 'healthcheck.probe.pending',
		state: 'pending'
	});
});

test('a field no probe fills is unknown without a value and plain with one', () => {
	const field = { probe: undefined };
	assert.deepEqual(shown({ state: 'error' }, { field }), {
		text: 'healthcheck.value.unknown',
		state: 'muted'
	});
	assert.deepEqual(shown({ state: 'error' }, { field, value: 'v' }), { text: 'v', state: 'value' });
});

test('a value shows its time only when the probe succeeded and the field asks for it', () => {
	const field = { show_ms: true };
	assert.deepEqual(shown({ state: 'ok', ms: 12.6 }, { field, value: 'v' }), {
		text: 'v (13 ms)',
		state: 'ok'
	});
	const untimed = { text: 'v', state: 'value' };
	assert.deepEqual(shown({ state: 'ok', ms: 12 }, { value: 'v' }), untimed);
	assert.deepEqual(shown({ state: 'ok' }, { field, value: 'v' }), untimed);
	assert.deepEqual(shown({ state: 'ok', ms: '12' }, { field, value: 'v' }), untimed);
	assert.deepEqual(shown({ state: 'pending', ms: 12 }, { field, value: 'v' }), untimed);
	assert.deepEqual(shown(undefined, { field, value: 'v' }), untimed);
});

test('a value whose probe failed is kept and marked', () => {
	const field = { show_ms: true };
	for (const state of ['error', 'timeout'])
		assert.deepEqual(shown({ state, ms: 12 }, { field, value: 'v' }), { text: 'v', state: 'fail' });
});

// ================================
// ================================
// ======= 4/ Opt-In Values =======
// ================================
// ================================

const OPT_IN_SCHEMA = {
	sections: [
		{ id: 'apps', fields: [{ id: 'names', opt_in: true }, { id: 'count' }] },
		{ id: 'devices', opt_in_columns: ['name', 'serial'] },
		{ id: 'columns_only', opt_in_columns: ['name'] },
		{ id: 'items_only' },
		{ id: 'empty', fields: [{ id: 'x', opt_in: true }] },
		{ id: 'text', fields: [{ id: 'length', opt_in: true }] },
		{ id: 'absent', fields: [{ id: 'x', opt_in: true }] }
	]
};

test('opt-in fields and columns are dropped from a copy', () => {
	const snapshot = {
		detailed: true,
		sections: {
			apps: { names: ['Editor'], count: 1 },
			devices: {
				items: [
					{ name: 'n', serial: 's', bus: 'usb' },
					{ name: 'm', bus: 'bt' }
				]
			},
			columns_only: { items: 'none' },
			items_only: { items: [{ name: 'kept' }] },
			empty: null,
			text: 'unread'
		}
	};
	const before = plain(snapshot);
	assert.deepEqual(plain(model.withoutOptIn(snapshot, OPT_IN_SCHEMA)), {
		detailed: false,
		sections: {
			apps: { count: 1 },
			devices: { items: [{ bus: 'usb' }, { bus: 'bt' }] },
			columns_only: { items: 'none' },
			items_only: { items: [{ name: 'kept' }] },
			empty: null,
			text: 'unread'
		}
	});
	assert.deepEqual(snapshot, before, "the host's snapshot is untouched");
});

test('a snapshot without sections only loses its details flag', () => {
	assert.deepEqual(plain(model.withoutOptIn({ detailed: true }, OPT_IN_SCHEMA)), {
		detailed: false
	});
});

// ===============================
// ===============================
// ======= 5/ The Identity =======
// ===============================
// ===============================

test("the report's identity comes from the versions and the system", () => {
	const info = model.reportInfo({
		driver: 'macos',
		generated_at: '2026-11-24T10:20:30.123Z',
		sections: { versions: { ergopti_version: '1.2.3', commit: 'abc' }, system: { os: 'macOS 15' } }
	});
	assert.deepEqual(plain(info), {
		driver: 'macos',
		version: '1.2.3',
		commit: 'abc',
		os: 'macOS 15',
		generated_utc: '2026-11-24T10:20:30.123Z',
		file_stamp: '20261124T102030Z'
	});
	assert.deepEqual(plain(model.issueFields(info)), {
		version: '1.2.3',
		os: 'macOS 15',
		driver: 'macos'
	});
});

test('an empty snapshot still has an identity', () => {
	assert.deepEqual(plain(model.reportInfo({})), {
		driver: 'unknown',
		version: 'unknown',
		commit: '',
		os: 'unknown',
		generated_utc: '',
		file_stamp: ''
	});
});

test('the file name keeps safe characters and replaces each other one by one', () => {
	assert.equal(
		model.fileName({ driver: 'azAZ09._-', version: 'é😀 /1', file_stamp: '2026Z' }),
		'ergopti-diagnostics-azAZ09._--____1-2026Z.md'
	);
});
