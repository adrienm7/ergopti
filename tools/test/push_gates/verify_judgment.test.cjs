// tools/test/push_gates/verify_judgment.test.cjs

/**
 * ==============================================================================
 * MODULE: Judgment Of The Reds Of A Change
 * DESCRIPTION:
 * Holds which red a push may keep: only one the base has too, or one this host cannot
 * run, each named.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { APP } = require('./helpers/planner.cjs');
const { noting, runPlanner, writeJournal } = require('./helpers/gate_run.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');

const CHECKS = [
	{ id: 'a', args: [], always: true },
	{ id: 'b', args: [], always: true, requires: ['go'] }
];
const EXCUSED =
	"verify-change: the remaining reds are not this change's: not run on this host or also red on the base (listed above).";

/** Runs the JS gate over these outcomes, one table for each time it is started. */
function js(t, outcomes, change = {}, args = []) {
	return runPlanner(t, ['--only-gates=js', ...args], {
		changed: ['x.js'],
		checks: CHECKS,
		...change,
		doubles: {
			'./lib/host-prerequisites.cjs': {
				GATE_REQUIRES: {},
				missingPrerequisites: (names) => names.map((name) => ({ name, why: 'absent' }))
			},
			...change.doubles
		},
		npm: (script, extra, options) => {
			const { status = 1, ...rows } = outcomes.shift();
			writeJournal(options.env.RUNNER_TEMP, rows);
			return { status };
		}
	});
}

test('a red check is run again alone, then asked on the base', (t) => {
	const asked = [];
	const { outcome, started, said } = js(t, [{ a: 'FAIL', b: 'PASS' }, { a: 'FAIL' }], {
		baseline: {
			js: (ids) => {
				asked.push(ids);
				return {};
			}
		}
	});
	assert.equal(outcome, 1);
	assert.deepEqual(
		started.map(({ extra }) => extra),
		[['--checks=a,b', '--jobs=auto'], ['--checks=a']]
	);
	assert.ok(said.includes('verify-change: re-running 1 red JS check(s) alone...'));
	assert.deepEqual(asked, [['a']]);
	assert.ok(said.includes('  js: introduced by this change (green or absent on the base): a'));
});

test('a red whose prerequisite is absent, or that passes alone, is no red of the change', (t) => {
	const absent = js(t, [{ a: 'PASS', b: 'FAIL' }]);
	assert.equal(absent.outcome, 0);
	assert.ok(
		absent.said.includes(
			'  not introduced by this change: not run here (runs in CI): b — go: absent'
		)
	);
	assert.deepEqual(absent.said.slice(-2), [
		EXCUSED,
		'verify-change: every red this change could introduce passed.'
	]);
	const alone = js(t, [
		{ a: 'FAIL', b: 'PASS' },
		{ status: 0, a: 'PASS' }
	]);
	assert.equal(alone.outcome, 0);
	assert.ok(alone.said.includes('  js: passed when re-run alone: a'));
});

test('the journal of a green run goes once read, the output of a red stays', (t) => {
	const kept = ({ started }) =>
		started.map(({ options }) => fs.existsSync(options.env.RUNNER_TEMP));
	assert.deepEqual(kept(js(t, [{ status: 0, a: 'PASS', b: 'PASS' }])), [false]);
	assert.deepEqual(
		kept(
			js(t, [
				{ a: 'FAIL', b: 'PASS' },
				{ status: 0, a: 'PASS' }
			])
		),
		[true, false]
	);
});

/** The capture of a red check, beside its journal. */
function captured(folder, id, text) {
	const own = path.join(folder, 'failures', id);
	fs.mkdirSync(own, { recursive: true });
	fs.writeFileSync(path.join(own, 'stdout.txt'), text);
	fs.writeFileSync(path.join(own, 'stderr.txt'), '');
	const receipt = { check_id: id, exit_code: 1, signal: null, error_code: null };
	fs.writeFileSync(path.join(own, 'receipt.json'), JSON.stringify(receipt));
}

test('a red the base has too is excused only when it says the same thing', (t) => {
	const run = (text, onBase) =>
		runPlanner(t, ['--only-gates=js'], {
			changed: ['x.js'],
			checks: CHECKS.slice(0, 1),
			baseline: { js: () => ({ a: ['exit code 1', onBase] }) },
			npm: (script, extra, options) => {
				writeJournal(options.env.RUNNER_TEMP, { a: 'FAIL' });
				captured(options.env.RUNNER_TEMP, 'a', text);
				return { status: 1 };
			}
		});
	const same = run(`old in ${REPO_ROOT}/x`, 'old in <checkout>/x');
	assert.equal(same.outcome, 0);
	assert.ok(same.said.includes('  js: pre-existing (also red on the base): a'));
	const other = run('new', 'old');
	assert.equal(other.outcome, 1);
	assert.ok(other.said.includes('  js:   here: new'));
	assert.ok(other.said.includes('  js:   base: old'));
});

