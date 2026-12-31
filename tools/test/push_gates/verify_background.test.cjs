// tools/test/push_gates/verify_background.test.cjs

/**
 * ==============================================================================
 * MODULE: Lua Suites Beside The Other Gates
 * DESCRIPTION:
 * Holds the suites a run starts in the background: they are judged test by test, end
 * with the run, and fail it when they die or are stopped.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { APP } = require('./helpers/planner.cjs');
const { luaSuite, noting, runPlanner } = require('./helpers/gate_run.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');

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
	shards: [
		{
			files: ['tests/unit/x/test_a.lua', 'tests/unit/x/test_b.lua'],
			red,
			names,
			opened: { 'tests/unit/x/test_a.lua': ['src/a.lua'] }
		}
	]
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
	const opened = new Map([[Object.keys(FILES)[0], ['src/a.lua']]]);
	assert.deepEqual(evidence.records, [['linux', Object.keys(FILES), opened]]);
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
	const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-stop-')), 'v');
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
