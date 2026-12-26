// tools/test/test-ci-clock-evidence-bytes.cjs

/**
 * ==============================================================================
 * MODULE: CI Clock Evidence Byte Receiving Test
 * DESCRIPTION:
 * Reads planted files, JSON texts, clock frames and status records, at their
 * exact bounds and one byte beyond, and requires the reason of each refusal.
 *
 * ROOT CAUSE ENCODED:
 * The one test of this receiver refused most spoiled inputs without reading why,
 * so a bound moved by one, or a check removed behind another that still threw,
 * stayed green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const evidence = require('../ci/verdicts/native_http_clock_evidence.cjs');
const { refuses, scratch } = require('./fixtures/planted-clock-evidence.cjs');

if (process.platform === 'win32') {
	console.log('SKIP ci-clock-evidence-bytes: the receiver reads POSIX file facts.');
	process.exit(0);
}

const MAX_FILE = 8388608;
const MAX_JSON = 1048576;
const root = scratch('clock-bytes-');
const json = (text, maximum) => evidence.uniqueJSON(Buffer.from(text), maximum);

/** A sparse file of this size. */
function sized(name, size) {
	const file = path.join(root, name);
	fs.writeFileSync(file, '');
	fs.truncateSync(file, size);
	return file;
}

/** Runs a read while the Nth bigint stat of a kind answers with other fields. */
function withStat(method, file, nth, change, body) {
	const original = fs[method];
	let seen = 0;
	fs[method] = (target, options) => {
		const stat = original(target, options);
		if (!options?.bigint || (method === 'lstatSync' && target !== file) || ++seen !== nth)
			return stat;
		return Object.assign(Object.create(Object.getPrototypeOf(stat)), stat, change(stat));
	};
	try {
		return body();
	} finally {
		fs[method] = original;
	}
}

function regularFileBounds() {
	assert.equal(evidence.regularBytes(sized('largest', MAX_FILE)).length, MAX_FILE);
	const unfit = 'Regular single-name input refused';
	refuses(() => evidence.regularBytes(sized('larger', MAX_FILE + 1)), unfit);
	const plain = sized('plain', 3);
	assert.equal(evidence.regularBytes(plain, 3).length, 3);
	refuses(() => evidence.regularBytes(plain, 2), unfit);
	refuses(() => evidence.regularBytes(root), unfit);
	const twice = sized('twice', 1);
	fs.linkSync(twice, path.join(root, 'twice-again'));
	refuses(() => evidence.regularBytes(twice), unfit);
	const nested = path.join(root, 'real', 'deeper');
	fs.mkdirSync(nested, { recursive: true });
	fs.writeFileSync(path.join(nested, 'inside'), 'x');
	fs.symlinkSync('real', path.join(root, 'alias'));
	refuses(
		() => evidence.regularBytes(path.join(root, 'alias', 'deeper', 'inside')),
		'Directory alias refused'
	);
	refuses(() => evidence.regularBytes(path.join(plain, 'below')), 'Directory alias refused');
}

/** Every fact read again after opening must still be the one first named. */
function regularFileRaces() {
	const file = sized('raced', 4);
	const read = (maximum) => () => evidence.regularBytes(file, maximum);
	const changes = {
		'no longer a file': () => ({ isFile: () => false }),
		'a second name': () => ({ nlink: 2n }),
		'another device': (stat) => ({ dev: stat.dev + 1n }),
		'another file': (stat) => ({ ino: stat.ino + 1n }),
		'a larger size': () => ({ size: 5n })
	};
	for (const [label, change] of Object.entries(changes))
		refuses(
			() => withStat('fstatSync', file, 1, change, read(4)),
			'Input acquisition changed',
			label
		);
	const late = { 'no longer a file': changes['no longer a file'] };
	late['a second name'] = changes['a second name'];
	for (const [label, change] of Object.entries(late))
		for (const [method, nth] of [
			['fstatSync', 2],
			['lstatSync', 2]
		])
			refuses(
				() => withStat(method, file, nth, change, read(4)),
				'Input type/size changed',
				`${method}: ${label}`
			);
	for (const field of ['dev', 'ino', 'size', 'mtimeNs', 'ctimeNs']) {
		const moved = (stat) => ({ [field]: stat[field] + 1n });
		refuses(
			() => withStat('lstatSync', file, 2, moved, read(4)),
			'Input changed while reading',
			'named ' + field
		);
		refuses(
			() =>
				withStat('fstatSync', file, 2, moved, () => withStat('lstatSync', file, 2, moved, read(4))),
			'Input changed while reading',
			'opened ' + field
		);
	}
}

function descriptorIsReleased() {
	const file = sized('released', 2);
	const open = () => fs.readdirSync('/proc/self/fd').length;
	if (!fs.existsSync('/proc/self/fd')) return;
	const before = open();
	evidence.regularBytes(file);
	refuses(
		() =>
			withStat(
				'fstatSync',
				file,
				1,
				() => ({ nlink: 2n }),
				() => evidence.regularBytes(file)
			),
		'Input acquisition changed'
	);
	assert.equal(open(), before, 'a read or a refusal left its descriptor open');
}