test('what a re-run says replaces what the first run said', (t) => {
	const texts = ['first', 'again'];
	const { outcome } = runPlanner(t, ['--only-gates=js'], {
		changed: ['x.js'],
		checks: CHECKS.slice(0, 1),
		baseline: { js: () => ({ a: ['exit code 1', 'again'] }) },
		npm: (script, extra, options) => {
			writeJournal(options.env.RUNNER_TEMP, { a: 'FAIL' });
			captured(options.env.RUNNER_TEMP, 'a', texts.shift());
			return { status: 1 };
		}
	});
	assert.equal(outcome, 0);
});

test('a red outside every check blocks, whatever the base says', (t) => {
	const { outcome, started, said } = js(t, [{ a: 'PASS', b: 'PASS' }]);
	assert.equal(outcome, 1);
	assert.equal(started.length, 1);
	assert.ok(said.includes('  js: candidate-regression in 0.0 s'));
});

test('a gate that names its failures is compared with the base by name', (t) => {
	const contexts = [];
	const run = (known) =>
		runPlanner(t, ['--only-gates=format', '--range=base..head'], {
			changed: ['a.py'],
			baseline: (of) => {
				contexts.push(of);
				return { gate: (gate, info, names) => names.filter((name) => known.includes(name)) };
			},
			doubles: {
				'./lib/gate-failures.cjs': {
					hear: (gate, start) => ({ ...start('inherit'), said: 'words' }),
					judgeWhole: (gate, said, onBase) => {
						assert.deepEqual([gate, said], ['format', 'words']);
						const names = onBase(['one', 'two']);
						const blocking = ['one', 'two'].filter((name) => !names.includes(name));
						return { environment: [], passedAlone: [], preExisting: names, blocking };
					}
				}
			},
			npm: () => ({ status: 1 })
		});
	assert.equal(run(['one']).outcome, 1);
	assert.equal(run(['one', 'two']).outcome, 0);
	const [{ root, baseRef, driverOfGate, npmScriptOf }] = contexts;
	assert.deepEqual([root, baseRef], [REPO_ROOT, 'base']);
	assert.equal(driverOfGate.hs, 'macos');
	assert.equal(npmScriptOf('format', { changedOnly: true }), 'format:check:changed');
	assert.equal(npmScriptOf('format', {}), 'format:check');
	assert.equal(npmScriptOf('linux-e2e', { changedOnly: true }), 'test:linux:e2e');
});

test('the base of an uncommitted change is HEAD, and it goes with the run', (t) => {
	let disposed = 0;
	runPlanner(t, ['--only-gates=format'], {
		changed: ['a.py'],
		baseline: (of) => {
			assert.equal(of.baseRef, 'HEAD');
			return { dispose: () => (disposed += 1) };
		}
	});
	assert.equal(disposed, 1);
	runPlanner(t, ['--only-gates=format'], {
		changed: ['a.py'],
		baseline: { dispose: () => (disposed += 1), gate: assert.fail },
		npm: () => ({ status: null, signal: 'SIGTERM' })
	});
	assert.equal(disposed, 2, 'after an interruption too');
});

test('a gate asked on the base runs in its checkout, and answers what failed there', (t) => {
	const answers = [
		{ status: 1 },
		{ status: 0 },
		{ status: 137 },
		{ status: null, error: new Error('no npm') }
	];
	const seen = [];
	const { started } = runPlanner(t, ['--only-gates=format'], {
		changed: ['a.py'],
		baseline: ({ runGateIn }) => ({
			gate: (gate, info) => {
				for (let index = 0; index < 4; index += 1) seen.push(runGateIn('/base', gate, info));
				seen.push(runGateIn('/base', 'swift-launcher', {}));
				return [];
			}
		}),
		doubles: {
			'./lib/gate-failures.cjs': {
				hear: (gate, start) => ({ ...start('inherit'), said: 'words' }),
				failuresOf: (gate, said) => ({ names: [gate, said], hidden: null }),
				judgeWhole: (gate, said, onBase) => {
					onBase(['x']);
					return { environment: [], passedAlone: [], preExisting: [], blocking: ['x'] };
				}
			}
		},
		npm: (script, extra, options) => (options.cwd === '/base' ? answers.shift() : { status: 1 })
	});
	assert.deepEqual(seen.slice(0, 4), [
		{ names: ['format', 'words'], hidden: null },
		{ names: [], hidden: null },
		null,
		null
	]);
	if (process.platform !== 'darwin') assert.equal(seen[4], null);
	assert.deepEqual(
		started.slice(0, 5).map(({ options }) => options.cwd),
		[REPO_ROOT, ...Array(4).fill('/base')]
	);
});

