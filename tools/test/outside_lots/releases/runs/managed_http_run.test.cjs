// tools/test/outside_lots/releases/runs/managed_http_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Managed HTTP Run Test
 * DESCRIPTION:
 * Every download of an update on Linux goes through this client. Its native run
 * proves it behind real proxies, with two curl; this goes through the whole run:
 * what is asked, with what, what is kept, and that a source, a tool, a version or
 * a build that is not the expected one stops it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const {
	ROOT,
	atTheEnd,
	changingOnce,
	linked,
	linux,
	moving,
	pipe,
	program,
	repo,
	sha256
} = require('../../support/native_run_world.cjs');
const {
	FACTS,
	FIRST_LINE,
	HEAD,
	PROVED,
	PUBLIC,
	RUNNER,
	SUBREAPER,
	answered,
	curl,
	digestOf,
	qualify,
	refuses,
	stepOf
} = require('../../support/managed_http_world.cjs');
const { elsewhere } = require('../../support/updater_run_cases.cjs');

const OWNER = repo('{tools.build}/stage-linux-network-runtime.py');

const BASH_HELPER = repo('{tools.lib}/host/git_bash.py');

const WORKER = repo('{tools.test}/run-linux-managed-http-phase.py');

const OWNED = [OWNER, BASH_HELPER, WORKER, repo('{tools}/__init__.py')];

const SAID = [
	FIRST_LINE,
	'[OK] Linux managed HTTP public transport: 31 actual native controls passed; 0 skipped.',
	`Linux managed HTTP source: ${HEAD}; inventory ${'2'.repeat(64)}; native ${'3'.repeat(64)}.`
];

/** The names of the sources a run copied, and where Lua finds them. */
function driverOf(at) {
	const snapshot = at('snapshot');
	const driver = path.join(snapshot, 'dependencies', repo('{ergoptia.linux}'));
	const core = path.join(driver, 'tests/hardware/core');
	return { snapshot, driver, core };
}

/** Each program is asked its part, on the copied sources. */
function asksEachProgram({ at, started, legacy }) {
	const { snapshot, driver, core } = driverOf(at);
	assert.deepEqual(started.map(stepOf), [
		...['modern', 'legacy', 'snapshot', 'flags', 'compile', 'output18', 'public30']
	]);
	assert.deepEqual(
		started.map(({ command, args }) => [command, args]),
		[
			[at('bin/curl'), ['--version']],
			[legacy, ['--version']],
			[
				'python3',
				[
					...['-B', path.join(ROOT, repo('{tools.test}/prepare-linux-managed-http-snapshot.py'))],
					...['--repository', ROOT, '--output', snapshot, '--expected-head', HEAD]
				]
			],
			['pkg-config', ['--cflags', '--libs', 'gio-2.0', 'gmodule-2.0']],
			[
				'cc',
				[
					...['-fPIC', '-shared', '-Wall', '-Wextra', '-Werror'],
					...[path.join(core, 'managed_http_gio_error.c'), '-o'],
					at('modules/libergopti-native-error.so'),
					...['-pthread', '-I/usr/include/gio', '-lgio-2.0']
				]
			],
			[
				'python3',
				[
					...['-B', path.join(core, 'run_native_subreaper.py'), 'luajit'],
					path.join(driver, 'tests/hardware/run_http_output_target_native_entry.lua'),
					driver
				]
			],
			[
				'python3',
				[
					...['-B', path.join(core, 'run_managed_http_native.py')],
					...['--composition', snapshot],
					...['--repository', path.join(snapshot, 'dependencies')],
					...['--dependency-inventory', path.join(snapshot, 'DEPENDENCY-FILES.json')],
					...['--expected-manifest', FACTS.expected_manifest],
					...['--expected-inventory-sha256', FACTS.expected_inventory_sha256],
					...['--expected-native-sha256', FACTS.expected_native_sha256],
					...['--expected-dependency-commit', HEAD],
					...['--expected-dependency-phase', 'working-tree-snapshot'],
					...['--control', path.join(core, 'run_managed_http_native.lua')],
					...['--error-module', at('modules')],
					...['--legacy-curl-path', legacy, '-f', '-v']
				]
			]
		]
	);
}

