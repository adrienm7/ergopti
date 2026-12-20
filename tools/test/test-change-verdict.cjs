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
const { judgeRed, classifyGateResult, basePath } = require('./verify-change.cjs');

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

// A Lua file list mixing files the base lacks with files it has: the pre-push
// run of 2026-12-20 was refused on a red the base shared (the IPv6 TCP probe)
// because a new test file made the whole base run unknown.
const luaInfo = { files: ['old_a.lua', 'old_b.lua', 'new_c.lua'] };
const luaBase = (redOnBase) => {
	const calls = [];
	return {
		calls,
		lacks: (files) => files.filter((file) => file.startsWith('new_')),
		gate: (gate, info) => {
			calls.push(info.files);
			// Like baselineContext().gate: a file the base lacks makes the run unknown.
			if (info.files.some((file) => file.startsWith('new_')))
				return { failed: [], unknown: [gate] };
			return { failed: redOnBase ? [gate] : [], unknown: [] };
		},
		js: none,
		dispose() {}
	};
};
const redWhen = (redFiles) => (gate, files) => files.some((file) => redFiles.includes(file));
const judgeLua = (base, redAlone) =>
	classifyGateResult('linux', judgeRed('linux', luaInfo, red, base, redAlone), true).kind;

let sharedBase = luaBase(true);
assert.equal(
	judgeLua(sharedBase, redWhen(['old_a.lua'])),
	'pre-existing',
	'new files green alone and old files red on the base too: pre-existing'
);
assert.deepEqual(
	sharedBase.calls,
	[['old_a.lua', 'old_b.lua']],
	'the base runs only the files it has'
);
assert.equal(
	judgeLua(luaBase(true), redWhen(['new_c.lua'])),
	'candidate-regression',
	'a red new file blocks even when the base is red'
);
assert.equal(
	judgeLua(luaBase(false), redWhen(['old_a.lua'])),
	'candidate-regression',
	'old files red on the change and green on the base block'
);
assert.equal(
	judgeLua(luaBase(true), redWhen([])),
	'candidate-regression',
	'halves that pass apart while the whole run was red block'
);
assert.throws(
	() =>
		Verdict.classifyNewFiles({
			gate: 'hs',
			files: ['a.lua'],
			newFiles: [],
			redAlone: () => true,
			baseline: () => ({ failed: [], unknown: [] })
		}),
	/needs at least one new file/,
	'classifyNewFiles refuses an empty new-file list'
);
const unknownBase = { ...luaBase(true), gate: () => ({ failed: [], unknown: ['linux'] }) };
assert.equal(
	judgeLua(unknownBase, redWhen(['old_a.lua'])),
	'candidate-regression',
	'a base that cannot run the old files proves nothing and blocks'
);

// A folder move leaves every test file at another path in the base: each is
// compared with its base self through the base's manifest, the longest id first,
// instead of all of them counting as new files that cannot be pre-existing.
{
	const current = {
		zz_app: 'zz_new/app',
		'zz_app.shared': 'zz_new/app/_shared',
		zz_tools: 'zz_tools'
	};
	const base = {
		zz_app: 'zz_old/app_plus',
		'zz_app.shared': 'zz_old/app_plus/_shared',
		zz_tools: 'zz_tools'
	};
	assert.equal(
		basePath('zz_new/app/linux/tests/unit/test_x.lua', current, base),
		'zz_old/app_plus/linux/tests/unit/test_x.lua'
	);
	assert.equal(basePath('zz_new/app', current, base), 'zz_old/app_plus');
	assert.equal(
		basePath(
			'zz_new/app/_shared/tests/x.lua',
			{ ...current, 'zz_app.shared': 'zz_new/app/common' },
			base
		),
		'zz_old/app_plus/_shared/tests/x.lua',
		'a file outside a renamed anchor follows its root'
	);
	assert.equal(basePath('zz_tools/test/x.cjs', current, base), 'zz_tools/test/x.cjs');
	assert.equal(
		basePath('zz_new/app/x.lua', current, { zz_tools: 'zz_tools' }),
		'zz_new/app/x.lua',
		'an id the base lacks keeps the path'
	);
	assert.equal(basePath('zz_new/application/x', current, base), 'zz_new/application/x');
}

console.log(
	'[OK] change verdict: missing prerequisites skip, pre-existing reds pass, introduced reds block.'
);
