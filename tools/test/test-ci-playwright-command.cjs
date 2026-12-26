// tools/test/test-ci-playwright-command.cjs

/**
 * ==============================================================================
 * MODULE: Browser Preparation Command Tests
 * DESCRIPTION:
 * Runs the command that installs the CI browsers on this host's own Playwright,
 * with every process it starts replaced: what it runs, in which order, how long
 * it waits and every refusal before anything runs.
 *
 * ROOT CAUSE ENCODED:
 * The preparation was tested through injected ports only, so the command's own
 * version checks, child processes and pauses were never run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Browsers = require('../ci/runner/install-playwright.cjs');
const { REPO_ROOT, abs } = require('../lib/repo-paths.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/runner/install-playwright.cjs');

function itsLimitsAreThoseOfTheStep() {
	assert.deepEqual(
		[Browsers.BROWSER_ATTEMPTS, Browsers.BROWSER_ATTEMPT_TIMEOUT_MS, Browsers.BROWSER_BACKOFF_MS],
		[3, 600000, [15000, 30000]]
	);
}

function aForeignBrowserOrGroupIsRefused() {
	const catalogue = {
		'ubuntu24.04-x64': { tools: ['a'], chromium: [], webkit: 'b', firefox: ['c'] }
	};
	const select = (names) => Browsers.prerequisites('ubuntu24.04-x64', true, catalogue, names);
	assert.throws(() => select(['firefox']), /browser selection refused/);
	for (const name of ['chromium', 'webkit'])
		assert.throws(() => select([name]), /native prerequisite catalogue refused/, name);
}

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'playwright-'));
const log = path.join(work, 'log');
const NOTE = `(line) => require('node:fs').appendFileSync(${JSON.stringify(log)}, line + '\\n')`;

/**
 * Runs the command with its processes, its pause and optionally its host planted.
 * @param {number[]} statuses Exit status of each process in turn; 0 once spent.
 */
function command(args, { statuses = [], before = '' } = {}) {
	fs.writeFileSync(log, '');
	const stub = path.join(work, 'stub.cjs');
	fs.writeFileSync(
		stub,
		`const statuses = ${JSON.stringify(statuses)};
require('node:child_process').spawnSync = (command, args, options) => {
	(${NOTE})(JSON.stringify({ command, args, options }));
	return { status: statuses.shift() ?? 0, signal: null };
};
Atomics.wait = (view, index, value, ms) => (${NOTE})(JSON.stringify({ wait: [view.length, view[index], value, ms] }));
${before}
`
	);
	const done = spawnSync(process.execPath, ['--require', stub, SCRIPT, ...args], {
		encoding: 'utf8'
	});
	const calls = fs.readFileSync(log, 'utf8').split('\n').filter(Boolean).map(JSON.parse);
	return { ...done, calls };
}

/** On a supported Ubuntu host the command installs packages, then browsers. */
function theCommandPreparesTheHost() {
	const done = command(['chromium']);
	assert.equal(done.status, 0, done.stderr);
	const [packages, download, ...rest] = done.calls;
	assert.deepEqual(rest, []);
	assert.equal(packages.command, 'sudo');
	assert.deepEqual(packages.args.slice(0, 4), [
		'python3',
		abs('tools.ci', 'runner/ubuntu_apt.py'),
		'-y',
		'--no-install-recommends'
	]);
	assert.deepEqual(packages.options, { stdio: 'inherit' });
	const cli = path.join(path.dirname(require.resolve('playwright/package.json')), 'cli.js');
	assert.deepEqual(
		[download.command, download.args],
		[process.execPath, [cli, 'install', 'chromium']]
	);
	assert.deepEqual(download.options, { stdio: 'inherit', timeout: 600000 });
	// Every download fails: the status stands, after the two pauses.
	const failed = command(['chromium'], { statuses: [0, 7, 7, 7] });
	assert.equal(failed.status, 7, failed.stderr);
	assert.deepEqual(
		failed.calls.filter(({ wait }) => wait).map(({ wait }) => wait),
		[
			[1, 0, 0, 15000],
			[1, 0, 0, 30000]
		]
	);
	assert.match(failed.stderr, /attempt 1 of 3 exited with status 7; retrying in 15 s/);
	assert.match(failed.stderr, /failed on each of its 3 attempts/);
}

function theCommandRefusesBeforeAnyProcess() {
	const refused = (done, message) => {
		assert.equal(done.status, 1, done.stdout);
		assert.match(done.stderr, message);
		assert.deepEqual(done.calls, []);
	};
	refused(command([]), /browser selection refused/);
	refused(
		command(['chromium'], {
			before: "Object.defineProperty(process, 'platform', { value: 'darwin' });"
		}),
		/^Native Ubuntu browser preparation requires Linux\.\n$/
	);
	const lock = path.join(REPO_ROOT, 'package-lock.json');
	for (const owner of ['playwright-core', 'playwright']) {
		const before = `const lock = require(${JSON.stringify(lock)});
lock.packages['node_modules/${owner}'].version = '0.0.0';`;
		refused(command(['chromium'], { before }), /installed version differs from the lock/);
	}
}

/** Whether this host is one the locked Playwright prepares. */
function supportedHost() {
	const core = path.dirname(require.resolve('playwright-core/package.json'));
	const host = require(path.join(core, 'lib/server/utils/hostPlatform.js'));
	return process.platform === 'linux' && host.isOfficiallySupportedPlatform;
}

try {
	itsLimitsAreThoseOfTheStep();
	aForeignBrowserOrGroupIsRefused();
	if (supportedHost()) {
		theCommandPreparesTheHost();
		theCommandRefusesBeforeAnyProcess();
	}
	assertSilentImport(SCRIPT);
	console.log('PASS browser preparation: its processes, its pauses and its refusals');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
