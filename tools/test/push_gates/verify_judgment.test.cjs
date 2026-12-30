// tools/test/push_gates/verify_judgment.test.cjs

/**
 * ==============================================================================
 * MODULE: Judgment Of The Reds Of A Change
 * DESCRIPTION:
 * Holds which red a push may keep: only one the base has too, or one this host cannot
 * run, each named. The background suites are judged like the others and fail the run
 * when they die.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { APP, Evidence } = require('./helpers/planner.cjs');
const { luaSuite, runPlanner, writeJournal } = require('./helpers/gate_run.cjs');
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

/** Evidence that notes what it is told of. */
function noting() {
	const records = [];
	return {
		records,
		doubles: {
			'./lib/gate-evidence.cjs': {
				...Evidence,
				openEvidence: () => ({
					passed: () => new Set(),
					carried: () => new Map(),
					record: (...args) => records.push(args)
				})
			}
		}
	};
}

test('only what ran and passed is kept as proven, a re-run on moved files never', (t) => {
	const once = [
		{ a: 'FAIL', b: 'PASS' },
		{ status: 0, a: 'PASS' }
	];
	const proven = [
		['js', ['b']],
		['js', ['a']]
	];
	// The checks of every change run first by themselves, then with the rest.
	const still = noting();
	js(t, structuredClone([...once, ...once]), still, ['--range=a..b']);
	assert.deepEqual(still.records, [...proven, ...proven]);
	const moved = noting();
	js(t, once, { ...moved, baseline: { changedFiles: () => ['x'] } }, ['--range=a..b']);
	assert.deepEqual(moved.records, [['js', ['b']]]);
});

const LINUX = `${APP}/linux/tests/unit/x`;
const FILES = { [`${LINUX}/test_a.lua`]: '', [`${LINUX}/test_b.lua`]: '' };

/** Runs the Linux suite of a changed test, with a background runner of these answers. */
function lua(t, answers, change = {}, args = []) {
	const suite = luaSuite(answers);
	const signals = [];
	t.mock.method(process, 'once', (signal, stop) => signals.push([signal, stop]));
	const stopped = [];
	const run = runPlanner(t, ['--only-gates=linux', ...args], {
		changed: Object.keys(FILES),
		files: FILES,
		spawn: suite.spawn,
		...change,
		doubles: {
			'./lib/job-slots.cjs': {
				ADDRESS_VARIABLE: 'PUSH_GATES_SLOTS',
				hostJobs: () => 7,
				startSlotServer: () => ({ address: 'here', stop: () => stopped.push('slots') })
			},
			...change.doubles
		}
	});
	return { ...run, suite, signals, stopped, address: process.env.PUSH_GATES_SLOTS };
}
const shards = (red, names) => ({
	shards: [{ files: ['tests/unit/x/test_a.lua', 'tests/unit/x/test_b.lua'], red, names }]
});

test('a Lua suite runs beside the others over the shards of its files', async (t) => {
	const evidence = noting();
	const log = `${Array.from({ length: 20 }, (_, at) => `line ${at}`).join('\n')}\n# lua_timing {}`;
	const run = lua(t, [{ log, report: shards([], {}) }], evidence, ['--range=a..b']);
	assert.equal(run.address, 'here', 'its runner shares the cores of the host');
	assert.equal(await run.outcome, 0);
	assert.equal(process.env.PUSH_GATES_SLOTS, undefined);
	assert.deepEqual(run.stopped, ['slots']);
	const [{ command, args, options, list }] = run.suite.runs;
	assert.equal(command, process.execPath);
	assert.equal(path.basename(args[0]), 'run-lua-shards.cjs');
	assert.equal(args[1], '--driver=linux');
	const logFile = args[3].slice('--report='.length, -'.json'.length);
	assert.match(path.basename(logFile), /^verify_change_linux_\d+_\d+\.log$/);
	assert.deepEqual(
		[options.cwd, options.stdio[0], options.windowsHide],
		[REPO_ROOT, 'ignore', true]
	);
	assert.equal(options.stdio[1], options.stdio[2]);
	assert.equal(list, 'tests/unit/x/test_a.lua\ntests/unit/x/test_b.lua\n');
	for (const file of [args[2].slice('--files='.length), `${logFile}.json`, logFile])
		assert.equal(fs.existsSync(file), false, file);
	assert.ok(run.said.includes('verify-change: linux started in the background (2 test file(s)).'));
	assert.ok(run.said.includes('  --- linux output (last 12 lines) ---'));
	assert.ok(run.said.includes('  line 8') && !run.said.includes('  line 7'));
	assert.equal(
		run.said.some((line) => String(line).includes('lua_timing')),
		false
	);
	assert.deepEqual(evidence.records, [['linux', Object.keys(FILES)]]);
});

