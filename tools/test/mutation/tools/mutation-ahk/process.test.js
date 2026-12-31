// tools/test/mutation/tools/mutation-ahk/process.test.js

/**
 * ==============================================================================
 * MODULE: One Run Of An AutoHotkey Script
 * DESCRIPTION:
 * What a script is given, when it is ended before its time, what is read of it, and
 * that nothing it leaves behind can answer for the next one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { runScript, runTests } from '../../../../mutation/ahk-process.cjs';
import { skip, withClock, withWine } from './lib/fake-wine.js';

const never = () => null;

test('a script gets its folder, its options and its variables', { skip }, () =>
	withWine(
		`console.log(JSON.stringify([ahk, option, runner, args, process.cwd(), process.env.EXTRA]));
		console.error('and this');`,
		async (session, folder) => {
			const runner = path.join(folder, 'run.ahk');
			const open = fs.readdirSync('/proc/self/fd').length;
			const { end, output } = await runScript(session, session.desktops[0], runner, {
				dir: session.root,
				args: ['--one', '--two'],
				env: { EXTRA: 'told' },
				stop: never
			});
			const [first, second] = output.split('\n');
			assert.deepEqual(JSON.parse(first), [
				'the-ahk.exe',
				'/ErrorStdOut',
				'run.ahk',
				['--one', '--two'],
				folder,
				'told'
			]);
			assert.deepEqual([second, end], ['and this', 'exit']);
			assert.deepEqual(session.stopped, [], 'nothing was left behind');
			assert.equal(fs.readdirSync('/proc/self/fd').length, open, 'every file is closed');
		}
	)
);

test('a script is ended as soon as it is told to stop', { skip }, () =>
	withWine(`fs.writeFileSync('pid', String(process.pid)); wait();`, (session, folder) =>
		withClock(async (clock) => {
			let asked = 0;
			const { end, ms } = await runScript(
				session,
				session.desktops[0],
				path.join(folder, 'a.ahk'),
				{
					dir: session.root,
					env: {},
					stop: () => {
						if (!fs.existsSync(path.join(folder, 'pid'))) return null;
						asked += 1;
						clock.ms += 500;
						return asked === 2 ? 'enough' : null;
					}
				}
			);
			assert.deepEqual([end, asked, ms], ['enough', 2, 1000]);
			const pid = fs.readFileSync(path.join(folder, 'pid'), 'utf8');
			assert.ok(!fs.existsSync(`/proc/${pid}`), 'it no longer runs');
		})
	)
);

test('a script is looked at every forty milliseconds', { skip }, (t) => {
	t.mock.timers.enable({ apis: ['setInterval'] });
	return withWine('wait();', async (session, folder) => {
		let asked = 0;
		const running = runScript(session, session.desktops[0], path.join(folder, 'a.ahk'), {
			dir: session.root,
			env: {},
			stop: () => ((asked += 1) === 2 ? 'enough' : null)
		});
		t.mock.timers.tick(39);
		assert.equal(asked, 0);
		t.mock.timers.tick(1);
		assert.equal(asked, 1);
		t.mock.timers.tick(40);
		assert.equal((await running).end, 'enough');
	});
});

test('a host without Wine says so', { skip }, () =>
	withWine('', async (session, folder) => {
		fs.rmSync(path.join(folder, 'bin', 'wine'));
		await assert.rejects(
			runScript(session, session.desktops[0], path.join(folder, 'a.ahk'), {
				dir: session.root,
				env: {},
				stop: never
			}),
			{ code: 'ENOENT' }
		);
	})
);

/** Shows a program as Linux does while it starts, for its first looks at each file. */
function starting(t, pid, left) {
	const read = fs.readFileSync;
	t.mock.method(fs, 'readFileSync', (file, ...rest) => {
		const name = Object.keys(left).find((one) => file === `/proc/${pid}/${one}`);
		return name && left[name]-- > 0 ? '' : read(file, ...rest);
	});
}

/**
 * Whether the desktop is stopped after a run beside which a program of that name lives.
 * @param {string} name
 * @param {string} [prefix] The desktop of the program, that of the run by default.
 * @param {(pid: number) => void} [look] Told of the program before the run.
 */
const stops = (name, prefix, look = () => {}) =>
	withWine('', async (session, folder) => {
		const program = path.join(folder, name);
		// A shell, and not `sleep`: where one program is every command, it obeys its name.
		fs.copyFileSync('/bin/sh', program);
		fs.chmodSync(program, 0o755);
		const [desktop] = session.desktops;
		const env = { WINEPREFIX: prefix ?? desktop.env.WINEPREFIX, LAST: '1' };
		const left = spawn(program, ['-c', 'read line'], {
			env,
			stdio: ['pipe', 'ignore', 'ignore']
		});
		try {
			await new Promise((resolve) => left.once('spawn', resolve));
			look(left.pid);
			const options = { dir: session.root, env: {}, stop: never };
			await runScript(session, desktop, path.join(folder, 'a.ahk'), options);
			assert.ok(session.stopped.every((one) => one === desktop));
			return session.stopped.length > 0;
		} finally {
			left.kill('SIGKILL');
		}
	});

test('a program that outlives its run ends with the whole desktop', { skip }, async () => {
	assert.equal(await stops('notepad.exe'), true);
	assert.equal(await stops('services.exe'), false, 'Wine runs this one itself');
	assert.equal(await stops('my-start.exe'), true, 'its name only ends like one of Wine');
	assert.equal(await stops('notepad.exe', '/another/prefix-10'), false, 'of another desktop');
});

