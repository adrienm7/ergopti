// tools/test/push_gates/verify_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Runs Of The Change Gates
 * DESCRIPTION:
 * Holds the exit status of verify-change, which is what lets a push through, and what
 * it says to who reads it: a red must fail, a gate not run must be named, and nothing
 * may be recorded as passed that did not run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { test } = require('node:test');
const { APP } = require('./helpers/planner.cjs');
const { runPlanner, writeJournal } = require('./helpers/gate_run.cjs');
const { Evidence } = require('./helpers/planner.cjs');

/** A file of a folder that goes with its test. */
function temporary(t, name = 'verdict.json') {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-run-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	return path.join(folder, name);
}
const red = { status: 1, signal: null };

test('a change without a file passes and records an empty verdict', (t) => {
	const file = temporary(t);
	const { outcome, said, started } = runPlanner(t, ['--range=a..b', `--verdict-out=${file}`], {
		changed: []
	});
	assert.equal(outcome, 0);
	assert.deepEqual(said, ['verify-change: nothing changed — nothing to verify.']);
	assert.deepEqual(started, []);
	assert.equal(fs.readFileSync(file, 'utf8'), '{"gates":[]}\n');
});

test('a pass records the gates that ran, in order, and a red records nothing', (t) => {
	const file = temporary(t);
	const args = [`--verdict-out=${file}`];
	const checks = [{ id: 'always', args: [], always: true }];
	const pass = runPlanner(t, args, { changed: ['a.json'], checks });
	assert.equal(pass.outcome, 0);
	assert.equal(fs.readFileSync(file, 'utf8'), '{"gates":["format","js"]}\n');
	assert.equal(pass.said.at(-1), 'verify-change: every required gate passed.');
	fs.rmSync(file);
	const fail = runPlanner(t, args, {
		changed: ['a.json'],
		npm: (script) => (script === 'test:js' ? red : {})
	});
	assert.equal(fail.outcome, 1);
	assert.equal(fs.existsSync(file), false);
	assert.equal(fail.errors.at(-1), 'verify-change: 1 gate(s) failed.');
});

