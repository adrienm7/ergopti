// tools/test/mutation/tools/maintainer-live/main.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks Entry Point
 * DESCRIPTION:
 * A wrong host or selection starts nothing; a run stops and releases every
 * session, also after a failure, removes its scratch and exits by the verdicts.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import loader from '../lib/load.cjs';

const { fakeProcess, load, until } = loader;
const AHK = 'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey64.exe';

/**
 * Loads the entry point over fakes.
 * @param {object} [o] argv, platform, env, checks, installed (AHK paths), others,
 *     ps (process listing), git(args), isMain.
 */
function world(o = {}) {
	const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'live-main-'));
	const state = { tmp, events: [], spawned: [], removed: [], sessions: [] };
	const fakeFs = {
		...fs,
		existsSync: (file) => (o.installed ?? [AHK]).includes(file),
		realpathSync: { native: (file) => `${file}` }
	};
	class LiveSession {
		constructor(ahk, scratch, name, overlay) {
			Object.assign(this, { ahk, scratch, name, overlay });
			state.sessions.push(this);
		}
		async stop() {
			state.events.push(`stop ${this.name}`);
		}
		release() {
			state.events.push(`release ${this.name}`);
		}
	}
	const proc = fakeProcess({
		argv: ['node', 'live', ...(o.argv ?? [])],
		platform: o.platform ?? 'win32',
		env: o.env ?? {}
	});
	const loaded = load('maintainer/windows-live-checks.cjs', {
		process: proc,
		isMain: o.isMain,
		stubs: {
			fs: fakeFs,
			os: { ...os, tmpdir: () => tmp },
			child_process: {
				spawnSync: (file, args, options) => {
					state.spawned.push({ file, args, options });
					if (file === 'git') return o.git(args);
					return { status: 0, stdout: o.ps ?? '' };
				}
			},
			'./windows-live-checks-session.cjs': {
				LiveSession,
				otherDriverPids: (scratch) => {
					state.asked = scratch;
					return o.others ?? [];
				},
				removeScratch: (folder) => {
					state.removed.push(folder);
					fs.rmSync(folder, { recursive: true, force: true });
				}
			},
			'./windows-live-checks-list.cjs': { CHECKS: o.checks ?? [check('a'), check('bb')] }
		}
	});
	state.run = () => loaded.main();
	state.process = proc;
	state.logs = loaded.logs;
	state.errors = loaded.errors;
	state.lines = () => loaded.logs.map((args) => args.join(' '));
	state.report = () =>
		JSON.parse(fs.readFileSync(path.join(tmp, 'ergopti-live-checks-report.json'), 'utf8'));
	state.dispose = () => fs.rmSync(tmp, { recursive: true, force: true });
	return state;
}
/** A check ending in `verdict`, which may open sessions first. */
function check(id, verdict = 'PASS', run) {
	return {
		id,
		title: `title of ${id}`,
		run: run ?? (async () => ({ state: verdict, detail: `detail of ${id}` }))
	};
}
const inWorld = (options, body) => async () => {
	const state = world(options);
	try {
		await body(state);
	} finally {
		state.dispose();
	}
};
const nothingStarted = (state) => {
	assert.deepEqual(state.spawned, []);
	assert.deepEqual(state.sessions, []);
	assert.deepEqual(fs.readdirSync(state.tmp), []);
};

test(
	'on another system nothing runs and the exit says so',
	inWorld({ platform: 'linux' }, async (state) => {
		assert.equal(await state.run(), 2);
		assert.deepEqual(state.lines(), ['Windows live checks: not executed, this is not Windows.']);
		nothingStarted(state);
	})
);

test(
	'--list prints each check and starts nothing',
	inWorld({ argv: ['--list'] }, async (state) => {
		assert.equal(await state.run(), 0);
		assert.deepEqual(state.lines(), ['a  title of a', 'bb  title of bb']);
		nothingStarted(state);
	})
);

