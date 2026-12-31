// tools/test/test-ubuntu-ci-acquisition.cjs
/** Pins host archive acquisition; distro containers retain their own managers. */
'use strict';

const { REPO_ROOT: root, expand: repoPath, abs: repoAbs } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const pipeline = require('./ci-pipeline.cjs');
const browsers = require('../ci/runner/install-playwright.cjs');
const archives = require('./lib/ubuntu-archive-steps.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const { rel: ownerRel } = require('../lib/repo-paths.cjs');

// Each floor is the workflow's exact count of signed acquisitions, so dropping any
// one of them fails (ci-linux.yml 45 -> 46: the container proofs of 2026-11-10).
const scopes = new Map([
	// 49: the install steps of the real keyring proof (run_keyring_receipts.sh),
	// the live desktop actions proof (run_desktop_actions_live.sh) and the
	// Wayland clipboard owner receipt (run_clipboard_owner_wayland.sh); 50: the
	// layout source installed into a real X server (run_layout_source_live.lua);
	// 51: the file-manager actions proof (run_file_manager_actions_live.sh);
	// 52: the model page's first Ollama install (run_model_browser_runtime_webkit.sh);
	// 53: the live daemon's pointer metrics (run_pointer_metrics_live.sh).
	['ci-linux.yml', 53],
	['ci-macos.yml', 3],
	['ci-common.yml', 2],
	['linux-layout.yml', 2]
]);
const command = repoPath('sudo python3 "$GITHUB_WORKSPACE/{tools.ci}/runner/ubuntu_apt.py"');

/** Rejects host updates outside the owner, missing acquisitions or forgiven failures. */
function problems(text, rel, floor) {
	const errors = [];
	let count = 0;
	for (const job of pipeline.jobsOfText(text, rel)) {
		for (const step of pipeline.steps(job.body)) {
			const lines = pipeline.runOf(step.body) || [];
			for (const line of lines.filter((line) => !line.trimStart().startsWith('#'))) {
				if (
					/\bplaywright\s+install(?:-deps)?\b[^\n]*--with-deps|\bplaywright\s+install-deps\b/.test(
						line
					)
				)
					errors.push('delegated host acquisition escapes the signed owner');
				if (/\bsudo\s+apt(?:-get)?\s+/.test(line)) errors.push('unscoped host acquisition');
				if (!line.includes('ubuntu_apt.py')) continue;
				count++;
				if (!line.trimStart().startsWith(command + ' ')) errors.push('foreign acquisition owner');
				if (/\|\||\|\s*tee\b/.test(line)) errors.push('acquisition status may not be forgiven');
			}
		}
	}
	if (count < floor) errors.push('missing acquisition floor');
	return errors;
}

const browserCommand = repoPath('node {tools.ci}/runner/install-playwright.cjs chromium webkit');
const coreOwner = pipeline.locate('shared-validation');
assert.equal(coreOwner.file, repoPath('{github.workflows}/ci-common.yml'));
assert.equal(
	pipeline.field(pipeline.job('core'), 'uses'),
	repoPath('./{github.workflows}/ci-common.yml')
);
const coreWorkflow = pipeline.file(coreOwner.file);

// The root still owns host source admission even after its acquisition moved.
const rootWorkflow = pipeline.file(pipeline.ENTRY_REL);
assert.deepEqual(problems(rootWorkflow, pipeline.ENTRY_REL, 0), [], pipeline.ENTRY_REL);
const rootStep = pipeline.step(pipeline.job('validate'), 'Compute tag and version');
for (const [invocation, expected] of [
	['sudo apt-get update', 'unscoped host acquisition'],
	[
		'npx playwright install --with-deps chromium',
		'delegated host acquisition escapes the signed owner'
	]
]) {
	const changed = rootWorkflow.replace(rootStep, () => rootStep + '\n          ' + invocation);
	assert.notEqual(changed, rootWorkflow, 'the root acquisition mutation changes its actual owner');
	assert.ok(problems(changed, pipeline.ENTRY_REL, 0).includes(expected));
}

assert.equal(
	pipeline.stepField(
		pipeline.step(pipeline.job('common-e2e'), 'Install shared UI browsers'),
		'run'
	),
	browserCommand
);
const unscopedBrowser = coreWorkflow.replace(
	browserCommand,
	'npx playwright install --with-deps chromium webkit'
);
assert.notEqual(unscopedBrowser, coreWorkflow);
assert.ok(problems(unscopedBrowser, coreOwner.file, 1).length);

const catalogue = {
	'ubuntu24.04-x64': {
		tools: ['fontconfig'],
		chromium: ['libnss3', 'fontconfig'],
		webkit: ['libgtk-3-0t64']
	}
};
const selected = ['fontconfig', 'libnss3', 'libgtk-3-0t64'];
browsers.pinnedVersion('1.58.2', '1.58.2');
for (const [actual, expected] of [
	['1.58.1', '1.58.2'],
	['1.58.2', undefined],
	[undefined, undefined],
	['', '']
])
	assert.throws(() => browsers.pinnedVersion(actual, expected));
assert.deepEqual(
	browsers.prerequisites('ubuntu24.04-x64', true, catalogue, ['chromium', 'webkit']),
	selected
);
for (const [platform, official, data, names] of [
	['debian12-x64', true, catalogue, ['chromium']],
	['ubuntu24.04-x64', false, catalogue, ['chromium']],
	['ubuntu24.04-x64', true, {}, ['chromium']],
	['ubuntu24.04-x64', true, catalogue, []],
	['ubuntu24.04-x64', true, catalogue, ['chromium', 'chromium']],
	['ubuntu24.04-x64', true, catalogue, ['--with-deps']],
	[
		'ubuntu24.04-x64',
		true,
		{ 'ubuntu24.04-x64': { tools: ['-o'], chromium: ['libnss3'] } },
		['chromium']
	]
])
	assert.throws(() => browsers.prerequisites(platform, official, data, names));
for (const [acquisition, browserExit] of [
	[0, 0],
	[100, 0],
	[0, 42]
]) {
	const calls = [];
	const waits = [];
	const result = browsers.prepare(['chromium', 'webkit'], {
		platform: 'ubuntu24.04-x64',
		official: true,
		catalogue,
		cli: '/owned/playwright/cli.js',
		execute: (exe, args) => {
			calls.push([exe, args]);
			return { status: calls.length === 1 ? acquisition : browserExit, signal: null };
		},
		log: () => {},
		sleep: (milliseconds) => waits.push(milliseconds)
	});
	assert.equal(result, acquisition || browserExit);
	// A failed browser download is retried to its bound and keeps its own status;
	// a failed native acquisition already retried inside ubuntu_apt.py.
	const expectedCalls =
		acquisition !== 0 ? 1 : browserExit === 0 ? 2 : 1 + browsers.BROWSER_ATTEMPTS;
	assert.equal(calls.length, expectedCalls);
	assert.deepEqual(waits, browserExit !== 0 ? browsers.BROWSER_BACKOFF_MS : []);
	assert.deepEqual(calls[0], [
		'sudo',
		[
			'python3',
			repoAbs('tools.ci', 'runner/ubuntu_apt.py'),
			'-y',
			'--no-install-recommends',
			...selected
		]
	]);
	if (acquisition === 0)
		assert.deepEqual(calls[1], [
			process.execPath,
			['/owned/playwright/cli.js', 'install', 'chromium', 'webkit']
		]);
}
// browser-download-retry-2026-11-23: one stalled CDN transfer stops only its
// own attempt, and the rerun uses the same command with the same deadline.
{
	const calls = [];
	const waits = [];
	const logs = [];
	const stalled = Object.assign(new Error('spawnSync node ETIMEDOUT'), { code: 'ETIMEDOUT' });
	const result = browsers.prepare(['chromium', 'webkit'], {
		platform: 'ubuntu24.04-x64',
		official: true,
		catalogue,
		cli: '/owned/playwright/cli.js',
		execute: (exe, args, options) => {
			calls.push([exe, args, options]);
			if (calls.length === 2) return { error: stalled, status: null, signal: 'SIGTERM' };
			return { status: 0, signal: null };
		},
		log: (message) => logs.push(message),
		sleep: (milliseconds) => waits.push(milliseconds)
	});
	assert.equal(result, 0);
	assert.equal(calls.length, 3);
	assert.equal(calls[0][2], undefined, 'the native acquisition keeps its own internal bounds');
	assert.deepEqual(calls[1], calls[2], 'the retry repeats the same command and deadline');
	assert.deepEqual(calls[1][2], { timeout: browsers.BROWSER_ATTEMPT_TIMEOUT_MS });
	assert.deepEqual(waits, [browsers.BROWSER_BACKOFF_MS[0]]);
	assert.deepEqual(logs, [
		'Playwright browser download attempt 1 of 3 exceeded 600 s; retrying in 15 s'
	]);
}
{
	let calls = 0;
	const logs = [];
	const stalled = Object.assign(new Error('spawnSync node ETIMEDOUT'), { code: 'ETIMEDOUT' });
	const result = browsers.prepare(['chromium'], {
		platform: 'ubuntu24.04-x64',
		official: true,
		catalogue,
		cli: '/owned/playwright/cli.js',
		execute: () =>
			++calls === 1
				? { status: 0, signal: null }
				: { error: stalled, status: null, signal: 'SIGTERM' },
		log: (message) => logs.push(message),
		sleep: () => {}
	});
	assert.equal(result, 1, 'a download that stalls on every attempt fails the step');
	assert.equal(calls, 1 + browsers.BROWSER_ATTEMPTS);
	assert.equal(logs.at(-1), 'Playwright browser download failed on each of its 3 attempts');
}
for (const terminal of [
	{ status: null, signal: null },
	{ status: 0, signal: 'SIGTERM' }
]) {
	assert.throws(() =>
		browsers.prepare(['chromium'], {
			platform: 'ubuntu24.04-x64',
			official: true,
			catalogue,
			execute: () => terminal
		})
	);
}
const spawnFailure = new Error('Constructed child acquisition refusal');
assert.throws(
	() =>
		browsers.prepare(['chromium'], {
			platform: 'ubuntu24.04-x64',
			official: true,
			catalogue,
			execute: () => ({ error: spawnFailure })
		}),
	(error) => error === spawnFailure
);
for (const terminal of [
	{ status: null, signal: null },
	{ status: 0, signal: 'SIGTERM' },
	{ status: 0 },
	{ error: spawnFailure }
]) {
	let calls = 0;
	assert.throws(
		() =>
			browsers.prepare(['chromium'], {
				platform: 'ubuntu24.04-x64',
				official: true,
				catalogue,
				cli: '/owned/playwright/cli.js',
				execute: () => (++calls === 1 ? { status: 0, signal: null } : terminal)
			}),
		terminal.error ? (error) => error === spawnFailure : undefined
	);
	assert.equal(calls, 2, 'browser terminal refusal follows exactly one successful acquisition');
}

for (const [file, floor] of scopes) {
	const rel = repoPath('{github.workflows}/') + file;
	// A pipeline file is read with its composite actions inlined, so the
	// acquisitions of the shared build actions count where they run.
	const text = pipeline.files().some((entry) => entry.rel === rel)
		? pipeline.file(rel)
		: readSpelled(path.join(root, rel));
	assert.deepEqual(problems(text, rel, floor), [], rel);
	if (file === 'ci-linux.yml') {
		const owned = pipeline
			.jobsOfText(text, rel)
			.filter((job) => job.id === 'e2e-linux')
			.flatMap((job) => pipeline.steps(job.body))
			.filter(
				(step) =>
					step.name === 'Install prerequisites for Qualify three actual XI2 property cookies'
			);
		assert.equal(owned.length, 1, 'the XI2 acquisition retains one genuine E2E install owner');
		const invocation = command + ' -y --no-install-recommends gcc libx11-dev libxi-dev xvfb';
		assert.equal(
			(pipeline.runOf(owned[0].body) || []).filter((line) => line.trim() === invocation).length,
			1,
			'the XI2 C and display prerequisites retain the signed acquisition owner'
		);
		assert.equal(text.split(invocation).length, 2, 'the XI2 acquisition mutation is unique');
		const withoutXi2 = text.replace(invocation, 'echo "XI2 acquisition omitted"');
		assert.notEqual(withoutXi2, text, 'the XI2 omission must change the actual workflow');
		assert.ok(
			problems(withoutXi2, rel, floor).includes('missing acquisition floor'),
			'the new XI2 acquisition cannot compensate for an omitted mandatory invocation'
		);
		const luaJitInvocation =
			command +
			' -y --no-install-recommends gcc luajit libx11-dev libxi-dev libx11-xcb1 libxkbcommon-dev libxkbcommon-x11-dev xkb-data xvfb';
		const luaJitOwner = pipeline
			.jobsOfText(text, rel)
			.filter((job) => job.id === 'integration-linux')
			.flatMap((job) => pipeline.steps(job.body))
			.filter(
				(step) =>
					step.name ===
					'Install prerequisites for Qualify actual LuaJIT XI2 ABI and property cookies'
			);
		assert.equal(
			luaJitOwner.length,
			1,
			'the LuaJIT acquisition retains one genuine independent integration owner'
		);
		assert.equal(
			(pipeline.runOf(luaJitOwner[0].body) || []).filter((line) => line.trim() === luaJitInvocation)
				.length,
			1,
			'the LuaJIT prerequisites retain the signed acquisition owner'
		);
		assert.equal(
			text.split(luaJitInvocation).length,
			2,
			'the LuaJIT acquisition mutation is unique'
		);
		const withoutLuaJit = text.replace(luaJitInvocation, 'echo "LuaJIT acquisition omitted"');
		assert.notEqual(withoutLuaJit, text, 'the LuaJIT omission must change the actual workflow');
		assert.ok(
			problems(withoutLuaJit, rel, floor).includes('missing acquisition floor'),
			'neither native XI2 acquisition can compensate for omission of the other'
		);
	}
	for (const [name, replacement] of [
		['unscoped install', 'sudo apt-get install'],
		['unscoped update', 'sudo apt-get update && sudo apt-get install'],
		['wrong owner', 'python3 /foreign/ubuntu_apt.py'],
		['missing invocation', 'echo']
	]) {
		const changed = text.replace(command, replacement);
		assert.notEqual(changed, text, name + ' must actually mutate ' + rel);
		assert.ok(problems(changed, rel, floor).length, name + ' must refuse ' + rel);
	}
	for (const suffix of [' || true', ' || exit 0', ' | tee acquired.log']) {
		const changed = text.replace(/(ubuntu_apt\.py"[^\n]*)/, '$1' + suffix);
		assert.notEqual(changed, text, 'failure mutation must find an invocation');
		assert.ok(problems(changed, rel, floor).length, 'swallowed status must refuse ' + rel);
	}
}

// The archive cache directory has one owner, ubuntu_apt.py's DEB_CACHE: every
// workflow path naming it must be that directory or one of its two halves.
const cacheOwner = readSpelled(repoAbs('tools.ci', 'runner/ubuntu_apt.py'));
const debCache = (cacheOwner.match(/^DEB_CACHE = Path\("([^"]+)"\)$/m) || [])[1];
assert.ok(debCache, 'ubuntu_apt.py declares DEB_CACHE');
for (const [rel, floor] of [
	[`${archives.ACTIONS_REL}/restore-ubuntu-archives/action.yml`, 3],
	[`${archives.ACTIONS_REL}/save-ubuntu-archives/action.yml`, 2]
]) {
	const mentions =
		fs
			.readFileSync(path.join(root, rel), 'utf8')
			.match(/\/var\/cache\/ergopti-ubuntu-apt-debs[^\s"']*/g) || [];
	assert.ok(mentions.length >= floor, `${rel} names each use of the archive cache`);
	for (const mention of mentions)
		assert.ok([debCache, debCache + '/used'].includes(mention), 'foreign archive path ' + mention);
}

// On 2026-12-30 the site job had no cache, and a slow mirror held it for its 30 minutes.
const folder = (rel, name) => fs.readdirSync(path.join(root, rel)).map((entry) => name(rel, entry));
const sources = [
	...folder(ownerRel('github.workflows'), (rel, entry) => `${rel}/${entry}`),
	...folder(archives.ACTIONS_REL, (rel, entry) => `${rel}/${entry}/action.yml`)
]
	.filter((rel) => rel.endsWith('.yml'))
	.map((rel) => ({ rel, text: readSpelled(path.join(root, rel)) }));
assert.deepEqual(archives.archiveProblems(sources), []);
/** The faults once one file is changed. */
function archiveFaults(name, from, to) {
	const changed = sources.map((source) =>
		source.rel.endsWith(name) ? { ...source, text: source.text.replaceAll(from, to) } : source
	);
	return archives
		.archiveProblems(changed)
		.map((problem) => problem.replace(/^\S*\/(?=[\w-]+(\/action)?\.yml)/, ''));
}
for (const [action, fault, jobs] of [
	['restore', 'is not restored before its install', 5],
	['save', 'is not kept', 2]
]) {
	const browsers = '\n        with:\n          set: shared-ui';
	const call = `./${archives.ACTIONS_REL}/${action}-ubuntu-archives${browsers}`;
	const faults = archiveFaults('ci-common.yml', call, `actions/checkout@v4${browsers}`);
	// Without a keeper left, no list is the one to keep.
	if (action === 'save') assert.deepEqual(faults, ['shared-ui: 0 package lists are kept, not one']);
	else assert.equal(faults.filter((problem) => problem.includes(fault)).length, jobs, action);
}
assert.deepEqual(archiveFaults('unstable-tests.yml', 'set: native-tools', 'set: other'), [
	'unstable-tests.yml stress: native-tools is not restored before its install'
]);
assert.deepEqual(
	archiveFaults('install-android-tools/action.yml', 'steps.archives.outputs', 'steps.a.outputs'),
	['action.yml action: android is kept wrongly']
);
const siteInstall =
	'Install production site browsers\n        timeout-minutes: 30\n        run: ' + browserCommand;
assert.equal(
	archiveFaults('ci-common.yml', siteInstall, siteInstall.replace(' webkit', ''))[0],
	'shared-ui: 2 package lists are kept, not one'
);

// The locked Playwright admits only the Ubuntu releases its own host check
// names. ubuntu-latest moved to 26.04 under it (2026-11) and every browser
// install refused the host, so each job that installs the browsers names a
// release, and that release must be one the locked version supports.
const hostPlatform = fs.readFileSync(
	path.join(
		path.dirname(require.resolve('playwright-core/package.json')),
		'lib/server/utils/hostPlatform.js'
	),
	'utf8'
);
const supportedUbuntu = new Set(
	[...hostPlatform.matchAll(/isUbuntu && version === "(\d+\.\d+)"/g)].map((match) => match[1])
);
assert.ok(supportedUbuntu.size > 0, 'the locked Playwright host check names no Ubuntu release');

/** Lists the browser-installing jobs whose runner the locked Playwright refuses. */
function browserRunnerProblems(text, rel) {
	const found = { jobs: 0, errors: [] };
	for (const job of pipeline.jobsOfText(text, rel)) {
		const installs = pipeline
			.steps(job.body)
			.some((step) =>
				(pipeline.runOf(step.body) || []).some((line) =>
					line.includes(repoPath('{tools.ci}/runner/install-playwright.cjs'))
				)
			);
		if (!installs) continue;
		found.jobs++;
		const runner = pipeline.field(job.body, 'runs-on');
		const release = /^ubuntu-(\d+\.\d+)$/.exec(runner || '');
		if (!release || !supportedUbuntu.has(release[1]))
			found.errors.push(`${rel} ${job.id}: runner ${runner} is not a release Playwright supports`);
	}
	return found;
}

const browserRunners = browserRunnerProblems(coreWorkflow, coreOwner.file);
assert.equal(
	browserRunners.jobs,
	5,
	'the two shared UI E2E jobs, the site accessibility shard, site geometry and site install jobs install the browsers'
);
assert.deepEqual(browserRunners.errors, []);
const floatingRunner = coreWorkflow.replace(/runs-on: ubuntu-24\.04\b/g, 'runs-on: ubuntu-latest');
assert.notEqual(floatingRunner, coreWorkflow, 'the runner mutation changes the workflow');
assert.equal(browserRunnerProblems(floatingRunner, coreOwner.file).errors.length, 5);

for (const [suite, tests] of [
	['ubuntu_apt_test.py', 41],
	['ubuntu_apt_slow_mirror_test.py', 9]
]) {
	const result = spawnSync(
		process.platform === 'win32' ? 'python' : 'python3',
		[ownerRel('tools.ci', `runner/${suite}`)],
		{ cwd: root, encoding: 'utf8' }
	);
	assert.ifError(result.error);
	assert.equal(result.signal, null);
	assert.equal(result.status, 0, result.stdout + result.stderr);
	assert.ok(result.stderr.includes(`Ran ${tests} tests in `), result.stderr);
}
console.log('PASS: signed Ubuntu host acquisition, failure controls and workflow mutations');