/** What the environment of each program holds, by its place in the run. */
function environmentOf(at, step, index) {
	const { driver } = driverOf(at);
	const base = {
		PATH: `${at('bin')}:/usr/bin`,
		KEPT: 'yes',
		LC_ALL: 'C.UTF-8',
		PYTHONDONTWRITEBYTECODE: '1',
		HTTPS_PROXY: 'private',
		http_proxy: 'private',
		LUA_PATH: undefined
	};
	const common = path.join(driver, '../common');
	const lua = `${driver}/?.lua;${driver}/?/init.lua;${common}/?.lua;${common}/?/init.lua`;
	const wanted = { ...base, ...(index > 2 && { LUA_PATH: lua }) };
	if (step !== 'output18') return wanted;
	return { ...wanted, HTTPS_PROXY: undefined, http_proxy: undefined, NO_PROXY: '*', no_proxy: '*' };
}

/** Each program has its owner, its time, its sinks and its environment. */
function ownsEachProgram({ at, started }) {
	const budgets = { snapshot: 150, output18: 60, public30: 900 };
	const fixtures = { output18: SUBREAPER, public30: PUBLIC };
	started.forEach((phase, index) => {
		const step = stepOf(phase);
		const label = String(index + 1).padStart(2, '0');
		assert.equal(phase.by, 'python3');
		assert.deepEqual(phase.owner.slice(0, 11), [
			...['-B', at('build-owner', WORKER), '--owner', at('build-owner', OWNER)],
			...['--owner-sha256', digestOf(path.join(ROOT, OWNER)), '--kind', phase.kind],
			...['--receipt', at(`${label}.owner`), '--budget']
		]);
		const fixture = fixtures[step];
		assert.deepEqual(
			phase.owner.slice(12),
			fixture ? ['--fixture-sha256', sha256(Buffer.from(fixture))] : []
		);
		const allowed = budgets[step] ?? 30;
		assert.ok(phase.budget <= allowed && phase.budget > allowed - 5, `${step} ${phase.budget}`);
		assert.deepEqual([phase.cwd, phase.stdio[0]], [at(), 'ignore']);
		assert.deepEqual(phase.modes, [0o700, 0o600, 0o600]);
		assert.deepEqual([at(`${label}.stdout`), at(`${label}.stderr`)].map(fs.existsSync), [
			true,
			true
		]);
		for (const [name, value] of Object.entries(environmentOf(at, step, index)))
			assert.equal(phase.env[name], value, `${step} ${name}`);
		assert.equal('LD_LIBRARY_PATH' in phase.env, false);
		assert.equal('PKG_CONFIG_SYSROOT_DIR' in phase.env, false);
		assert.equal('NO_PROXY' in phase.env, step === 'output18');
	});
}

linux('each program is lent its own time, to the millisecond', () =>
	atTheEnd(async () => {
		const lent = {};
		const { status } = await qualify({}, ({ started }) => {
			for (const phase of started) lent[stepOf(phase)] = phase.budget;
		});
		assert.equal(status, 0);
		const { snapshot, output18, public30, ...others } = lent;
		assert.deepEqual([snapshot, output18, public30], [150, 60, 900]);
		assert.deepEqual([...new Set(Object.values(others))], [30]);
	})
);

