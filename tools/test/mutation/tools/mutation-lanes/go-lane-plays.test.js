// tools/test/mutation/tools/mutation-lanes/go-lane-plays.test.js

/**
 * ==============================================================================
 * MODULE: What The Go Lane Asks Of Go
 * DESCRIPTION:
 * The commands the lane gives, for how long, and what it makes of their answers:
 * which tests a mutant meets and in what order, when it is killed, and when a
 * failure is the machine's and stops the run.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { skip, withGo } from './lib/fake-go.js';
import { write } from './lib/repository.js';

const require = createRequire(import.meta.url);
const HOST = { linux: 'linux', darwin: 'darwin', win32: 'windows' }[process.platform];
const [SECOND, THIRD] = ['linux', 'darwin', 'windows'].filter((name) => name !== HOST);
const LISTER = path.join(repoPaths.REPO_ROOT, repoPaths.rel('tools'), 'mutation', 'go');

const FAST = 'm/a_test.go#TestFast';
const SLOW = 'm/a_test.go#TestSlow';
const DEEP = 'm/deep/b_test.go#TestDeep';

/** A mutant of a file, woven in or compiled apart. */
const mutant = (id, file, more = {}) => ({
	id,
	path: file,
	package: 'm',
	form: 'switch',
	site: id,
	...more
});

/** Gives some work the lane, new each time, over a module of two packages. */
const play = (work, more = {}) =>
	withGo(async (go) => {
		const root = path.join(go.folder, 'root');
		const at = (name) => path.join(root, name);
		write(root, {
			'm/go.mod': 'module m\n',
			'm/a.go': 'package m // one = 1\n',
			'm/other.go': 'package m\n',
			'm/a_test.go': 'func TestFast(t *T) {}\nfunc TestSlow(t *T) {}\nfunc helper() {}\n',
			'm/deep/b.go': 'package deep\n',
			'm/deep/b_test.go': 'func TestDeep(t *T) {}\n'
		});
		const mutants = [
			mutant(1, at('m/a.go')),
			mutant(2, at('m/a.go'), { form: 'invalid' }),
			mutant(3, at('m/a.go'), { form: 'build', start: 19, end: 20, replacement: '2' }),
			mutant(4, at('m/other.go'))
		];
		const plan = {
			lists: {
				m: {
					host: {
						mutants,
						files: [at('m/a.go'), at('m/other.go'), at('m/deep/b.go')],
						overlay: { [at('m/a.go')]: 'woven a', [at('m/other.go')]: 'woven other' },
						binaries: [
							{ package: 'm', folder: at('m'), uses: ['m'] },
							{ package: 'm/deep', folder: at('m/deep'), uses: ['m', 'm/deep'] }
						]
					},
					[SECOND]: { mutants: [], files: [] },
					[THIRD]: { mutants: [mutant(9, at('m/far.go'))], files: [at('m/far.go')] }
				}
			},
			tests: {
				TestFast: { folder: at('m'), sites: '1\n' },
				TestSlow: { folder: at('m'), sites: '1\n4\n' },
				TestDeep: { folder: at('m/deep'), sites: '4\n' }
			},
			...more
		};
		go.plan(plan);
		// What it was told of a module is kept by the process: each test asks anew.
		const file = require.resolve('../../../../mutation/go-lane.cjs');
		delete require.cache[file];
		const { listGoMutants, openGoLane } = require(file);
		const lanes = [];
		const each = async (items, job) => {
			for (const item of items) await job(item, 0);
		};
		const open = async (accepts = () => true) => {
			listGoMutants('m/a.go', root);
			const lane = await openGoLane({ tests: accepts, root, each });
			lanes.push(lane);
			return lane;
		};
		const replan = (change) => {
			change(plan);
			go.plan(plan);
		};
		try {
			await work({ ...go, root, at, mutants, list: listGoMutants, open, openGoLane, each, replan });
		} finally {
			lanes.forEach((lane) => lane.dispose());
		}
	});

