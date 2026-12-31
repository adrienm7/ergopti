// tools/test/mutation/tools/mutation-lanes/lua-lane.test.js

/**
 * ==============================================================================
 * MODULE: Lua Lane Verdicts
 * DESCRIPTION:
 * A small driver whose runner reports as the real ones do: which test files
 * reach a line, what a kept measure depends on, and what a mutant's run says.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import lua from '../../../../mutation/lua-lane.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { write } from './lib/repository.js';

const { LuaLane, openLuaLane, run } = lua;
const skip =
	(spawnSync('luajit', ['-v']).error && 'needs luajit') ||
	(process.platform === 'win32' && 'the lanes end process groups');
const ROOT = repoPaths.rel('ergoptia.linux');
const unit = (name) => `${ROOT}/tests/unit/${name}.lua`;

const RUNNER = `local list = arg[1]:match("^%-%-files=(.*)$")
package.path = "./?.lua;" .. package.path
local red = false
for name in io.lines(list) do
	local module = name:gsub("%.lua$", ""):gsub("/", ".")
	print(">>> Loading " .. module)
	local log = io.open("ran", "a")
	log:write(name, "\\n")
	log:close()
	if not pcall(require, module) then
		print("  FAIL " .. module)
		red = true
	end
end
os.exit(red and 1 or 0)
`;

const SOURCE = `local M = {}
function M.double(x)
	return x
		+ x
end
function M.other()
	return 1
end
return M
`;

const TESTS = {
	'tests/unit/test_double': 'assert(require("mod").double(2) == 4)',
	'tests/unit/test_other': 'assert(require("mod").other() == 1)',
	'tests/unit/test_red': 'require("mod") error("always")',
	'tests/meta/test_text': 'require("mod")',
	'tests/unit/helper': 'return 1'
};

/** A repository holding one driver, and a sandbox copy of it. */
function driver(extra = {}) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-lane-')));
	const files = {
		[`${ROOT}/tests/run.lua`]: RUNNER,
		[`${ROOT}/mod.lua`]: SOURCE,
		[`${ROOT}/data.json`]: '{"a":1}',
		...Object.fromEntries(
			Object.entries({ ...TESTS, ...extra }).map(([name, text]) => [`${ROOT}/${name}.lua`, text])
		)
	};
	const repo = path.join(base, 'repo');
	const root = path.join(base, 'w0');
	write(repo, files);
	write(root, files);
	const entries = new Map();
	const cache = { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) };
	const options = {
		driver: 'linux',
		files: Object.keys(files),
		roots: [root],
		cache,
		repo,
		tests: () => true,
		each: async (items, job) => {
			for (const item of items) await job(item, 0);
		}
	};
	const ran = () => {
		const log = path.join(root, ROOT, 'ran');
		const found = fs.existsSync(log) ? fs.readFileSync(log, 'utf8').split('\n') : [];
		fs.rmSync(log, { force: true });
		return found.filter(Boolean);
	};
	const dispose = () => fs.rmSync(base, { recursive: true, force: true });
	return { base, repo, root, options, entries, ran, dispose };
}

/** Runs a body on an opened lane, with what opening it printed. */
async function withLane(body, extra) {
	const made = driver(extra);
	const log = console.log;
	const said = [];
	try {
		console.log = (text) => said.push(text);
		const lane = await openLuaLane(made.options);
		console.log = log;
		made.ran();
		await body({ ...made, lane, said });
	} finally {
		console.log = log;
		made.dispose();
	}
}

const paths = [`${ROOT}/mod.lua`];
const select = (lane, line, endLine = line) => lane.select(paths, { line, endLine }).sort();

test('a line is judged by the unit files that execute it', { skip }, () =>
	withLane(({ lane, said, entries }) => {
		assert.deepEqual(select(lane, 4), [unit('test_double')]);
		assert.deepEqual(select(lane, 7), [unit('test_other')]);
		assert.deepEqual(select(lane, 4, 7), [unit('test_double'), unit('test_other')]);
		assert.ok(said.some((text) => text.includes(`left out: ${unit('test_red')}`)));
		assert.equal(entries.size, 2);
		assert.equal(lane.hashOf(unit('test_red')), 'not measured');
		assert.match(lane.hashOf(unit('test_double')), /^[0-9a-f]{16}$/);
		const lines = entries.get(`coverage:3:linux:${unit('test_double')}`);
		assert.deepEqual(Object.keys(lines.lines), [`${ROOT}/mod.lua`]);
		assert.ok(lines.used.includes(unit('test_double')));
		assert.deepEqual(lane.loads(['return 1', 'return (']), [true, false]);
	})
);

