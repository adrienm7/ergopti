// tools/test/mutation/tools/mutation/lua-kill-learning.test.js

/**
 * ==============================================================================
 * MODULE: What the Lua Lane Learns From a Kill
 * DESCRIPTION:
 * A run that prints more than is kept must still say which test ended it, the
 * first runs of a mutant must stay short, and the test that killed the nearest
 * line must lead: one red test settles a mutant, so its place is the time taken.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import lua from '../../../../mutation/lua-lane.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { write } from '../mutation-lanes/lib/repository.js';

const { LuaLane } = lua;
const skip =
	(spawnSync('luajit', ['-v']).error && 'needs luajit') ||
	(process.platform === 'win32' && 'the lanes end process groups');
const ROOT = repoPaths.rel('ergoptia.linux');
const SOURCE = `${ROOT}/mod.lua`;
const unit = (name) => `${ROOT}/tests/unit/${name}.lua`;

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
// More than the lane keeps of a run.
const FLOOD = 'io.write(string.rep("x\\n", 400000)) io.stdout:flush()';

/** A lane over test files of these texts, quickest in their order, and what a run ran. */
async function withLane(tests, body) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-learn-')));
	try {
		const root = path.join(base, 'w0');
		write(root, {
			[`${ROOT}/tests/run.lua`]: RUNNER,
			...Object.fromEntries(Object.entries(tests).map(([name, text]) => [unit(name), text]))
		});
		const lane = new LuaLane({ driver: 'linux', files: [], roots: [root], repo: root });
		const names = Object.keys(tests).map(unit);
		for (const [index, name] of names.entries())
			lane.coverage.set(name, { ms: index + 1, sets: {} });
		const log = path.join(root, ROOT, 'ran');
		const ran = () => {
			const found = fs.readFileSync(log, 'utf8').trim().split('\n');
			fs.rmSync(log);
			return found.map((name) => `${ROOT}/${name}`);
		};
		await body({ lane, names, ran });
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

const judge = (lane, names, line = 1) => lane.judge(0, names, undefined, { file: SOURCE, line });

/** Judges two mutants killed by the last file, and tells which ran first the second time. */
const firstAfterAKill = (tests) => {
	let first;
	return withLane(tests, async ({ lane, names, ran }) => {
		lane.without = async () => true;
		assert.equal((await judge(lane, names)).state, 'killed');
		ran();
		await judge(lane, names);
		first = ran()[0];
	}).then(() => first);
};

test('a killer is learned from a run that flooded before loading it', { skip }, async () => {
	const tests = { test_a: '', test_b: FLOOD, test_c: 'error("red")' };
	assert.equal(await firstAfterAKill(tests), unit('test_c'));
});

test('a killer is learned when it floods after its own name', { skip }, async () => {
	const tests = { test_a: '', test_b: '', test_c: `${FLOOD} error("red")` };
	assert.equal(await firstAfterAKill(tests), unit('test_c'));
});

/** A lane whose runs are only noted, red when they hold the file the mutant's line names. */
function noting(count, redOf) {
	const lane = new LuaLane({ driver: 'linux', files: [], roots: ['/none/w0'], repo: '/none' });
	const names = Array.from({ length: count }, (_, index) => unit(`test_${index}`));
	for (const [index, name] of names.entries()) lane.coverage.set(name, { ms: index + 1, sets: {} });
	const runs = [];
	let line = 0;
	lane.without = async () => true;
	lane.launch = async (_worker, chunk) => {
		runs.push(chunk);
		const red = chunk.indexOf(unit(redOf[line]));
		const loaded = red === -1 ? chunk : chunk.slice(0, red + 1);
		const output = loaded
			.map((file) => `>>> Loading tests.unit.${path.basename(file, '.lua')}\n`)
			.join('');
		return { status: red === -1 ? 0 : 1, output };
	};
	const at = async (mutantLine) => {
		line = mutantLine;
		runs.length = 0;
		await judge(lane, names, mutantLine);
		return runs;
	};
	return { names, at };
}

test('the runs of a mutant grow from one file to ten', async () => {
	const { names, at } = noting(37, {});
	const runs = await at(1);
	assert.deepEqual(
		runs.map((chunk) => chunk.length),
		[1, 2, 4, 8, 10, 10, 2]
	);
	assert.deepEqual(runs.flat(), names);
});

test('the killer of the nearest line leads, the latest among equals', async () => {
	const { at } = noting(20, { 10: 'test_5', 500: 'test_9', 12: 'test_5', 480: 'test_9' });
	await at(10);
	await at(500);
	assert.equal((await at(12))[0][0], unit('test_5'));
	assert.equal((await at(480))[0][0], unit('test_9'));
});

/** A lane of files taking these times, whose runs are noted and answered by a status. */
function launches(times, answer) {
	const lane = new LuaLane({ driver: 'linux', files: [], roots: ['/none/w0'], repo: '/none' });
	const names = times.map((_, index) => unit(`test_${index}`));
	for (const [index, name] of names.entries())
		lane.coverage.set(name, { ms: times[index], sets: {} });
	const launched = [];
	// The tests are green on the unchanged source.
	lane.without = async () => true;
	lane.launch = async (_worker, chunk, extra, timeoutMs) => {
		launched.push({ chunk, extra, timeoutMs });
		return answer;
	};
	return { lane, names, launched };
}

test('a run may take twelve times its files, never under fifteen seconds, and stops at a red', async () => {
	const { lane, names, launched } = launches([1, 1000, 2000], { status: 0, output: '' });
	assert.deepEqual(await judge(lane, names), { state: 'survived', tests: names });
	// The first-red stop comes from the environment, the runner being the driver's own.
	const extra = {
		LUA_INIT: `@${fileURLToPath(new URL('../../../../mutation/failfast.lua', import.meta.url))}`
	};
	assert.deepEqual(launched, [
		{ chunk: names.slice(0, 1), extra, timeoutMs: 15000 },
		{ chunk: names.slice(1), extra, timeoutMs: 36000 }
	]);
});

test('a red run that names no test file teaches no killer', async () => {
	const { lane, names } = launches([1, 2], { status: 1, output: 'crashed before any file\n' });
	assert.equal((await judge(lane, names)).state, 'killed');
	assert.deepEqual(lane.order.killersNear(SOURCE, 1), []);
});