test('a module is listed once for each system, this one first', { skip }, () =>
	play(({ list, asked, root, at, mutants }) => {
		assert.deepEqual(list('m/a.go', root), [
			mutants[0],
			{ ...mutants[1], state: 'invalid', settled: true },
			mutants[2]
		]);
		assert.deepEqual(asked(), [{ args: ['run', '.', at('m')], cwd: LISTER, system: '', cgo: '' }]);
		assert.deepEqual(list('m/other.go', root), [mutants[3]]);
		assert.deepEqual(list('m/deep/b.go', root), [], 'a folder below is of the same module');
		assert.deepEqual(asked(), [], 'its answer is kept');
		const [far] = list('m/far.go', root);
		assert.deepEqual([far.id, far.state, far.settled], [9, 'not judged on this system', true]);
		assert.deepEqual(
			asked().map(({ system, cgo }) => [system, cgo]),
			[
				[SECOND, '0'],
				[THIRD, '0']
			]
		);
		assert.throws(() => list('m/none.go', root), {
			message: `m/none.go is built for none of ${HOST}, ${SECOND}, ${THIRD}`
		});
		assert.throws(() => list('a.go', root), { message: 'a.go belongs to no Go module' });
	})
);

test('a module of the repository keeps the file that names what it imports', { skip }, () =>
	play(({ list, asked, replan }) => {
		const module = repoPaths.expand('{ergoptia.shared}/core/network/native/go/native_http');
		const file = `${module}/none.go`;
		replan((plan) => (plan.lists.native_http = {}));
		assert.throws(() => list(file), /is built for none of/);
		const [{ args }] = asked();
		assert.deepEqual(args.slice(2), [
			path.join(repoPaths.REPO_ROOT, module),
			path.join(
				repoPaths.REPO_ROOT,
				repoPaths.rel('tools.test'),
				'fixtures/native-http-receiving/go.mod'
			)
		]);
		assert.ok(fs.existsSync(args[3]));
	})
);

test('its tests are compiled with that file too', { skip }, () =>
	play(async ({ list, asked, replan, at, openGoLane, each }) => {
		const module = repoPaths.expand('{ergoptia.shared}/core/network/native/go/native_http');
		const file = path.join(repoPaths.REPO_ROOT, module, 'any.go');
		const binaries = [{ package: 'n', folder: at('m'), uses: ['n'] }];
		replan(
			(plan) =>
				(plan.lists.native_http = { host: { mutants: [], files: [file], overlay: {}, binaries } })
		);
		assert.deepEqual(list(`${module}/any.go`), []);
		const [{ args: listed }] = asked();
		const lane = await openGoLane({ tests: () => true, each });
		try {
			const [{ args }] = asked().filter((one) => one.args[0] === 'test');
			assert.equal(args[4], `-modfile=${listed[3]}`);
			assert.equal(args[5], '-o');
		} finally {
			lane.dispose();
		}
	})
);

test('the system of the host comes first, by the name Go gives it', { skip }, async () => {
	const platform = Object.getOwnPropertyDescriptor(process, 'platform');
	for (const [name, systems] of [
		['darwin', 'darwin, linux, windows'],
		['win32', 'windows, linux, darwin'],
		['linux', 'linux, darwin, windows']
	]) {
		Object.defineProperty(process, 'platform', { ...platform, value: name });
		try {
			await play(({ list, root }) => {
				assert.throws(() => list('m/none.go', root), {
					message: `m/none.go is built for none of ${systems}`
				});
			});
		} finally {
			Object.defineProperty(process, 'platform', platform);
		}
	}
});

test('a toolchain that fails, or is not there, says so', { skip }, async () => {
	await play(
		({ list, root }) => {
			assert.throws(() => list('m/a.go', root), { message: 'go run failed:\nno such thing\n' });
		},
		{ broken: 'run' }
	);
	await play(({ list, root }) => {
		const before = process.env.PATH;
		process.env.PATH = path.join(root, 'nothing');
		try {
			assert.throws(() => list('m/a.go', root), /^Error: the Go toolchain could not run: .*ENOENT/);
		} finally {
			process.env.PATH = before;
		}
	});
});

