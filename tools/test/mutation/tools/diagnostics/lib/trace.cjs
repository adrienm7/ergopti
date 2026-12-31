// tools/test/mutation/tools/diagnostics/lib/trace.cjs

/**
 * ==============================================================================
 * MODULE: Windows Hook Trace Fixtures
 * DESCRIPTION: A literal passing trace, split by record family. Field order is free.
 * ==============================================================================
 */
'use strict';

const assert = require('node:assert/strict');
const h = require('./harness.cjs');
const { readTrace } = h.fresh('windows/windows_group7_trace.cjs');

const EXPECTED = { samples: 3, sequence: 'ahk-before-native' };
const MARKER = '0x00000000FFC3D42E';
const BACKENDS = ['SendEvent', 'SendInput'];
const CHANNELS = ['hotif', 'down', 'hotkey', 'char', 'up'];

/** The fields each callback channel adds. */
const CHANNEL_FIELDS = {
	hotif: { registered_fixture: 'a', decision: true },
	hotkey: { registered_fixture: 'a' },
	down: { vk: 65, sc: 30 },
	up: { vk: 65, sc: 30 },
	char: { codepoint: 97 }
};

const ahk = (channel, caseId, qpc) => ({
	type: 'ahk',
	sequence: '0',
	qpc: String(qpc),
	channel,
	case_id: caseId,
	...CHANNEL_FIELDS[channel]
});

/** The two emissions and the settled receipt of one case. */
function caseRecords(backend, caseId, first) {
	const row = (type, fields) => ({ type, case_id: caseId, backend, ...fields });
	return [
		row('emission', { phase: 'before', qpc: String(first) }),
		row('emission', { phase: 'after', qpc: String(first + 20) }),
		row('receiving', { value_codepoints: [97], qpc: String(first + 200), settled: true })
	];
}

/** Independent protocol fixture, split by record family. */
function parts(samples = 3, sequence = EXPECTED.sequence) {
	const start = {
		send_marker: MARKER,
		send_level: 31,
		samples,
		fixture_codepoint: 97,
		mode: 'synthetic',
		requested_install_sequence: sequence,
		qpc_frequency: '10000000',
		generation: '1',
		token: '901',
		owner: '8123',
		schema: 1,
		type: 'start'
	};
	const emissions = [];
	const calls = [];
	const native = [];
	let n = 0;
	for (const backend of BACKENDS)
		for (let sample = 1; sample <= samples; sample++) {
			const caseId = `${backend}-${sample}`;
			const first = 1000 + n++ * 1000;
			emissions.push(...caseRecords(backend, caseId, first));
			CHANNELS.forEach((c, i) => calls.push(ahk(c, caseId, first + i + 2)));
			for (const up of [false, true])
				native.push({
					reserved: 0,
					decision: 4,
					message: up ? 257 : 256,
					time: up ? 4294967295 : 0,
					flags: up ? 144 : 16,
					sc: 30,
					vk: 65,
					capture_sequence: '0',
					extra_info: MARKER,
					qpc: String(first + (up ? 10 : 1)),
					sequence: String(native.length + 1),
					type: 'native'
				});
		}
	const page = {
		overflow: 0,
		enabled: 0,
		page_count: native.length,
		page_offset: 0,
		stored: native.length,
		capacity: 256,
		last_sequence: String(native.length),
		first_sequence: '1',
		dropped: '0',
		attempted: String(native.length),
		generation: '1',
		token: '901',
		owner: '8123',
		type: 'page'
	};
	const complete = {
		production_qualified: false,
		physical_qualified: false,
		hook_order_qualified: false,
		hotif_clear: true,
		hotkey_stop: true,
		trace_stop: true,
		inputhook_stop: true,
		native_stop: true,
		type: 'complete'
	};
	return { start, emissions, calls, page, native, complete };
}

/** Serialises the parts, numbering the AHK callbacks in order. */
function encode(p) {
	p.calls.forEach((row, i) => (row.sequence === '0' ? (row.sequence = String(i + 1)) : null));
	return (
		[p.start, ...p.emissions, ...p.calls, p.page, ...p.native, p.complete]
			.map((row) => JSON.stringify(row))
			.join('\n') + '\n'
	);
}
const read = (change, expected = EXPECTED) => {
	const p = parts(expected.samples, expected.sequence);
	change?.(p);
	return readTrace(encode(p), expected);
};
const refused = (change, message = { code: 'ERR_ASSERTION' }, why = String(change)) =>
	assert.throws(() => read(change), message, why);

module.exports = {
	readTrace,
	EXPECTED,
	MARKER,
	BACKENDS,
	CHANNELS,
	ahk,
	parts,
	encode,
	read,
	refused
};