test(
	'without AutoHotkey v2 nothing runs',
	inWorld({ installed: [] }, async (state) => {
		assert.equal(await state.run(), 2);
		assert.deepEqual(state.lines(), [
			'Windows live checks: not executed, AutoHotkey v2 is not installed.'
		]);
		nothingStarted(state);
	})
);

test(
	'an unknown check is refused before anything is started',
	inWorld({ argv: ['--only', 'zz'] }, async (state) => {
		assert.equal(await state.run(), 2);
		assert.deepEqual(state.errors, [['No check matches --only.']]);
		nothingStarted(state);
	})
);

const opening = (id, verdict) =>
	check(id, verdict, async (context) => {
		context.newSession('one');
		context.newSession('two');
		return { state: verdict, detail: `detail of ${id}` };
	});

test('every installed place and the environment variable name the interpreter', async () => {
	const places = [
		AHK,
		'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey.exe',
		'C:\\Program Files (x86)\\AutoHotkey\\v2\\AutoHotkey.exe'
	];
	for (const [installed, env, expected] of [
		[[places[0], places[1]], {}, places[0]],
		[[places[1]], {}, places[1]],
		[[places[2]], {}, places[2]],
		[[], { ERGOPTI_AHK_EXE: 'X:\\ahk.exe' }, 'X:\\ahk.exe']
	]) {
		const state = world({ installed, env, checks: [opening('s', 'PASS')] });
		assert.equal(await state.run(), 0);
		assert.equal(state.sessions[0].ahk, expected);
		state.dispose();
	}
});

test(
	'each check opens its own sessions, stopped and released before the next',
	inWorld({ checks: [opening('a', 'PASS'), opening('b', 'PASS')] }, async (state) => {
		assert.equal(await state.run(), 0);
		assert.deepEqual(
			state.events,
			['a', 'b'].flatMap((id) =>
				['one', 'two'].flatMap((n) => [`stop ${id}-${n}`, `release ${id}-${n}`])
			)
		);
		const [first] = state.sessions;
		assert.deepEqual(first.overlay, {});
		assert.equal(path.dirname(first.scratch), state.tmp);
		assert.match(path.basename(first.scratch), /^ergopti-live-/);
		assert.deepEqual(state.removed, [first.scratch]);
		assert.equal(fs.existsSync(first.scratch), false);
	})
);

test(
	'sessions are stopped and the scratch removed when reporting itself fails',
	inWorld(
		{ checks: [check('a', 'PASS', async (c) => (c.newSession('x'), undefined))] },
		async (state) => {
			await assert.rejects(state.run(), /state/);
			assert.deepEqual(state.events, ['stop a-x', 'release a-x']);
			assert.equal(state.removed.length, 1);
		}
	)
);

test(
	'the context says which other drivers share the desktop',
	inWorld(
		{
			others: [4, 5],
			checks: [
				check('c', 'PASS', async (context) => ({
					state: 'PASS',
					detail: `${context.otherDriverPids()} | ${context.otherDriverReason()} | ${context.ahk} | ${context.scratch}`
				}))
			]
		},
		async (state) => {
			await state.run();
			const [result] = state.report().results;
			assert.equal(
				result.detail,
				`4,5 | another driver runs on this desktop (pid 4, 5) and a session beside it stays paused; close it to run this check | ${AHK} | ${state.asked}`
			);
		}
	)
);

test(
	'a quiet desktop gives no reason to skip',
	inWorld(
		{
			checks: [
				check('c', 'PASS', async (context) => ({
					state: 'PASS',
					detail: String(context.otherDriverReason())
				}))
			]
		},
		async (state) => {
			await state.run();
			assert.equal(state.report().results[0].detail, 'null');
		}
	)
);

const PS = '11\t"C:\\ahk.exe" "D:\\dir\\my_script.AHK" x\r\n12\tpowershell -c 1\r\n13\r\n';