test('each package is compiled once with every mutant, and its tests run alone', { skip }, () =>
	play(async ({ list, open, asked, ran, at, root }) => {
		// What another system builds is listed, never compiled.
		list('m/far.go', root);
		const lane = await open();
		const compiled = asked().filter(({ args }) => args[0] === 'test');
		const binary = (index) => path.join(lane.base, `woven-${index}`);
		const overlay = `-overlay=${path.join(lane.base, 'woven', 'overlay.json')}`;
		assert.deepEqual(
			compiled.map(({ args, cwd, texts }) => ({ args, cwd, texts })),
			['m', 'm/deep'].map((name, index) => ({
				args: ['test', '-c', '-vet=off', overlay, '-o', binary(index), name],
				cwd: at('m'),
				texts: [
					[at('m/a.go'), 'woven a'],
					[at('m/other.go'), 'woven other']
				]
			}))
		);
		assert.deepEqual([...lane.tests.keys()], [FAST, SLOW, DEEP]);
		assert.deepEqual(
			ran().map(({ scratch: _, limit: __, ...asked }) => asked),
			[
				['Fast', 'm', 0],
				['Slow', 'm', 0],
				['Deep', 'm/deep', 1]
			].map(([name, folder, index]) => ({
				binary: `woven-${index}`,
				args: [`-test.run=^(?:Test${name})$`, '-test.failfast', '-test.count=1'],
				cwd: at(folder)
			}))
		);
		assert.deepEqual(lane.tests.get(SLOW).sites, new Set([1, 4]));
		assert.equal(typeof lane.tests.get(SLOW).ms, 'number');
		assert.match(path.basename(lane.base), /^ergopti-go-mutation-/);
		lane.dispose();
		assert.ok(!fs.existsSync(lane.base));
		assert.ok(fs.existsSync(root));
	})
);

test('a verdict lasts while the sources and the test’s own file do', { skip }, () =>
	play(async ({ open, root }) => {
		const hashes = async () => {
			const lane = await open();
			return [FAST, SLOW, DEEP].map((id) => lane.hashOf(id));
		};
		const [fast, slow, deep] = await hashes();
		assert.equal(fast, slow, 'they stand in one file');
		assert.notEqual(fast, deep);
		assert.match(fast, /^[0-9a-f]{16}$/);
		write(root, { 'm/deep/b_test.go': 'func TestDeep(t *T) {}\n//\n' });
		const second = await hashes();
		assert.deepEqual([second[0], second[2] === deep], [fast, false]);
		write(root, { 'm/deep/b.go': 'package deep //\n' });
		const third = await hashes();
		assert.ok(third[0] !== fast && third[2] !== second[2]);
		write(root, { 'm/data.txt': '' });
		assert.notEqual((await hashes())[0], third[0], 'a new file is one it may read');
	})
);

test('only the files the configuration names give tests', { skip }, () =>
	play(async ({ open }) => {
		const lane = await open((file) => file === 'm/deep/b_test.go');
		assert.deepEqual([...lane.tests.keys()], [DEEP]);
		assert.equal(lane.hashOf(FAST), undefined);
		await assert.rejects(
			open(() => false),
			{ message: 'the go lane selects no test' }
		);
	})
);

test('a test may be red once without any mutant, never twice', { skip }, async () => {
	await play(async ({ open, ran, replan }) => {
		replan(({ tests }) => (tests.TestFast.red = [1]));
		const lane = await open();
		assert.equal(ran().filter(({ args }) => args[0].includes('Fast')).length, 2);
		assert.deepEqual(lane.tests.get(FAST).sites, new Set([1]), 'what the first run noted is gone');
	});
	await play(async ({ open, ran, replan, folder }) => {
		replan(({ tests }) => (tests.TestFast.red = [1, 2, 3]));
		// A folder of its own: another lane may open beside this one in the shared folder.
		const before = process.env.TMPDIR;
		const own = path.join(folder, 'own');
		fs.mkdirSync(own);
		process.env.TMPDIR = own;
		try {
			await assert.rejects(open(), {
				message: `red without any mutant: ${FAST}\nred at 2\n`
			});
		} finally {
			if (before === undefined) delete process.env.TMPDIR;
			else process.env.TMPDIR = before;
		}
		assert.equal(ran().length, 2);
		assert.deepEqual(fs.readdirSync(own), [], 'nothing is left of a lane that did not open');
	});
});

test('each run has temporary files of its own, and none stays', { skip }, () =>
	play(async ({ open, ran, mutants }) => {
		const lane = await open();
		await lane.judgeMutant(0, mutants[0], lane.select([], mutants[0]));
		const folders = ran().map(({ scratch }) => {
			assert.deepEqual(scratch.held, [], 'what a run left is not there for the next');
			return scratch.folder;
		});
		assert.ok(folders.length > 3);
		for (const folder of folders) {
			assert.equal(path.dirname(folder), lane.base, 'it goes with the lane');
			assert.equal(fs.existsSync(folder), false);
		}
	})
);

