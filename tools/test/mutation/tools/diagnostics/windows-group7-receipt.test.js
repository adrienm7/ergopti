// tools/test/mutation/tools/diagnostics/windows-group7-receipt.test.js

/**
 * ==============================================================================
 * MODULE: Windows Receiving Receipt Tests
 * DESCRIPTION: The CSV protocol reader and command line of
 * windows_group7_receipt.cjs on literal native output; no Windows input runs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { readReceipt, HEADER, COMPLETE } = h.fresh('windows/windows_group7_receipt.cjs');

const BACKENDS = ['SendEvent', 'SendInput'];
const CASES = ['long-text', 'unicode-text', 'clipboard-paste'];
const EXPECTED = { samples: 3, mode: 'idle', sequence: 'ahk-before-native' };

/** Native stdout for the given parameters; row() may rewrite one row's fields. */
function output(expected = EXPECTED, row = (f) => f) {
	const count = expected.mode === 'idle' ? '0' : '6';
	const rows = [];
	for (const backend of BACKENDS)
		for (const kind of CASES)
			for (let i = 1; i <= expected.samples; i++)
				rows.push(
					row(
						[
							backend,
							kind,
							String(i),
							'1.0000',
							`${i}.5000`,
							count,
							count,
							expected.mode,
							expected.sequence
						],
						rows.length
					).join(',')
				);
	return [HEADER, ...rows, COMPLETE, ''].join('\n');
}
/** Sets fields of the first row only. */
const first = (values, expected = EXPECTED) =>
	output(expected, (fields, i) => {
		if (i === 0) for (const [k, v] of Object.entries(values)) fields[k] = v;
		return fields;
	});
const refused = (stdout, message, expected = EXPECTED) =>
	assert.throws(() => readReceipt(stdout, expected), message);

test('the protocol lines are exact', () => {
	assert.equal(
		HEADER,
		'backend,case,sample,send_ms,receive_ms,queued,replayed,mode,install_sequence'
	);
	assert.equal(
		COMPLETE,
		'COMPLETE exact native Edit receiving; production and physical hook order remain unqualified.'
	);
});

test('complete observations are summarised per backend and case', () => {
	const expected = { samples: 4, mode: 'idle', sequence: 'native-before-ahk' };
	// Unsorted receive times: median is the upper middle, numeric order.
	const times = ['10.0000', '9.0000', '100.0000', '2.0000'];
	const result = readReceipt(
		output(expected, (f) => {
			f[4] = times[Number(f[2]) - 1];
			return f;
		}),
		expected
	);
	const { groups, ...head } = result;
	assert.deepEqual(head, {
		schema_version: 1,
		mode: 'idle',
		requested_install_sequence: 'native-before-ahk',
		qualification: 'native-owned-edit-primitives-only',
		production_qualified: false,
		physical_hook_order_qualified: false,
		simultaneous_physical_typing_qualified: false,
		production_backend_policy_changed: false
	});
	assert.deepEqual(
		groups.map((g) => [g.backend, g.case]),
		BACKENDS.flatMap((b) => CASES.map((c) => [b, c]))
	);
	assert.deepEqual(groups[0], {
		backend: 'SendEvent',
		case: 'long-text',
		samples: times.map((t, i) => ({
			sample: i + 1,
			send_ms: 1,
			receive_ms: Number(t),
			captured: 0,
			replayed: 0
		})),
		receive_median_ms: 10,
		receive_max_ms: 100
	});
});

test('physical mode records the captured edges and CRLF output is accepted', () => {
	const expected = { ...EXPECTED, mode: 'physical' };
	const result = readReceipt(output(expected).replace(/\n/g, '\r\n'), expected);
	assert.equal(result.mode, 'physical');
	assert.deepEqual(result.groups[5].samples[2], {
		sample: 3,
		send_ms: 1,
		receive_ms: 3.5,
		captured: 6,
		replayed: 6
	});
	assert.equal(result.groups[0].receive_median_ms, 2.5);
	// The final newline is optional.
	assert.equal(readReceipt(output().slice(0, -1), EXPECTED).groups.length, 6);
});

test('supervisor parameters are closed', () => {
	for (const samples of [3, 100]) {
		const expected = { ...EXPECTED, samples };
		assert.equal(readReceipt(output(expected), expected).groups[0].samples.length, samples);
	}
	for (const samples of [2, 101, 3.5, '3']) {
		const expected = { ...EXPECTED, samples };
		refused(output(expected), { code: 'ERR_ASSERTION' }, expected);
	}
	for (const change of [{ mode: 'busy' }, { sequence: 'other' }]) {
		const expected = { ...EXPECTED, ...change };
		refused(output(expected), { code: 'ERR_ASSERTION' }, expected);
	}
});