/** The proofs and the copies are kept for us alone. */
function keepsItsProofs({ at, modern }) {
	assert.equal(digestOf(at('bin/curl')), digestOf(modern));
	for (const name of ['', 'bin', 'modules', 'bin/curl', 'build-owner/tools/test'])
		assert.equal(fs.statSync(at(name)).mode & 0o777, 0o700, name);
	for (const name of ['QUALIFICATION.json', ...OWNED.map((file) => `build-owner/${file}`)])
		assert.equal(fs.statSync(at(name)).mode & 0o777, 0o600, name);
	const of = (file) => digestOf(path.join(ROOT, file));
	const kept = {
		status: 'passed',
		output_native: 18,
		public_native: 31,
		skipped: 0,
		owner_kernel_sha256: of(OWNER),
		phase_worker_sha256: of(WORKER),
		bash_helper_sha256: of(BASH_HELPER),
		dependency_commit: HEAD,
		inventory_sha256: FACTS.expected_inventory_sha256,
		manifest_sha256: FACTS.expected_manifest,
		native_sha256: FACTS.expected_native_sha256
	};
	assert.equal(
		fs.readFileSync(at('QUALIFICATION.json'), 'utf8'),
		`${JSON.stringify(kept, null, 2)}\n`
	);
}

linux('a green run proves the client with both curl, and keeps its proofs', async () => {
	const outcome = await qualify({}, (inside) => {
		for (const holds of [asksEachProgram, ownsEachProgram, keepsItsProofs]) holds(inside);
	});
	assert.deepEqual(outcome, { status: 0, said: SAID, failed: [] });
});

linux('the old curl has its libraries, the compiler its root, Lua its modules', async () => {
	const given = {
		environment: {
			LD_LIBRARY_PATH: '/before',
			PATH: '',
			ERGOPTI_NATIVE_LUA_CPATH: '/modules/?.so',
			ERGOPTI_MANAGED_NATIVE_GIO_SYSROOT: ROOT
		},
		prepare: ({ environment, libraries }) =>
			(environment.ERGOPTI_MANAGED_NATIVE_LEGACY_LIBRARY_PATH = libraries)
	};
	const { status } = await qualify(given, ({ at, started, libraries }) => {
		const all = (name) => started.map(({ env }) => env[name]);
		const before = '/before';
		assert.deepEqual(all('LD_LIBRARY_PATH'), [
			...[before, `${libraries}:${before}`, before, before, before, before, before]
		]);
		assert.deepEqual(all('PKG_CONFIG_SYSROOT_DIR'), [
			...[undefined, undefined, undefined, ROOT, ROOT, undefined, undefined]
		]);
		assert.deepEqual(all('LUA_CPATH'), Array(7).fill('/modules/?.so'));
		assert.deepEqual(all('PATH'), Array(7).fill(`${at('bin')}:/usr/bin:/bin`));
		assert.deepEqual(started.at(-1).args.slice(-2), ['--legacy-curl-library-path', libraries]);
	});
	assert.equal(status, 0);
	const alone = await qualify({ ...given, environment: {} }, ({ started, libraries }) =>
		assert.equal(started[1].env.LD_LIBRARY_PATH, libraries)
	);
	assert.equal(alone.status, 0);
	const odd = (value) => ({
		environment: { ERGOPTI_MANAGED_NATIVE_LEGACY_LIBRARY_PATH: value },
		act: ({ started }) => assert.equal(started.length, 1)
	});
	for (const value of ['relative', '/tmp:/tmp', '/tmp\n', '/tmp\r', '/tmp\0', RUNNER])
		await refuses('prerequisites', odd(value));
	const root = (value) => ({
		environment: { ERGOPTI_MANAGED_NATIVE_GIO_SYSROOT: value },
		act: ({ started }) => assert.equal(started.length, 3)
	});
	for (const value of ['tools', '/tmp\n', '/tmp\r', '/tmp\0', RUNNER, 7])
		await refuses('gio-native-build', root(value));
	assert.equal((await qualify(root(''), () => {})).status, 0);
});

