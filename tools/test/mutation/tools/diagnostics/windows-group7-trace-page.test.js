// tools/test/mutation/tools/diagnostics/windows-group7-trace-page.test.js

/**
 * ==============================================================================
 * MODULE: Windows Hook Trace Page Tests
 * DESCRIPTION: The native page, its edges and the command line of
 * windows_group7_trace.cjs; no hook or AHK runs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { rel } = require('#paths');
const h = require('./lib/harness.cjs');
const { readTrace, EXPECTED, MARKER, parts, encode, read, refused } = require('./lib/trace.cjs');

test('the page is closed, frozen and complete', () => {
	for (const [key, value] of [
		['type', 'x'],
		['owner', '1'],
		['token', '1'],
		['generation', '2'],
		['dropped', '1'],
		['overflow', 1],
		['enabled', 1],
		['capacity', 255],
		['page_offset', 1],
		['stored', 0],
		['stored', 11],
		['stored', 13],
		['stored', '12'],
		['stored', 257],
		['page_count', 11],
		['attempted', '13'],
		['first_sequence', '0'],
		['last_sequence', '11']
	])
		refused((p) => (p.page[key] = value), undefined, `${key} ${value}`);
	refused((p) => (p.page.extra = 1), /Unexpected or missing/);
	refused((p) => p.native.pop(), /missing or has extra entries/);
	refused(
		(p) => {
			p.page.stored = p.page.page_count = 0;
			p.page.attempted = '0';
			p.native = [];
		},
		{ code: 'ERR_ASSERTION' }
	);
	const shifted = read((p) => {
		p.native.forEach((row, i) => (row.sequence = String(i + 5)));
		p.page.first_sequence = '5';
		p.page.last_sequence = '16';
	});
	assert.equal(shifted.native_observations[11].sequence, '16');
	refused((p) => {
		p.native.forEach((row, i) => (row.sequence = String(i)));
		p.page.first_sequence = '0';
		p.page.last_sequence = '11';
	});
});

/** Pads the first case with down edges up to a full page. */
const stored = (total) => (p) => {
	while (p.native.length < total) p.native.push({ ...p.native[0] });
	p.native.forEach((row, i) => (row.sequence = String(i + 1)));
	p.page.stored = p.page.page_count = total;
	p.page.attempted = p.page.last_sequence = String(total);
};

test('a full page is admitted up to its capacity', () => {
	// 256 entries pass the page checks and fail only on the edges of the case.
	refused(stored(256), /Missing or duplicate actual native edges/);
	refused(stored(257), /^(?!.*actual native edges)/s);
	assert.throws(
		() => read(stored(257)),
		(error) => !/native edges/.test(error.message)
	);
});

test('each native entry is a trusted synthetic edge of its case', () => {
	const at = (index, key, value, message) =>
		refused((p) => (p.native[index][key] = value), message, `${key} ${value}`);
	at(0, 'type', 'x');
	at(0, 'sequence', '2', /append sequence differs/);
	at(1, 'sequence', '3', /append sequence differs/);
	at(0, 'qpc', '999', /outside an owned case/);
	at(0, 'qpc', '1201', /outside an owned case/);
	at(0, 'vk', 66);
	at(0, 'sc', 31);
	for (const key of ['flags', 'time', 'message', 'decision', 'reserved']) {
		at(0, key, -1);
		at(0, key, 0x100000000);
		at(0, key, 0.5);
		at(0, key, '0');
	}
	const flags = /lacks trusted injected flags/;
	at(0, 'flags', 0, flags);
	at(0, 'flags', 18, flags);
	at(0, 'decision', 3, /injected pass provenance/);
	at(0, 'extra_info', '0x0', /SendLevel marker differs/);
	at(0, 'capture_sequence', '1', /physical FIFO capture/);
	at(0, 'reserved', 1);
	at(0, 'message', 258, /Unexpected native key message/);
	at(0, 'flags', 144, /up flag differs/);
	at(1, 'flags', 16, /up flag differs/);
	refused((p) => (p.native[0].extra = 1), /Unexpected or missing/);
	for (const qpc of ['1000', '1200'])
		assert.equal(read((p) => (p.native[0].qpc = qpc)).cases[0].native_edges.length, 2);
});

test('each case owns exactly one down and one up edge', () => {
	refused((p) => (p.native[1].qpc = '2001'), /Missing or duplicate actual native edges/);
	refused((p) => {
		p.native[1].message = 256;
		p.native[1].flags = 16;
	});
	refused((p) => {
		p.native[0].message = 257;
		p.native[0].flags = 144;
	});
});

test('the command line writes one new receipt or names the refusal', (t) => {
	const directory = h.tmp(t);
	const stdout = encode(parts());
	const input = h.write(directory, 'stdout', stdout);
	const out = directory + '/receipt.json';
	const call = (...args) => h.cli('windows/windows_group7_trace.cjs', args);
	const good = call(input, '3', EXPECTED.sequence, out);
	assert.equal(good.status, 0, good.stderr);
	assert.equal(
		good.stdout,
		'Owned synthetic callback trace verified: 6 cases; qualification remains false.\n'
	);
	assert.equal(
		fs.readFileSync(out, 'utf8'),
		JSON.stringify(readTrace(stdout, EXPECTED), null, 2) + '\n'
	);
	const again = call(input, '3', EXPECTED.sequence, out);
	assert.equal(again.status, 1);
	assert.match(again.stderr, /^FAIL hook trace: EEXIST/);
	const short = call(input, '3', EXPECTED.sequence);
	assert.equal(short.status, 1);
	assert(
		short.stderr.startsWith(
			'FAIL hook trace: Use: node windows_group7_trace.cjs stdout samples sequence output'
		),
		short.stderr
	);
});

test('refusals of the page name their cause', () => {
	refused((p) => (p.page.owner = '1'), /Stale page identity\./);
	refused((p) => (p.page.dropped = '1'), /Native observations were dropped\./);
	refused((p) => (p.page.overflow = 1), /Native evidence is incomplete\./);
	refused((p) => (p.page.enabled = 1), /Native session was not frozen\./);
});

test('an empty page is refused before the cases are judged', () => {
	assert.throws(
		() =>
			read((p) => {
				p.native = [];
				p.page.stored = p.page.page_count = 0;
				p.page.attempted = p.page.last_sequence = '0';
			}),
		(error) => error.code === 'ERR_ASSERTION' && !/native edges/.test(error.message)
	);
});

test('the send marker comes from one whole canonical header line', (t) => {
	const header = (text) =>
		t.mock.method(fs, 'readFileSync', (file, encoding) => {
			assert(file.endsWith(rel('ergoptia.windows', 'platform', 'native', 'nav_event_owner.h')));
			assert.equal(encoding, 'utf8');
			return text;
		});
	const define = '#define ERGOPTI_NAV_AHK_SEND_LEVEL_BASE 0x4Du';
	const stdout = encode(parts()).replaceAll(MARKER, '0x000000000000002E');
	const good = header(`// x\n${define}\n// y\n`);
	assert.equal(readTrace(stdout, EXPECTED).cases.length, 6);
	good.mock.restore();
	for (const text of [`// ${define}`, `${define} + 1`, '']) {
		const mock = header(text);
		assert.throws(() => readTrace(stdout, EXPECTED), /Missing canonical native AHK marker\./);
		mock.mock.restore();
	}
});
