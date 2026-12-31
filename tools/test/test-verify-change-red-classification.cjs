// tools/test/test-verify-change-red-classification.cjs

/**
 * A red result is evidence of an outcome, not automatically evidence that the
 * current diff caused it. Pin the three-way classification used by the
 * change-scoped diagnostic mode.
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const vm = require('node:vm');
const { createRequire } = require('node:module');

const { classifyGateResult, GATE_COMMANDS } = require(path.resolve(__dirname, 'verify-change.cjs'));
const { PROBES, GATE_REQUIRES, missingPrerequisites } = require('./lib/host-prerequisites.cjs');

let result = classifyGateResult('js', { status: 1 }, true);
assert.equal(result.kind, 'candidate-regression');
assert.equal(result.blockingInDiagnosis, true);

result = classifyGateResult('js', { status: 1 }, false);
assert.equal(result.kind, 'baseline-or-history');
assert.equal(result.blockingInDiagnosis, false);

result = classifyGateResult('js', { status: null, error: new Error('spawn failed') }, true);
assert.equal(result.kind, 'environment-failure');
assert.equal(result.blockingInDiagnosis, true);

result = classifyGateResult('ahk-suite', { skipped: 'interpreter absent' }, true);
assert.equal(result.kind, 'environment-deferral');
assert.equal(result.blockingInDiagnosis, false);

result = classifyGateResult('js', { status: 0 }, true);
assert.equal(result.kind, 'pass');

// The native Linux gates were red on every host without what only CI installs,
// whatever the change: each names what it cannot make itself.
for (const gate of [
	'linux-nix-native',
	'linux-updater-temp-native',
	'linux-updater-archive-native',
	'linux-managed-http-native',
	'linux-runtime-native',
	'linux-portable-network-native'
])
	assert.ok(
		GATE_COMMANDS[gate] && GATE_REQUIRES[gate]?.length > 0,
		`${gate} declares its host prerequisites`
	);
for (const [gate, requires] of Object.entries(GATE_REQUIRES))
	for (const name of requires)
		assert.ok(Object.hasOwn(PROBES, name), `${gate} requires ${name}, which no probe answers`);
assert.deepEqual(
	missingPrerequisites(['zstd'], { hostedCi: true, probes: { zstd: () => 'absent' } }),
	[],
	'a hosted runner never defers a gate: what it lacks stays a red'
);

console.log('verify-change red classification: ok');

/**
 * Runs the actual CLI control flow with synthetic Git and child-process receipts.
 * No platform suite executes and no working tree is modified.
 * @param {string} failedScript Npm script whose child returns failure.
 * @param {boolean} full Whether to exercise full diagnostic classification.
 * @param {string[]} files Changed paths supplied by the synthetic Git receipt.
 * @param {string[]} absent Host prerequisites the fixture lacks.
 * @returns {object} Captured exit, commands and diagnostic output.
 */
function reportCli(
	failedScript,
	full = true,
	files = [repoPath('{docs.audits}/performance/ahk/report.md')],
	absent = []
) {
	const source = path.join(__dirname, 'verify-change.cjs');
	const originalRequire = createRequire(source);
	const entry = { exports: {} };
	const output = [];
	const commands = [];
	let exitCode;
	function load(name) {
		// The planner's host guard probes the real host; these cases pin red classification only.
		if (name === './lib/host-toolchain.cjs') return { requireCiEquivalentHost() {} };
		// A host with Wine must neither run the suite nor change the classification under test.
		if (name === './lib/wine-gate.cjs')
			return { run: () => ({ skipped: 'no Wine in this fixture' }) };
		if (name === './lib/host-prerequisites.cjs')
			return {
				GATE_REQUIRES,
				missingPrerequisites: (names) =>
					names
						.filter((entry) => absent.includes(entry))
						.map((entry) => ({ name: entry, why: 'fixture' }))
			};
		if (name === 'node:fs') return { ...fs, existsSync: () => false };
		// It reads real commits; this fixture's range names none.
		if (name === '../lint/check-mount-edits.cjs') return { rangeMismatches: () => [] };
		if (name === './lib/diff-text.cjs') return { diffTextReader: () => () => '' };
		if (name === './lib/nearest-ahk-tests.cjs') return { nearestAhkTests: (tests) => tests };
		// The range's changed paths, as Git's inventory reader returns them.
		if (name === '../lib/host/git-paths.cjs') return { gitPaths: () => [...files] };
		if (name === 'node:child_process')
			return {
				execFileSync: (command) => {
					assert.equal(command, 'git');
					return files.join('\0') + '\0';
				},
				spawnSync: (command, args) => {
					assert.equal(command, 'npm', 'no real driver may execute in this fixture');
					commands.push(args[1]);
					return { status: args[1] === failedScript ? 1 : 0 };
				}
			};
		return originalRequire(name);
	}
	load.main = entry;
	vm.runInNewContext(fs.readFileSync(source, 'utf8'), {
		require: load,
		module: entry,
		__dirname,
		process: {
			argv: ['node', source, '--range=fixture', ...(full ? ['--all', '--diagnose'] : [])],
			env: process.env,
			platform: process.platform,
			exit: (code) => {
				exitCode = code;
			}
		},
		console: {
			log: (value) => output.push(String(value)),
			error: (value) => output.push(String(value))
		}
	});
	return { exitCode, commands, output: output.join('\n') };
}