linux('both curl are the given programs, of the versions they stand for', async () => {
	const act = ({ started }) => assert.equal(started.length, 0);
	const name = (which, field) => `ERGOPTI_MANAGED_NATIVE_${which.toUpperCase()}_${field}`;
	for (const which of ['modern', 'legacy']) {
		const other = (spoil) => ({
			act,
			prepare(inside) {
				const file = inside[which];
				spoil(file, inside);
				if (fs.existsSync(file) && fs.lstatSync(file).isFile())
					inside.environment[name(which, 'SHA256')] = digestOf(file);
			}
		});
		for (const spoil of [
			(file) => fs.writeFileSync(file, 'text'),
			(file) => fs.chmodSync(file, 0o644),
			(file) => fs.rmSync(file),
			(file) => {
				fs.renameSync(file, `${file}-real`);
				fs.symlinkSync(`${file}-real`, file);
			},
			(file, { environment }) => {
				fs.renameSync(file, `${file}-real`);
				environment[name(which, 'CURL')] = `${file}-real`;
			}
		])
			await refuses('prerequisites', other(spoil));
		for (const [field, value] of [
			['CURL', undefined],
			['CURL', 'curl'],
			['SHA256', undefined],
			['SHA256', '0'.repeat(64)],
			['SHA256', '0'.repeat(65)]
		])
			await refuses('prerequisites', { act, environment: { [name(which, field)]: value } });
		for (const odd of ['\n', '\r'])
			await refuses('prerequisites', {
				act,
				prepare({ temporary, environment }) {
					const folder = path.join(temporary, `odd${odd}`);
					environment[name(which, 'CURL')] = program(folder, 'curl', which);
				}
			});
	}
	for (const head of [undefined, `${HEAD}0`, `x${HEAD}`])
		await refuses('prerequisites', {
			act,
			environment: { ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: head }
		});
	const versions = (step, stdout) => answered(step, { stdout });
	for (const [step, good] of [
		['modern', [['8.7.0'], ['8.10.1'], ['9.0.0']]],
		['legacy', [['7.76.0'], ['7.88.1'], ['8.6.9']]]
	])
		for (const [version] of good)
			assert.equal((await qualify(versions(step, curl(version)))).status, 0, version);
	for (const [step, stdout] of [
		['modern', curl('8.6.9', '8.7.0')],
		['modern', curl('8.7.0', '8.6.9')],
		['modern', curl('7.88.1')],
		['legacy', curl('7.75.0', '7.76.0')],
		['legacy', curl('7.76.0', '7.75.0')],
		['legacy', curl('6.99.0')],
		['legacy', curl('8.7.0', '8.6.0')],
		['legacy', curl('8.6.0', '8.7.0')],
		['modern', `a ${curl('8.14.1')}`],
		['modern', 'curl 8.14.1\nlibcurl/8.14.1\n'],
		['modern', 'curl 8.14.1 xlibcurl/8.14.1\n']
	])
		await refuses('prerequisites', versions(step, stdout));
	for (const step of ['modern', 'legacy']) {
		const stdout = curl(step === 'modern' ? '8.14.1' : '7.88.1');
		await refuses('prerequisites', answered(step, { stdout, stderr: 'x' }));
		await refuses('prerequisites', answered(step, { stdout, status: 1 }));
	}
});

linux('the snapshot is the one of the commit', async () => {
	const admission =
		(change) =>
		({ args }) =>
			fs.writeFileSync(
				path.join(args[args.indexOf('--output') + 1], 'ADMISSION.json'),
				JSON.stringify({ ...FACTS, ...change })
			);
	const snapshot = (change) => ({
		changes: { snapshot: (phase) => void admission(change)(phase) }
	});
	for (const key of ['expected_manifest', 'expected_inventory_sha256', 'expected_native_sha256'])
		for (const value of [undefined, '1'.repeat(65), `x${'1'.repeat(64)}`])
			await refuses('source-snapshot', snapshot({ [key]: value }));
	await refuses('source-snapshot', snapshot({ expected_dependency_commit: 'b'.repeat(40) }));
	await refuses('source-snapshot', snapshot({ expected_dependency_phase: 'commit' }));
	await refuses('source-snapshot', snapshot({ more: 'x'.repeat(1024 * 1024) }));
	for (const answer of [{ status: 1 }, { stderr: 'x' }])
		await refuses('source-snapshot', answered('snapshot', answer));
});