/** A test whose child interpreter runs the driver's module from a folder it removes at the end. */
const throughLink = (load) => `local scratch = os.tmpname()
os.remove(scratch)
local function run(command) assert(os.execute(command)) end
run("mkdir " .. scratch .. " && ln -s \\"$(pwd)\\" " .. scratch .. "/driver")
local probe = assert(io.open(scratch .. "/probe.lua", "w"))
probe:write('os.exit(assert(loadfile(${load}))().double(2) == 4 and 0 or 1)')
probe:close()
run("cd " .. scratch .. " && luajit probe.lua " .. scratch)
run("rm -rf " .. scratch)`;

test(
	'a line only a child process reaches through a link counts, gone as the link is',
	{ skip },
	() =>
		withLane(
			({ lane }) => {
				const reaching = ['test_double', 'test_linked', 'test_near'].map(unit);
				assert.deepEqual(select(lane, 4), reaching);
				assert.deepEqual(select(lane, 7), [unit('test_other')]);
			},
			{
				'tests/unit/test_linked': throughLink('arg[1] .. "/driver/mod.lua"'),
				'tests/unit/test_near': throughLink('"driver/mod.lua"')
			}
		)
);

test('a line of a long statement is found at an earlier one, not too far', { skip }, () =>
	withLane(({ lane }) => {
		assert.deepEqual(select(lane, 3), [unit('test_double'), unit('test_other')]);
		lane.coverage.clear();
		lane.coverage.set('near', { ms: 2, sets: { 'mod.lua': new Set([10]) } });
		lane.coverage.set('whole', { ms: 1, sets: { 'mod.lua': new Set(['*']) } });
		const at = (line) => lane.select(['mod.lua'], { line, endLine: line });
		assert.deepEqual(at(10), ['near', 'whole']);
		assert.deepEqual(at(50), ['near', 'whole']);
		assert.deepEqual(at(51), ['whole']);
		assert.deepEqual(at(9), ['whole']);
	})
);

test('a measure is kept while the files it ran are the same', { skip }, () =>
	withLane(async ({ options, ran, repo, lane }) => {
		const reopen = async () => {
			const again = await openLuaLane(options);
			return { again, ran: ran().filter((name) => name !== 'tests/unit/test_red.lua') };
		};
		const log = console.log;
		console.log = () => {};
		try {
			const same = await reopen();
			assert.deepEqual(same.ran, []);
			assert.deepEqual(select(same.again, 4), [unit('test_double')]);
			write(repo, { [unit('test_other')]: `${TESTS['tests/unit/test_other']} --` });
			assert.deepEqual((await reopen()).ran, ['tests/unit/test_other.lua']);
			write(repo, { [`${ROOT}/data.json`]: '{"a":2}' });
			const data = await reopen();
			assert.equal(data.ran.length, 2);
			assert.notEqual(data.again.hashOf(unit('test_double')), lane.hashOf(unit('test_double')));
			fs.rmSync(path.join(repo, `${ROOT}/mod.lua`));
			assert.equal((await reopen()).ran.length, 2);
		} finally {
			console.log = log;
		}
	})
);

/** Writes a mutant of the module into the sandbox and judges it. */
async function judge({ lane, root }, replacement, tests) {
	const start = SOURCE.indexOf('\t\t+ x');
	const mutant = { file: paths[0], paths, source: SOURCE, start, end: start + 5, replacement };
	write(root, { [paths[0]]: SOURCE.replace('\t\t+ x', replacement) });
	return lane.judge(0, tests, undefined, mutant);
}

test('a mutant survives only when every file passes', { skip }, () =>
	withLane(async (made) => {
		const tests = [unit('test_other'), unit('test_double')];
		assert.deepEqual(await judge(made, '\t\t+ 2', tests), { state: 'survived', tests });
		assert.deepEqual(made.ran().sort(), [
			'tests/unit/test_double.lua',
			'tests/unit/test_other.lua'
		]);
		const killed = await judge(made, '\t\t- x', tests);
		assert.equal(killed.state, 'killed');
	})
);

test('the file that killed runs first for the next mutant', { skip }, () =>
	withLane(
		async (made) => {
			const names = ['a', 'b', 'c', 'd'].map((letter) => unit(`test_${letter}`));
			const tests = [...names, unit('test_double')];
			for (const name of tests) made.lane.coverage.set(name, { ms: 1, sets: {} });
			made.lane.coverage.get(unit('test_double')).ms = 2;
			await judge(made, '\t\t- x', tests);
			const first = made.ran();
			assert.equal(first.length, 7, 'the killer again, then without the mutant');
			assert.equal(first[4], 'tests/unit/test_double.lua');
			await judge(made, '\t\t- x', tests);
			assert.equal(made.ran()[0], 'tests/unit/test_double.lua');
		},
		Object.fromEntries(['a', 'b', 'c', 'd'].map((letter) => [`tests/unit/test_${letter}`, '']))
	)
);

