// tools/test/mutation/tools/mutation-lanes/lua-runs.test.js

/**
 * ==============================================================================
 * MODULE: Lua Lane Processes and Time Limits
 * DESCRIPTION:
 * What ends with a command, how long a mutant's run may take, which test is
 * remembered as its killer and what a missing or refused measure gives.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import lua from '../../../../mutation/lua-lane.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { write } from './lib/repository.js';

const { LuaLane, run } = lua;
const MODULE = fileURLToPath(new URL('../../../../mutation/lua-lane.cjs', import.meta.url));
const skip =
	(spawnSync('luajit', ['-v']).error && 'needs luajit') ||
	(process.platform !== 'linux' && 'reads /proc');
const ROOT = repoPaths.rel('ergoptia.linux');

/** A lane over a driver whose runner is the given Lua, with test files of these texts. */
async function withRunner(runner, tests, body) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-runs-')));
	try {
		const root = path.join(base, 'w0');
		const names = Object.keys(tests).map((name) => `${ROOT}/tests/unit/${name}.lua`);
		write(root, {
			[`${ROOT}/tests/run.lua`]: runner,
			[`${ROOT}/mod.lua`]: 'return 1',
			...Object.fromEntries(
				Object.entries(tests).map(([name, text]) => [`${ROOT}/tests/unit/${name}.lua`, text])
			)
		});
		const entries = new Map();
		const cache = { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) };
		const lane = new LuaLane({ driver: 'linux', files: [], roots: [root], cache, repo: root });
		for (const [index, name] of names.entries())
			lane.coverage.set(name, { ms: index + 1, sets: {} });
		await body({ lane, base, root, names, entries });
		// As the command does with every lane once it has judged.
		lane.dispose();
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

const RUNNER = `for name in io.lines(arg[1]:match("=(.*)$")) do
	print(">>> Loading " .. name:gsub("%.lua$", ""):gsub("/", "."))
	io.stdout:flush()
	local log = io.open("ran", "a")
	log:write(name, "\\n")
	log:close()
	if not pcall(dofile, name) then os.exit(1) end
end
os.exit(0)
`;
const MUTANT = {
	file: `${ROOT}/mod.lua`,
	paths: [`${ROOT}/mod.lua`],
	source: 'return 1',
	start: 7,
	end: 8,
	replacement: '2',
	line: 1
};
/** A test the mutant above turns red. */
const NOTICES = 'assert(dofile("mod.lua") == 1)';
/** Judges the mutant in its place, as a run does. */
const judge = (lane, names) => {
	fs.writeFileSync(path.join(lane.roots[0], MUTANT.file), 'return 2');
	return lane.judge(0, names, undefined, MUTANT);
};
const ran = (root) => {
	const log = path.join(root, ROOT, 'ran');
	const found = fs.readFileSync(log, 'utf8').trim().split('\n');
	fs.rmSync(log);
	return found;
};

/** Whether a process still runs. */
function runs(pid) {
	try {
		return !/^\d+ \(.*\) Z/s.test(fs.readFileSync(`/proc/${pid}/stat`, 'utf8'));
	} catch {
		return false;
	}
}

test(
	'what a command leaves in its group is killed, deaf to requests or not',
	{ skip },
	async () => {
		const script = 'bash -c \'trap "" TERM; echo $$; exec >/dev/null 2>&1; sleep 30\' & sleep 0.3';
		const { status, output } = await run('bash', ['-c', script], { timeoutMs: 20000 });
		assert.equal(status, 0);
		const pid = Number(output.trim());
		try {
			assert.ok(pid > 1);
			for (let turn = 0; turn < 100 && runs(pid); turn += 1)
				await new Promise((resolve) => setTimeout(resolve, 20));
			assert.equal(runs(pid), false);
		} finally {
			if (pid > 1 && runs(pid)) process.kill(pid, 'SIGKILL');
		}
	}
);

test('a group that cannot be ended is not passed over', { skip }, () => {
	// The refusal is raised in an event handler, so it ends a process of its own.
	const script = `const { run } = require(${JSON.stringify(MODULE)});
process.kill = () => { throw Object.assign(new Error('refused'), { code: 'EPERM' }); };
run('true', [], { timeoutMs: 20000 }).then(() => process.exit(0));`;
	const result = spawnSync(process.execPath, ['-e', script], { encoding: 'utf8', timeout: 60000 });
	assert.notEqual(result.status, 0);
	assert.match(result.stderr, /refused/);
});