test('a red Lua test is asked on the base, and its log shown whole', async (t) => {
	const report = shards(['tests/unit/x/test_b.lua'], { 'tests/unit/x/test_b.lua': ['one'] });
	const log = Array.from({ length: 20 }, (_, at) => `line ${at}`).join('\n');
	const asked = [];
	const alone = [];
	const judge = (red, onBase) => {
		asked.length = 0;
		return lua(t, [{ status: 1, log, report }], {
			baseline: {
				lua: async (gate, questions) => {
					asked.push(gate, questions);
					return questions.map(() => ({ red: onBase, unknown: false }));
				}
			},
			doubles: {
				'./lib/lua-shards.cjs': {
					runLuaShards: async (options) => {
						alone.push(options);
						return { shards: [red ? { red: ['x'], names: { x: ['one'] } } : { red: [] }] };
					}
				}
			}
		});
	};
	const blocked = judge(true, []);
	assert.equal(await blocked.outcome, 1);
	assert.ok(blocked.said.includes('  --- linux output ---') && blocked.said.includes('  line 0'));
	assert.ok(blocked.said.includes('verify-change: re-running 1 red linux test file(s) alone...'));
	assert.deepEqual(alone[0], {
		driver: 'linux',
		driverRoot: path.join(REPO_ROOT, APP, 'linux'),
		lists: [['tests/unit/x/test_b.lua']],
		jobs: 7
	});
	const file = `${LINUX}/test_b.lua`;
	assert.deepEqual(asked, ['linux', [{ file, files: [file], names: ['one'], alone: true }]]);
	assert.equal(await judge(true, ['one']).outcome, 0);
	const beside = judge(false, []);
	assert.equal(await beside.outcome, 1);
	assert.deepEqual(
		asked[1][0].files,
		Object.keys(FILES),
		'green alone, it is asked after its shard'
	);
});

test('a Lua runner that died, or could not start, is red', async (t) => {
	const doubles = {
		'./lib/lua-shards.cjs': {
			runLuaShards: async ({ lists }) => ({ shards: lists.map(() => ({ red: [] })) })
		}
	};
	const died = lua(t, [{ status: 1 }], { doubles });
	assert.equal(await died.outcome, 1, 'without a report every file is red');
	const absent = lua(t, [{ error: 'no node' }], { doubles });
	assert.equal(await absent.outcome, 1);
	const outside = lua(t, [{ status: 1, report: shards([], {}) }], {
		baseline: { lua: assert.fail }
	});
	assert.equal(await outside.outcome, 1, 'red though no file is');
});

test('a host that cannot run a Lua suite leaves it to the CI', async (t) => {
	const run = lua(t, [{ report: { skipped: 'no LuaJIT' } }]);
	assert.equal(await run.outcome, 0);
	assert.ok(run.said.includes('  skipped: no LuaJIT'));
});

test('a Lua suite stopped from outside ends the run', async (t) => {
	const file = path.join(
		fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'push-gates-stop-')),
		'v'
	);
	t.after(() => fs.rmSync(path.dirname(file), { recursive: true, force: true }));
	const run = lua(t, [{ status: null, signal: 'SIGKILL' }], {}, [`--verdict-out=${file}`]);
	assert.equal(await run.outcome, 130);
	assert.equal(fs.existsSync(file), false);
	assert.deepEqual(run.stopped, ['slots']);
	assert.ok(run.said.includes('  --- linux output ---'), 'its log is shown whole');
});

test('a gate stopped from outside stops the suites running beside it', async (t) => {
	const run = lua(
		t,
		[{}, {}],
		{ changed: [...Object.keys(FILES), 'a.py'], npm: () => ({ status: 130 }) },
		['--only-gates=linux']
	);
	assert.equal(await run.outcome, 0);
	const suite = luaSuite([{}]);
	t.mock.method(process, 'once', () => {});
	const both = runPlanner(t, [], {
		changed: [...Object.keys(FILES), 'a.py'],
		files: FILES,
		spawn: suite.spawn,
		npm: () => ({ status: 130 })
	});
	assert.equal(await both.outcome, 130);
	assert.equal(suite.runs[0].child.killed, true);
	suite.runs[0].child.exitCode = 0;
});

test('an interruption of the run stops its suites and fails it', async (t) => {
	const run = lua(t, [{}]);
	const exits = [];
	t.mock.method(process, 'exit', (code) => exits.push(code));
	assert.deepEqual(
		run.signals.map(([signal]) => signal),
		['SIGINT', 'SIGTERM', 'SIGHUP']
	);
	run.signals[1][1]();
	assert.equal(run.suite.runs[0].child.killed, true);
	assert.deepEqual(exits, [130]);
	assert.equal(
		run.errors[0],
		'\nverify-change: SIGTERM received; no further gate runs and the change is not verified.'
	);
	await run.outcome;
	const ended = lua(t, [{}]);
	ended.suite.runs[0].child.exitCode = 0;
	ended.signals[0][1]();
	assert.equal(ended.suite.runs[0].child.killed, undefined, 'one that ended is left alone');
	await ended.outcome;
});

test('the time of a background suite is its own, not the wait for it', async (t) => {
	const run = lua(t, [{}]);
	const now = Date.now();
	t.mock.method(Date, 'now', () => now + 3600000);
	assert.equal(await run.outcome, 0);
	const [, seconds] = /linux: -?(\d+)\.\d s \(pass\)/.exec(run.said.join('\n'));
	assert.ok(Number(seconds) < 60);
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
