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
const { spawnSync } = require('node:child_process');
const Verdict = require('./lib/change-verdict.cjs');
const { PROBES, missingPrerequisites } = require('./lib/host-prerequisites.cjs');
const { HOST_PREREQUISITES, loadInventory } = require('./lib/js-feature-inventory.cjs');
const { writeJournal } = require('./lib/journal-fixture.cjs');
const { baseLuaPaths } = require('./lib/change-baseline.cjs');
const { APP_ROOT } = require('./lib/change-features.cjs');
const { judgeRed, judgeLuaRed, classifyGateResult, basePath } = require('./verify-change.cjs');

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

// The push of 2026-12-24 passed with two stale generated files: something in the
// run had regenerated them, so the red drift check was green when run again.
verdict = Verdict.classifyFailures({
	failed: ['drift'],
	requiresOf: none,
	missing: none,
	retry: () => [],
	baseline: () => ({ failed: [], unknown: [] }),
	changedFiles: () => ['generated.json']
});
assert.deepEqual(verdict.blocking, ['drift'], 'a pass on files the run changed excuses nothing');
assert.deepEqual(verdict.passedAlone, []);
assert.ok(
	Verdict.describeVerdict(verdict).some((line) => line.includes('generated.json')),
	'the changed files are named'
);
{
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-tracked-files-'));
	const git = (...args) =>
		assert.equal(spawnSync('git', args, { cwd: root, encoding: 'utf8' }).status, 0);
	try {
		for (const name of ['edited', 'stale', 'kept']) fs.writeFileSync(path.join(root, name), 'old');
		git('init', '--quiet');
		git('add', '--all');
		git('-c', 'user.name=t', '-c', 'user.email=t@example.com', 'commit', '--quiet', '-m', 'base');
		fs.writeFileSync(path.join(root, 'edited'), 'by the user, before the gates');
		const changed = Verdict.watchTrackedFiles(root);
		fs.writeFileSync(path.join(root, 'untracked'), 'a report');
		assert.deepEqual(changed(), [], 'an edit made before the gates is not theirs');
		fs.writeFileSync(path.join(root, 'stale'), 'regenerated');
		fs.writeFileSync(path.join(root, 'edited'), 'and again');
		assert.deepEqual(changed().sort(), ['edited', 'stale']);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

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

for (const name of HOST_PREREQUISITES)
	assert.equal(typeof PROBES[name], 'function', `${name} may be declared, so it has a probe`);

// With nothing on PATH, each command probe says what is missing. The runner's Node
// stands in for a present python: only the name on PATH counts.
const emptyFolder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-verdict-path-'));
const realPath = process.env.PATH;
try {
	process.env.PATH = emptyFolder;
	for (const command of ['lua', 'luajit', 'makensis', 'python', 'llvm', 'go'])
		assert.match(PROBES[command](), /^no working .+ on PATH$/, command);
	const suffix = process.platform === 'win32' ? '.exe' : '';
	fs.copyFileSync(process.execPath, path.join(emptyFolder, `python${suffix}`));
	assert.equal(PROBES.python(), null, 'any interpreter name serves a check that looks for one');
	assert.notEqual(PROBES.python3(), null, 'a check that starts python3 needs that name');
} finally {
	process.env.PATH = realPath;
	fs.rmSync(emptyFolder, { recursive: true, force: true });
}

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
	writeJournal(path.join(journal, 'runner'));
	assert.deepEqual(
		Verdict.redChecksFromJournals(journal).sort(),
		['killed', 'red'],
		'a red result and an interrupted check are red'
	);
} finally {
	fs.rmSync(journal, { recursive: true, force: true });
}

// A whole gate is judged by the failures its output names (test-gate-failures.cjs).
const baseRed = { gate: (gate, info, names) => names, js: none, dispose() {} };
const baseGreen = { gate: () => [], js: none, dispose() {} };
const red = {
	status: 1,
	said: '1..1\nRUNNING 1/1 - a test\nnot ok 1 - a test — no\n# 0 passed, 1 failed.\n'
};
assert.equal(
	classifyGateResult('ahk-suite', judgeRed('ahk-suite', {}, red, baseRed), true).kind,
	'pre-existing',
	'a failure red on the base and on head does not block'
);
assert.equal(
	classifyGateResult('ahk-suite', judgeRed('ahk-suite', {}, red, baseGreen), true).kind,
	'candidate-regression',
	'a failure the base does not have, or cannot say, blocks'
);
assert.equal(
	classifyGateResult('ahk-suite', judgeRed('ahk-suite', {}, { status: 1 }, baseRed), true).kind,
	'candidate-regression',
	'a red that names no failure blocks, whatever the base says'
);

// The Lua suites are judged file by file. The pre-push run of 2026-12-20 was
// refused on a red the base shared (the IPv6 TCP probe) because a new test file
// made the whole base run unknown; and one red on the base used to excuse every
// other red of the suite.
/**
 * Judges a red Lua gate against synthetic runs.
 * @param {object} runs
 * @param {{files: string[], red: string[]|Record<string, string[]>}[]} runs.shards The red run.
 * @param {string[]|Record<string, string[]>} [runs.alone] Files red when run alone on the change.
 * @param {string[]|Record<string, string[]>} [runs.base] Files red on the base, alone or after
 *   others. A record names the failing tests of each file, a list means one same test.
 * @returns {Promise<{kind: string, lists: string[][], retried: string[], text: string}>}
 */
async function judgeLua({ shards, alone = [], base = [] }) {
	const prefix = `${APP_ROOT}/linux/`;
	const lists = [];
	const retried = [];
	const named = (red) =>
		Array.isArray(red) ? Object.fromEntries(red.map((file) => [file, ['one test']])) : red;
	const [aloneNames, baseNames] = [named(alone), named(base)];
	const printed = [];
	const log = console.log;
	console.log = (line) => printed.push(line);
	const judged = await judgeLuaRed(
		'linux',
		{ files: shards.flatMap((shard) => shard.files).map((file) => prefix + file) },
		{
			status: 1,
			shards: shards.map(({ files, red }) => ({
				files: files.map((file) => prefix + file),
				red: Object.keys(named(red)).map((file) => prefix + file),
				names: Object.fromEntries(
					Object.entries(named(red)).map(([file, names]) => [prefix + file, names])
				)
			}))
		},
		{
			lua: async (gate, asked) => {
				assert.equal(gate, 'linux');
				return asked.map(({ files, names }) => {
					const list = files.map((file) => file.slice(prefix.length));
					lists.push(list);
					// Like baselineContext().lua: a file the base lacks makes its list unknown.
					if (list.some((file) => file.startsWith('new_'))) return { red: [], unknown: true };
					const red = baseNames[list.at(-1)] || [];
					return { red: names.filter((name) => red.includes(name)), unknown: false };
				});
			}
		},
		async (gate, files) => {
			const names = files.map((file) => file.slice(prefix.length));
			retried.push(...names);
			return new Map(
				files.flatMap((file, at) => (aloneNames[names[at]] ? [[file, aloneNames[names[at]]]] : []))
			);
		}
	).finally(() => {
		console.log = log;
	});
	return {
		kind: classifyGateResult('linux', judged, true).kind,
		lists,
		retried,
		text: printed.join('\n')
	};
}

/** One red file, several tests: the base excuses the tests it fails too, by name. */
async function luaTestNames() {
	const file = 'old_b.lua';
	const twoTests = [{ files: ['old_a.lua', file], red: { [file]: ['known', 'fresh'] } }];
	const hidden = await judgeLua({
		shards: twoTests,
		alone: { [file]: ['known', 'fresh'] },
		base: { [file]: ['known'] }
	});
	assert.equal(
		hidden.kind,
		'candidate-regression',
		'a new failure in a file already red on the base blocks'
	);
	assert.match(hidden.text, /old_b\.lua — fresh$/m, 'and only the new failure is named');
	assert.equal(
		(
			await judgeLua({
				shards: twoTests,
				alone: { [file]: ['known', 'fresh'] },
				base: { [file]: ['fresh', 'known', 'other'] }
			})
		).kind,
		'pre-existing',
		'a file whose every failing test is red on the base is pre-existing'
	);
	const beside = await judgeLua({
		shards: twoTests,
		alone: { [file]: ['known'] },
		base: { [file]: ['known'] }
	});
	assert.equal(
		beside.kind,
		'candidate-regression',
		'a test red only beside its shard is judged too when another one is red alone'
	);
	assert.deepEqual(beside.lists, [[file], ['old_a.lua', file]]);
}

/** The Lua verdicts: what may be excused by the base, and what never is. */
async function luaVerdicts() {
	const shards = [
		{ files: ['old_a.lua', 'old_b.lua', 'new_c.lua'], red: ['old_b.lua'] },
		{ files: ['old_d.lua'], red: [] }
	];
	const shared = await judgeLua({ shards, alone: ['old_b.lua'], base: ['old_b.lua'] });
	assert.equal(shared.kind, 'pre-existing', 'a file red alone on both sides is pre-existing');
	assert.deepEqual(shared.retried, ['old_b.lua'], 'only the red file runs again on the change');
	assert.deepEqual(shared.lists, [['old_b.lua']], 'the base runs only the red file');

	assert.equal(
		(await judgeLua({ shards, alone: ['old_b.lua'], base: ['old_a.lua'] })).kind,
		'candidate-regression',
		'another red file of the base excuses nothing'
	);
	assert.equal(
		(await judgeLua({ shards, alone: ['old_b.lua'] })).kind,
		'candidate-regression',
		'a file red on the change and green on the base blocks'
	);
	const fresh = [{ files: ['old_a.lua', 'new_c.lua'], red: ['old_a.lua', 'new_c.lua'] }];
	assert.equal(
		(await judgeLua({ shards: fresh, alone: ['old_a.lua', 'new_c.lua'], base: ['old_a.lua'] }))
			.kind,
		'candidate-regression',
		'a red new file blocks beside a pre-existing red'
	);
	const ordered = await judgeLua({ shards });
	assert.equal(
		ordered.kind,
		'candidate-regression',
		'a file red only after its shard blocks when the base is green in that order'
	);
	assert.deepEqual(
		ordered.lists,
		[['old_a.lua', 'old_b.lua']],
		'the base replays the red file after the same earlier files'
	);
	assert.equal(
		(await judgeLua({ shards, base: ['old_b.lua'] })).kind,
		'pre-existing',
		'an order the base fails in too is pre-existing'
	);
	const silent = { status: 1, shards: [{ files: ['old_a.lua'], red: [] }] };
	const unowned = await judgeLuaRed('linux', { files: [] }, silent, {}, () => {
		throw new Error('nothing to re-run');
	});
	assert.equal(
		classifyGateResult('linux', unowned, true).kind,
		'candidate-regression',
		'a red run that names no red file blocks'
	);
	const dead = await judgeLuaRed(
		'linux',
		{ files: [`${APP_ROOT}/linux/old_a.lua`] },
		{ status: null, signal: null, error: new Error('no runner') },
		{ lua: async (_, asked) => asked.map(() => ({ red: [], unknown: false })) },
		async (_, files) => new Map(files.map((name) => [name, ['one test']]))
	);
	assert.notEqual(
		classifyGateResult('linux', dead, true).kind,
		'pre-existing',
		'a runner without a report has every file red'
	);
	await assert.rejects(
		Verdict.classifyLuaFiles({ shards: [{ files: ['a.lua'], red: [] }] }),
		/needs at least one red file/
	);
}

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

// The trees move together below a folder the base does not have: the Lua run on
// the base finds its runner and its driver by each tree's own id.
{
	const { ids } = require('../lib/repo-paths.cjs');
	const inBase = Object.fromEntries(
		Object.entries(ids).map(([id, value]) => [
			id,
			value.startsWith(`${APP_ROOT}/`) ? `zz_old${value.slice(APP_ROOT.length)}` : value
		])
	);
	for (const driver of ['macos', 'linux'])
		assert.deepEqual(
			baseLuaPaths((file) => basePath(file, ids, inBase), driver),
			{
				selector: 'zz_old/_shared/tests/lua/core/runner_files.lua',
				driverRoot: `zz_old/${driver}`
			}
		);
}

luaVerdicts()
	.then(luaTestNames)
	.then(() =>
		console.log(
			'[OK] change verdict: missing prerequisites skip, pre-existing reds pass, introduced reds block.'
		)
	);