/** A test that needs its scratch file to itself, under a name every run gives it, and leaves it. */
const FIXED_NAME = `local path = (os.getenv("TMPDIR") or "/tmp") .. "/fixed"
assert(not io.open(path), "another run left its file")
assert(io.open(path, "w")):close()
os.execute("mkdir $TMPDIR/closed && touch $TMPDIR/closed/file && chmod 0 $TMPDIR/closed; sleep 0.5")
assert(io.open(path), "another run removed it"):close()`;

test('each run has temporary files of its own, and none stays', { skip }, () =>
	withRunner(RUNNER, { test_a: FIXED_NAME }, async ({ lane, base, root, names }) => {
		const before = process.env.TMPDIR;
		const shared = path.join(base, 'shared');
		fs.mkdirSync(shared);
		process.env.TMPDIR = shared;
		try {
			lane.roots.push(root);
			const both = await Promise.all(
				[0, 1].map((worker) => lane.judge(worker, names, undefined, MUTANT))
			);
			assert.deepEqual(
				both.map(({ state }) => state),
				['survived', 'survived']
			);
			assert.equal((await judge(lane, names)).state, 'survived', 'the next mutant finds it empty');
			assert.equal((await lane.launch(0, names, {}, 200)).timedOut, true);
		} finally {
			if (before === undefined) delete process.env.TMPDIR;
			else process.env.TMPDIR = before;
		}
		assert.deepEqual(fs.readdirSync(shared), [], 'nothing went to the shared folder');
		assert.deepEqual(
			fs.readdirSync(base).filter((name) => name.startsWith('tmp-')),
			[],
			'an ended run leaves nothing, killed or not'
		);
	})
);

test('what a run printed is read whole, however many end together', { skip }, async () => {
	const TOGETHER = 80;
	const ended = await Promise.all(
		Array.from({ length: TOGETHER }, (_, index) =>
			run('luajit', ['-e', `io.write("end ${index}") os.exit(1)`], { timeoutMs: 60000 })
		)
	);
	assert.deepEqual(
		ended.map(({ output }) => output),
		ended.map((_, index) => `end ${index}`)
	);
});

test('a child that left the group of an ended run does not hold it', { skip }, async () => {
	const started = Date.now();
	const ended = await run('sh', ['-c', 'setsid sleep 20 & echo told'], { timeoutMs: 60000 });
	assert.deepEqual(ended, { status: 0, timedOut: false, output: 'told\n' });
	assert.ok(Date.now() - started < 15000);
});

test('the runs of a mutant hold one file, then two, then four', { skip }, () => {
	const tests = Object.fromEntries(
		Array.from({ length: 17 }, (_, index) => [`test_${index + 10}`, ''])
	);
	tests.test_13 = NOTICES;
	return withRunner(RUNNER, tests, async ({ lane, names, root }) => {
		const verdict = await judge(lane, names);
		assert.deepEqual(verdict, { state: 'killed', tests: [names[3]] }, 'the file that killed alone');
		const alone = names[3].slice(ROOT.length + 1);
		assert.deepEqual(ran(root).slice(3), [alone, alone, alone], 'red, red again, green without');
		assert.equal(fs.readFileSync(path.join(root, MUTANT.file), 'utf8'), 'return 2');
	});
});

/** Judges the mutant with what the lane says of it. */
async function toldJudge(lane, names) {
	const [log, said] = [console.log, []];
	console.log = (text) => said.push(text);
	try {
		return { verdict: await judge(lane, names), said };
	} finally {
		console.log = log;
	}
}

/** A test red on its first run alone, as one the host's load stops. */
const ONCE = `local seen = io.open("seen")
if not seen then io.open("seen", "w"):close() error("once") end`;