test(
	'the report names the other scripts, the verdicts, their times and the table',
	inWorld(
		{
			ps: PS,
			checks: [
				check('long-name', 'PASS'),
				check('x', 'FAIL', async () => {
					await new Promise((resolve) => setTimeout(resolve, 120));
					throw new Error('boom\nstack');
				}),
				check('y', 'PASS', async () => {
					throw 'plain';
				})
			]
		},
		async (state) => {
			assert.equal(await state.run(), 1);
			const [listing] = state.spawned;
			assert.equal(listing.file, 'powershell.exe');
			assert.deepEqual(listing.args.slice(0, 2), ['-NoProfile', '-Command']);
			assert.match(
				listing.args[2],
				/^Get-CimInstance Win32_Process -Filter "Name like 'AutoHotkey%'" \| ForEach-Object \{ "\$\(\$_\.ProcessId\)`t\$\(\$_\.CommandLine\)" \}$/
			);
			assert.deepEqual(listing.options, { encoding: 'utf8', windowsHide: true });
			const others = ['11 my_script.AHK', '12 powershell -c 1', '13 undefined'];
			assert.deepEqual(state.lines(), [
				'Other AutoHotkey processes during this run (3):',
				...others.map((line) => `  ${line}`),
				'PASS         long-name  detail of long-name',
				'FAIL         x  boom',
				'FAIL         y  plain',
				`\n${[
					'PASS         long-name  detail of long-name',
					'FAIL         x          boom',
					'FAIL         y          plain'
				].join('\n')}`
			]);
			const report = state.report();
			assert.deepEqual(report.others, others);
			assert.deepEqual(
				report.results.map(({ seconds, ...rest }) => rest),
				[
					{ id: 'long-name', state: 'PASS', detail: 'detail of long-name' },
					{ id: 'x', state: 'FAIL', detail: 'boom' },
					{ id: 'y', state: 'FAIL', detail: 'plain' }
				]
			);
			assert.match(report.results[1].seconds, /^0\.[1-9]$/);
			const text = fs.readFileSync(path.join(state.tmp, 'ergopti-live-checks-report.json'), 'utf8');
			assert.equal(text, JSON.stringify(report, null, 2));
		}
	)
);

for (const [argv, verdicts, code] of [
	[[], ['PASS', 'NOT EXECUTED'], 0],
	[[], ['FAIL', 'PASS'], 1],
	[['--strict'], ['PASS', 'NOT EXECUTED'], 1],
	[['--strict'], ['PASS', 'PASS'], 0]
])
	test(`exit ${code} for ${verdicts.join(' and ')} with "${argv.join()}"`, async () => {
		const state = world({ argv, checks: verdicts.map((v, i) => check(`c${i}`, v)) });
		assert.equal(await state.run(), code);
		state.dispose();
	});

test(
	'--only runs the named checks alone',
	inWorld({ argv: ['--only', 'bb,zz'] }, async (state) => {
		assert.equal(await state.run(), 0);
		assert.deepEqual(
			state.report().results.map((r) => r.id),
			['bb']
		);
	})
);

test(
	'--keep leaves the scratch folder and says where',
	inWorld({ argv: ['--keep'], checks: [opening('a', 'PASS')] }, async (state) => {
		await state.run();
		const [{ scratch }] = state.sessions;
		assert.deepEqual(state.removed, []);
		assert.ok(fs.existsSync(scratch));
		assert.ok(state.lines().includes(`Scratch kept at ${scratch}`));
	})
);

const prefix = `${repoPaths.rel('ergoptia.windows')}/`;
const isAdded = (name) => name.endsWith('added.ahk');
/** A git answering two commits, the older first as asked. */
function fakeGit(changed) {
	return (args) => {
		if (args[0] === 'log') return { status: 0, stdout: 'old1\nnew2\n' };
		if (args[0] === 'diff-tree') {
			const rows = (changed[args.at(-1)] ?? []).map(
				(name) => name && `${isAdded(name) ? 'A' : 'M'}\t${name}`
			);
			return { status: 0, stdout: rows.join('\r\n') };
		}
		const [commit, name] = args[1].split(':');
		return isAdded(name)
			? { status: 128, stdout: '', stderr: 'fatal: no such path' }
			: { status: 0, stdout: `${commit} ${name}` };
	};
}

