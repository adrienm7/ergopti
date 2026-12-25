// tools/test/mutation/tools/diagnostics/windows-group7-trace.test.js

/**
 * ==============================================================================
 * MODULE: Windows Hook Trace Reader Tests
 * DESCRIPTION: The records, emissions, callbacks and cohorts read by
 * windows_group7_trace.cjs; no hook or AHK runs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const {
	readTrace,
	EXPECTED,
	CHANNELS,
	ahk,
	parts,
	encode,
	read,
	refused
} = require('./lib/trace.cjs');

test('a complete trace yields the exact unqualified evidence', () => {
	const p = parts();
	const stdout = encode(p);
	const { ahk_observations, native_observations, cases, ...head } = readTrace(stdout, EXPECTED);
	assert.deepEqual(head, {
		schema_version: 1,
		mode: 'synthetic',
		requested_install_sequence: 'ahk-before-native',
		qualification: 'synthetic-owned-receiver-callback-observations-only',
		hook_order_qualified: false,
		physical_qualified: false,
		production_qualified: false,
		ahk_attribution_semantics: 'owned-case-and-qpc-window',
		native_sequence_semantics: 'append-completion-order',
		native_qpc_semantics: 'hook-entry-time',
		owner: '8123',
		token: '901',
		generation: '1',
		qpc_frequency: '10000000'
	});
	assert.deepEqual(ahk_observations, p.calls);
	assert.deepEqual(native_observations, p.native);
	assert.equal(cases.length, 6);
	assert.deepEqual(cases[3], {
		case_id: 'SendInput-1',
		backend: 'SendInput',
		first: '4000',
		last: '4200',
		ahk_channels: { hotif: 1, hotkey: 1, down: 1, char: 1, up: 1 },
		native_edges: p.native.slice(6, 8),
		ahk_callback_status: 'PASS',
		ahk_callback_reason: 'complete_actual_callback_cohort'
	});
	const crlf = readTrace(stdout.replace(/\n/g, '\r\n'), EXPECTED);
	assert.equal(crlf.cases.length, 6);
});

test('supervisor parameters are closed', () => {
	for (const samples of [3, 20])
		assert.equal(read(null, { samples, sequence: 'native-before-ahk' }).cases.length, samples * 2);
	for (const expected of [
		{ samples: 2, sequence: 'ahk-before-native' },
		{ samples: 21, sequence: 'ahk-before-native' },
		{ samples: 3.5, sequence: 'ahk-before-native' },
		{ samples: 3, sequence: 'other' }
	])
		assert.throws(() => read(null, expected), { code: 'ERR_ASSERTION' });
});

test('the text is bounded, newline terminated JSON objects', () => {
	const good = encode(parts());
	const refuse = (text, message) => assert.throws(() => readTrace(text, EXPECTED), message);
	refuse(good.slice(0, -1), /requires a final newline/);
	refuse('\n', /Missing trace protocol/);
	refuse('{}\n', /Missing trace protocol/);
	refuse('{}\n{}\n', /Unexpected or missing trace fields/);
	const lines = good.split('\n');
	for (const value of ['null', '[]', '1', '"x"'])
		refuse([value, ...lines.slice(1)].join('\n'), { code: 'ERR_ASSERTION' });
	const pad = (size) => good.replace('{', '{' + ' '.repeat(size - Buffer.byteLength(good)));
	assert.equal(readTrace(pad(1048576), EXPECTED).cases.length, 6);
	refuse(pad(1048577), /Trace protocol exceeds its bound/);
});

test('field names are canonical and unique', () => {
	const good = encode(parts());
	const refuse = (from, to, message) =>
		assert.throws(() => readTrace(good.replace(from, to), EXPECTED), message, to);
	refuse('{', '{"type":"start",', /Duplicate trace field/);
	refuse('"schema":1', '"schema" : 1,"schema":1', /Duplicate trace field/);
	refuse('"schema":1', '"Schema":1', /Noncanonical trace field spelling/);
	refuse('"schema":1', '"sche-ma":1', /Noncanonical trace field spelling/);
	refuse('"schema":1', '"sch\\u0065ma":1', /Noncanonical trace field spelling/);
	refuse('"schema":1', '"schema1":1', /Noncanonical trace field spelling/);
	// One name hidden by a repeat keeps the key count but not the uniqueness.
	refuse('"owner":"8123"', '"owner":"\\":\\"","owner":"8123"', /Duplicate trace field/);
});

test('the start record is closed and exact', () => {
	for (const [key, value] of [
		['type', 'other'],
		['schema', 2],
		['mode', 'physical'],
		['fixture_codepoint', 98],
		['samples', 4],
		['requested_install_sequence', 'native-before-ahk'],
		['send_level', 30],
		['send_marker', '0x00000000FFC3D42F']
	])
		refused((p) => (p.start[key] = value), undefined, key);
	for (const key of ['owner', 'token', 'generation', 'qpc_frequency']) {
		refused((p) => (p.start[key] = '0'), undefined, key);
		refused((p) => (p.start[key] = 5), /must retain its decimal string/, key);
		refused((p) => (p.start[key] = '01'), /Malformed UInt64/, key);
		refused((p) => (p.start[key] = 'x1'), /Malformed UInt64/, key);
		refused((p) => (p.start[key] = '1x'), /Malformed UInt64/, key);
		refused((p) => (p.start[key] = '18446744073709551616'), /UInt64 overflow/, key);
	}
	refused((p) => (p.start.extra = 1), /Unexpected or missing/);
	const widest = read((p) => {
		p.start.qpc_frequency = '18446744073709551615';
	});
	assert.equal(widest.qpc_frequency, '18446744073709551615');
});

test('the completion acknowledges every owner and grants nothing', () => {
	refused((p) => (p.complete.type = 'x'), /Missing natural cleanup/);
	for (const key of ['native_stop', 'inputhook_stop', 'trace_stop', 'hotkey_stop', 'hotif_clear'])
		refused((p) => (p.complete[key] = false), /Diagnostic owner remains live/, key);
	for (const key of ['hook_order_qualified', 'physical_qualified', 'production_qualified'])
		refused((p) => (p.complete[key] = true), /cannot grant native production/, key);
	refused((p) => (p.complete.extra = 1), /Unexpected or missing/);
});

test('emissions and receipts keep identity, order and interval', () => {
	const order = /Emission identity\/order differs/;
	for (const index of [0, 1]) {
		for (const [key, value] of [
			['type', 'x'],
			['case_id', 'SendEvent-2'],
			['backend', 'SendInput'],
			['phase', index === 0 ? 'after' : 'before']
		])
			refused((p) => (p.emissions[index][key] = value), order, key);
		refused((p) => (p.emissions[index].extra = 1), /Unexpected or missing/);
	}
	for (const [key, value] of [
		['type', 'x'],
		['case_id', 'SendEvent-2'],
		['backend', 'SendInput']
	])
		refused((p) => (p.emissions[2][key] = value), undefined, key);
	refused((p) => (p.emissions[2].extra = 1), /Unexpected or missing/);
	for (const value of [[98], [97, 97], []])
		refused((p) => (p.emissions[2].value_codepoints = value), /changed or duplicated input/);
	refused((p) => (p.emissions[2].settled = 1));
	const interval = /Invalid case QPC interval/;
	refused((p) => (p.emissions[0].qpc = '0'), interval);
	refused((p) => (p.emissions[0].qpc = '1021'), interval);
	refused((p) => (p.emissions[2].qpc = '1020'), interval);
	const tight = read((p) => {
		p.emissions[1].qpc = '1000';
	});
	assert.equal(tight.cases[0].first, '1000');
	const overlap = /Case windows overlap/;
	refused((p) => (p.emissions[0 + 3].qpc = '1200'), overlap);
	refused((p) => (p.emissions[0 + 3].qpc = '1199'), overlap);
});

test('AHK callbacks are typed, sequenced and inside their case', () => {
	const call = (p, channel) => p.calls.find((row) => row.channel === channel);
	for (const channel of CHANNELS) {
		refused((p) => (call(p, channel).extra = 1), /Unexpected or missing/);
		refused((p) => delete call(p, channel).qpc, /Unexpected or missing/);
	}
	refused((p) => (p.calls[1].sequence = '1'), /missing or duplicated/);
	refused((p) => (p.calls[0].sequence = '2'), /missing or duplicated/);
	refused((p) => (call(p, 'char').channel = 'other'), undefined);
	refused((p) => {
		const row = call(p, 'hotkey');
		row.channel = 'other';
		delete row.registered_fixture;
	}, /Unknown AHK callback/);
	for (const channel of ['down', 'up']) {
		refused((p) => (call(p, channel).vk = 66));
		refused((p) => (call(p, channel).sc = 31));
	}
	for (const channel of ['hotif', 'hotkey'])
		refused((p) => (call(p, channel).registered_fixture = 'b'));
	refused((p) => (call(p, 'char').codepoint = 98));
	refused((p) => (call(p, 'hotif').decision = false));
	refused((p) => (p.calls[0].case_id = 'x'), /belongs to an unknown case/);
	const outside = /lies outside its owned case/;
	refused((p) => (p.calls[0].qpc = '999'), outside);
	refused((p) => (p.calls[0].qpc = '1201'), outside);
	for (const qpc of ['1000', '1200'])
		assert.equal(read((p) => (p.calls[0].qpc = qpc)).cases.length, 6);
});

test('the AHK evidence is bounded', () => {
	const extra = (total) => (p) => {
		while (p.calls.length < total) p.calls.push(ahk('hotif', 'SendEvent-1', 1005));
	};
	assert.equal(read(extra(256)).cases[0].ahk_channels.hotif, 227);
	refused(extra(257), /AHK evidence overflow/);
});

test('callback cohorts are complete for SendEvent and all or none for SendInput', () => {
	const without = (predicate) => (p) => (p.calls = p.calls.filter((row) => !predicate(row)));
	const absent = read(without((row) => row.case_id === 'SendInput-1'));
	assert.equal(absent.cases[3].ahk_callback_status, 'UNRUN');
	assert.equal(absent.cases[3].ahk_callback_reason, 'sendinput_ahk_callbacks_not_observed');
	assert.equal(absent.cases[4].ahk_callback_status, 'PASS');
	refused(
		without((row) => row.case_id === 'SendEvent-1'),
		/Missing actual hotif callback: SendEvent-1/
	);
	for (const channel of CHANNELS) {
		refused(
			without((row) => row.case_id === 'SendInput-1' && row.channel === channel),
			new RegExp(`Missing actual ${channel} callback: SendInput-1`)
		);
		const twice = (p) => p.calls.push(ahk(channel, 'SendInput-3', 6005));
		if (channel === 'hotif') assert.equal(read(twice).cases[5].ahk_channels.hotif, 2);
		else refused(twice, new RegExp(`Duplicate ${channel} callback`));
	}
});

test('a trace without its native page is refused by name', () => {
	const p = parts();
	p.calls.forEach((row, index) => (row.sequence = String(index + 1)));
	const rows = [p.start, ...p.emissions, ...p.calls, p.complete];
	const text = rows.map((row) => JSON.stringify(row)).join('\n') + '\n';
	assert.throws(() => readTrace(text, EXPECTED), {
		code: 'ERR_ASSERTION',
		message: 'The trace ends before the native page.'
	});
});