test('a run that is interrupted leaves nothing of the lane', { skip }, () =>
	play(({ folder }) => {
		const own = path.join(folder, 'interrupted');
		fs.mkdirSync(own);
		const module = require.resolve('../../../../mutation/go-lane.cjs');
		const script = `const { listGoMutants, openGoLane } = require(${JSON.stringify(module)});
const root = ${JSON.stringify(path.join(folder, 'root'))};
listGoMutants('m/a.go', root);
openGoLane({ tests: () => true, root, each: () => process.exit(130) });`;
		const { status, stderr } = spawnSync(process.execPath, ['-e', script], {
			encoding: 'utf8',
			env: { ...process.env, TMPDIR: own }
		});
		assert.equal(status, 130, stderr);
		assert.deepEqual(fs.readdirSync(own), []);
	})
);

test('a lane that cannot be cleared still says why it did not open', { skip }, () =>
	play(async ({ open, replan, folder }) => {
		replan(({ tests }) => (tests.TestFast.red = [1, 2, 3]));
		const [remove, warn, before] = [fs.rmSync, console.warn, process.env.TMPDIR];
		const own = path.join(folder, 'held');
		fs.mkdirSync(own);
		const said = [];
		process.env.TMPDIR = own;
		console.warn = (text) => said.push(text);
		// A child of a test may still write there while it is removed.
		fs.rmSync = (target, options) => {
			if (path.basename(target).startsWith('ergopti-go-mutation-'))
				throw Object.assign(new Error('not empty'), { code: 'ENOTEMPTY' });
			return remove(target, options);
		};
		try {
			await assert.rejects(open(), /^Error: red without any mutant/);
		} finally {
			[fs.rmSync, console.warn] = [remove, warn];
			if (before === undefined) delete process.env.TMPDIR;
			else process.env.TMPDIR = before;
		}
		assert.equal(said.length, 1);
		assert.match(said[0], /^The files of the Go lane stay in .*: not empty$/);
	})
);

test('a test may reserve the addresses the runtime of Go asks for', { skip }, () =>
	play(async ({ open, ran }) => {
		await open();
		for (const { limit } of ran()) assert.equal(limit, String(4 * 1024 * 1024));
	})
);

test('a test that reaches nothing is given no mutant woven in', { skip }, () =>
	play(async ({ open, mutants, replan }) => {
		replan(({ tests }) => delete tests.TestFast.sites);
		const lane = await open();
		assert.deepEqual(lane.tests.get(FAST).sites, new Set());
		const ms = { [FAST]: 3, [SLOW]: 2, [DEEP]: 1 };
		for (const [id, time] of Object.entries(ms)) lane.tests.get(id).ms = time;
		assert.deepEqual(lane.select([], mutants[0]), [SLOW]);
		assert.deepEqual(lane.select([], mutants[3]), [DEEP, SLOW], 'the quickest first');
		assert.deepEqual(lane.select([], mutants[2]), [DEEP, SLOW, FAST], 'a build is read by all');
		const own = { ...mutants[3], package: 'm/deep' };
		assert.deepEqual(lane.select([], own), [DEEP], 'a site is counted in its package');
		assert.deepEqual(lane.select([], { ...own, form: 'build' }), [DEEP]);
		assert.deepEqual(lane.loads(['a', 'b']), [true, true]);
	})
);

test('half a second of tests runs together, each package apart, then the rest', { skip }, () =>
	play(async ({ open }) => {
		const lane = await open();
		const chunks = (times, ids = Object.keys(times)) => {
			for (const [id, ms] of Object.entries(times)) lane.tests.get(id).ms = ms;
			return lane.chunks(ids).map((run) => [run.name, ...run.ids]);
		};
		assert.deepEqual(chunks({ [FAST]: 200, [SLOW]: 300 }), [['m', FAST, SLOW]]);
		assert.deepEqual(chunks({ [FAST]: 200, [SLOW]: 301 }), [
			['m', FAST],
			['m', SLOW]
		]);
		assert.deepEqual(chunks({ [FAST]: 900, [SLOW]: 901 }), [
			['m', FAST],
			['m', SLOW]
		]);
		assert.deepEqual(chunks({ [FAST]: 1, [DEEP]: 1, [SLOW]: 1 }), [
			['m', FAST, SLOW],
			['m/deep', DEEP]
		]);
		assert.deepEqual(chunks({}), []);
	})
);

