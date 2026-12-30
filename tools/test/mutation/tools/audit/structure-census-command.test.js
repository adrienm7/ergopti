// tools/test/mutation/tools/audit/structure-census-command.test.js

/**
 * ==============================================================================
 * MODULE: Folder Census, The Command
 * DESCRIPTION:
 * Runs census.cjs ({tools}/audit/structure) on a scripted Git index: the folders it
 * counts against the bounds, the ones a counterpart keeps, and the printed summary.
 *
 * ROOT CAUSE ENCODED:
 * The command is how a person reads the state of the trees before a move. Its text
 * was printed by no test, so a swapped count would have been believed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { TREES_REL } from '../../../../lib/paths.cjs';
import { REPO, fakeProcess, load, tool } from '../lib/load-source.js';

const SCRIPT = tool('audit', 'structure', 'census.cjs');
const many = (folder, count) => Array.from({ length: count }, (_, n) => `${folder}/${n}.lua`);
const FILES = [
	...many('windows/menu', 21),
	...many('macos/menu', 20),
	'linux/menu/only.lua',
	'linux/lonely/only.lua',
	...many('macos/tests/unit', 41),
	'macos/tests/meta/only.lua',
	'macos/vendor/lib/x.lua',
	...many('common/tests/unit', 2),
	'common/lua/menu/only.lua',
	'elsewhere/alone/x.lua'
];

/** Runs the command on an index holding `files`. */
function run(args = [], files = FILES) {
	const asked = [];
	const loaded = load(SCRIPT, {
		main: true,
		process: fakeProcess({ argv: ['node', SCRIPT, ...args] }),
		fakes: {
			child_process: {
				execFileSync: (program, argv, options) => {
					asked.push([program, argv[0], argv.at(-1), options.cwd]);
					return files.map((file) => `${TREES_REL}/${file}\0`).join('');
				}
			}
		}
	});
	return { asked, out: loaded.console.out, written: loaded.process.written };
}

test('the command prints one line per tree, then what the drivers share', () => {
	const { asked, out } = run();
	assert.deepEqual(asked, [['git', 'ls-files', TREES_REL, REPO]]);
	const line = (tree, folders, [over, single, kept], [testsOver, testsSingle], exempt) =>
		`${tree}: ${folders} folders; code ${over} oversized, ${single} singleton (+${kept} kept for ` +
		`parity); tests ${testsOver} oversized, ${testsSingle} singleton; ${exempt} exempt`;
	assert.deepEqual(out, [
		'bounds: 2..20 direct entries per folder (40 in tests)',
		line('windows', 1, [1, 0, 0], [0, 0], 0),
		line('macos', 6, [0, 0, 0], [1, 1], 2),
		line('linux', 2, [0, 1, 1], [0, 0], 0),
		line('common', 4, [0, 1, 1], [0, 1], 0),
		'architecture folders shared by all three drivers: 1 of 2; 1 on one or two drivers only'
	]);
});

test('--json prints the whole census, folder by folder', () => {
	const { out, written } = run(['--json']);
	assert.deepEqual(out, []);
	const data = JSON.parse(written.join(''));
	assert.deepEqual(data.mismatches, [{ folder: 'lonely', on: ['linux'] }]);
	const of = (tree, folder) =>
		data.folders.find((f) => f.tree === tree && f.folder === folder).violation;
	assert.deepEqual(
		[of('windows', 'menu'), of('macos', 'menu'), of('linux', 'menu'), of('macos', 'vendor/lib')],
		['oversized', null, 'singleton_parity', null]
	);
	assert.ok(!data.folders.some((f) => f.tree === 'elsewhere'), 'only the four trees are held');
});
