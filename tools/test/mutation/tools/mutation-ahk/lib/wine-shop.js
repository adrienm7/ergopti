// tools/test/mutation/tools/mutation-ahk/lib/wine-shop.js

/**
 * ==============================================================================
 * MODULE: A Small AutoHotkey Repository
 * DESCRIPTION:
 * The mutation tool copied beside one driver source of a few functions, the suite's
 * real framework and a few tests, so the Windows lane runs for real under Wine
 * without the two thousand tests of the driver.
 * ==============================================================================
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

import { isolatedGitEnv } from '../../../../lib/isolated-git-env.cjs';
import wine from '../../../../lib/wine-host.cjs';
import repoPaths from '../../../../../lib/repo-paths.cjs';
import { writeFiles } from './suite.js';

const { expand, REPO_ROOT } = repoPaths;
const CONFIG = 'shop.mutation.json';
const RUN_LIMIT_MS = 300000;
export const DRIVER = expand('{ergoptia.windows}');
const COPIED = [
	'manifest/paths.json',
	'package.json',
	...['lib', 'mutation', 'test/lib', 'test/validate-ahk-suite-manifest.cjs'].map((name) =>
		expand(`{tools}/${name}`)
	),
	expand('{tools}/dev/cloud-host-pins.json'),
	expand('{updater}/data/windows_release_toolchain.json'),
	`${DRIVER}/tests/test_framework.ahk`
];

/** Why this host cannot run AutoHotkey, or false: a test then says it was not run. */
export const skip = wine.unavailable() ?? false;

/** The runner of a suite, with the two lines the lane looks for. */
export const RUNNER = [
	'#Requires AutoHotkey v2.0',
	'#SingleInstance Force',
	'#Warn All, Off',
	// Nobody would close the window of an error.
	'OnError((Failure, *) => (FileAppend("not ok 0 - FATAL " . Failure.Message . Failure.Stack, "*"), ExitApp(1)))',
	'global _AHK_FILES_LIST := "", _AHK_LIST_FILE := "", _AHK_DUMP_PLAN := ""',
	'for Argument in A_Args {',
	'	Parts := StrSplit(Argument, "=", , 2)',
	'	if Parts[1] == "--files"',
	'		_AHK_FILES_LIST := Parts[2]',
	'	if Parts[1] == "--list"',
	'		_AHK_LIST_FILE := Parts[2]',
	'	if Parts[1] == "--dump-plan"',
	'		_AHK_DUMP_PLAN := Parts[2]',
	'}',
	'#Include test_framework.ahk',
	'#Include ../shop.ahk',
	'%TESTS%',
	'; Watchdog: kill the process if RunTests() never returns',
	'ProcessStatePutBack() {',
	'}',
	'TEST_STATE_PUT_BACK := ProcessStatePutBack',
	'RunTests()'
];

/**
 * Writes the repository below a folder.
 * @param {string} root The folder.
 * @param {string[]} source The lines of the driver's one source.
 * @param {Record<string, string[]>} tests The test files, by their name.
 */
export function writeShop(root, source, tests) {
	for (const item of COPIED)
		fs.cpSync(path.join(REPO_ROOT, item), path.join(root, item), { recursive: true });
	const modules = fs.realpathSync(path.join(REPO_ROOT, 'node_modules'));
	fs.symlinkSync(modules, path.join(root, 'node_modules'), 'junction');
	const names = Object.keys(tests).map((name) => `unit/apps/${name}`);
	const include = names.map((name) => `#Include ${name}`).join('\n');
	writeFiles(root, {
		[`${DRIVER}/shop.ahk`]: source,
		[`${DRIVER}/tests/run_all.ahk`]: RUNNER.join('\n').replace('%TESTS%', () => include),
		...Object.fromEntries(
			Object.entries(tests).map(([name, lines]) => [`${DRIVER}/tests/unit/apps/${name}`, lines])
		),
		[CONFIG]: JSON.stringify({
			schema: 1,
			targets: [{ lane: 'windows', mutate: [`${DRIVER}/shop.ahk`] }]
		}),
		'.gitignore': '.mutation-cache/\nnode_modules\n*.report\n',
		[`${expand('{packages}')}/README.md`]: 'No module here.\n'
	});
	spawnSync('git', ['init', '-q'], { cwd: root, env: isolatedGitEnv() });
}

/** Runs the command in the repository: its exit code, what it said and its report. */
export function judge(root, ...options) {
	const report = path.join(root, 'judged.report');
	const command = [expand('{tools}/mutation/run.cjs'), CONFIG, `--report=${report}`, ...options];
	const done = spawnSync(process.execPath, command, {
		cwd: root,
		env: { ...isolatedGitEnv(), CI: '' },
		encoding: 'utf8',
		timeout: RUN_LIMIT_MS,
		killSignal: 'SIGKILL'
	});
	const said = `${done.stdout}${done.stderr}`;
	const mutants = fs.existsSync(report) ? JSON.parse(fs.readFileSync(report, 'utf8')) : null;
	return { status: done.status, said, mutants };
}
