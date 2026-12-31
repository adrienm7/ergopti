// tools/test/outside_lots/releases/runs/updater_archive_receipt.test.cjs

/**
 * ==============================================================================
 * MODULE: Updater Archive Receipt Test
 * DESCRIPTION:
 * What the native run of an archive update reads by itself: the fifteen checks of its
 * three cases, the inventory of a build and its bounds, and the place a refusal is
 * told from.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { sha256 } = require('../../support/native_run_world.cjs');
const { RUNNER, transcript } = require('../../support/updater_archive_world.cjs');

test('the cause of a refusal names its check, on one line', () => {
	const { refusalSite } = require(RUNNER);
	const error = (message, ...frames) =>
		Object.assign(new Error(message), { stack: [`Error: ${message}`, ...frames].join('\n') });
	const place = (name) => `    at check (/r/tools/test/${name}:12:3)`;
	const thrower = '    at refused (/r/tools/test/a.cjs:1:1)';
	assert.equal(
		refusalSite(error('no', thrower, '    at other (/x/y.cjs:1:1)', place('b.cjs'))),
		'no at b.cjs:12'
	);
	assert.equal(refusalSite(error('no', '    at C:\\r\\tools\\test\\c.cjs:9:3')), 'no at c.cjs:9');
	assert.equal(refusalSite(error('one\r\ntwo')), 'one two');
	assert.equal(refusalSite(error('x'.repeat(300))), 'x'.repeat(200));
	assert.equal(refusalSite(Object.assign(error('no'), { stack: undefined })), 'no');
	for (const reason of ['text', undefined]) assert.equal(refusalSite(reason), 'non-Error refusal');
});

test('the inventory of a payload names every file, its rights and its content', () => {
	const { payloadInventory } = require(RUNNER);
	const { mkdtempSync, rmSync } = fs;
	const folder = mkdtempSync(path.join(require('node:os').tmpdir(), 'ergopti-payload-'));
	try {
		const at = (...names) => path.join(folder, ...names);
		fs.mkdirSync(at('b'));
		for (const [name, mode] of [
			['b/x.lua', 0o755],
			['b.txt', 0o644],
			['é\u007f.txt', 0o600]
		]) {
			fs.writeFileSync(at(name), name);
			fs.chmodSync(at(name), mode);
		}
		let asked = 0;
		const text =
			`[["b.txt",420,"${sha256('b.txt')}"],["b/x.lua",493,"${sha256('b/x.lua')}"],` +
			`["\\u00e9\\u007f.txt",384,"${sha256('é\u007f.txt')}"]]`;
		assert.equal(
			payloadInventory(folder, () => (asked += 1)),
			sha256(text)
		);
		assert.equal(asked, 6, 'the time is looked at for each folder and each file');
		const refusal = { message: 'Native archive admission or physical closure refused.' };
		assert.throws(() => payloadInventory(at('b.txt'), () => {}), refusal);
		fs.symlinkSync(at('b'), at('link'));
		assert.throws(() => payloadInventory(folder, () => {}), refusal);
		assert.throws(() => payloadInventory(at('link'), () => {}), refusal);
		fs.unlinkSync(at('link'));
		fs.writeFileSync(at('big'), '');
		fs.truncateSync(at('big'), 32 * 1024 * 1024);
		assert.match(
			payloadInventory(folder, () => {}),
			/^[0-9a-f]{64}$/
		);
		fs.truncateSync(at('big'), 32 * 1024 * 1024 + 1);
		assert.throws(() => payloadInventory(folder, () => {}), {
			message:
				'A payload file is over MOST_FILE_BYTES (33554432): big: raise it if the build really grew.'
		});
	} finally {
		rmSync(folder, { recursive: true, force: true });
	}
});

test('only the fifteen checks of the three cases, all closed, give credit', () => {
	const { pipelineReceipt } = require(RUNNER);
	const told = (stdout, more) =>
		pipelineReceipt({ status: 0, signal: null, error: null, stdout, stderr: '', ...more });
	const good = transcript();
	assert.equal(told(good), true);
	const lines = good.split('\n');
	const first = lines.findIndex((line) => line.startsWith('Native subreaper: '));
	const without = (...indexes) => lines.filter((_, index) => !indexes.includes(index)).join('\n');
	const swapped = [lines[1], lines[0], ...lines.slice(2)].join('\n');
	const closure = lines[first + 1];
	for (const stdout of [
		swapped,
		without(0),
		`${lines[0]}\n${good}`,
		without(first),
		without(first + 1),
		without(first, first + 1),
		good.replace('physically reaped', 'reaped'),
		good.replace('"pending":0', '"pending":1'),
		good.replace('"rescue":0', '"rescue":1'),
		good.replace('"rescue":0', '"rescue":0,"more":0'),
		good.replace('"adopted":2', '"adopted":3'),
		good.replace(closure, closure.replace('2', '"2"')),
		good.replace('{"adopted"', '{adopted'),
		good.trimEnd()
	])
		assert.equal(told(stdout), false, stdout.slice(0, 300));
	assert.equal(told(good, { stderr: 'x' }), false);
});

test('a payload has bounds: its bytes, its files', () => {
	const { payloadInventory } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'ergopti-bounds-'));
	const { readdirSync, lstatSync, readFileSync } = fs;
	const megabytes = 1024 * 1024;
	/** Inventories a folder that would hold files of these sizes. */
	const inventory = (sizes, isFile = true) => {
		fs.readdirSync = () => sizes.map((_, index) => String(index).padStart(6, '0'));
		fs.lstatSync = (place) => {
			if (place === folder) return lstatSync(place);
			const size = sizes[Number(path.basename(place))];
			return {
				isSymbolicLink: () => false,
				isDirectory: () => false,
				isFile: () => isFile,
				mode: 0o644,
				size
			};
		};
		fs.readFileSync = () => Buffer.alloc(0);
		try {
			return payloadInventory(folder, () => {});
		} finally {
			Object.assign(fs, { readdirSync, lstatSync, readFileSync });
		}
	};
	try {
		const full = Array(8).fill(32 * megabytes);
		assert.match(inventory(full), /^[0-9a-f]{64}$/);
		const raise = 'raise it if the build really grew';
		assert.throws(() => inventory([...full, 1]), {
			message: `The payload is over MOST_PAYLOAD_BYTES (268435456) at 000008: ${raise}.`
		});
		assert.throws(() => inventory([1, 32 * megabytes + 1]), {
			message: `A payload file is over MOST_FILE_BYTES (33554432): 000001: ${raise}.`
		});
		assert.match(inventory(Array(20000).fill(0)), /^[0-9a-f]{64}$/);
		assert.throws(() => inventory([1], false), {
			message: 'Native archive admission or physical closure refused.'
		});
		assert.throws(() => inventory(Array(20001).fill(0)), {
			message: `The payload is over MOST_PAYLOAD_FILES (20000) at 020000: ${raise}.`
		});
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
