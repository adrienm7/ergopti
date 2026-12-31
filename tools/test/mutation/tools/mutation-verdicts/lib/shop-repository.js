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
import { fileURLToPath } from 'node:url';

import { isolatedGitEnv } from '../../../../lib/isolated-git-env.cjs';
import repoPaths from '../../../../../lib/repo-paths.cjs';

const { expand, REPO_ROOT } = repoPaths;

export const CONFIG = 'shop.mutation.json';
// Far above what a run takes on a loaded host.
const RUN_LIMIT_MS = 60000;
/** Two mutants: the comparison and the number. */
export const LUA = 'return a == 1\n';
const COPIED = [
	'manifest/paths.json',
	'manifest/products.json',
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

const STUB = 'stub-lanes.cjs';

/**
 * A repository of two Lua twins whose lanes answer from a scenario, so the
 * command is run without any test of its own.
 * @returns {object} The repository of openShop(), with `scenario` and `calls`.
 */
export function openStubShop() {
	const shop = openShop();
	fs.copyFileSync(
		path.join(path.dirname(fileURLToPath(import.meta.url)), STUB),
		path.join(shop.root, expand('{tools}/mutation/lanes.cjs'))
	);
	shop.write('a.lua', LUA);
	fs.mkdirSync(path.join(shop.root, 'mount'));
	shop.write('mount/a.lua', LUA);
	shop.write('.gitignore', '.mutation-cache/\nnode_modules\n*.report\n*.log\nscenario.json\n');
	const remove = (file) => fs.rmSync(path.join(shop.root, file), { recursive: true, force: true });
	/** Starts a run afresh with what the lanes are to answer. */
	shop.scenario = (plan = {}, targets = [{ lane: 'linux', mutate: ['a.lua'] }]) => {
		shop.write('scenario.json', JSON.stringify(plan));
		shop.write(CONFIG, JSON.stringify({ schema: 1, targets, equivalents: [] }));
		remove('calls.log');
		remove('.mutation-cache');
	};
	shop.calls = (call) =>
		shop
			.read('calls.log')
			.split('\n')
			.filter(Boolean)
			.map((line) => JSON.parse(line))
			.filter((entry) => entry.call === call);
	return shop;
}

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
	let hung = false;
	/**
	 * Runs the command and returns its exit code and all it said. A command that
	 * never ends is stopped, and fails every later run at once.
	 */
	const run = (...args) => {
		const command = [expand('{tools}/mutation/run.cjs'), ...args];
		if (hung) return { status: null, said: 'an earlier run never ended' };
		const options = { cwd: root, env, encoding: 'utf8', timeout: RUN_LIMIT_MS };
		const done = spawnSync(process.execPath, command, { ...options, killSignal: 'SIGKILL' });
		hung = done.error?.code === 'ETIMEDOUT';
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