test("a program that is still starting is not taken for nobody's", { skip }, async (t) => {
	const looks = { environ: 3, cmdline: 3 };
	assert.equal(await stops('notepad.exe', undefined, (pid) => starting(t, pid, looks)), true);
	// It received its memory after its environment was looked at, before its command line was.
	const between = { environ: 1, cmdline: 0 };
	assert.equal(await stops('notepad.exe', undefined, (pid) => starting(t, pid, between)), true);
});

const PLAN = `fs.writeFileSync(given('--dump-plan'),
	'group\\tunit/a.ahk\\tone\\ngroup\\tunit/a.ahk\\ttwo\\n');
const results = unix(process.env.ERGOPTI_AHK_RESULTS_FILE);
`;
const FILES = ['unit/a.ahk', 'unit/b.ahk'];

/** Runs a runner that plays some lines after writing its plan of two tests. */
const tested = (play, options = {}, look = () => {}) =>
	withWine(PLAN + play, async (session, folder) => {
		const {
			tests,
			output: _output,
			ms: _ms,
			...result
		} = await runTests(session, session.desktops[0], path.join(folder, 'run.ahk'), {
			files: FILES,
			limitMs: 60000,
			...options
		});
		look(folder);
		assert.deepEqual(fs.readdirSync(session.root), [], 'the run leaves no file');
		return { ...result, tests: tests.map(({ test: name, status }) => `${name} ${status}`) };
	});

const DONE = { end: 'exit', fatal: false, unreadable: false };

test('a runner is told its files, its tests and where to write', { skip }, async () => {
	const seen = {};
	const look = (folder) =>
		Object.assign(seen, JSON.parse(fs.readFileSync(`${folder}/seen`, 'utf8')));
	const play = `const list = args.some((arg) => arg.startsWith('--list=')) && text(given('--list'));
		fs.writeFileSync(results, 'ok 1 - one\\nok 2 - two\\n');
		fs.writeFileSync('seen', JSON.stringify({
			files: text(given('--files')), list, kept: process.env.KEPT,
			inside: path.dirname(path.dirname(results)) === path.join(process.cwd(), 'session')
		}));`;
	assert.deepEqual(await tested(play, { names: ['one', 'two'], env: { KEPT: 'yes' } }, look), {
		...DONE,
		tests: ['one pass', 'two pass']
	});
	assert.deepEqual(seen, {
		files: 'unit/a.ahk\nunit/b.ahk\n',
		list: 'one\ntwo\n',
		kept: 'yes',
		inside: true
	});
	await tested(play, {}, look);
	assert.equal(seen.list, false, 'every test of the files without a list');
});

const RED = `fs.writeFileSync(results, 'not ok 1 - one\\n');`;

test(
	'a run ends at the first watched test that fails, and goes on after another',
	{ skip },
	async () => {
		assert.deepEqual(await tested(`${RED} wait();`, { watched: new Set(['one']) }), {
			...DONE,
			end: 'failure',
			tests: ['one fail', 'two unfinished']
		});
		const later = `${RED} setTimeout(() => fs.appendFileSync(results, 'ok 2 - two\\n'), 300);`;
		const whole = { ...DONE, tests: ['one fail', 'two pass'] };
		assert.deepEqual(await tested(later, { watched: new Set(['two']) }), whole);
		assert.deepEqual(await tested(later), whole, 'none is watched while the coverage is measured');
	}
);

test('a run that outlives its limit is ended', { skip }, async () => {
	await withClock(async (clock) => {
		const options = {
			get limitMs() {
				// The clock moves once the limit is set.
				setTimeout(() => (clock.ms += 11), 300);
				return 10;
			}
		};
		assert.equal((await tested('wait();', options)).end, 'limit');
		const short = 'setTimeout(() => {}, 300);';
		assert.equal((await tested(short, { limitMs: 0 })).end, 'exit', 'its last moment is its own');
	});
});

test('a plan is read once it is whole', { skip }, async () => {
	// The runner writes its plan in one go, but a look can fall in the middle of a line.
	const slowly = `const plan = given('--dump-plan');
		const whole = text(plan);
		const cut = whole.indexOf('group', 1) + 3;
		fs.writeFileSync(plan, whole.slice(0, cut));
		setTimeout(() => {
			fs.appendFileSync(plan, whole.slice(cut));
			fs.writeFileSync(results, 'ok 1 - one\\nnot ok 2 - two\\n');
			wait();
		}, 300);`;
	assert.deepEqual(await tested(slowly, { watched: new Set(['two']) }), {
		...DONE,
		end: 'failure',
		tests: ['one pass', 'two fail']
	});
	// Ended while it wrote its plan, a run has no test to name.
	const cut = `fs.writeFileSync(given('--dump-plan'), 'group\\tunit/a.ahk\\tone\\ngro'); wait();`;
	assert.deepEqual(await tested(cut, { limitMs: 300 }), { ...DONE, end: 'limit', tests: [] });
});

test('a script that raises as it loads, or cannot be read, says so', { skip }, async () => {
	const none = ['one unfinished', 'two unfinished'];
	const fatal = `fs.writeFileSync(results, 'not ok 0 - FATAL no such file\\n');`;
	assert.deepEqual(await tested(fatal, { watched: new Set(['one']) }), {
		...DONE,
		fatal: true,
		tests: none
	});
	const refused = `console.log('Z:\\\\a.ahk (3) : ==> Missing operand.');`;
	assert.deepEqual(await tested(refused), { ...DONE, unreadable: true, tests: none });
	const warned = `fs.writeFileSync(results, 'ok 1 - one\\n'); ${refused}`;
	assert.equal((await tested(warned)).unreadable, false, 'a child script said it');
	assert.equal((await tested('')).unreadable, false);
});