test('a red run ends the mutant before the later files', { skip }, () =>
	withLane(
		async (made) => {
			const tests = [1, 2, 3, 4, 5].map((n) => unit(`test_${n}`));
			for (const [index, name] of tests.entries())
				made.lane.coverage.set(name, { ms: index, sets: {} });
			assert.deepEqual(await judge(made, '\t\t- x', tests), { state: 'killed', tests: [tests[0]] });
			assert.deepEqual([...new Set(made.ran())], ['tests/unit/test_1.lua']);
		},
		Object.fromEntries(
			[1, 2, 3, 4, 5].map((n) => [
				`tests/unit/test_${n}`,
				n === 1 ? TESTS['tests/unit/test_double'] : ''
			])
		)
	)
);

test('a lane without a unit test to run is refused', { skip }, async () => {
	const made = driver();
	try {
		await assert.rejects(
			openLuaLane({ ...made.options, tests: (file) => file.includes('/meta/') }),
			/the linux lane selects no unit test file/
		);
	} finally {
		made.dispose();
	}
});

test('a command ends with its status and both outputs', { skip }, async () => {
	const script = 'process.stdout.write("out"); process.stderr.write("err"); process.exit(4)';
	const result = await run(process.execPath, ['-e', script], { timeoutMs: 20000 });
	assert.equal(result.status, 4);
	assert.equal(result.timedOut, false);
	assert.deepEqual([...result.output.matchAll(/out|err/g)].map(String).sort(), ['err', 'out']);
});

test('a command may not take more memory than a worker is allowed', { skip }, async () => {
	const { output } = await run('bash', ['-c', 'ulimit -v'], { timeoutMs: 20000 });
	assert.equal(output, `${1536 * 1024}\n`);
});

test('a command flooding its output is cut off, not kept whole', { skip }, async () => {
	const script = 'for (let i = 0; i < 100; i++) require("fs").writeSync(1, "x".repeat(10000))';
	const { output, status } = await run(process.execPath, ['-e', script], { timeoutMs: 20000 });
	assert.equal(status, 0);
	assert.ok(output.length >= 200000 && output.length < 400000, String(output.length));
});

test('a Lua lane names no file it did not measure', () => {
	const lane = new LuaLane({ driver: 'macos', files: [], roots: ['/none/w0'], repo: '/none' });
	assert.equal(lane.hashOf('any'), 'not measured');
	assert.equal(lane.interpreter, 'lua');
	assert.equal(lane.root, repoPaths.rel('ergoptia.macos'));
});

test('a command that cannot be started is refused, its time limit dropped', { skip }, async () => {
	const options = { cwd: path.join(os.tmpdir(), 'ergopti-no-such-folder'), timeoutMs: 200 };
	await assert.rejects(run('true', [], options), { code: 'ENOENT' });
	await new Promise((resolve) => setTimeout(resolve, 600));
});

test('a cut output keeps exactly its last bytes, a name on its edge once', { skip }, async () => {
	const kept = 200000;
	const write = (text) => `process.stdout.write(${text})`;
	const exact = await run(process.execPath, ['-e', write(`"x".repeat(${kept + 1})`)], {
		timeoutMs: 20000
	});
	// One byte over the limit is already cut: the limit is what is kept, not a bound near it.
	assert.equal(exact.output, 'x'.repeat(kept));
	const name = '>>> Loading tests.unit.test_edge\n';
	const rest = 'z'.repeat(kept - name.length);
	// The name opens what is kept: it stays in the text and is not named before it again.
	const edge = write(`"x".repeat(1000) + ${JSON.stringify(name)} + "z".repeat(${rest.length})`);
	const { output } = await run(process.execPath, ['-e', edge], { timeoutMs: 20000 });
	assert.equal(output.length, kept);
	assert.ok(output === name + rest, 'the name at the edge is kept once');
});

test('a command that cannot be found is reported by the memory wrapper', { skip }, async () => {
	// The wrapper names itself, so the error is not taken for one of the test runner.
	const { status, output } = await run('ergopti-no-such-command', [], { timeoutMs: 20000 });
	assert.equal(status, 127);
	assert.match(output, /^limited: .*ergopti-no-such-command/);
});

test('the state of a test changes with the fixture it names and never runs', { skip }, () => {
	const extra = {
		'tests/unit/test_named': 'assert(require("mod").double(2) == 4, "tests/fixtures/child.lua")',
		'tests/fixtures/child': 'return 1'
	};
	return withLane(async ({ lane, options, repo }) => {
		const state = (one) =>
			[unit('test_named'), unit('test_double')].map((name) => one.hashOf(name));
		const before = state(lane);
		const log = console.log;
		console.log = () => {};
		try {
			write(repo, { [`${ROOT}/tests/fixtures/child.lua`]: 'return 2' });
			const [named, other] = state(await openLuaLane(options));
			assert.notEqual(named, before[0]);
			assert.equal(other, before[1]);
		} finally {
			console.log = log;
		}
	}, extra);
});