test('a mutant is killed by a test that fails twice with it and passes without', { skip }, () =>
	play(async ({ open, mutants, ran, replan }) => {
		const lane = await open();
		const judged = async (red, tests = [FAST, SLOW]) => {
			ran();
			replan((plan) => (plan.tests.TestFast.red = red));
			const verdict = await lane.judgeMutant(0, mutants[0], tests);
			return [verdict, ran()];
		};
		for (const id of [FAST, SLOW, DEEP]) lane.tests.get(id).ms = 1;
		const [killed, runs] = await judged([1, 2]);
		assert.deepEqual(killed, { state: 'killed', tests: [FAST, SLOW] });
		const same = { binary: 'woven-0', tests: '-test.run=^(?:TestFast|TestSlow)$' };
		assert.deepEqual(
			runs.map(({ active, binary, args }) => ({ active, binary, tests: args[0] })),
			[
				{ active: '1', ...same },
				{ active: '1', ...same },
				{ active: undefined, ...same }
			]
		);
		assert.equal((await judged([1, 2]))[1].length, 2, 'the unchanged code is asked once');
		const [once, again] = await judged([1]);
		assert.deepEqual([once.state, again.length], ['survived', 2]);
		assert.deepEqual(once.tests, [FAST, SLOW]);
		const [alive, played] = await judged([], [FAST, DEEP]);
		assert.deepEqual(
			[alive.state, played.map(({ binary }) => binary)],
			['survived', ['woven-0', 'woven-1']]
		);
	})
);

test('tests red without any mutant too kill none', { skip }, () =>
	play(async ({ open, mutants, replan }) => {
		const lane = await open();
		replan((plan) => (plan.tests.TestFast.red = [1, 2, 3, 4, 5]));
		const [log, said] = [console.log, []];
		console.log = (text) => said.push(text);
		try {
			const { state } = await lane.judgeMutant(0, mutants[0], [FAST]);
			assert.equal(state, 'survived');
		} finally {
			console.log = log;
		}
		assert.deepEqual(said, [`  not believed, ${FAST}: fails without any mutant too`]);
	})
);

test('a test has ten times its usual time under a mutant, ten seconds at least', { skip }, () =>
	play(async ({ open, mutants, each }) => {
		const lane = await open();
		const asked = [];
		const answers = [];
		lane.launch = async (name, binary, ids, env, timeoutMs) => {
			asked.push(timeoutMs);
			return answers.shift() ?? { status: 0, output: '' };
		};
		const times = async (fast, slow) => {
			lane.tests.get(FAST).ms = fast;
			lane.tests.get(SLOW).ms = slow;
			asked.length = 0;
			await lane.judgeMutant(0, mutants[0], [FAST, SLOW]);
			return [...asked];
		};
		assert.deepEqual(await times(1, 2), [10000]);
		assert.deepEqual(await times(1100, 2000), [11000, 20000]);
		const over = { timedOut: true, status: null };
		answers.push({ status: 0, output: '' }, over);
		assert.equal((await lane.judgeMutant(0, mutants[0], [FAST, SLOW])).state, 'survived');
		answers.push({ status: 0, output: '' }, over, over);
		const late = await lane.judgeMutant(0, mutants[0], [FAST, SLOW]);
		assert.deepEqual(late, { state: 'timeout', tests: [SLOW] });
		asked.length = 0;
		await each([FAST], (id) => lane.measure(id, 0));
		assert.deepEqual(asked, [120000], 'and two minutes without one');
	})
);

test('a mutant that cannot be woven in is compiled in its place', { skip }, () =>
	play(async ({ open, mutants, asked, ran, at }) => {
		const lane = await open();
		asked();
		ran();
		assert.equal((await lane.judgeMutant(3, mutants[2], [DEEP])).state, 'survived');
		const [{ args, cwd, texts }, ...others] = asked();
		assert.deepEqual(others, []);
		assert.deepEqual(texts, [[at('m/a.go'), 'package m // one = 2\n']]);
		assert.deepEqual(args.slice(3), [
			`-overlay=${path.join(lane.base, 'own-3', 'overlay.json')}`,
			'-o',
			path.join(lane.base, 'built-3'),
			'm/deep'
		]);
		assert.equal(cwd, at('m'));
		assert.deepEqual(
			ran().map(({ binary, cwd: folder }) => [binary, folder]),
			[['built-3', at('m/deep')]]
		);
	})
);
