// tools/test/mutation/tools/mutation-verdicts/lib/shop-repository.js

/**
 * ==============================================================================
 * MODULE: A Small Repository for the Mutation Command
 * DESCRIPTION:
 * The tool copied beside a module of a few lines and its Python test, so the
 * command is run for real without touching this checkout.
 * ==============================================================================
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import { isolatedGitEnv } from '../../../../lib/isolated-git-env.cjs';
import repoPaths from '../../../../../lib/repo-paths.cjs';

const { expand, REPO_ROOT } = repoPaths;

export const CONFIG = 'shop.mutation.json';
const COPIED = [
	'manifest/paths.json',
	'package.json',
	...['lib', 'mutation', 'test/lib'].map((folder) => expand(`{tools}/${folder}`))
];

/** `total` is tested, `SPARE` is read by nothing and `never` is never called. */
export const SHOP = [
	'SPARE = 5',
	'',
	'',
	'def total(price, count):',
	'    return price * count',
	'',
	'',
	'def never():',
	'    return 7',
	''
].join('\n');

export const TEST = [
	'import unittest',
	'import shop',
	'',
	'',
	'class ShopTest(unittest.TestCase):',
	'    def test_total(self):',
	'        self.assertEqual(shop.total(2, 3), 6)',
	''
].join('\n');

/** The entry naming the mutant of SPARE, which nothing observes. */
export const SPARE = {
	file: 'shop.py',
	source: 'SPARE = 5',
	original: '5',
	replacement: '6',
	reason: 'Nothing of this module reads the spare value.'
};

/**
 * Creates the repository.
 * @returns {{root: string, write: Function, read: Function, list: Function, run: Function, dispose: Function}}
 */
export function openShop() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-shop-'));
	for (const item of COPIED)
		fs.cpSync(path.join(REPO_ROOT, item), path.join(root, item), { recursive: true });
	const modules = fs.realpathSync(path.join(REPO_ROOT, 'node_modules'));
	fs.symlinkSync(modules, path.join(root, 'node_modules'), 'junction');
	const write = (file, text) => fs.writeFileSync(path.join(root, file), text);
	const env = { ...isolatedGitEnv(), CI: '' };
	spawnSync('git', ['init', '-q'], { cwd: root, env });
	write('shop.py', SHOP);
	write('test_shop.py', TEST);
	write('.gitignore', '.mutation-cache/\n__pycache__/\nnode_modules\n*.report\n');
	/** Writes the configuration of the module. */
	const list = (equivalents = [], mutate = ['shop.py']) =>
		write(
			CONFIG,
			JSON.stringify({
				schema: 1,
				targets: [{ lane: 'python', mutate, tests: ['test_shop.py'] }],
				equivalents
			})
		);
	list();
	/** Runs the command and returns its exit code and all it said. */
	const run = (...args) => {
		const command = [expand('{tools}/mutation/run.cjs'), ...args];
		const done = spawnSync(process.execPath, command, { cwd: root, env, encoding: 'utf8' });
		return { status: done.status, said: `${done.stdout}${done.stderr}` };
	};
	return {
		root,
		write,
		list,
		run,
		read: (file) => fs.readFileSync(path.join(root, file), 'utf8'),
		dispose: () => fs.rmSync(root, { recursive: true, force: true })
	};
}
