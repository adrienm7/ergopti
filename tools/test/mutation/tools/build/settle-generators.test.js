// tools/test/mutation/tools/build/settle-generators.test.js

/**
 * ==============================================================================
 * MODULE: Generators At Once Test Suite
 * DESCRIPTION:
 * Pins when a run of all the generators at once (settle-generators.cjs) proves the
 * generated files current, over files of a private folder: one that is stale, that
 * another generator reads too early, that fails or that is written again never does
 * in the pass that saw it.
 * ==============================================================================
 */

import repoPaths from '#paths';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { loadScript } from './lib/load-script.js';

const { settle } = createRequire(import.meta.url)(
	'../../../../build/generators/settle-generators.cjs'
);
const turn = () => new Promise(setImmediate);

/**
 * Runs generators over a private folder.
 * @param {Record<string, string>} files What the folder holds.
 * @param {Record<string, (io: object) => unknown>} generators What each one does.
 * @param {number} [jobs] How many run at once.
 * @returns {Promise<{isSettled: boolean, most: number, ran: string[], left: Record<string, string>}>}
 */
async function settled(files, generators, jobs = 8) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'settle-generators-'));
	const at = (name) => path.join(root, name);
	const io = {
		read: (name) => fs.readFileSync(at(name), 'utf8'),
		write: (name, text) => fs.writeFileSync(at(name), text),
		// As generated-writes.cjs does: an identical file is left alone.
		generate(name, text) {
			if (!fs.existsSync(at(name)) || io.read(name) !== text) io.write(name, text);
		}
	};
	for (const [name, text] of Object.entries(files)) io.write(name, text);
	const ran = [];
	let running = 0;
	let most = 0;
	try {
		const isSettled = await settle({
			root,
			jobs,
			outputs: ['one', 'two'],
			scripts: Object.keys(generators),
			async start(script) {
				ran.push(script);
				most = Math.max(most, ++running);
				try {
					await generators[script](io);
					await turn();
				} finally {
					running--;
				}
			}
		});
		const left = Object.fromEntries(fs.readdirSync(root).map((name) => [name, io.read(name)]));
		return { isSettled, most, ran, left };
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** Two generators that each write one output from the source. */
const APART = {
	a: (io) => io.generate('one', `1${io.read('source')}`),
	b: (io) => io.generate('two', `2${io.read('source')}`)
};

test('current outputs are proved by one pass of every generator', async () => {
	const run = await settled({ source: 'x', one: '1x', two: '2x' }, APART);
	assert.equal(run.isSettled, true);
	assert.deepEqual(run.ran, ['a', 'b']);
});

test('a stale or missing output is written, and proved by the next pass', async () => {
	for (const files of [
		{ source: 'x', one: 'old', two: '2x' },
		{ source: 'x', two: '2x' }
	]) {
		const run = await settled(files, APART);
		assert.equal(run.isSettled, true);
		assert.deepEqual(run.ran, ['a', 'b', 'a', 'b']);
		assert.deepEqual(run.left, { source: 'x', one: '1x', two: '2x' });
	}
});

test('an output made from a file another generator had yet to write proves nothing', async () => {
	const chain = {
		async a(io) {
			await turn();
			io.generate('one', `1${io.read('source')}`);
		},
		b: (io) => io.generate('two', `2${io.read('one')}`)
	};
	const run = await settled({ source: 'x', one: 'old', two: 'old' }, chain);
	assert.equal(run.isSettled, false, 'the second pass still had to write');
	const current = await settled({ source: 'x', one: '1x', two: '21x' }, chain);
	assert.equal(current.isSettled, true);
});

test('an output written again counts, even with the same bytes', async () => {
	const again = { a: (io) => io.write('one', io.read('one')) };
	const run = await settled({ one: '1', two: '2' }, again);
	assert.equal(run.isSettled, false);
	assert.equal(run.ran.length, 2);
});

test('a generator that fails proves nothing, and the others still run', async () => {
	const failing = {
		a() {
			throw new Error('refused');
		},
		b: APART.b
	};
	const run = await settled({ source: 'x', one: '1x', two: '2x' }, failing);
	assert.equal(run.isSettled, false);
	assert.deepEqual(run.ran, ['a', 'b']);
});

test('no more generators run at once than asked', async () => {
	const many = Object.fromEntries(Array.from({ length: 9 }, (_, i) => [`g${i}`, () => {}]));
	for (const jobs of [1, 3]) {
		const run = await settled({ one: '1', two: '2' }, many, jobs);
		assert.equal(run.most, jobs);
		assert.equal(run.ran.length, 9);
	}
});

/**
 * Asks from a synchronous script.
 * @param {object|null} failure What the child process ends with.
 * @returns {{answer: () => boolean, calls: unknown[][]}}
 */
function asked(failure) {
	const calls = [];
	const { module } = loadScript('generators/settle-generators.cjs', {
		modules: {
			'node:fs': fs,
			'node:os': os,
			'node:path': path,
			'node:util': { promisify: (given) => given },
			'node:child_process': {
				execFileSync(...args) {
					calls.push(args);
					if (failure) throw failure;
				}
			},
			'../../lib/repo-paths.cjs': { REPO_ROOT: '/repo' },
			'./generators.cjs': {},
			'./run-generator.cjs': {}
		},
		globals: {
			__filename: repoPaths.expand('/repo/{tools.build}/generators/settle-generators.cjs'),
			process: { execPath: '/bin/node' }
		}
	});
	return { answer: module.exports.settleGenerators, calls };
}

test('a synchronous script gets the answer of a process of its own', () => {
	const proved = asked(null);
	assert.equal(proved.answer(), true);
	assert.deepEqual(proved.calls, [
		[
			'/bin/node',
			[repoPaths.expand('/repo/{tools.build}/generators/settle-generators.cjs')],
			{ cwd: '/repo', stdio: 'pipe' }
		]
	]);
	assert.equal(asked(Object.assign(new Error('unsettled'), { status: 3 })).answer(), false);
});

test('a pass that could not run at all is an error, not an answer', () => {
	const broken = Object.assign(new Error('Cannot find module'), { status: 1 });
	assert.throws(() => asked(broken).answer(), broken);
});
