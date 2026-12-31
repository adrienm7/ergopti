// tools/test/run-python-tool-tests.cjs

/**
 * ==============================================================================
 * MODULE: Python Tool Test Runner
 * DESCRIPTION:
 * Runs the *_test.py files of the tools folder, each in a process of its own. No gate ran
 * them: one pinned a digest of the tree before `_shared` became `common`, and
 * stayed red without anyone seeing it.
 *
 * FEATURES & RATIONALE:
 * 1. Every tracked file runs, but those CALLED_BY_OTHERS lists with their reason:
 *    a new test is run without being registered anywhere.
 * 2. One file at a time. The suite holds one entry per part (--part=<k>/<n>), so
 *    its queue shares them over the cores with the other checks.
 * 3. In a verify-change run (VERIFY_CHANGE_SCOPE) only the tests of the change run:
 *    a changed test, and those that name a changed file. The complete suite runs all.
 *
 * USAGE: node run-python-tool-tests.cjs [--part=<k>/<n>]
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

const TOOLS = rel('tools');
// The longest takes 40 s alone. This only ends a test that hangs.
const HANG_BOUND_MS = 600_000;
const TAIL_LINES = 40;

const ARGUMENTS = 'another program gives it its arguments';
const ASSETS = 'its build assets are supplied by the build of the driver';
const MAC = 'it needs the console user of a Mac';
/** The tests no one can run by name, below the tools folder, and why. */
const CALLED_BY_OTHERS = {
	'build/remap_runtime_idle_test.py': ARGUMENTS,
	'build/remap_runtime_queue_test.py': ARGUMENTS,
	'build/vhd_driver_resource_build_test.py': ASSETS,
	'build/vhd_driver_resource_callback_test.py': ASSETS,
	'build/vhd_driver_resource_custody_test.py': ASSETS,
	'diagnostics/hs274_shutdown_test.py': MAC,
	'diagnostics/installed_cli_frontend_test.py': ARGUMENTS,
	'diagnostics/installed_hid_startup_test.py': ARGUMENTS,
	'diagnostics/installed_hid_stop_test.py': ARGUMENTS,
	'diagnostics/macos_owned_process_native_test.py': MAC,
	'diagnostics/macos_release_stage_route_test.py': ARGUMENTS,
	'diagnostics/macos_stream_payload_mode_test.py': ARGUMENTS,
	'test/linux_uninstall_transaction_test.py': ARGUMENTS,
	'test/macos_managed_ollama_source_test.py': ARGUMENTS
};

/** The NUL-separated paths of a text. */
const paths = (text) => text.split('\0').filter(Boolean);

/**
 * The tests to run by name.
 * @param {string[]} tracked Every tracked test, repo-relative.
 * @param {Record<string, string>} [others] Those left out, below the tools folder.
 * @returns {string[]} Sorted.
 */
function runnable(tracked, others = CALLED_BY_OTHERS) {
	const out = new Set(Object.keys(others).map((file) => `${TOOLS}/${file}`));
	for (const file of out)
		if (!tracked.includes(file)) throw new Error(`${file} is left out but does not exist`);
	return tracked.filter((file) => !out.has(file)).sort();
}

/**
 * The tests a change can turn red.
 * @param {string[]} tests
 * @param {string[]} changed Repo-relative paths.
 * @param {(file: string) => string} read
 * @returns {string[]}
 */
function touched(tests, changed, read) {
	const names = changed.map((file) => path.posix.basename(file, '.py'));
	return tests.filter((test) => {
		if (changed.includes(test)) return true;
		const text = read(test);
		return names.some((name) => text.includes(name));
	});
}

/**
 * One part of the tests, « 2/3 ». A test keeps its part whatever is added beside it:
 * check-scans.json records what each part reads, and moved tests would make it wrong.
 */
function partOf(tests, part) {
	const [, index, count] = /^([1-9]\d*)\/([1-9]\d*)$/.exec(part) ?? [];
	if (!index || Number(index) > Number(count)) throw new Error(`no such part: ${part}`);
	const partIndex = (test) => createHash('sha256').update(test).digest().readUInt32BE() % count;
	return tests.filter((test) => partIndex(test) === index - 1);
}

/** Runs one test; what it printed when it is red, "" when it is green. */
function redOf(python, test, cwd) {
	const run = spawnSync(python, [test], {
		cwd,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		env: { ...process.env, PYTHONDONTWRITEBYTECODE: '1', PYTHONIOENCODING: 'utf-8' }
	});
	if (run.status === 0) return '';
	const ended = run.error?.message ?? run.signal ?? `exit ${run.status}`;
	const lines = `${run.stdout ?? ''}${run.stderr ?? ''}`.trimEnd().split('\n').slice(-TAIL_LINES);
	return [`${test}: ${ended}`, ...lines].join('\n  ');
}

function main(argv) {
	const part = /^--part=(.+)$/.exec(argv[0] ?? '--part=1/1')?.[1];
	if (!part || argv.length > 1)
		throw new Error('usage: run-python-tool-tests.cjs [--part=<k>/<n>]');
	const listed = spawnSync('git', ['ls-files', '-z', '--', `${TOOLS}/**_test.py`], {
		cwd: REPO_ROOT,
		encoding: 'utf8'
	});
	if (listed.status !== 0) throw new Error(`git ls-files failed: ${listed.stderr}`);
	const absolute = (file) => path.join(REPO_ROOT, file);
	let tests = runnable(paths(listed.stdout).filter((file) => fs.existsSync(absolute(file))));
	if (tests.length === 0) throw new Error('no Python test found');
	tests = partOf(tests, part);
	const scope = process.env.VERIFY_CHANGE_SCOPE;
	if (scope)
		tests = touched(tests, paths(fs.readFileSync(scope, 'utf8')), (file) =>
			fs.readFileSync(absolute(file), 'utf8')
		);
	const python = pythonExecutable();
	const reds = tests.map((test) => redOf(python, test, REPO_ROOT)).filter(Boolean);
	for (const red of reds) console.error(red);
	console.log(
		`Python tests of ${TOOLS}/, part ${part}: ${tests.length} file(s), ${reds.length} red.`
	);
	return reds.length === 0 ? 0 : 1;
}

if (require.main === module) process.exitCode = main(process.argv.slice(2));

module.exports = { partOf, redOf, runnable, touched };
