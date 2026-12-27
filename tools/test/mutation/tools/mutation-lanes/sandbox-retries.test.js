// tools/test/mutation/tools/mutation-lanes/sandbox-retries.test.js

/**
 * ==============================================================================
 * MODULE: Removal of the Mutation Sandboxes Under Refusal
 * DESCRIPTION:
 * A child of a mutant may still write in a copy, or the host may refuse a
 * removal. The copies are then tried again, and an unexpected refusal is never
 * taken for a removal.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import sandboxes from '../../../../mutation/sandbox.cjs';

const { openSandboxes, removeTree } = sandboxes;
const posix = process.platform === 'win32' && 'POSIX modes and tar';
const BASH = posix ? '' : ['/bin/bash', '/usr/bin/bash'].find((file) => fs.existsSync(file));

/** Runs a body with `fs.rmSync` replaced; the real one is handed to the fake. */
function withRemoval(fake, body) {
	const real = fs.rmSync;
	fs.rmSync = (folder, options) => fake(real, folder, options);
	try {
		return body();
	} finally {
		fs.rmSync = real;
	}
}

const refusal = (code) => Object.assign(new Error(`refused: ${code}`), { code });

for (const code of ['EACCES', 'EPERM'])
	test(`a removal refused with ${code} is tried again, once`, () => {
		const tree = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-retry-'));
		let calls = 0;
		withRemoval(
			(real, folder, options) => {
				calls += 1;
				if (calls === 1) throw refusal(code);
				return real(folder, options);
			},
			() => removeTree(tree)
		);
		assert.equal(calls, 2);
		assert.equal(fs.existsSync(tree), false);
	});

test('any other refusal reaches the caller and nothing is tried again', () => {
	// Its own folder: a mutant that goes on would open every folder under it.
	const tree = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-retry-'));
	let calls = 0;
	try {
		assert.throws(
			() =>
				withRemoval(
					() => {
						calls += 1;
						throw refusal('EBUSY');
					},
					() => removeTree(tree)
				),
			{ code: 'EBUSY' }
		);
		assert.equal(calls, 1);
	} finally {
		fs.rmSync(tree, { recursive: true, force: true });
	}
});

test('a copy still written by a child is retried five times, a second apart', () => {
	const { roots, dispose } = openSandboxes(1, ['package.json']);
	const base = path.dirname(roots[0]);
	const seen = [];
	withRemoval((real, folder, options) => {
		seen.push({ folder, options });
		return real(folder, options);
	}, dispose);
	assert.deepEqual(seen, [
		{ folder: base, options: { maxRetries: 5, retryDelay: 1000, recursive: true, force: true } }
	]);
	assert.equal(fs.existsSync(base), false);
});

test(
	'a copy tool that is missing stops the run, under the name of the copy',
	{ skip: posix },
	() => {
		const bin = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-bin-'));
		const saved = process.env.PATH;
		try {
			fs.symlinkSync(BASH, path.join(bin, 'bash'));
			process.env.PATH = bin;
			assert.throws(
				() => openSandboxes(1, ['package.json']),
				/the sandbox copy failed: [\s\S]*^copy: (?:line )?\d+: tar: /m
			);
		} finally {
			process.env.PATH = saved;
			fs.rmSync(bin, { recursive: true, force: true });
		}
	}
);
