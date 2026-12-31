// tools/test/test-linux-swift-launcher-build.cjs

/**
 * ==============================================================================
 * MODULE: Gate of the Launcher's Linux Build
 * DESCRIPTION:
 * Holds that a change of the launcher compiles its tests before a push, that a refused
 * build is red, and that a host without Swift says so instead of passing.
 *
 * ROOT CAUSE:
 * Two branches each named a test type the same way. Joined, the launcher's tests no
 * longer compiled on Linux, and the push was green: its only launcher gate needs a Mac.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { errorsOf, run, unavailable } = require('./run-linux-swift-launcher-build.cjs');
const { GATE_COMMANDS, selectGates } = require('./verify-change.cjs');

const GATE = 'swift-launcher-linux';
const TOOLCHAIN = () => '/toolchain';
const CLASH = "/tree/B.swift:1:6: error: invalid redeclaration of 'SystemCall'";

/** Runs the gate over a build that answers `answer`, and returns what it said. */
function judged(answer, find = TOOLCHAIN) {
	const told = [];
	let scratch = null;
	const code = run({
		find,
		jobs: 1,
		copy: (folder) => {
			assert.ok(fs.existsSync(folder), 'the scratch folder exists while it builds');
			scratch = folder;
			return folder;
		},
		build: (folder) => {
			assert.equal(folder, scratch, 'the prepared package is the one built');
			if (answer instanceof Error) throw answer;
			return answer;
		},
		log: (line) => told.push(line),
		error: (line) => told.push(line)
	});
	return { code, scratch, told: told.join('\n') };
}

function checkSelection() {
	for (const file of [
		repoPaths.rel('ergoptia.macos', 'launcher', 'Tests', 'Any.swift'),
		repoPaths.rel('ergoptia.macos', 'launcher', 'Sources', 'Any.swift'),
		repoPaths.expand('{tools}/mutation/swift/split.json'),
		repoPaths.expand('{tools}/mutation/swift/shims/Any.swift')
	])
		assert.ok(selectGates([file]).has(GATE), `${file} compiles the launcher`);
	assert.ok(!selectGates([repoPaths.rel('ergoptia.linux', 'any.lua')]).has(GATE));
	const { npm, platform, unavailable: lacking } = GATE_COMMANDS[GATE];
	assert.equal(platform, 'linux', 'a Mac compiles the real launcher instead');
	assert.equal(lacking, unavailable, 'a host without Swift is skipped with its reason');
	const manifest = path.join(repoPaths.REPO_ROOT, 'package.json');
	const { scripts } = JSON.parse(fs.readFileSync(manifest, 'utf8'));
	assert.match(scripts[npm], /^node \S+\/run-linux-swift-launcher-build\.cjs$/);
}

function checkVerdicts() {
	const good = judged({ ok: true, output: '' });
	assert.equal(good.code, 0);
	assert.match(good.told, /no test was run/, 'a build does not pass for a test run');
	assert.ok(!fs.existsSync(good.scratch), 'nothing stays behind');

	const bad = judged({ ok: false, output: `[1/2] Compiling\n${CLASH}\n${CLASH}\nnote: here` });
	assert.equal(bad.code, 1);
	assert.equal(bad.told.split(CLASH).length, 2, 'an error is told once');
	assert.ok(!bad.told.includes('[1/2]'), 'the progress of the build is not told');
	assert.ok(!fs.existsSync(bad.scratch), 'nothing stays behind a refused build');

	assert.deepEqual(errorsOf('linker stopped'), ['linker stopped'], 'a refusal is never silent');
}

function checkMissingSwift() {
	assert.match(
		unavailable(() => null),
		/was not run here/
	);
	assert.equal(unavailable(TOOLCHAIN), '');
	const absent = judged({ ok: true, output: '' }, () => null);
	assert.equal(absent.code, 1, 'started by hand without Swift, it does not pass');
	assert.equal(absent.scratch, null, 'and it builds nothing');
	assert.throws(() => judged(new Error('swift could not run')), /could not run/);
}

checkSelection();
checkVerdicts();
checkMissingSwift();
console.log(
	"[OK] the launcher's Linux build is selected, red when refused, and never a silent pass"
);