test('a failure that does not come back is no kill, and the next files judge', { skip }, () =>
	withRunner(RUNNER, { test_a: '', test_b: ONCE, test_c: '' }, async ({ lane, names, root }) => {
		const { verdict, said } = await toldJudge(lane, names);
		assert.deepEqual(verdict, { state: 'survived', tests: names });
		assert.deepEqual(said, [
			`  not believed, ${names[1]}: failed once with a mutant, then passed with the same one`
		]);
		assert.deepEqual(
			ran(root).map((name) => name.at(-5)),
			['a', 'b', 'b', 'c']
		);
		fs.rmSync(path.join(root, ROOT, 'seen'));
		fs.writeFileSync(path.join(root, names[2]), NOTICES);
		assert.deepEqual((await toldJudge(lane, names)).verdict, {
			state: 'killed',
			tests: [names[2]]
		});
	})
);

test('a file red without any mutant kills none, and is asked once', { skip }, () =>
	withRunner(RUNNER, { test_a: 'error("always")', test_b: '' }, async ({ lane, names, root }) => {
		const { verdict, said } = await toldJudge(lane, names);
		assert.deepEqual(verdict, { state: 'survived', tests: names });
		assert.deepEqual(said, [`  not believed, ${names[0]}: fails without any mutant too`]);
		assert.equal(ran(root).length, 5, 'twice with the mutant, twice without, then the next file');
		assert.deepEqual((await toldJudge(lane, names)).said, [], 'said once');
		assert.equal(ran(root).length, 3, 'the unchanged source is not run again');
	})
);

test('files stopped before any of them started are doubted together', { skip }, () => {
	const deaf = 'if io.open(arg[1]:match("=(.*)$")):read("a"):find("test_b") then os.exit(1) end';
	return withRunner(deaf, { test_a: '', test_b: '', test_c: '' }, async ({ lane, names }) => {
		const { said } = await toldJudge(lane, names);
		assert.deepEqual(said, [
			`  not believed, ${names[1]}, ${names[2]}: fails without any mutant too`,
			`  not believed, ${names[1]}: fails without any mutant too`
		]);
	});
});