test('the envelope needs the header, the completion and every row', () => {
	refused(output().replace(HEADER, HEADER + 'x'), /Missing exact CSV protocol header/);
	refused(
		output().replace(COMPLETE, 'RETAINED'),
		/Missing native retirement\/completion acknowledgement/
	);
	refused(output() + '\n', /Missing native retirement/);
	const lines = output().split('\n');
	refused(lines.toSpliced(1, 1).join('\n'), /Missing or extra observations/);
	refused(lines.toSpliced(1, 0, lines[1]).join('\n'), /Missing or extra observations/);
});

test('each row has nine fields in the expected identity and order', () => {
	const row = (change) => output(EXPECTED, (f, i) => (i === 0 ? change(f) : f));
	refused(
		row((f) => f.slice(0, 8)),
		/Malformed receiving row/
	);
	refused(
		row((f) => [...f, 'x']),
		/Malformed receiving row/
	);
	for (const [index, value] of [
		[0, 'SendInput'],
		[1, 'unicode-text'],
		[2, '2'],
		[2, '01'],
		[7, 'physical'],
		[8, 'native-before-ahk']
	])
		refused(first({ [index]: value }), /Observation identity\/order changed/);
});

test('measurements are four decimal places and coherent', () => {
	for (const value of ['1.000', '1.00000', '1', 'x1.0000', '1.0000x', '-1.0000', '.0000', 'NaN']) {
		refused(first({ 3: value }), /Invalid elapsed measurement/);
		refused(first({ 4: value }), /Invalid elapsed measurement/);
	}
	const huge = '9'.repeat(400) + '.0000';
	refused(first({ 4: huge }), /Elapsed measurements are not coherent/);
	refused(first({ 3: huge, 4: huge }), /Elapsed measurements are not coherent/);
	refused(first({ 3: '2.0000', 4: '1.9999' }), /Elapsed measurements are not coherent/);
	const equal = readReceipt(first({ 3: '12.3456', 4: '12.3456' }), EXPECTED);
	assert.equal(equal.groups[0].samples[0].send_ms, 12.3456);
});

test('capture counts are canonical, acknowledged and bounded per mode', () => {
	for (const value of ['01', '1.0', '-1', 'x', '', ' 0', '0 ', 'x0', '0x']) {
		refused(first({ 5: value }), /Invalid capture count/);
		refused(first({ 6: value }), /Invalid capture count/);
	}
	const big = '9007199254740993';
	refused(first({ 5: big, 6: big }), /Capture count overflow/);
	refused(first({ 6: '1' }), /Unacknowledged capture debt/);
	refused(first({ 5: '10', 6: '10' }), /Idle mode claims physical input/);
	const physical = { ...EXPECTED, mode: 'physical' };
	const counts = (n) => first({ 5: String(n), 6: String(n) }, physical);
	for (const n of [6, 10, 8192])
		assert.equal(readReceipt(counts(n), physical).groups[0].samples[0].captured, n);
	for (const n of [0, 5, 8193])
		refused(counts(n), /Missing bounded physical capture edges/, physical);
});

test('the command line writes the receipt or names the refusal', (t) => {
	const directory = h.tmp(t);
	const input = h.write(directory, 'stdout', output());
	const out = directory + '/receipt.json';
	const call = (...args) => h.cli('windows/windows_group7_receipt.cjs', args);
	const good = call(input, '3', 'idle', 'ahk-before-native', out);
	assert.equal(good.status, 0, good.stderr);
	assert.equal(
		fs.readFileSync(out, 'utf8'),
		JSON.stringify(readReceipt(output(), EXPECTED), null, 2) + '\n'
	);
	const bad = call(input, '4', 'idle', 'ahk-before-native', directory + '/no');
	assert.equal(bad.status, 1);
	assert.match(bad.stderr, /^Missing or extra observations/);
	const short = call(input, '3', 'idle', 'ahk-before-native');
	assert.equal(short.status, 1);
	assert(
		short.stderr.startsWith(
			'Use: node windows_group7_receipt.cjs stdout samples mode sequence output\n'
		),
		short.stderr
	);
	assert(!fs.existsSync(directory + '/no'));
});

test('either count alone may overflow', () => {
	const big = '9007199254740993';
	for (const index of [5, 6]) refused(first({ [index]: big }), /Capture count overflow/);
});
