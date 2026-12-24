// tools/test/mutation/tools/build/generated-writes.test.js

/**
 * ==============================================================================
 * MODULE: Generated File Writes Mutation Suite
 * DESCRIPTION:
 * Pins the generators' write preload (tools/build/generated-writes.cjs) on real
 * files of a temporary folder: which writes are skipped, which go to Node as
 * they are, and each step of a replacement, its retries and its clean-up.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test, { after } from 'node:test';

import { loadScript } from './lib/load-script.js';

const FOLDER = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'mutation-writes-')));
after(() => fs.rmSync(FOLDER, { recursive: true, force: true }));
const PID = 4242;
let count = 0;

/**
 * Loads the preload over an fs that records its calls.
 * @param {object} [overrides] Functions that replace the real ones.
 * @returns {{write: Function, calls: unknown[][], waits: unknown[][], named: Function}}
 */
function load(overrides = {}) {
	const calls = [];
	const waits = [];
	const fake = {};
	for (const name of [
		'writeFileSync',
		'renameSync',
		'statSync',
		'readFileSync',
		'realpathSync',
		'chmodSync',
		'rmSync'
	]) {
		const run = overrides[name] ?? fs[name];
		fake[name] = (...args) => {
			calls.push([name, ...args]);
			return run(...args);
		};
	}
	loadScript('generated-writes.cjs', {
		modules: { 'node:fs': fake, 'node:path': path },
		globals: {
			process: { pid: PID },
			Atomics: {
				wait: (view, ...rest) =>
					waits.push([view.constructor.name, view.buffer.constructor.name, view.length, ...rest])
			}
		}
	});
	return {
		write: fake.writeFileSync,
		calls,
		waits,
		named: (...names) => calls.filter(([name]) => names.includes(name))
	};
}

/** A new path in the folder, with this content when one is given. */
function file(content) {
	const target = path.join(FOLDER, `file-${++count}`);
	if (content !== undefined) fs.writeFileSync(target, content);
	return target;
}

/** An error as fs throws it. */
function failure(code) {
	return Object.assign(new Error(`refused: ${code}`), { code });
}

test('identical bytes are not written, whatever form they come in', () => {
	const text = 'né\n';
	const encoded = Buffer.from(text);
	const wide = Buffer.concat([Buffer.from('xx'), encoded, Buffer.from('yyy')]);
	for (const [data, ...options] of [
		[text],
		[text, undefined],
		[text, null],
		[text, 'utf8'],
		[text, {}],
		[text, { encoding: 'utf8' }],
		[text, { encoding: undefined }],
		[text, { encoding: null }],
		[encoded.toString('base64'), 'base64'],
		[encoded.toString('base64'), { encoding: 'base64' }],
		[encoded],
		[new Uint8Array(encoded)],
		// A view of a larger buffer is only its own bytes.
		[wide.subarray(2, 2 + encoded.length)],
		[new DataView(wide.buffer, wide.byteOffset + 2, encoded.length)]
	]) {
		const target = file(text);
		const { write, named } = load();
		write(target, data, ...options);
		assert.deepEqual(named('writeFileSync', 'renameSync', 'chmodSync', 'rmSync'), []);
		assert.deepEqual(named('statSync'), [['statSync', target, { throwIfNoEntry: false }]]);
		assert.deepEqual(named('readFileSync'), [['readFileSync', target]]);
	}
});

test('different bytes replace the file through a sibling, keeping its mode', () => {
	for (const [before, next, reads] of [
		['old\n', 'new\n', 1],
		// A file of another size cannot be identical: it is not even read.
		['old\n', 'longer\n', 0],
		['old\n', '', 0],
		['', 'x', 0]
	]) {
		const target = file(before);
		fs.chmodSync(target, 0o751);
		const temporary = `${target}.${PID}.tmp`;
		const { write, named, waits } = load();
		write(target, next);
		assert.equal(fs.readFileSync(target, 'utf8'), next);
		assert.equal(fs.statSync(target).mode & 0o777, 0o751);
		assert.equal(fs.existsSync(temporary), false);
		assert.equal(named('readFileSync').length, reads);
		assert.deepEqual(named('writeFileSync', 'renameSync', 'rmSync'), [
			['writeFileSync', temporary, Buffer.from(next)],
			['renameSync', temporary, target]
		]);
		assert.deepEqual(waits, []);
	}
});