let cli = reportCli('test:linux:runtime-native', true, undefined, ['zstd']);
assert(
	!cli.commands.includes('test:linux:runtime-native'),
	'a gate this host cannot run is not run'
);
assert.match(cli.output, /linux-runtime-native runs in CI only, this host lacks zstd \(fixture\)/);
cli = reportCli('test:js');
assert.equal(
	cli.exitCode,
	1,
	'a covering suite failure must not become non-blocking historical debt'
);
assert.match(cli.output, /js: candidate-regression/);
assert.equal(cli.commands.filter((script) => script === 'test:js').length, 1);
assert(
	!cli.commands.includes('lint:conventions:strict'),
	'full audits execute report lint through JS exactly once'
);
cli = reportCli('test:hs');
assert.equal(
	cli.exitCode,
	0,
	'an unrelated Hammerspoon failure remains historical for a report-only change'
);
assert.match(cli.output, /hs: baseline-or-history/);
cli = reportCli('lint:conventions:strict', false);
assert.equal(cli.exitCode, 1, 'standalone report lint failure must propagate to the CLI exit');
assert.deepEqual(cli.commands, [
	'format:check:changed',
	'lint:conventions:strict',
	'test:js:always',
	// The checks that scan the folder of the change.
	'test:js'
]);
cli = reportCli('format:check:changed', false);
assert.equal(cli.exitCode, 1, 'an actual formatting refusal must fail scoped verification');
assert.deepEqual(cli.commands, [
	'format:check:changed',
	'lint:conventions:strict',
	'test:js:always',
	// The checks that scan the folder of the change.
	'test:js'
]);
console.log(
	'verify-change report coverage: standalone, covering and unrelated failures classified correctly.'
);

const ahkTest = repoPath('{ergoptia.windows}/tests/unit/ai/menu/test_regressions.ahk');
cli = reportCli('test:ahk-loop-capture', false, [ahkTest]);
assert.equal(cli.exitCode, 1, 'a static loop-capture refusal must block an AHK-only change');
assert.deepEqual(cli.commands, [
	'test:ahk-encoding',
	'test:ahk-loop-capture',
	'test:js:always',
	'test:js'
]);
assert.match(cli.output, /ahk-loop-capture CANDIDATE-REGRESSION/);
cli = reportCli('test:js', false, [ahkTest, repoPath('{tools.test}/probe.cjs')]);
assert.equal(cli.exitCode, 1, 'the covering JS refusal must still block a mixed AHK change');
assert.equal(cli.commands.filter((script) => script === 'test:js').length, 1);
assert(
	!cli.commands.includes('test:ahk-loop-capture'),
	'the covering JS gate owns the static check'
);
cli = reportCli('test:js', true, [ahkTest]);
assert.equal(cli.exitCode, 1, 'a covering-suite failure remains blocking in full diagnosis');
assert.match(cli.output, /js: candidate-regression/);
assert(
	!cli.commands.includes('test:ahk-loop-capture'),
	'full audits also avoid repeating the guard'
);
console.log(
	'verify-change AHK loop guard: portable refusal and covering-suite deduplication passed.'
);
