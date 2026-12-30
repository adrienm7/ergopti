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
const judge = (lane, names) => lane.judge(0, names, undefined, { file: `${ROOT}/mod.lua` });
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
				[0, 1].map((worker) => lane.judge(worker, names, undefined, { file: `${ROOT}/mod.lua` }))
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

test('the runs of a mutant hold one file, then two, then four', { skip }, () => {
	const tests = Object.fromEntries(
		Array.from({ length: 17 }, (_, index) => [`test_${index + 10}`, ''])
	);
	tests.test_13 = 'error("red")';
	return withRunner(RUNNER, tests, async ({ lane, names }) => {
		const verdict = await judge(lane, names);
		assert.deepEqual(verdict, { state: 'killed', tests: names.slice(3, 7) });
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
	const tests = { test_a: '', test_b: flood, test_c: 'error("red")' };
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