linux('the error module is built with flags that are flags', async () => {
	const act = ({ started }) => assert.equal(started.length, 4);
	for (const answer of [
		...['', '-I/a;b', '$(x)', '-I/usr -I"/a"'].map((stdout) => ({ stdout })),
		{ stdout: '-lgio', status: 1 },
		{ stdout: '-lgio', stderr: 'x' }
	])
		await refuses('gio-native-build', { ...answered('flags', answer), act });
	for (const answer of [{ status: 1 }, { stdout: 'x' }, { stderr: 'x' }])
		await refuses('gio-native-build', answered('compile', answer));
	await refuses('gio-native-build', {
		changes: { compile: ({ args }) => fs.rmSync(args[args.indexOf('-o') + 1]) }
	});
});

test('another system defers the qualification', async () => {
	assert.deepEqual(await elsewhere(RUNNER), {
		status: 0,
		said: ['[DEFERRED] Managed HTTP native qualification requires its Linux lane.']
	});
});

linux('the command ends as its run does', () => {
	const env = { ...process.env, ERGOPTI_MANAGED_NATIVE_MODERN_CURL: '' };
	const { status, stdout, stderr } = childProcess.spawnSync(process.execPath, [RUNNER], {
		encoding: 'utf8',
		env
	});
	assert.deepEqual(
		[status, stdout, stderr],
		[
			1,
			'',
			'[FAIL] Linux managed HTTP native prerequisites: admission or completed cleanup receipt refused.\n'
		]
	);
});

linux('a source of the run is a plain file, that does not move', async () => {
	const file = OWNED[3];
	const act = ({ started }) => assert.equal(started.length, 0);
	await moving(file, (other) =>
		refuses('prerequisites', {
			act,
			prepare({ temporary }) {
				other.file = path.join(temporary, 'link');
				fs.symlinkSync(path.join(ROOT, file), other.file);
			}
		})
	);
	await changingOnce(file, () => refuses('prerequisites', { act }));
	// The library that was built, and the proofs, are the ones of the run.
	await refuses('gio-native-build', {
		changes: { compile: ({ args }) => void linked(args[args.indexOf('-o') + 1]) }
	});
	const progress = `  public cases finished 31/31 (${PROVED.map(([name]) => `${name}=ok`).join(', ')}); running: none`;
	await refuses(
		'public30',
		{
			changes: {
				public30: ({ cwd }) => void fs.writeFileSync(path.join(cwd, 'QUALIFICATION.json'), '')
			}
		},
		[progress],
		SAID.slice(0, 2)
	);
});

linux('no other place than a folder is taken for the libraries or the compiler', async () => {
	// Such a folder exists, and is still refused for its name.
	for (const [name, phase] of [
		['LEGACY_LIBRARY_PATH', 'prerequisites'],
		['GIO_SYSROOT', 'gio-native-build']
	])
		for (const odd of ['\n', '\r', ...(name === 'GIO_SYSROOT' ? [] : [':'])])
			await refuses(phase, {
				prepare({ temporary, environment }) {
					const folder = path.join(temporary, `odd${odd}`);
					fs.mkdirSync(folder);
					environment[`ERGOPTI_MANAGED_NATIVE_${name}`] = folder;
				}
			});
});

linux(
	'what the caller or the system gave is kept as it is, and nothing is taken for it',
	async () => {
		const { status } = await qualify(
			{
				environment: { LUA_CPATH: '/mine/?.so', ERGOPTI_NATIVE_LUA_CPATH: undefined },
				prepare: ({ temporary }) => fs.chmodSync(temporary, 0o2700)
			},
			({ at, started }) => {
				assert.ok(started.every(({ env }) => env.LUA_CPATH === '/mine/?.so'));
				assert.equal(fs.statSync(at()).mode & 0o7777, 0o700);
			}
		);
		assert.equal(status, 0);
		await refuses('gio-native-build', {
			changes: {
				compile({ args }) {
					const library = args[args.indexOf('-o') + 1];
					fs.rmSync(library);
					fs.mkdirSync(library);
				}
			}
		});
		await refuses('prerequisites', {
			prepare({ modern }) {
				fs.rmSync(modern);
				pipe(modern, 0o755);
			}
		});
	}
);