test(
	'--without-fix-of boots the sources as they were before the named commits',
	inWorld(
		{
			argv: ['--without-fix-of', 'new2,old1'],
			checks: [opening('a', 'PASS')],
			git: fakeGit({
				old1: [`${prefix}a.ahk`, `${prefix}tests/t.ahk`, 'README.md', ''],
				new2: [`${prefix}a.ahk`, `${prefix}sub/added.ahk`]
			})
		},
		async (state) => {
			await state.run();
			assert.deepEqual(state.sessions[0].overlay, {
				'a.ahk': `old1^ ${prefix}a.ahk`,
				'sub/added.ahk': null
			});
			const calls = state.spawned.filter((c) => c.file === 'git');
			assert.deepEqual(calls[0].args, [
				'log',
				'--no-walk',
				'--reverse',
				'--format=%H',
				'new2',
				'old1'
			]);
			assert.deepEqual(calls[1].args, [
				'diff-tree',
				'--no-commit-id',
				'--name-status',
				'-r',
				'old1'
			]);
			assert.deepEqual(calls[2].args, ['show', `old1^:${prefix}a.ahk`]);
			assert.deepEqual(calls[0].options, {
				cwd: repoPaths.REPO_ROOT,
				encoding: 'utf8',
				maxBuffer: 1 << 28
			});
		}
	)
);

test(
	'commits that changed no driver source are refused before anything starts',
	inWorld(
		{ argv: ['--without-fix-of', 'old1'], git: fakeGit({ old1: ['README.md'] }) },
		async (state) => {
			await assert.rejects(state.run(), { message: 'old1 changed no driver source' });
			assert.deepEqual(state.sessions, []);
			assert.deepEqual(fs.readdirSync(state.tmp), []);
		}
	)
);

const failures = {
	'a commit Git does not know': ['log', { status: 128, stdout: '', stderr: 'fatal: bad revision' }],
	'a commit whose files cannot be listed': [
		'diff-tree',
		{ status: 128, stdout: '', stderr: 'fatal: bad object' }
	],
	'a list of files cut at its limit': [
		'diff-tree',
		{ status: 0, stdout: `M\t${prefix}a.ahk`, error: new Error('spawnSync git ENOBUFS') }
	],
	'an earlier source this clone does not hold': [
		'show',
		{ status: 128, stdout: '', stderr: 'fatal: invalid object name' }
	]
};
for (const [what, [command, answer]] of Object.entries(failures))
	test(`${what} is refused before anything starts, never read as « nothing to put back »`, async () => {
		const answers = fakeGit({ old1: [`${prefix}a.ahk`], new2: [`${prefix}b.ahk`] });
		// Only the second commit fails: the sources of the first are already read.
		const fails = (args) =>
			args[0] === command && (command === 'log' || args.join().includes('new2'));
		const state = world({
			argv: ['--without-fix-of', 'old1,new2'],
			checks: [opening('a', 'PASS')],
			git: (args) => (fails(args) ? answer : answers(args))
		});
		try {
			const why = answer.error?.message ?? answer.stderr;
			await assert.rejects(state.run(), (error) => {
				assert.ok(error.message.startsWith(`git ${command} `), error.message);
				return error.message.includes(why);
			});
			assert.deepEqual(state.sessions, []);
		} finally {
			state.dispose();
		}
	});

test('run as a script it sets the exit code, a failure to run being 2', async () => {
	const good = world({ isMain: true, argv: ['--list'] });
	await until(() => good.process.exitCode !== undefined);
	assert.equal(good.process.exitCode, 0);
	good.dispose();
	const bad = world({ isMain: true, argv: ['--without-fix-of', 'x'], git: () => null });
	await until(() => bad.process.exitCode !== undefined);
	assert.equal(bad.process.exitCode, 2);
	assert.equal(bad.errors.length, 1);
	bad.dispose();
});

test('loaded as a module it runs nothing', async () => {
	const idle = world({ argv: ['--list'] });
	await new Promise((resolve) => setTimeout(resolve, 5));
	assert.equal(idle.process.exitCode, undefined);
	assert.deepEqual(idle.lines(), []);
	idle.dispose();
});
