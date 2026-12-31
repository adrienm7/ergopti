// tools/test/run-python-tests.cjs

/**
 * ==============================================================================
 * MODULE: Python Test Runner
 * DESCRIPTION:
 * Runs every tracked Python test that needs nothing but this repository, found
 * by its name, in one of three groups: the builders, the diagnostics, the rest.
 *
 * ROOT CAUSE ENCODED:
 * Most Python tests were started by the mutation lanes alone, which no change
 * runs: hundreds of them could break, with what they guard, and stay unseen.
 *
 * FEATURES & RATIONALE:
 * 1. A new test file runs without a list to edit. One that cannot run here is
 *    named with its reason, and a reason that names no file any more is a failure.
 * 2. A file runs as a unittest suite, or as a program when it holds no test case.
 *    A suite that runs no test is a failure.
 *
 * USAGE:  node run-python-tests.cjs [build|diagnostics|rest|all] [part of a path]
 *         node run-python-tests.cjs --packages    the pins of what they import, for pip
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { globToRegExp } = require('../lib/quality/literal-ratchet.cjs');
const paths = require('../lib/repo-paths.cjs');
const { hostJobs, runPool } = require('./lib/job-slots.cjs');

/** Either spelling: a name with a hyphen, which Python cannot import, hid tests nothing started. */
const NAME = /(?:^|\/)(?:test[-_][^/]*|[^/]*[-_]test)\.py$/;
const BUILD = `${paths.expand('{tools.build}')}/`;
const DIAGNOSTICS = `${paths.expand('{tools}/diagnostics')}/`;
const GROUPS = {
	build: (file) => file.startsWith(BUILD),
	diagnostics: (file) => file.startsWith(DIAGNOSTICS),
	rest: (file) => !file.startsWith(BUILD) && !file.startsWith(DIAGNOSTICS),
	all: () => true
};
/** The tests started elsewhere, or that this host cannot run, by glob. */
const LEFT_OUT = [
	['{ergoptia.linux}/tests/hardware/**', 'the Linux lanes start it with a desktop or a device'],
	['**/xkb_generation/tests/**', 'run-xkb-python-tests.cjs starts it'],
	['**/xkb_installation/**', 'run-xkb-python-tests.cjs starts it'],
	['{tools.test}/python-network/**', 'run-python-network-tests.cjs starts it with its needs'],
	['{tools}/diagnostics/hs274_*', 'run-hs274-diagnostics-tests.cjs starts it with its needs'],
	['{ai.package}/src/macos/data/test_*', 'test:model-hw-calc starts the copy of the application'],
	[
		'{tools.test}/test-linux-archive-native-lifecycle.py',
		'test-linux-source-toolchain.cjs starts it'
	],
	['{tools.test}/test-linux-metrics-aggregation-native.py', 'the Linux lane starts it'],
	['{tools.test}/test-linux-native-dialog-titles.py', 'the Linux lane starts it with a desktop'],
	[
		'{tools.test}/test-linux-runtime-acceptance-diagnostics.py',
		'linux-acceptance-diagnostics.cjs starts it with its source'
	],
	[
		'{tools.test}/test-linux-runtime-boundary-diagnostics.py',
		'linux-acceptance-diagnostics.cjs starts it with its source'
	],
	[
		'{tools.test}/test-linux-runtime-checkpoint-flush.py',
		'linux-acceptance-diagnostics.cjs starts it with its source'
	],
	[
		'{tools.test}/test-linux-updater-archive-snapshot.py',
		'run-linux-archive-source-controls.cjs starts it with an archive'
	],
	[
		'{tools.test}/test-linux-window-visible-search-diagnostics.py',
		'linux-acceptance-diagnostics.cjs starts it with its source'
	],
	['{tools.test}/test-metrics-histogram-native.py', 'the Common lane starts it with its Lua'],
	[
		'{tools.test}/linux_uninstall_transaction_test.py',
		'test-linux-uninstall-sandbox.cjs starts it'
	],
	[
		'{tools.test}/macos_managed_ollama_catalogue_test.py',
		'test-macos-managed-ollama-catalogue.cjs starts it with a source'
	],
	['{tools.test}/macos_managed_ollama_source_test.py', 'reads the Ollama sources it is given'],
	[
		'{tools.test}/test_windows_key_combination_source_roster.py',
		'reads the inputs a preparation writes, which no lane starts'
	],
	['{ergoptia.macos}/tests/support/core/native_http_receiving_test.py', 'needs httpcore2'],
	['{tools.build}/remap_runtime_idle_test.py', 'compiles the sources of Karabiner'],
	['{tools.build}/remap_runtime_queue_test.py', 'compiles the sources of Karabiner'],
	['{tools.build}/vhd_driver_resource_build_test.py', 'reads the driver sources it is given'],
	['{tools.build}/vhd_driver_resource_callback_test.py', 'reads the driver sources it is given'],
	['{tools.build}/vhd_driver_resource_custody_test.py', 'reads the driver sources it is given'],
	['{tools}/diagnostics/installed_cli_frontend_test.py', 'compiles sources given on a Mac'],
	['{tools}/diagnostics/installed_hid_startup_test.py', 'compiles sources given on a Mac'],
	['{tools}/diagnostics/installed_hid_stop_test.py', 'compiles sources given on a Mac'],
	['{tools}/diagnostics/macos_owned_process_native_test.py', 'reads the processes of a Mac'],
	['{tools}/diagnostics/macos_release_stage_route_test.py', 'the macOS lane gives it a stage'],
	['{tools}/diagnostics/macos_stream_payload_mode_test.py', 'is given a stream of a Mac, by hand'],
	[
		'{tools}/diagnostics/apple_shortcuts_installed_target/test_collector_source_binding.py',
		'reads the copies of its owners laid beside it for a Mac'
	],
	[
		'{tools}/diagnostics/test_number_row_current_network_companion.py',
		'is given the reviewed files it receives (its README has the command)'
	],
	[
		// The rename of the shared folder moved the reviewed file's SHA-256 and not its Git
		// blob. The records that hold both are the maintainer's review: theirs to renew.
		'{tools}/diagnostics/number_row_current_test_causal_admission_mutation_test.py',
		'red until the maintainer renews the reviewed Git blob'
	],
	[
		'{tools}/diagnostics/test_number_row_current_test_causal.py',
		'test-number-row-current-test-causal.cjs starts it with its files'
	],
	['{tools}/diagnostics/test_number_row_native_causal.py', 'is given the files it receives'],
	['{tools}/diagnostics/test_number_row_source_composition.py', 'is given an approved source']
];
/** The packages of others the tests import: the module, then its name on PyPI and in uv.lock. */
const PACKAGES = { lxml: 'lxml', PIL: 'pillow', requests: 'requests' };
/** A computer without one is told which files did not run; CI installs them all, so there it fails. */
const LACKS = new RegExp(
	`^ModuleNotFoundError: No module named '(${Object.keys(PACKAGES).join('|')})'$`,
	'm'
);
const SECONDS = 1;
const LIMIT_MS = 300_000;
const NO_TEST_RAN = 5;
const TAIL_LINES = 40;