test('the gates are listed with their reasons, and a plan runs none', (t) => {
	const { outcome, said, started, errors } = runPlanner(t, ['--plan'], {
		changed: ['a.json', `${APP}/linux/x/a.sh`]
	});
	assert.equal(outcome, 0);
	assert.deepEqual([started, errors], [[], []]);
	const text = said.join('\n');
	assert.match(
		text,
		/^verify-change: 2 changed file\(s\)\.\nverify-change: silent-failure pre-checks passed\.\n\n {2}Gates required by this change:\n {3}- format {2}\(CI checks/
	);
	assert.match(text, /\n {7}e\.g\. a\.json\n/);
	const linux = [
		'       0 test file(s) of this change; the complete suite runs in CI and with --all',
		`       no test names ${APP}/linux/x/a.sh`
	];
	assert.ok(text.includes(`\n${linux.join('\n')}\n`));
	assert.match(text, /\n {7}1 JS check\(s\) read the changed files\n/);
	assert.doesNotMatch(text, /CI lanes/);
});

test('a host unlike CI is refused before a run, not before a plan', (t) => {
	const asked = [];
	const doubles = {
		'./lib/host-toolchain.cjs': { requireCiEquivalentHost: (entry) => asked.push(entry) }
	};
	runPlanner(t, ['--plan'], { doubles });
	assert.deepEqual(asked, []);
	runPlanner(t, [], { doubles });
	assert.deepEqual(asked, ['verify-change']);
});

test('the CI lanes of a range are told', (t) => {
	const plan = {
		lanes: { common: true, linux: true, macos: false },
		tail: { common: true, linux: false },
		reasons: { common: 'c', linux: 'l', macos: 'm' },
		features: ['tap_hold', 'keyboard']
	};
	const asked = [];
	const Impact = {
		LANES: ['common', 'linux', 'macos'],
		lanesOfAppFile: () => [],
		// No page is built from the changed file.
		classifySiteFile: () => ({ site: false }),
		repositoryPorts: (files) => ({ ports: files }),
		planImpact: (...args) => {
			asked.push(args);
			return plan;
		}
	};
	const doubles = { '../ci/scope/change-impact.cjs': Impact };
	const text = () => runPlanner(t, ['--plan', '--range=a..b'], { doubles }).said.join('\n');
	assert.ok(
		text().endsWith(
			'\n  CI lanes this range affects (Common runs the checks it selects):\n     common: runs (c)\n     linux: unit tests only (l)\n     macos: skipped (m)\n     features: tap_hold, keyboard\n'
		)
	);
	assert.deepEqual(asked, [[['a.txt'], { ports: ['a.txt'] }]]);
	plan.features = [];
	assert.doesNotMatch(text(), /features:/);
});

test('a range with a commit outside the scopes, or an edit a mount loses, is refused', (t) => {
	const refused = runPlanner(t, ['--range=a..b'], {
		doubles: {
			'../lib/modules/commit-scopes.cjs': {
				rangeSubjects: (range, run) => {
					assert.equal(typeof run, 'function');
					return [range];
				},
				refuseSubjects: ([range]) => [`one of ${range}`, 'two']
			}
		}
	});
	assert.equal(refused.outcome, 1);
	assert.deepEqual(refused.errors, [
		'verify-change: commit subjects outside the closed scope list:',
		'   - one of a..b',
		'   - two',
		'Reword them (npm run lint:commit-scopes -- --list shows the scopes).'
	]);
	const lost = runPlanner(t, ['--range=a..b'], {
		doubles: {
			'../lint/check-mount-edits.cjs': {
				rangeMismatches: (root, range) => [{ commit: 'new' }, { commit: '0123456789abc', range }],
				refusal: (rows, base) => [`${rows.length} from ${base}`, rows[1].range]
			}
		}
	});
	assert.equal(lost.outcome, 1);
	assert.deepEqual(lost.errors, ['2 from 0123456789^', 'a..b']);
	assert.deepEqual([refused.started, lost.started], [[], []]);
	const tree = runPlanner(t, [], {
		doubles: { '../lint/check-mount-edits.cjs': { rangeMismatches: assert.fail } }
	});
	assert.equal(tree.outcome, 0, 'a working tree has no commit to judge');
});

test('a test that never runs, or reads a function that is not there, stops the run', (t) => {
	const file = `${APP}/windows/tests/unit/test_a.ahk`;
	const { outcome, errors, started } = runPlanner(t, [], {
		changed: [file, `${APP}/windows/tests/unit/test_gone.ahk`],
		files: {
			[file]:
				'_DriverFuncBody("Deep") _DriverFuncBody("First") _DriverFuncBody("Gone") _DriverFuncBody( "Here" ) _DriverFuncBody("InTest")',
			[`${APP}/windows/a.ahk`]: 'Here() {\n}',
			[`${APP}/windows/b.ahk`]: 'First() {\n}',
			[`${APP}/linux/b.ahk`]: 'Gone() {\n}',
			[`${APP}/windows/a.txt`]: 'Gone() {\n}',
			[`${APP}/windows/tests/b.ahk`]: 'InTest() {\n}',
			[`${APP}/windows/vendor/b.ahk`]: 'Gone() {\n}',
			[`${APP}/windows/_generated/b.ahk`]: 'Gone() {\n}',
			[`${APP}/windows/deep/er/c.ahk`]: 'Deep() {\n}'
		}
	});
	assert.equal(outcome, 1);
	assert.deepEqual(started, []);
	assert.equal(
		errors[0],
		'\n  SILENT-FAILURE PRE-CHECKS FAILED — these would not have shown up as a red suite:\n'
	);
	const why =
		'but no such function is defined in the driver — the body comes back empty and every absence assertion on it passes vacuously';
	assert.deepEqual(errors.slice(1), [
		`   - ${file} scans _DriverFuncBody("Gone") ${why}`,
		`   - ${file} scans _DriverFuncBody("InTest") ${why}`,
		''
	]);
});

test('only the asked gates run again, and one the change does not select is refused', (t) => {
	const change = { changed: ['a.json'] };
	const kept = runPlanner(t, ['--only-gates=format'], change);
	assert.equal(kept.outcome, 0);
	assert.deepEqual(
		kept.started.map(({ script }) => script),
		['format:check:changed']
	);
	assert.ok(kept.said.includes('verify-change: running only format (--only-gates).'));
	const refused = runPlanner(t, ['--only-gates=format,nope,hs'], change);
	assert.equal(refused.outcome, 2);
	assert.deepEqual(refused.errors, [
		'verify-change: --only-gates names gates this change does not select: nope, hs.'
	]);
	const file = temporary(t);
	const none = runPlanner(t, ['--only-gates=', `--verdict-out=${file}`], change);
	assert.equal(none.outcome, 0);
	assert.deepEqual(none.started, []);
	assert.deepEqual(none.said.slice(-2), [
		'verify-change: running only no gate (--only-gates).',
		'verify-change: no gate matches these files. Run with --all if in doubt.'
	]);
	assert.equal(fs.readFileSync(file, 'utf8'), '{"gates":[]}\n');
	const both = runPlanner(t, ['--only-gates=js,format'], change);
	assert.ok(both.said.includes('verify-change: running only js, format (--only-gates).'));
});

test('a diagnosis is a full audit', (t) => {
	const { outcome, errors } = runPlanner(t, ['--diagnose']);
	assert.equal(outcome, 2);
	assert.deepEqual(errors, [
		'verify-change: --diagnose is a full-audit classifier and requires --all.'
	]);
});

test('each npm gate runs in the checkout, through a shell, with the changed files', (t) => {
	let scope = null;
	const { started } = runPlanner(t, [], {
		changed: ['a.json', 'b c.json'],
		npm: (script, extra, options) => {
			scope = options.env.VERIFY_CHANGE_SCOPE;
			assert.equal(fs.readFileSync(scope, 'utf8'), 'a.json\0b c.json\0');
			return {};
		}
	});
	const [format, js] = started;
	assert.deepEqual(format.given, ['run', 'format:check:changed']);
	assert.deepEqual(js.given, ['run', 'test:js', '--', '--checks=always', '--jobs=auto']);
	const { REPO_ROOT } = require('../../lib/repo-paths.cjs');
	assert.deepEqual(
		[js.options.cwd, js.options.shell, js.options.stdio],
		[REPO_ROOT, true, 'inherit']
	);
	assert.equal(js.options.env.PATH ?? js.options.env.Path, process.env.PATH ?? process.env.Path);
	assert.match(path.basename(js.options.env.RUNNER_TEMP), /^verify-change-js-/);
	assert.match(path.basename(scope), /^verify_change_scope_\d+_\d+\.txt$/);
	assert.equal(fs.existsSync(scope), false, 'the list goes with the run');
	assert.equal(started.length, 2);
});

test('a full audit runs every gate once, in order, with neither list nor base', (t) => {
	const { outcome, started, said } = runPlanner(t, ['--all'], {
		changed: [],
		doubles: {
			'./lib/host-prerequisites.cjs': { GATE_REQUIRES: {}, missingPrerequisites: () => [] },
			'./lib/wine-gate.cjs': { run: () => ({ status: 0 }) },
			'./lib/change-baseline.cjs': { baselineContext: assert.fail },
			'../lib/android-app.cjs': { unavailable: () => '', NETWORK_EXIT: 75 },
			'../lib/ios-app.cjs': { unavailable: () => 'no Swift' },
			'./lib/gate-evidence.cjs': { ...Evidence, openEvidence: assert.fail }
		},
		npm: (script, extra, options) => {
			assert.equal(options.env?.VERIFY_CHANGE_SCOPE, undefined);
			return {};
		}
	});
	assert.equal(outcome, 0);
	const scripts = started.map(({ script }) => script);
	assert.equal(new Set(scripts).size, scripts.length);
	for (const name of ['format:check', 'test:js', 'test:hs', 'test:linux', 'test:android'])
		assert.ok(scripts.includes(name), name);
	assert.ok(scripts.indexOf('test:js') < scripts.indexOf('test:hs'));
	for (const name of ['test:ios', 'test:js:always', 'test:ahk-loop-capture'])
		assert.equal(scripts.includes(name), false, name);
	assert.ok(said.includes('  skipped: no Swift'));
	assert.equal(
		said.at(-1),
		'verify-change: required gates passed or were explicitly deferred; deferred native validation remains unexecuted.'
	);
});

test('a full diagnosis blocks on the gates of the change alone', (t) => {
	const doubles = {
		'./lib/host-prerequisites.cjs': { GATE_REQUIRES: {}, missingPrerequisites: () => [] },
		'./lib/wine-gate.cjs': { run: () => ({ status: 0 }) },
		'../lib/android-app.cjs': { reaches: () => false, unavailable: () => 'no SDK' },
		'../lib/ios-app.cjs': { reaches: () => false, unavailable: () => 'no Swift' }
	};
	const run = (broken) =>
		runPlanner(t, ['--all', '--diagnose'], {
			changed: ['a.py'],
			doubles,
			npm: (script) => (broken.includes(script) ? red : {})
		});
	const history = run(['test:hs']);
	assert.equal(history.outcome, 0);
	assert.ok(history.said.includes('verify-change diagnosis:'));
	assert.ok(
		history.said.includes(
			'  - hs: baseline-or-history (reported, non-blocking for this scoped change)'
		)
	);
	assert.match(history.said.at(-1), /^verify-change: gates required by the current diff passed/);
	const own = run(['format:check', 'test:hs']);
	assert.equal(own.outcome, 1);
	assert.ok(own.said.includes('  - format: candidate-regression (blocks this scoped change)'));
	assert.equal(own.errors.at(-1), 'verify-change: 1 current-diff gate(s) still require diagnosis.');
	const covered = run(['test:js']);
	assert.equal(covered.outcome, 1, 'the cross-cutting checks of the change run in the js gate');
});

test('every gate that passed is said so', (t) => {
	const { said } = runPlanner(t, ['--all', '--diagnose'], {
		changed: [],
		doubles: {
			'./lib/host-prerequisites.cjs': { GATE_REQUIRES: {}, missingPrerequisites: () => [] },
			'./lib/wine-gate.cjs': { run: () => ({ status: 0 }) },
			'../lib/android-app.cjs': { unavailable: () => '' },
			'../lib/ios-app.cjs': { unavailable: () => '' }
		}
	});
	const skipped = said.filter((line) => String(line).startsWith('  - ')).length;
	assert.equal(said.includes('  every full-audit gate passed.'), skipped === 0);
});

test('the time and the class of each gate are listed at the end', (t) => {
	let now = 1000;
	t.mock.method(Date, 'now', () => now);
	const { said, errors } = runPlanner(t, [], {
		changed: ['a.py'],
		npm: (script) => {
			now += script === 'format:check:changed' ? 2500 : 60000;
			return script === 'format:check:changed' ? red : {};
		}
	});
	assert.deepEqual(said.slice(-4), [
		'\n  Elapsed per gate:',
		'   - format: 2.5 s (candidate-regression)',
		'   - cross-cutting: 60.0 s (pass)',
		''
	]);
	assert.ok(said.includes('\n=== format ==='));
	assert.ok(said.includes('  cross-cutting: pass in 60.0 s'));
	assert.deepEqual(errors.slice(0, 1), [
		'  format CANDIDATE-REGRESSION: this gate covers the current diff; inspect the exact assertion before attributing causality'
	]);
});

test('a gate stopped from outside ends the run at once with its own status', (t) => {
	const file = temporary(t);
	const { outcome, errors, started } = runPlanner(t, [`--verdict-out=${file}`], {
		changed: ['a.py'],
		npm: () => ({ status: null, signal: 'SIGINT' })
	});
	assert.equal(outcome, 130);
	assert.equal(started.length, 1);
	assert.equal(fs.existsSync(file), false);
	assert.match(
		errors[0],
		/^\nverify-change: format was interrupted after 0\.\d s; no further gate runs and the change is not verified\.$/
	);
});

test('a gate that could not start fails the run', (t) => {
	const { outcome, errors } = runPlanner(t, [], {
		changed: ['a.py'],
		npm: (script) =>
			script === 'format:check:changed' ? { status: null, error: new Error('no npm') } : {}
	});
	assert.equal(outcome, 1);
	assert.equal(errors[0], '  format ENVIRONMENT-FAILURE: no npm');
});

/** Evidence kept over runs: what is recorded passes from one to the next. */
function kept() {
	const store = new Map();
	return {
		store,
		opened: [],
		module() {
			return {
				...Evidence,
				openEvidence: (options) => {
					this.opened.push(options);
					return {
						passed: (gate) => new Set(store.get(gate)),
						carried: () => new Map(),
						record: (gate, units) => store.set(gate, [...(store.get(gate) ?? []), ...units])
					};
				}
			};
		}
	};
}

test('what only reads the tree runs first and is not repeated, nor what already passed', (t) => {
	const evidence = kept();
	const checks = [
		{ id: 'always', args: [], always: true },
		{ id: 'own', args: ['a.cjs'] }
	];
	const change = {
		changed: ['a.cjs'],
		checks,
		doubles: { './lib/gate-evidence.cjs': evidence.module() },
		npm: (script, extra, options) => {
			const ids = extra[0]?.replace('--checks=', '').split(',') ?? [];
			if (script === 'test:js')
				writeJournal(options.env.RUNNER_TEMP, Object.fromEntries(ids.map((id) => [id, 'PASS'])));
			return {};
		}
	};
	const first = runPlanner(t, ['--range=a..b'], change);
	assert.equal(first.outcome, 0);
	assert.deepEqual(
		first.started.map(({ script, extra }) => [script, extra[0]]),
		[
			['format:check:changed', undefined],
			['test:js', '--checks=always'],
			['test:js', '--checks=own']
		]
	);
	assert.equal(evidence.opened[0].range, 'a..b');
	assert.deepEqual(evidence.opened[0].files, ['a.cjs']);
	assert.equal(typeof evidence.opened[0].carrierOf([]), 'function');
	const second = runPlanner(t, ['--range=a..b'], change);
	assert.equal(second.outcome, 0);
	assert.deepEqual(second.started, []);
	assert.ok(
		second.said.includes('  js: 2 unit(s) already passed on this exact commit; not run again')
	);
	assert.ok(second.said.includes('   - js: 0.0 s (pass)'));
	const fresh = runPlanner(t, ['--range=a..b', '--fresh'], change);
	assert.equal(fresh.started.length, 2, 'asked fresh, nothing is reused');
});

const COMMAND = require.resolve('../verify-change.cjs');

test('the command exits with the status of its run', (t) => {
	const double = temporary(t, 'double.cjs');
	const lib = JSON.stringify(path.join(path.dirname(COMMAND), 'lib', 'host-toolchain.cjs'));
	const git = JSON.stringify(require.resolve('../../lib/host/git-paths.cjs'));
	fs.writeFileSync(
		double,
		`require(${lib}).requireCiEquivalentHost = () => {};
		require(${git}).gitPaths = () => { if (process.env.GIT_DIR) throw new Error('of a hook'); if (process.env.PUSH_GATES_BROKEN) throw new Error('broken'); return []; };`
	);
	const run = (args, environment = {}) =>
		spawnSync(process.execPath, ['--require', double, COMMAND, ...args], {
			encoding: 'utf8',
			env: { ...process.env, GIT_DIR: 'the repository of a hook', ...environment }
		});
	const pass = run([]);
	assert.equal(pass.status, 0, pass.stderr);
	assert.equal(pass.stdout, 'verify-change: nothing changed — nothing to verify.\n');
	assert.equal(run(['--diagnose']).status, 2);
	assert.equal(run([], { PUSH_GATES_BROKEN: '1' }).status, 1);
});