test('a new file is resolved, written whole and given no mode', () => {
	const target = file();
	const { write, named } = load();
	write(path.relative(process.cwd(), target), 'created');
	assert.equal(fs.readFileSync(target, 'utf8'), 'created');
	assert.deepEqual(named('readFileSync', 'realpathSync', 'chmodSync'), []);
	assert.deepEqual(named('renameSync'), [['renameSync', `${target}.${PID}.tmp`, target]]);
});

test('a link stays a link and its target is replaced', () => {
	const target = file('old');
	const link = file();
	fs.symlinkSync(target, link);
	load().write(link, 'new');
	assert.ok(fs.lstatSync(link).isSymbolicLink());
	assert.equal(fs.readFileSync(target, 'utf8'), 'new');
});

test('anything but a whole write to a path is left to Node, unchanged', () => {
	const target = file('same');
	const append = { flag: 'a' };
	const both = { encoding: 'utf8', flag: 'a' };
	const list = ['same'];
	for (const [first, data, options] of [
		[target, 'same', append],
		[target, 'same', both],
		[target, list, undefined],
		[7, 'same', undefined],
		[Buffer.from(target), 'same', undefined]
	]) {
		const { write, calls } = load({ writeFileSync: () => {} });
		write(first, data, options);
		assert.equal(calls.length, 1, 'nothing is looked up before the native write');
		assert.equal(calls[0][0], 'writeFileSync');
		assert.equal(calls[0][1], first);
		assert.equal(calls[0][2], data);
		assert.equal(calls[0][3], options);
	}
});

test('a target that is no regular file is written natively', () => {
	const { write, named } = load({
		writeFileSync: () => {},
		statSync: () => ({ isFile: () => false, size: 4 })
	});
	write('/dev/pipe', 'same', 'utf8');
	assert.deepEqual(named('writeFileSync', 'readFileSync', 'renameSync'), [
		['writeFileSync', '/dev/pipe', 'same', 'utf8']
	]);
});

test('a held target is retried every 50 ms until it is free', () => {
	for (const code of ['EACCES', 'EBUSY', 'EPERM']) {
		const target = file('old');
		let refusals = 3;
		const { write, waits, named } = load({
			renameSync: (from, to) => {
				if (refusals-- > 0) throw failure(code);
				fs.renameSync(from, to);
			}
		});
		write(target, 'new');
		assert.equal(fs.readFileSync(target, 'utf8'), 'new');
		assert.equal(named('renameSync').length, 4);
		assert.deepEqual(waits, Array(3).fill(['Int32Array', 'SharedArrayBuffer', 1, 0, 0, 50]));
		assert.deepEqual(named('rmSync'), []);
	}
});

test('a target still held at the twentieth attempt fails and leaves no temporary file', () => {
	const target = file('old');
	const error = failure('EBUSY');
	const { write, waits, named } = load({
		renameSync: () => {
			if (named('renameSync').length > 25) throw new Error('retried for ever');
			throw error;
		}
	});
	assert.throws(
		() => write(target, 'new'),
		(thrown) => thrown === error
	);
	assert.equal(named('renameSync').length, 20);
	assert.equal(waits.length, 19);
	assert.equal(fs.readFileSync(target, 'utf8'), 'old');
	assert.deepEqual(named('rmSync'), [['rmSync', `${target}.${PID}.tmp`, { force: true }]]);
	assert.equal(fs.existsSync(`${target}.${PID}.tmp`), false);
});

test('any other rename error fails at once', () => {
	const target = file('old');
	const error = failure('EXDEV');
	const { write, waits, named } = load({
		renameSync: () => {
			throw error;
		}
	});
	assert.throws(
		() => write(target, 'new'),
		(thrown) => thrown === error
	);
	assert.equal(named('renameSync').length, 1);
	assert.deepEqual(waits, []);
	assert.equal(fs.existsSync(`${target}.${PID}.tmp`), false);
});

test('a write into a missing folder reports the write, not the clean-up', () => {
	const target = path.join(FOLDER, 'absent', 'file.txt');
	const { write } = load();
	assert.throws(
		() => write(target, 'x'),
		(error) => error.code === 'ENOENT' && error.syscall === 'open'
	);
});