/** Runs Python on some arguments; its exit code and everything it said. */
function python(args) {
	return new Promise((resolve, reject) => {
		const child = spawn(pythonExecutable(), args, {
			cwd: paths.REPO_ROOT,
			env: { ...process.env, PYTHONDONTWRITEBYTECODE: '1', PYTHONUTF8: '1' },
			stdio: ['ignore', 'pipe', 'pipe'],
			timeout: LIMIT_MS
		});
		const chunks = [];
		for (const stream of [child.stdout, child.stderr])
			stream.on('data', (chunk) => chunks.push(chunk));
		child.on('error', reject);
		child.on('close', (code, signal) =>
			resolve({ code: code ?? signal, said: Buffer.concat(chunks).toString('utf8') })
		);
	});
}

/**
 * Runs one test file.
 * @param {string} file Its path.
 * @returns {Promise<{lacks?: string, wrong?: string}>} The package it lacks, or what is wrong.
 */
async function runFile(file) {
	const { dir, base } = path.posix.parse(file);
	const suite = await python(['-m', 'unittest', 'discover', '-s', dir, '-p', base]);
	const none = suite.code === NO_TEST_RAN || /^Ran 0 tests/m.test(suite.said);
	const { code, said } = none ? await python([file]) : suite;
	if (code === 0) return {};
	const [, lacks] = LACKS.exec(said) || [];
	if (lacks) return { lacks: `${file} (${lacks})` };
	const wrong = `${file} (${code})\n${said.trimEnd().split('\n').slice(-TAIL_LINES).join('\n')}`;
	return { wrong };
}

/** The test files of a group, once those left out are checked to exist. */
function chosenFiles(group) {
	const files = gitPaths(paths.REPO_ROOT, ['ls-files', '-z', '*.py']).filter((file) =>
		NAME.test(file)
	);
	const left = LEFT_OUT.map(([glob, reason]) => {
		const pattern = globToRegExp(paths.expand(glob));
		const found = files.filter((file) => pattern.test(file));
		if (found.length === 0) throw new Error(`${glob} names no Python test: remove « ${reason} »`);
		return found;
	});
	const out = new Set(left.flat());
	return files.filter((file) => GROUPS[group](file) && !out.has(file));
}

/** What pip installs before the tests: each package at the version uv.lock pins. */
function pins() {
	const { package: locked } = parse(fs.readFileSync(path.join(paths.REPO_ROOT, 'uv.lock'), 'utf8'));
	return Object.values(PACKAGES).map((name) => {
		const found = locked.find((one) => one.name === name);
		if (!found) throw new Error(`uv.lock pins no ${name}: add it to pyproject.toml, then uv lock`);
		return `${name}==${found.version}`;
	});
}

/** Runs the command. */
async function main() {
	if (process.argv[2] === '--packages') return console.log(pins().join(' '));
	const [group = 'all', part = '', ...more] = process.argv.slice(2);
	if (!Object.hasOwn(GROUPS, group) || more.length > 0)
		throw new Error(
			`usage: run-python-tests.cjs [${Object.keys(GROUPS).join('|')}] [part of a path]`
		);
	const files = chosenFiles(group).filter((file) => file.includes(part));
	if (files.length === 0) throw new Error(`no Python test of ${group} has « ${part} » in its path`);
	const units = files.map((file) => ({ seconds: SECONDS, run: () => runFile(file) }));
	const results = await runPool(units, hostJobs());
	const [lacking, failed] = ['lacks', 'wrong'].map((kind) =>
		results.map((result) => result[kind]).filter(Boolean)
	);
	for (const words of failed) console.error(`\nFAIL ${words}`);
	if (lacking.length > 0) console.log(`\nNOT RUN, a package is missing: ${lacking.join(', ')}`);
	const passed = files.length - failed.length - lacking.length;
	console.log(`\n${passed} of ${files.length} Python test files pass (${group}).`);
	if (failed.length > 0 || (process.env.CI && lacking.length > 0)) process.exitCode = 1;
}

main().catch((error) => {
	console.error(error.stack);
	process.exit(2);
});
