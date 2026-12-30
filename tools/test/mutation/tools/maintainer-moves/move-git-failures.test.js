// tools/test/mutation/tools/maintainer-moves/move-git-failures.test.js

/**
 * ==============================================================================
 * MODULE: Movers Against A Failing Git Mutation Suite
 * DESCRIPTION:
 * split-folder.cjs and rename-product.cjs when Git itself stops answering: it
 * cannot be started any more, or floods its answer. Each names the reason and
 * leaves the files where they are.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { askedWindows } from './lib/asked-windows.js';
import { shell, standIn } from './lib/git-stand-in.js';
import { json, repository } from './lib/repo.js';
import repoPaths from '../../../../lib/repo-paths.cjs';

const PRODUCTS = {
	schema: 1,
	reverse_dns: { current: 'fr.old', target: 'fr.next', former: [] },
	products: { app: { current: { display: 'Oldapp', slug: 'oldapp' }, target: {}, former: [] } },
	literal_holders: { include: [], exclude: [] },
	manual_actions: []
};
const BASELINES = Object.fromEntries(
	['product-name-literal', 'repo-path-literal', 'css-quality', 'code-quality'].map((name) => [
		repoPaths.rel('tools.lint', `baselines/${name}-baseline.json`),
		json({ files: {} })
	])
);
const RENAME = ['--product', 'app', '--set', 'display=Newapp', '--apply'];
const RENAMED = { 'manifest/products.json': json(PRODUCTS), 'Oldapp.md': 'Oldapp\n', ...BASELINES };

/** Removes itself once it has answered this subcommand: the next call finds no Git. */
const goneAfter = (subcommand) => `[ "$1" = ${subcommand} ] && /bin/rm "$0"`;

test('a split whose Git cannot be started any more names it', shell, (t) => {
	const files = { 'kit/a.cjs': '1;\n', 'map.tsv': 'kit/a.cjs\tkit/one/a.cjs\n' };
	const repo = repository(t, { files });
	const env = standIn(repo, goneAfter('ls-files'));
	const run = repo.run('split-folder.cjs', ['--map', 'map.tsv', '--apply'], env);
	assert.equal(run.status, 1);
	assert.equal(run.stderr, 'split-folder: spawnSync git ENOENT\n');
	assert.ok(repo.has('kit/a.cjs'));
});

test('a rename whose Git cannot be started any more names it', shell, (t) => {
	const repo = repository(t, { files: RENAMED });
	const env = standIn(repo, goneAfter('status'));
	const run = repo.run('rename-product.cjs', RENAME, env);
	assert.equal(run.status, 1);
	assert.equal(run.stderr, 'rename-product: spawnSync git ENOENT\n');
	assert.ok(repo.has('Oldapp.md'));
});

test('a state of the tree longer than 256 MiB refuses the rename', shell, (t) => {
	const repo = repository(t, { files: RENAMED });
	// Blank, so only its length can be refused: just past the cap, under its double.
	const flood = `/usr/bin/head -c ${(1 << 28) + 65536} /dev/zero | /usr/bin/tr '\\0' ' '; exit 0`;
	const env = standIn(repo, `if [ "$1" = status ]; then ${flood}; fi`);
	const run = repo.run('rename-product.cjs', RENAME, env);
	assert.equal(run.status, 1);
	// Node may end Git or find it already done; either way the cap is named.
	assert.equal(run.stderr, 'rename-product: git status failed: spawnSync git ENOBUFS\n');
	assert.ok(repo.has('Oldapp.md'));
});

test('neither a split nor a rename opens a window for Git', (t) => {
	const files = { 'kit/a.cjs': '1;\n', 'map.tsv': 'kit/a.cjs\tkit/one/a.cjs\n' };
	const kit = repository(t, { files });
	const split = askedWindows(kit);
	const done = kit.run('split-folder.cjs', ['--map', 'map.tsv', '--apply'], split.env);
	assert.equal(done.status, 0, done.stderr);
	assert.deepEqual(new Set(split.hidden('mv')), new Set([true]));
	const product = repository(t, { files: RENAMED });
	const rename = askedWindows(product);
	product.run('rename-product.cjs', RENAME, rename.env);
	assert.ok(!product.has('Oldapp.md'));
	assert.deepEqual(rename.hidden('mv'), [true]);
});
