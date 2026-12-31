// tools/test/lib/mutation-command-cases.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Command Cases
 * DESCRIPTION:
 * Runs the mutation command itself on a small repository whose only surviving
 * mutant is listed as equivalent, and requires the exit code of each run.
 *
 * FEATURES & RATIONALE:
 * 1. The command finds its repository by manifest/paths.json, so a copy of the
 *    tool beside a two-line module is one: nothing of this checkout is mutated.
 * 2. The Python lane judges it, the one that needs no other host than a checkout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { expand, REPO_ROOT } = require('../../lib/repo-paths.cjs');
const { isolatedGitEnv } = require('./isolated-git-env.cjs');

const COPIED = [
	'manifest/paths.json',
	'manifest/products.json',
	'package.json',
	...['lib', 'mutation', 'test/lib'].map((folder) => expand(`{tools}/${folder}`))
];
const MODULE = 'shop.mutation.json';
const SHOP = 'SPARE = 5\n\n\ndef total(price, count):\n    return price * count\n';
const TEST = [
	'import unittest',
	'import shop',
	'',
	'',
	'class ShopTest(unittest.TestCase):',
	'    def test_total(self):',
	'        self.assertEqual(shop.total(2, 3), 6)',
	''
].join('\n');
const KILLS = `${TEST}\n    def test_spare(self):\n        self.assertEqual(shop.SPARE, 5)\n`;

/** Requires the exit code and the last words of the command for each state of the list. */
function checkCommand() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-command-'));
	const write = (file, text) => fs.writeFileSync(path.join(root, file), text);
	const run = (command, args) =>
		spawnSync(command, args, { cwd: root, encoding: 'utf8', env: { ...isolatedGitEnv(), CI: '' } });
	const judge = (...flags) => {
		const args = [expand('{tools}/mutation/run.cjs'), MODULE, '--workers=1', ...flags];
		const { status, stdout, stderr } = run(process.execPath, args);
		return { status, said: `${stdout}${stderr}` };
	};
	try {
		for (const item of COPIED)
			fs.cpSync(path.join(REPO_ROOT, item), path.join(root, item), { recursive: true });
		const modules = fs.realpathSync(path.join(REPO_ROOT, 'node_modules'));
		fs.symlinkSync(modules, path.join(root, 'node_modules'), 'junction');
		write('shop.py', SHOP);
		write('test_shop.py', TEST);
		write('.gitignore', '.mutation-cache/\n__pycache__/\nnode_modules\n');
		const list = (equivalents) =>
			write(
				MODULE,
				JSON.stringify({
					schema: 1,
					targets: [{ lane: 'python', mutate: ['shop.py'], tests: ['test_shop.py'] }],
					equivalents
				})
			);
		const spare = {
			file: 'shop.py',
			source: 'SPARE = 5',
			original: '5',
			replacement: '6',
			reason: 'Nothing of this module reads the spare value.'
		};
		assert.equal(run('git', ['init', '-q']).status, 0);

		list([]);
		const open = judge();
		assert.equal(open.status, 1, open.said);
		assert.match(open.said, /^SURVIVED {2}shop\.py:1 number: 5 -> 6$/m);

		list([spare]);
		const measured = judge();
		assert.equal(
			measured.status,
			1,
			`a run that left it out is not the final one\n${measured.said}`
		);
		assert.match(measured.said, /^1 listed equivalents were not re-run/m);
		assert.doesNotMatch(measured.said, /SURVIVED|STALE/);
		assert.match(measured.said, /^2 verdicts were kept from earlier runs/m);

		const checked = judge('--check-equivalents');
		assert.equal(checked.status, 0, `every mutant judged, the last one listed\n${checked.said}`);

		write('test_shop.py', KILLS);
		const stale = judge('--check-equivalents');
		assert.equal(stale.status, 1, `a test kills it now\n${stale.said}`);
		assert.match(stale.said, /^STALE equivalent: shop\.py: 5 -> 6$/m);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

module.exports = { checkCommand };
