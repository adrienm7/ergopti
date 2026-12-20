// tools/test/test-change-verdict.cjs

/**
 * ==============================================================================
 * MODULE: Change Verdict Self-Test
 * DESCRIPTION:
 * Proves that verify-change blocks a push only on reds the pushed range
 * introduced: a red whose host prerequisite is missing is not run here, a red
 * also red on the base is pre-existing, and only a red that is green (or
 * absent) on the base blocks.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-17 every pre-push run on the maintainer's PC was refused by
 * seventeen JS checks that fail there whatever the change (no python3, no
 * symlink privilege, no long paths, dev's own reds), so no push could pass.
 * ==============================================================================
 */

'use strict';

require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Verdict = require('./lib/change-verdict.cjs');
const { missingPrerequisites } = require('./lib/host-prerequisites.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { judgeRed, classifyGateResult } = require('./verify-change.cjs');

const none = () => [];

// ==================================================
// ==================================================
// ======= 1/ Classification ========================
// ==================================================
// ==================================================

let verdict = Verdict.classifyFailures({
	failed: ['a'],
	requiresOf: none,
	missing: none,
	retry: (ids) => ids,
	baseline: () => ({ failed: ['a'], unknown: [] })
});
assert.deepEqual(verdict.preExisting, ['a'], 'a check red on head and on the base is pre-existing');
assert.deepEqual(verdict.blocking, [], 'a pre-existing red does not block');

verdict = Verdict.classifyFailures({
	failed: ['a'],
	requiresOf: none,
	missing: none,
	retry: (ids) => ids,
	baseline: () => ({ failed: [], unknown: [] })
});
assert.deepEqual(verdict.blocking, ['a'], 'a check green on the base and red on head blocks');

verdict = Verdict.classifyFailures({
	failed: ['new'],
	requiresOf: none,
	missing: none,
	retry: (ids) => ids,
	baseline: () => ({ failed: ['new'], unknown: ['new'] })
});
assert.deepEqual(
	verdict.blocking,
	['new'],
	'a check the base does not have cannot be pre-existing'
);

let baselineCalls = 0;
verdict = Verdict.classifyFailures({
	failed: ['py', 'b'],
	requiresOf: (id) => (id === 'py' ? ['python3'] : []),
	missing: (names) => names.map((name) => ({ name, why: 'absent' })),
	retry: () => [],
	baseline: () => {
		baselineCalls += 1;
		return { failed: [], unknown: [] };
	}
});
assert.deepEqual(
	verdict.environment.map((item) => item.id),
	['py'],
	'a red whose declared prerequisite is missing is not run here'
);
assert.deepEqual(verdict.passedAlone, ['b'], 'a red that passes when re-run alone is a pass');
assert.equal(baselineCalls, 0, 'nothing left red needs the base');
assert.deepEqual(verdict.blocking, []);
assert.ok(
	Verdict.describeVerdict(verdict).some((line) => line.startsWith('not run here (runs in CI): py')),
	'a missing prerequisite is reported loudly'
);

// ==================================================
// ==================================================
// ======= 2/ Prerequisite probes ===================
// ==================================================
// ==================================================

const absentProbes = {
	python3: () => 'absent',
	pwsh: () => null,
	symlink: () => null,
	'git-long-paths': () => null
};
assert.deepEqual(
	missingPrerequisites(['python3', 'pwsh'], { hostedCi: false, probes: absentProbes }),
	[{ name: 'python3', why: 'absent' }],
	'only the probed-absent prerequisite is missing'
);
assert.deepEqual(
	missingPrerequisites(['python3'], { hostedCi: true, probes: absentProbes }),
	[],
	'hosted CI must provide every prerequisite, so it never skips a red'
);
assert.throws(() => missingPrerequisites(['ruby'], { hostedCi: false, probes: absentProbes }));

const features = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-verdict-inventory-'));
try {
	const probeFolder = path.join(
		features,
		...require('../lib/repo-paths.cjs').rel('tools.test', 'features', 'probe').split('/')
	);
	fs.mkdirSync(probeFolder, { recursive: true });
	fs.writeFileSync(
		path.join(probeFolder, 'suite.json'),
		JSON.stringify({
			schema_version: 1,
			feature: 'probe',
			checks: [
				{
					id: 'probe-check',
					ordinal: 1,
					name: 'probe',
					cmd: 'node',
					args: ['probe.cjs'],
					repro: 'node probe.cjs',
					requires: ['ruby']
				}
			]
		})
	);
	assert.throws(
		() => loadInventory(features),
		/invalid host prerequisite/,
		'an undeclared prerequisite name is refused'
	);
} finally {
	fs.rmSync(features, { recursive: true, force: true });
}

// ==================================================
// ==================================================
// ======= 3/ Journals and whole gates ==============
// ==================================================
// ==================================================

const journal = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-verdict-journal-'));
try {
	fs.mkdirSync(path.join(journal, 'runner'));
	fs.writeFileSync(
		path.join(journal, 'runner', 'timings.ndjson'),
		[
			{ type: 'start', check_id: 'ok' },
			{ type: 'result', check_id: 'ok', status: 'PASS' },
			{ type: 'start', check_id: 'red' },
			{ type: 'result', check_id: 'red', status: 'FAIL' },
			{ type: 'start', check_id: 'killed' }
		]
			.map((row) => JSON.stringify(row))
			.join('\n')
	);
	assert.deepEqual(
		Verdict.redChecksFromJournals(journal).sort(),
		['killed', 'red'],
		'a red result and an interrupted check are red'
	);
} finally {
	fs.rmSync(journal, { recursive: true, force: true });
}

const baseRed = { gate: () => ({ failed: ['ahk-suite'], unknown: [] }), js: none, dispose() {} };
const baseGreen = { gate: () => ({ failed: [], unknown: [] }), js: none, dispose() {} };
const baseUnknown = {
	gate: () => ({ failed: [], unknown: ['ahk-suite'] }),
	js: none,
	dispose() {}
};
const red = { status: 1 };
assert.equal(
	classifyGateResult('ahk-suite', judgeRed('ahk-suite', {}, red, baseRed), true).kind,
	'pre-existing',
	'a gate red on the base and on head does not block'
);
assert.equal(
	classifyGateResult('ahk-suite', judgeRed('ahk-suite', {}, red, baseGreen), true).kind,
	'candidate-regression',
	'a gate green on the base and red on head blocks'
);
assert.equal(
	classifyGateResult('ahk-suite', judgeRed('ahk-suite', {}, red, baseUnknown), true).kind,
	'candidate-regression',
	'a gate the base cannot run proves nothing and blocks'
);

// ==================================================
// ==================================================
// ======= Lua suites listing files the base lacks ==
// ==================================================
// ==================================================

// A change that adds a test file left the base unable to run the listed suite,
// so every red of it blocked, a host-only one included (2026-12-20: an IPv6
// probe in a container without IPv6). The new files are now judged alone, and
// the files the base has are compared with the base.
const NEW = ['driver/tests/unit/test_new.lua'];
const OLD = ['driver/tests/unit/test_old.lua'];
/**
 * Splits a red Lua suite with fake runs.
 * @param {string[]} redOnChange Files whose run on the change is red.
 * @param {{failed: string[], unknown: string[]}} base Run of the old files on the base.
 * @returns {object} The verdict.
 */
const split = (redOnChange, base) =>
	Verdict.classifyNewFiles({
		gate: 'linux',
		newFiles: NEW,
		oldFiles: OLD,
		runChange: (files) => files.some((file) => redOnChange.includes(file)),
		runBase: () => base
	});
const suiteRedOnBase = { failed: ['linux'], unknown: [] };
const suiteGreenOnBase = { failed: [], unknown: [] };

verdict = split([...NEW], suiteGreenOnBase);
assert.equal(verdict.blocking.length, 1, 'a red new file blocks');
assert.match(verdict.blocking[0], /files the base lacks/);

verdict = split([...OLD], suiteRedOnBase);
assert.deepEqual(verdict.blocking, [], 'an existing file also red on the base does not block');
assert.equal(verdict.preExisting.length, 1, 'it is pre-existing');

verdict = split([...OLD], suiteGreenOnBase);
assert.equal(verdict.blocking.length, 1, 'an existing file newly red blocks');
assert.match(verdict.blocking[0], /files the base has/);

verdict = split([...OLD], { failed: [], unknown: ['linux'] });
assert.equal(
	verdict.blocking.length,
	1,
	'a base that cannot run the existing files proves nothing'
);

verdict = split([...NEW, ...OLD], suiteRedOnBase);
assert.equal(verdict.blocking.length, 1, 'a red new file blocks even beside a pre-existing red');
assert.equal(verdict.preExisting.length, 1);

verdict = split([], suiteRedOnBase);
assert.equal(verdict.blocking.length, 1, 'a suite red only when its files run together blocks');
assert.match(verdict.blocking[0], /together/);
assert.equal(verdict.passedAlone.length, 1, 'the existing files passed alone');

console.log(
	'[OK] change verdict: missing prerequisites skip, pre-existing reds pass, introduced reds block, new test files are judged alone.'
);