function jsonBounds() {
	const string = (length) => '"' + 'a'.repeat(length - 2) + '"';
	assert.equal(json(string(MAX_JSON)).length, MAX_JSON - 2);
	refuses(() => json(string(MAX_JSON + 1)), 'JSON bound refused');
	refuses(() => json('"ab"', 3), 'JSON bound refused');
	refuses(() => evidence.uniqueJSON('1'), 'JSON bound refused');
	assert.throws(() => evidence.uniqueJSON(Buffer.from([0x22, 0xff, 0x22])), TypeError);
	const nested = (levels) => '['.repeat(levels) + '0' + ']'.repeat(levels);
	assert.doesNotThrow(() => json(nested(32)));
	refuses(() => json(nested(33)), 'JSON depth refused');
	assert.equal(json('null'), null);
	assert.equal(json('5'), 5);
	assert.equal(json('true'), true);
}

function jsonGrammar() {
	assert.deepEqual(json(' \t\r\n{ "a" : [ 1 , 2 ] , "b" : { } , "c" : [ ] } '), {
		a: [1, 2],
		b: {},
		c: []
	});
	assert.equal(json('"a b\\"c\\\\"'), 'a b"c\\');
	const refusals = {
		'"a\u0001"': 'JSON control refused',
		'"open': 'JSON string incomplete',
		'"abc\\': 'JSON escape refused',
		'\u00a01': 'JSON token refused',
		'[x]': 'JSON token refused',
		'': 'JSON token refused',
		'{a:1}': 'JSON key refused',
		'{"a":1,"a":2}': 'JSON duplicate field refused',
		'{"a" 1}': 'JSON separator refused',
		'[1 2]': 'JSON collection refused',
		'1 2': 'JSON trailing input refused',
		'{"x":1e999}': 'JSON nonfinite refused'
	};
	for (const [text, reason] of Object.entries(refusals))
		refuses(() => json(text), reason, JSON.stringify(text));
}

const frameOf = (samples, extra = '') =>
	Buffer.from(JSON.stringify({ version: 1, system_uptime: samples }) + extra + '\n');
const sixteen = (value) => Array(16).fill(value);

function frameBounds() {
	const full = (length) => {
		const body = frameOf(sixteen(50.5));
		return frameOf(sixteen(50.5), ' '.repeat(length - body.length));
	};
	assert.equal(full(4096).length, 4096);
	assert.equal(evidence.frame(full(4096), 50, 51).length, 16);
	const raw = 'Clock raw frame refused';
	refuses(() => evidence.frame(full(4097), 50, 51), raw);
	refuses(() => evidence.frame(Buffer.from([0x80, 0x0a]), 50, 51), raw);
	// A lone newline and a DEL byte pass the frame rule; the JSON grammar refuses them.
	refuses(() => evidence.frame(Buffer.from('\n'), 50, 51), 'JSON token refused');
	refuses(() => evidence.frame(Buffer.from([0x7f, 0x0a]), 50, 51), 'JSON token refused');
	refuses(() => evidence.frame('{}\n', 50, 51), raw);
}

function frameSamples() {
	assert.deepEqual(evidence.frame(frameOf(sixteen(50)), 50, 50), sixteen(50));
	assert.equal(evidence.frame(frameOf(sixteen(65)), 50, 65).length, 16);
	assert.equal(evidence.frame(frameOf(sixteen(0.5)), 0.5, 1).length, 16);
	const bracket = 'Clock bracket refused';
	refuses(() => evidence.frame(frameOf(sixteen(0)), 0, 1), bracket);
	refuses(() => evidence.frame(frameOf(sixteen(50)), 50, 66), bracket);
	refuses(
		() => evidence.frame(Buffer.from('{"version":1,"system_uptime":[],"x":1}\n'), 50, 51),
		'Clock grammar refused'
	);
	refuses(
		() => evidence.frame(frameOf(Array(15).fill(50.5)), 50, 51),
		'Exact sixteen samples refused'
	);
	const falling = [...sixteen(50.5).slice(1), 50.25];
	refuses(() => evidence.frame(frameOf(falling), 50, 51), 'Clock sample epoch/order refused');
}

function statusRecords() {
	const record = () => ({
		schema: 1,
		owned_process: { command: 0, capture: 0 },
		public_native: { command: 255, capture: 0 },
		independent_client: { command: 1, capture: 0 }
	});
	const read = (value) => () => evidence.nativeStatuses(Buffer.from(JSON.stringify(value)));
	assert.deepEqual(read(record())(), record());
	const padded = JSON.stringify(record());
	refuses(
		() => evidence.nativeStatuses(Buffer.from(padded + ' '.repeat(4097 - padded.length))),
		'JSON bound refused'
	);
	refuses(read({ ...record(), extra: 1 }), 'Native roster statuses refused');
	refuses(read({ ...record(), schema: 2 }), 'Native status schema refused');
	refuses(
		() => evidence.nativeStatuses(Buffer.from(padded.replace('"schema":1', '"schema":1.0'))),
		'Native status schema refused'
	);
	refuses(
		read({ ...record(), public_native: { command: 0 } }),
		'Native command capture statuses refused'
	);
	for (const bad of [
		{ command: 256, capture: 0 },
		{ command: -1, capture: 0 },
		{ command: 0, capture: 1 }
	])
		refuses(read({ ...record(), independent_client: bad }), 'Native command capture failed');
}

try {
	regularFileBounds();
	regularFileRaces();
	descriptorIsReleased();
	jsonBounds();
	jsonGrammar();
	frameBounds();
	frameSamples();
	statusRecords();
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('OK ci-clock-evidence-bytes');