test('a file behind one that is red by itself judges all the same', { skip }, () => {
	// Nothing says which file the run stopped in, so the whole run is doubted.
	const silent = RUNNER.replace(/print\(.*\n/, '\n');
	const tests = { test_a: '', test_b: 'error("always")', test_c: NOTICES };
	return withRunner(silent, tests, async ({ lane, names }) => {
		assert.deepEqual((await toldJudge(lane, names)).verdict, {
			state: 'killed',
			tests: [names[2]]
		});
	});
});

test('the output of every run is whole when several end at once', { skip }, async () => {
	const line = 'print(">>> Loading tests.unit.test_a") os.exit(1)';
	const outputs = [];
	await Promise.all(
		Array.from({ length: 4 }, async () => {
			for (let turn = 0; turn < 20; turn += 1)
				outputs.push((await run('luajit', ['-e', line], { timeoutMs: 20000 })).output);
		})
	);
	assert.deepEqual(new Set(outputs), new Set(['>>> Loading tests.unit.test_a\n']));
});

test(
	'a process that left the group with the output open delays the run a second',
	{ skip },
	async () => {
		const word = `held-${process.pid}`;
		const script = `echo said; setsid bash -c 'sleep 20; exit' ${word} & sleep 0.2`;
		const started = Date.now();
		try {
			const { status, output } = await run('bash', ['-c', script], { timeoutMs: 20000 });
			assert.deepEqual([status, output], [0, 'said\n']);
			assert.ok(Date.now() - started < 10000, 'it is not waited for');
		} finally {
			spawnSync('pkill', ['-f', `${word}$`]);
		}
	}
);

test(
	'a run waits a second for the last words, and leaves no timer once it has them',
	{ skip },
	async (t) => {
		const timers = [];
		const start = globalThis.setTimeout;
		t.mock.method(globalThis, 'setTimeout', (work, ms) => {
			const timer = start(work, ms);
			timers.push({ ms, timer });
			return timer;
		});
		const cleared = t.mock.method(globalThis, 'clearTimeout');
		await run('true', [], { timeoutMs: 20000 });
		assert.deepEqual(
			timers.map(({ ms }) => ms),
			[20000, 1000]
		);
		const ended = new Set(cleared.mock.calls.map(({ arguments: [timer] }) => timer));
		for (const { ms, timer } of timers) assert.ok(ended.has(timer), `the timer of ${ms} ms`);
	}
);

test('the lane says that test files share a run', { skip }, () =>
	withRunner(RUNNER, { test_a: '' }, ({ lane }) => {
		assert.equal(lane.inRuns, true, 'what an earlier tool let live there is judged again');
	})
);

test('a file red once on the unchanged source still kills what it notices', { skip }, () => {
	const unlucky = `if dofile("mod.lua") == 2 then error("noticed") end
${ONCE}`;
	return withRunner(RUNNER, { test_a: unlucky }, async ({ lane, names }) => {
		assert.deepEqual((await toldJudge(lane, names)).verdict, { state: 'killed', tests: names });
	});
});

test('a run that takes too long is confirmed like a red one', { skip }, () => {
	const slow = `${ONCE.replace('error("once")', 'os.execute("sleep 30")')}`;
	return withRunner(RUNNER, { test_a: slow }, async ({ lane, names, root }) => {
		const launch = lane.launch.bind(lane);
		lane.launch = (worker, chunk, extra) => launch(worker, chunk, extra, 700);
		assert.equal((await toldJudge(lane, names)).verdict.state, 'survived');
		fs.writeFileSync(
			path.join(root, names[0]),
			'if dofile("mod.lua") == 2 then os.execute("sleep 30") end'
		);
		assert.deepEqual((await toldJudge(lane, names)).verdict, { state: 'timeout', tests: names });
	});
});

test('a run may take twelve times what its files usually do', { skip }, () =>
	withRunner(RUNNER, { test_long: 'os.execute("sleep 17")' }, async ({ lane, names }) => {
		lane.coverage.get(names[0]).ms = 2500;
		assert.deepEqual(await judge(lane, names), { state: 'survived', tests: names });
	})
);

test('a killer is remembered from an output that was cut', { skip }, () => {
	const flood = 'io.write(string.rep("x", 400000)) io.stdout:flush()';
	const tests = { test_a: '', test_b: flood, test_c: NOTICES };
	return withRunner(RUNNER, tests, async ({ lane, names, root }) => {
		assert.equal((await judge(lane, names)).state, 'killed');
		ran(root);
		await judge(lane, names);
		assert.equal(ran(root)[0], 'tests/unit/test_c.lua');
	});
});

test('the quickest files come first', { skip }, () =>
	withRunner(RUNNER, { test_a: '', test_b: '', test_c: '' }, ({ lane, names }) => {
		const sets = { 'mod.lua': new Set([1]) };
		[30, 10, 20].forEach((ms, index) => lane.coverage.set(names[index], { ms, sets }));
		assert.deepEqual(lane.select(['mod.lua'], { line: 1, endLine: 1 }), [
			names[1],
			names[2],
			names[0]
		]);
	})
);

test('a test that publishes no line is kept, and reaches nothing', { skip }, () =>
	withRunner('return\n', { test_a: '' }, async ({ lane, names, entries }) => {
		lane.coverage.clear();
		await lane.measure(names[0], 0);
		assert.deepEqual(lane.select([`${ROOT}/mod.lua`], { line: 1, endLine: 1 }), []);
		const [entry] = entries.values();
		assert.deepEqual([entry.lines, entry.used], [{}, []]);
	})
);

test('a measure reads each file once', { skip }, () =>
	withRunner(RUNNER, { test_a: '' }, ({ lane, root, names }) => {
		const before = lane.stateOf(names);
		fs.writeFileSync(path.join(root, names[0]), 'changed');
		assert.equal(lane.stateOf(names), before);
		assert.notEqual(lane.stateOf([`${ROOT}/absent.lua`]), lane.stateOf([]));
	})
);

test('many texts are checked, and nothing of the check stays', { skip }, () =>
	withRunner(RUNNER, {}, ({ lane, base }) => {
		const texts = Array.from({ length: 200 }, (_, index) => (index % 2 ? 'return (' : 'x = 1'));
		assert.deepEqual(
			lane.loads(texts),
			texts.map((text) => text === 'x = 1')
		);
		assert.deepEqual(
			fs.readdirSync(base).filter((name) => name.startsWith('loads-')),
			[]
		);
		lane.interpreter = 'false';
		assert.throws(() => lane.loads(['x = 1']), /the load check failed/);
	})
);

// An interpreter that ends in time with status 0 can still have said more than the
// buffer holds: Node then cuts the answers, and only its error says so. Just past
// 64 MiB, under every larger size, so the buffer is held to its exact size too.
test('a load check cut by the size of its answers is refused', { skip }, () =>
	withRunner(RUNNER, {}, ({ lane, base }) => {
		const flood = path.join(base, 'flood.sh');
		fs.writeFileSync(
			flood,
			"#!/bin/sh\ntrap '' TERM\n/usr/bin/head -c 67150000 /dev/zero | /usr/bin/tr '\\0' '1'\nexit 0\n"
		);
		fs.chmodSync(flood, 0o755);
		lane.interpreter = flood;
		assert.throws(() => lane.loads(['x = 1']), /the load check failed: .*ENOBUFS/);
	})
);

const needsLua = skip || (spawnSync('lua', ['-v']).error && 'needs lua');

test('many texts are checked by an interpreter that flushes each answer', { skip: needsLua }, () =>
	withRunner(RUNNER, {}, ({ lane }) => {
		// Lua 5.4 flushes each print: a buffer too small for the answers ends it before it is done.
		lane.interpreter = 'lua';
		const texts = Array.from({ length: 200 }, (_, index) => (index % 3 ? 'x = 1' : 'return ('));
		assert.deepEqual(
			lane.loads(texts),
			texts.map((text) => text === 'x = 1')
		);
	})
);

test('the texts are checked in a folder of their own, inside the sandboxes', { skip }, () =>
	withRunner(RUNNER, {}, ({ lane, base }) => {
		// This interpreter notes its list and removes its folder itself, which the lane allows.
		const noted = path.join(base, 'noted');
		const interpreter = path.join(base, 'interpreter');
		fs.writeFileSync(
			interpreter,
			`#!/bin/sh\nprintf '%s' "$2" > '${noted}'\nrm -r "$(dirname "$2")"\necho 1\n`,
			{ mode: 0o755 }
		);
		lane.interpreter = interpreter;
		assert.deepEqual(lane.loads(['x = 1']), [true]);
		const folder = path.dirname(fs.readFileSync(noted, 'utf8'));
		assert.equal(path.dirname(folder), base);
		assert.match(path.basename(folder), /^loads-/);
	})
);

test('the coverage run of a file has ten minutes and says what to record', { skip }, () =>
	withRunner(RUNNER, { test_a: '' }, async ({ lane, base, root, names }) => {
		const launched = [];
		lane.launch = async (worker, files, extra, timeoutMs) => {
			launched.push({ worker, files, extra, timeoutMs });
			return { status: 1, output: '' };
		};
		assert.equal(await lane.cover(names[0], 0, false), null);
		assert.equal(await lane.cover(names[0], 0, true), null);
		const hook = `@${path.join(path.dirname(MODULE), 'coverage.lua')}`;
		const expected = (whole) => ({
			worker: 0,
			files: [names[0]],
			extra: {
				ERGOPTI_MUTATION_SANDBOX: root,
				ERGOPTI_MUTATION_HOME: path.join(root, ROOT),
				ERGOPTI_MUTATION_COVERAGE: path.join(base, 'coverage-0'),
				ERGOPTI_MUTATION_COVERAGE_WHOLE: whole,
				LUA_INIT: hook
			},
			timeoutMs: 600000
		});
		assert.deepEqual(launched, [expected('0'), expected('1')]);
	})
);

test('a missing file or a split list never takes the state of another', { skip }, () =>
	withRunner(RUNNER, { test_a: '' }, ({ lane, names }) => {
		const [present] = names;
		const content = createHash('sha256').update('').digest('hex');
		// A missing file named after a present one and its digest must not read as that file.
		assert.notEqual(lane.stateOf([`${present}${content}`]), lane.stateOf([present]));
		// Two files are not the one file named by both together.
		assert.notEqual(
			lane.stateOf([present, 'absent']),
			lane.stateOf([`${present}${content}absent`])
		);
		// The data digest is text, so a state made of it is the same on every run.
		assert.match(lane.data, /^[0-9a-f]{64}$/);
	})
);