test(
	'a red run under Wine is judged by its report',
	{ skip: process.platform === 'win32' },
	(t) => {
		const wine = () => null;
		const report = { notRun: [] };
		const { outcome, said } = runPlanner(t, ['--only-gates=ahk-parse'], {
			changed: [`${APP}/windows/a.ahk`],
			files: { [`${APP}/windows/a.ahk`]: '' },
			baseline: { wine },
			doubles: {
				'./lib/wine-gate.cjs': {
					run: () => ({ status: 1, wine: report }),
					judge: (...args) => {
						assert.deepEqual(args, ['ahk-parse', 'load-check', report, REPO_ROOT, wine]);
						return { environment: [], passedAlone: [], preExisting: ['old'], blocking: [] };
					}
				}
			}
		});
		assert.equal(outcome, 0);
		assert.ok(
			said.includes('  not introduced by this change: pre-existing (also red on the base): old')
		);
	}
);

test('a red nothing explains in words is still said', (t) => {
	const verdict = { environment: [], passedAlone: [], preExisting: [], blocking: [] };
	const { said } = runPlanner(t, ['--only-gates=format'], {
		changed: ['a.py'],
		doubles: {
			'./lib/gate-failures.cjs': { hear: (gate, run) => run('inherit'), judgeWhole: () => verdict }
		},
		npm: () => ({ status: 1 })
	});
	assert.ok(said.includes('  not introduced by this change: every red result was explained'));
});

test('only what ran and passed is kept as proven, a re-run on moved files never', (t) => {
	const once = [
		{ a: 'FAIL', b: 'PASS' },
		{ status: 0, a: 'PASS' }
	];
	const proven = [
		['js', ['b'], new Map()],
		['js', ['a'], new Map()]
	];
	// The checks of every change run first by themselves, then with the rest.
	const still = noting();
	js(t, structuredClone([...once, ...once]), still, ['--range=a..b']);
	assert.deepEqual(still.records, [...proven, ...proven]);
	const moved = noting();
	js(t, once, { ...moved, baseline: { changedFiles: () => ['x'] } }, ['--range=a..b']);
	assert.deepEqual(moved.records, [['js', ['b'], new Map()]]);
});

/** The gates of a verdict file, or null without one. */
function recorded(t, run) {
	const folder = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'push-gates-verdict-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const file = path.join(folder, 'verdict.json');
	const { outcome } = run(`--verdict-out=${file}`);
	assert.equal(outcome, 0);
	return JSON.parse(fs.readFileSync(file, 'utf8')).gates;
}

test('a verdict vouches for the gates that passed, not for one excused or left to the CI', (t) => {
	// The base may be fixed, or the tool installed, before the same patches are pushed again.
	const change = { changed: ['x.js'], checks: CHECKS.slice(0, 1) };
	const excused = recorded(t, (out) =>
		runPlanner(t, [out], {
			...change,
			baseline: { js: () => ({ a: ['no output'] }) },
			doubles: {
				'./lib/check-outputs.cjs': {
					outputsOf: () => new Map(),
					compareOutputs: (ids) => ({ known: ids, report: [] })
				}
			},
			npm: (script, extra, options) => {
				if (script !== 'test:js') return { status: 0 };
				writeJournal(options.env.RUNNER_TEMP, { a: 'FAIL' });
				return { status: 1 };
			}
		})
	);
	assert.deepEqual(excused, ['format']);
	const deferred = recorded(t, (out) =>
		runPlanner(t, [out], { changed: ['x.js', `${APP}/linux/platform/a.sh`], checks: change.checks })
	);
	assert.deepEqual(deferred, ['format', 'js'], 'no test covers the Linux file here');
	const both = recorded(t, (out) =>
		runPlanner(t, [out, '--range=a..b'], {
			...change,
			...noting(),
			baseline: { js: () => ({ a: ['no output'] }) },
			doubles: {
				...noting().doubles,
				'./lib/check-outputs.cjs': {
					outputsOf: () => new Map(),
					compareOutputs: (ids) => ({ known: ids, report: [] })
				}
			},
			npm: ((runs) => (script, extra, options) => {
				if (script !== 'test:js') return { status: 0 };
				// The checks that only read the tree pass; the same gate is then red.
				const status = (runs += 1) === 1 ? 'PASS' : 'FAIL';
				writeJournal(options.env.RUNNER_TEMP, { a: status });
				return { status: runs === 1 ? 0 : 1 };
			})(0)
		})
	);
	assert.deepEqual(both, ['format']);
});
