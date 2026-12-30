// tools/test/mutation/tools/build/build-remote-mirrors.test.js

/**
 * ==============================================================================
 * MODULE: Remote Contract Mirrors Tests
 * DESCRIPTION:
 * The mirror pairs and files of synthetic manifests, and the command line's
 * writes and removals over an in-memory tree.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { fakeConsole, load } = require('./lib/load-source.cjs');
const { fakeFs } = require('./lib/fake-tree.cjs');

const NAME = 'mounts/build-remote-mirrors.cjs';

const MANIFEST = {
	ids: { reg: 'new/reg', still: 'still' },
	remote_contracts: {
		reg: { frozen: ['old/reg', 'new/reg', 'older'] },
		still: { frozen: ['still'] }
	}
};

/**
 * Loads the module over a fake repository.
 * @param {{manifest?: object, tracked?: string[], files?: object, main?: boolean}} [over]
 */
function mirrors({ manifest = MANIFEST, tracked = [], files = {}, main = false } = {}) {
	const fs = fakeFs(files);
	const modes = [];
	fs.statSync = (p) => ({ mode: p.length });
	fs.chmodSync = (p, mode) => modes.push([p, mode]);
	const asked = [];
	const console = fakeConsole();
	const loaded = load(NAME, {
		main,
		console,
		modules: {
			'node:fs': fs,
			'../../lib/repo-paths.cjs': {
				REPO_ROOT: '/repo',
				manifest,
				resolveIds: (given) => given.ids
			},
			'../../lib/host/git-paths.cjs': {
				gitPaths: (...args) => {
					asked.push(args);
					return tracked;
				}
			}
		}
	});
	return { api: loaded.exports, fs, modes, asked, console };
}

const PAIRS = [
	{ id: 'reg', source: 'new/reg', frozen: 'old/reg' },
	{ id: 'reg', source: 'new/reg', frozen: 'older' }
];

test('a pair exists for every frozen path the folder left', () => {
	const { api } = mirrors();
	assert.deepEqual(api.mirrorPairs(), PAIRS);
	assert.deepEqual(api.mirrorPairs({ ids: {} }), []);
});

test('a contract of an unknown id is refused', () => {
	const { api } = mirrors();
	for (const id of ['nope', 'toString'])
		assert.throws(() => api.mirrorPairs({ ids: {}, remote_contracts: { [id]: { frozen: [] } } }), {
			message: `remote_contracts names unknown path id "${id}".`
		});
});

test('every tracked file below a source is mirrored', () => {
	const tracked = ['new/reg/a', 'new/reg/d/b', 'new/regx/c', 'new/reg', 'x/new/reg/e'];
	const { api, asked } = mirrors({ tracked });
	const expected = [
		{ source: 'new/reg/a', mirror: 'old/reg/a' },
		{ source: 'new/reg/d/b', mirror: 'old/reg/d/b' },
		{ source: 'new/reg/a', mirror: 'older/a' },
		{ source: 'new/reg/d/b', mirror: 'older/d/b' }
	];
	assert.deepEqual(api.mirrorFiles(tracked, MANIFEST), expected);
	assert.deepEqual(asked, []);
	assert.deepEqual(api.mirrorFiles(), expected);
	assert.deepEqual(asked, [['/repo', ['ls-files', '-z']]]);
	assert.deepEqual(
		api.mirrorOutputs(),
		expected.map((f) => f.mirror)
	);
});

test('a repository with no moved folder has no output and asks Git nothing', () => {
	const { api, asked } = mirrors({ manifest: { ids: {} } });
	assert.deepEqual(api.mirrorOutputs(), []);
	assert.deepEqual(asked, []);
});

test('the command line writes changed mirrors and removes orphaned ones', () => {
	const tracked = [
		'new/reg/a',
		'new/reg/b',
		'old/reg/b',
		'old/reg/gone',
		'old/regx/keep',
		'older/a'
	];
	const files = {
		'/repo/new/reg/a': 'A',
		'/repo/new/reg/b': 'B',
		'/repo/old/reg/b': 'B',
		'/repo/old/reg/gone': 'G',
		'/repo/old/regx/keep': 'K',
		'/repo/older/a': 'stale'
	};
	const manifest = MANIFEST;
	const { fs, modes, console, asked } = mirrors({ manifest, tracked, files, main: true });
	assert.deepEqual(asked, [['/repo', ['ls-files', '-z']]]);
	assert.deepEqual(console.logs, [
		'wrote old/reg/a',
		'wrote older/a',
		'wrote older/b',
		'removed old/reg/gone'
	]);
	assert.deepEqual(
		fs.ops.filter(([op]) => op !== 'mkdir'),
		[
			['write', '/repo/old/reg/a', undefined],
			['write', '/repo/older/a', undefined],
			['write', '/repo/older/b', undefined],
			['rm', '/repo/old/reg/gone', undefined]
		]
	);
	assert.deepEqual(
		fs.ops.filter(([op]) => op === 'mkdir'),
		[
			['mkdir', '/repo/old/reg', { recursive: true }],
			['mkdir', '/repo/older', { recursive: true }],
			['mkdir', '/repo/older', { recursive: true }]
		]
	);
	assert.equal(String(fs.files.get('/repo/older/a')), 'A');
	assert.deepEqual(modes, [
		['/repo/old/reg/a', '/repo/new/reg/a'.length],
		['/repo/older/a', '/repo/new/reg/a'.length],
		['/repo/older/b', '/repo/new/reg/b'.length]
	]);
});

test('loading the module writes nothing', () => {
	const { fs, asked } = mirrors({ tracked: ['new/reg/a'] });
	assert.deepEqual(fs.ops, []);
	assert.deepEqual(asked, []);
});
