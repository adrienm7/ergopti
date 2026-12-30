// tools/test/outside_lots/releases/updater_archive_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Updater Archive Run Test
 * DESCRIPTION:
 * The Linux updater is proved on a build of the very sources of the commit, with
 * the pinned curl, in a clone. This goes through the whole run with doubles in
 * place of the programs: what each is asked, what is kept, and that nothing
 * passes once an input, a tool or an answer is not the one expected.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const {
	ELF,
	ROOT,
	copyInputs,
	inWorld,
	program,
	sha256
} = require('../support/native_run_world.cjs');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');

const RUNNER = require.resolve('../../run-linux-updater-archive-native.cjs');
const HEAD = 'a'.repeat(40);
const BUILDER = 'tools/build/build-linux-driver.sh';
const HARDWARE = 'apps/ergoptia/src/linux/tests/hardware';
const FIXTURES = ['updater/run_updater_archive_pipeline.py', 'updater/run_archive_pipeline.lua'];
const GUARDIAN = 'core/run_native_subreaper.py';
const BACKEND = 'linux/bin/libergopti_archive_publication.so';
const VERSION = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8')).version;
const BASH = bashExecutable();
const digestOf = (file) => sha256(fs.readFileSync(file));

/** What the pipeline prints when its three cases hold. */
function transcript() {
	const common = [
		'actual source resolves genuine standalone installation',
		'selected checksum dispatch has actual owned admission',
		'one actual archive receipt waits retained physical owners'
	];
	const lines = ['happy', 'wrong_digest', 'smoke_rollback'].flatMap((mode) => [
		...[
			...common,
			mode === 'wrong_digest'
				? 'wrong digest exposes zero verified installation authority'
				: 'actual verified brand enters native tar installation',
			'actual loop and exact namespace descriptor owners physically drain'
		].map((name) => `PIPELINE_PASS ${mode} ${name}`),
		...[2, 0].flatMap((adopted) => [
			`Native subreaper: ${adopted} adopted descendants physically reaped`,
			`Native subreaper closure: {"adopted":${adopted},"pending":0,"rescue":0}`
		]),
		`PIPELINE_RESULT ${mode} passed=5 failed=0 skipped=0`
	]);
	lines.push('PIPELINE_NATIVE_RESULT cases=3 checks=15 failed=0 skipped=0 closure=complete');
	return `${lines.join('\n')}\n`;
}

/** The step of the run a started program is. */
function stepOf({ command, args, kind }) {
	if (kind === 'archive') return 'archive';
	if (command === 'git')
		return args.includes('rev-parse') ? 'head' : args.includes('clone') ? 'clone' : 'checkout';
	if (command === 'python3') return 'snapshot';
	if (command === 'openssl') return 'certificate';
	return path.basename(command) === 'curl' ? 'curl' : 'build';
}

/** What each program lays down; `changes` replaces or completes a step. */
function programs(changes = {}) {
	const steps = {
		head: () => ({ stdout: `${HEAD}\n` }),
		clone: ({ args }) =>
			copyInputs(
				[
					...require(RUNNER).OWNER_INPUTS,
					BUILDER,
					...[...FIXTURES, GUARDIAN].map((name) => `${HARDWARE}/${name}`)
				],
				args.at(-1)
			),
		snapshot({ args }) {
			const output = args[args.indexOf('--output') + 1];
			fs.mkdirSync(output);
			fs.writeFileSync(
				path.join(output, 'ADMISSION.json'),
				JSON.stringify({
					phase: 'working-tree-snapshot',
					source_head: HEAD,
					inventory_sha256: '1'.repeat(64)
				})
			);
		},
		curl: () => ({ stdout: 'curl 8.14.1 (x86_64) libcurl/8.14.1 OpenSSL/3\nmore\n' }),
		build({ cwd, env }) {
			const payload = path.join(cwd, 'build/linux');
			fs.mkdirSync(path.join(payload, '_shared'), { recursive: true });
			fs.writeFileSync(
				path.join(payload, '_shared/build_stamp.txt'),
				`commit=${env.ERGOPTI_BUILD_COMMIT}\nversion=${env.ERGOPTI_BUILD_VERSION}\n`
			);
			program(path.join(payload, path.dirname(BACKEND)), path.basename(BACKEND));
		},
		certificate({ args }) {
			for (const name of ['-keyout', '-out'])
				fs.writeFileSync(args[args.indexOf(name) + 1], name, { mode: 0o644 });
		},
		archive: () => ({ stdout: transcript() })
	};
	return (phase, world) => {
		const step = stepOf(phase);
		const answer = steps[step]?.(phase, world);
		return changes[step] ? (changes[step](phase, world, answer) ?? answer) : answer;
	};
}

/** Runs the whole qualification in its world. */
async function qualify(
	{ changes, environment = {}, options = {}, prepare = () => {} },
	act = () => {}
) {
	let outcome;
	await inWorld(RUNNER, programs(changes), async (world) => {
		const tools = path.join(world.temporary, 'tools');
		const curl = program(path.join(world.temporary, 'modern'), 'curl', 'pinned');
		program(tools, 'luajit');
		Object.assign(world, { tools, curl });
		world.environment = {
			PATH: `relative${path.delimiter}${tools}`,
			ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: HEAD,
			ERGOPTI_MANAGED_NATIVE_MODERN_CURL: curl,
			ERGOPTI_MANAGED_NATIVE_MODERN_SHA256: digestOf(curl),
			GIT_DIR: '/nowhere',
			LUA_PATH: '/nowhere',
			KEPT: 'yes',
			...environment
		};
		prepare(world);
		const log = (line) => world.said.push(line);
		const error = (line) => world.failed.push(line);
		const given = { root: ROOT, environment: world.environment, log, error, ...options };
		const status = await world.runner.run(given);
		outcome = { status, said: world.said, failed: world.failed };
		await act(world);
	});
	return outcome;
}

const GREEN =
	'[OK] Linux updater archive pipeline: 3 actual native cases; 15 checks; 0 skipped; closure complete.';

/** The run stops in this phase, for this reason when one is told. */
async function refuses(
	phase,
	given,
	reason = 'Native archive admission or physical closure refused.'
) {
	const { status, said, failed } = await qualify(given, given.act);
	assert.deepEqual([status, said, failed.length], [1, [], 1], failed.join());
	const start = `[FAIL] Linux updater archive native ${phase}: admission or physical closure refused; private evidence retained. Refusal: `;
	assert.ok(failed[0].startsWith(start), failed[0]);
	const told = failed[0].slice(start.length).replace(/ at [\w.-]+\.cjs:\d+$/, '');
	if (reason instanceof RegExp) assert.match(told, reason);
	else assert.equal(told, reason);
}

test(
	'a green run asks each program its part, once, and keeps its proofs',
	{ skip: process.platform !== 'linux' },
	async () => {
		const outcome = await qualify({}, (world) => {
			const work = world.work();
			const at = (...names) => path.join(work, ...names);
			const { started } = world;
			assert.deepEqual(started.map(stepOf), [
				'head',
				'clone',
				'checkout',
				'snapshot',
				'curl',
				'build',
				'certificate',
				'archive'
			]);
			const [head, clone, checkout, snapshot, curl, build, certificate, archive] = started;
			assert.deepEqual(head.args, ['-C', ROOT, 'rev-parse', 'HEAD']);
			assert.deepEqual(clone.args, [
				'clone',
				'--no-local',
				'--no-hardlinks',
				'--no-checkout',
				ROOT,
				at('repository')
			]);
			assert.deepEqual(checkout.args, ['-C', at('repository'), 'checkout', '--detach', HEAD]);
			assert.deepEqual(snapshot.args, [
				'-B',
				at('owner/tools/test/prepare-linux-updater-archive-snapshot.py'),
				'--repository',
				ROOT,
				'--clone',
				at('repository'),
				'--output',
				at('snapshot'),
				'--expected-head',
				HEAD
			]);
			assert.deepEqual([curl.command, curl.args], [at('bin/curl'), ['--version']]);
			assert.deepEqual([build.command, build.args], [BASH, [at('repository', BUILDER)]]);
			assert.deepEqual(certificate.args, [
				...['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', at('key.pem')],
				...['-out', at('certificate.pem'), '-days', '2', '-subj', '/CN=127.0.0.1'],
				...['-addext', 'subjectAltName=IP:127.0.0.1']
			]);
			const payload = at('repository/build/linux');
			const [fixture, lua, guardian] = [...FIXTURES, GUARDIAN].map((name) =>
				at('repository', HARDWARE, name)
			);
			const qualification = JSON.parse(fs.readFileSync(at('QUALIFICATION.json'), 'utf8'));
			const inventory = qualification.payload_inventory_sha256;
			assert.match(inventory, /^[0-9a-f]{64}$/);
			assert.deepEqual(archive.args, [
				...['-B', fixture, '--payload', payload, '--expected-payload-inventory', inventory],
				...['--work', at('cases'), '--luajit', path.join(world.tools, 'luajit')],
				...['--bash', BASH, '--expected-bash-sha256', digestOf(BASH)],
				...[
					'--lua-fixture',
					lua,
					'--expected-lua-sha256',
					digestOf(path.join(ROOT, HARDWARE, FIXTURES[1]))
				],
				...['--guardian', guardian],
				...['--expected-guardian-sha256', digestOf(path.join(ROOT, HARDWARE, GUARDIAN))],
				...['--certificate', at('certificate.pem'), '--key', at('key.pem')]
			]);
			// How each is owned: its place, its kind, its time and its number.
			const owned = started.map(({ label, kind, budgetMs, cwd }) => [
				label,
				kind,
				budgetMs,
				path.relative(work, cwd)
			]);
			assert.deepEqual(owned, [
				['01', 'command', 120000, ''],
				['02', 'command', 120000, ''],
				['03', 'command', 120000, ''],
				['04', 'command', 180000, ''],
				['05', 'command', 120000, ''],
				['06', 'command', 600000, 'repository'],
				['07', 'command', 120000, ''],
				['08', 'archive', 600000, '']
			]);
			for (const phase of started) {
				assert.equal(phase.work, work);
				assert.equal(phase.worker, at('owner/tools/test/run-linux-managed-http-phase.py'));
				assert.equal(phase.owner, at('owner/tools/build/stage-linux-network-runtime.py'));
				assert.equal(
					phase.ownerSha,
					digestOf(path.join(ROOT, 'tools/build/stage-linux-network-runtime.py'))
				);
				assert.equal(phase.gateDeadline, head.gateDeadline);
				const { env } = phase;
				assert.deepEqual(
					[
						env.GIT_DIR,
						env.LUA_PATH,
						env.LUA_CPATH,
						env.KEPT,
						env.LC_ALL,
						env.PYTHONDONTWRITEBYTECODE
					],
					[undefined, undefined, undefined, 'yes', 'C.UTF-8', '1']
				);
				assert.deepEqual(
					[env.GIT_CONFIG_GLOBAL, env.GIT_CONFIG_NOSYSTEM, env.GIT_OPTIONAL_LOCKS],
					['/dev/null', '1', '0']
				);
			}
			const left = Number(head.gateDeadline - process.hrtime.bigint()) / 1e9;
			assert.ok(left > 1700 && left <= 1800, 'the whole run has thirty minutes');
			assert.equal(archive.fixtureSha, digestOf(path.join(ROOT, HARDWARE, FIXTURES[0])));
			assert.equal(head.fixtureSha, undefined);
			assert.equal(curl.env.PATH, `${at('bin')}${path.delimiter}${world.environment.PATH}`);
			assert.deepEqual(
				[
					build.env.ERGOPTI_BUILD_VERSION,
					build.env.ERGOPTI_BUILD_COMMIT,
					build.env.PKG_CONFIG_SYSROOT_DIR
				],
				[VERSION, HEAD, undefined]
			);
			assert.equal(archive.env.ERGOPTI_BUILD_VERSION, undefined, 'only the build is told');

			const source = {
				source_head: HEAD,
				source_phase: 'working-tree-snapshot',
				source_inventory_sha256: '1'.repeat(64),
				build_purpose: 'source_validation',
				build_version: VERSION,
				version_source: 'admitted_package_json'
			};
			const admission = {
				schema: 1,
				...source,
				bash_sha256: digestOf(BASH),
				builder_sha256: digestOf(path.join(ROOT, BUILDER)),
				backend_sha256: sha256(Buffer.concat([ELF, Buffer.from('x')])),
				payload_inventory_sha256: inventory,
				physical_build_closed: true
			};
			assert.equal(
				fs.readFileSync(at('BUILD-ADMISSION.json'), 'utf8'),
				`${JSON.stringify(admission, null, 2)}\n`
			);
			const identities = Object.fromEntries(
				world.runner.OWNER_INPUTS.map((file) => [file, digestOf(path.join(ROOT, file))])
			);
			assert.equal(
				fs.readFileSync(at('QUALIFICATION.json'), 'utf8'),
				`${JSON.stringify(
					{
						status: 'passed',
						...source,
						payload_inventory_sha256: inventory,
						source_identities: identities,
						fixture_sha256: archive.fixtureSha,
						lua_sha256: digestOf(path.join(ROOT, HARDWARE, FIXTURES[1])),
						native_cases: 3,
						native_checks: 15,
						skipped: 0,
						physical_phase_closed: true
					},
					null,
					2
				)}\n`
			);
			// What is kept is ours alone, and both copies of the source are gone.
			const modes = { '': 0o700, bin: 0o700, 'bin/curl': 0o700, 'key.pem': 0o600 };
			for (const name of ['BUILD-ADMISSION.json', 'QUALIFICATION.json', 'owner/package.json'])
				modes[name] = 0o600;
			for (const [name, mode] of Object.entries(modes))
				assert.equal(fs.statSync(at(name)).mode & 0o777, mode, name);
			assert.deepEqual(
				[fs.existsSync(at('repository')), fs.existsSync(at('snapshot'))],
				[false, false]
			);
			assert.equal(digestOf(at('bin/curl')), digestOf(world.curl));
		});
		assert.deepEqual(outcome, { status: 0, said: [GREEN], failed: [] });
	}
);

const linux = (name, act) => test(name, { skip: process.platform !== 'linux' }, act);

linux('the version, the Lua modules and the build kit are the ones given', async () => {
	await qualify(
		{
			environment: {
				ERGOPTI_BUILD_VERSION: '2.0.0-dev.7',
				ERGOPTI_NATIVE_LUA_CPATH: '/lua/?.so',
				ERGOPTI_MANAGED_NATIVE_GIO_SYSROOT: '/usr'
			}
		},
		(world) => {
			assert.equal(world.failed.length, 0, world.failed.join());
			const build = world.started.find((phase) => stepOf(phase) === 'build');
			assert.equal(build.env.ERGOPTI_BUILD_VERSION, '2.0.0-dev.7');
			assert.equal(build.env.PKG_CONFIG_SYSROOT_DIR, '/usr');
			assert.ok(world.started.every(({ env }) => env.LUA_CPATH === '/lua/?.so'));
			const read = (name) => JSON.parse(fs.readFileSync(path.join(world.work(), name), 'utf8'));
			for (const name of ['BUILD-ADMISSION.json', 'QUALIFICATION.json'])
				assert.deepEqual(
					[read(name).build_version, read(name).version_source],
					['2.0.0-dev.7', 'explicit_build_input']
				);
		}
	);
	assert.equal((await qualify({ environment: { ERGOPTI_BUILD_VERSION: '' } })).status, 0);
});

linux('a run without its commit, its root or its curl starts nothing useful', async () => {
	for (const environment of [
		{ ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: undefined },
		{ ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: `${HEAD}0` },
		{ ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: `x${HEAD}` }
	])
		await refuses('prerequisites', {
			environment,
			act: ({ started }) => assert.equal(started.length, 0)
		});
	await refuses('prerequisites', { options: { root: 'relative' } });
	await refuses('prerequisites', { options: { root: path.join(ROOT, 'package.json') } });
	const link = {};
	await refuses('prerequisites', {
		prepare: ({ temporary }) => fs.symlinkSync(ROOT, (link.root = path.join(temporary, 'link'))),
		options: {
			get root() {
				return link.root;
			}
		}
	});
	const curl = 'actual-curl';
	for (const [name, value] of [
		['ERGOPTI_MANAGED_NATIVE_MODERN_CURL', undefined],
		['ERGOPTI_MANAGED_NATIVE_MODERN_CURL', 'curl'],
		['ERGOPTI_MANAGED_NATIVE_MODERN_CURL', BASH],
		['ERGOPTI_MANAGED_NATIVE_MODERN_SHA256', undefined],
		['ERGOPTI_MANAGED_NATIVE_MODERN_SHA256', '1'.repeat(63)],
		['ERGOPTI_MANAGED_NATIVE_MODERN_SHA256', '1'.repeat(64)]
	])
		await refuses(curl, { environment: { [name]: value } });
});

linux('the pinned curl is a program, the pinned one, and answers its version', async () => {
	const pin = (world, bytes) => {
		fs.writeFileSync(world.curl, bytes);
		world.environment.ERGOPTI_MANAGED_NATIVE_MODERN_SHA256 = sha256(bytes);
	};
	await refuses('actual-curl', { prepare: (world) => pin(world, Buffer.from('#!/bin/sh\n')) });
	await refuses(
		'actual-curl',
		{ prepare: ({ curl }) => fs.chmodSync(curl, 0o644) },
		/^EACCES: permission denied/
	);
	await refuses('actual-curl', {
		prepare({ curl }) {
			fs.renameSync(curl, `${curl}.real`);
			fs.symlinkSync(`${curl}.real`, curl);
		}
	});
	for (const answer of [
		{ stdout: 'curl 8.14.10 (x) libcurl/8.14.1\n' },
		{ stdout: 'curl 8.14.1 (x) libcurl/8.14.0\n' },
		{ stdout: 'a curl 8.14.1 libcurl/8.14.1\n' },
		{ stdout: 'first\ncurl 8.14.1 (x) libcurl/8.14.1\n' },
		{ stdout: 'curl 8.14.1 (x) libcurl/8.14.1\n', stderr: 'warning' }
	])
		await refuses('actual-curl', { changes: { curl: () => answer } });
	const plain = { stdout: 'curl 8.14.1\tlibcurl/8.14.1\r\n' };
	await refuses('actual-curl', { changes: { curl: () => plain } });
	for (const place of [({ curl }) => curl, (world) => path.join(world.work(), 'bin/curl')])
		await refuses('actual-curl', {
			changes: { curl: (_phase, world) => fs.appendFileSync(place(world), 'more') }
		});
});

linux('a program that fails stops the run, and is named', async () => {
	const cases = [
		[
			'prerequisites',
			'head',
			{ status: 1 },
			'child 01 (git) ended status=1 signal=null error=undefined; transcript kept in 01.stderr'
		],
		[
			'prerequisites',
			'clone',
			{ signal: 'SIGKILL', status: null },
			'child 02 (git) ended status=null signal=SIGKILL error=undefined; transcript kept in 02.stderr'
		],
		[
			'working-tree-snapshot',
			'snapshot',
			{ error: 'late' },
			'child 04 (python3) ended status=0 signal=null error=late; transcript kept in 04.stderr'
		],
		['canonical-build', 'build', { status: 2 }, /^child 06 \(bash\) ended status=2 /],
		['certificate', 'certificate', { status: 1 }, /^child 07 \(openssl\)/],
		['archive', 'archive', { status: 1, stdout: transcript() }, /^child 08 \(python3\)/]
	];
	for (const [phase, step, answer, reason] of cases)
		await refuses(phase, { changes: { [step]: () => answer } }, reason);
	for (const answer of [
		{ stdout: `${'b'.repeat(40)}\n` },
		{ stdout: HEAD },
		{ stdout: `${HEAD}\n`, stderr: 'x' }
	])
		await refuses('prerequisites', { changes: { head: () => answer } });
	await refuses('archive', { changes: { archive: () => ({ stdout: 'PIPELINE_PASS\n' }) } });
});

linux('the copied sources are the ones of the commit, to the end', async () => {
	const receipt =
		(change) =>
		({ args }) => {
			const file = path.join(args[args.indexOf('--output') + 1], 'ADMISSION.json');
			fs.writeFileSync(
				file,
				JSON.stringify({ ...JSON.parse(fs.readFileSync(file, 'utf8')), ...change })
			);
		};
	for (const change of [
		{ phase: 'other' },
		{ source_head: 'b'.repeat(40) },
		{ inventory_sha256: undefined },
		{ inventory_sha256: '1'.repeat(65) },
		{ inventory_sha256: `x${'1'.repeat(64)}` }
	])
		await refuses('working-tree-snapshot', { changes: { snapshot: receipt(change) } });
	const inClone = (step, file) => ({
		[step]: (_phase, world) =>
			fs.appendFileSync(path.join(world.work(), 'repository', file), 'more')
	});
	for (const file of ['package.json', 'tools/__init__.py'])
		await refuses('working-tree-snapshot', { changes: inClone('snapshot', file) });
	await refuses('canonical-build', { changes: inClone('curl', 'package.json') });
	for (const step of ['build', 'archive'])
		await refuses(step === 'build' ? 'canonical-build' : 'archive', {
			changes: inClone(step, 'tools/build/write_build_stamp.sh')
		});
});

linux('a version that is no version is not built', async () => {
	for (const version of [
		'1.2',
		'v1.2.3',
		'1.2.3-',
		'1.2.3\n',
		'1.2.3+x',
		`1.2.3-${'a'.repeat(123)}`
	])
		await refuses('canonical-build', { environment: { ERGOPTI_BUILD_VERSION: version } });
	const long = `1.2.3-${'a'.repeat(122)}`;
	assert.equal((await qualify({ environment: { ERGOPTI_BUILD_VERSION: long } })).status, 0);
	for (const kit of ['relative', path.join(ROOT, 'package.json'), '/usr\n'])
		await refuses('canonical-build', { environment: { ERGOPTI_MANAGED_NATIVE_GIO_SYSROOT: kit } });
	const link = {
		environment: {
			get ERGOPTI_MANAGED_NATIVE_GIO_SYSROOT() {
				return link.place;
			}
		},
		prepare(world) {
			link.place = path.join(world.temporary, 'kit');
			fs.symlinkSync('/usr', link.place);
			world.environment.ERGOPTI_MANAGED_NATIVE_GIO_SYSROOT = link.place;
		}
	};
	await refuses('canonical-build', link);
});

linux('the build carries its stamp and its library, and is not altered by the proof', async () => {
	const payload = (world, ...names) => path.join(world.work(), 'repository/build/linux', ...names);
	const build = (act) => ({ changes: { build: (_phase, world) => void act(world) } });
	await refuses(
		'canonical-build',
		build((world) =>
			fs.writeFileSync(payload(world, '_shared/build_stamp.txt'), `commit=${HEAD}\n`)
		)
	);
	await refuses(
		'canonical-build',
		build((world) => fs.rmSync(payload(world, '_shared/build_stamp.txt'))),
		/^ENOENT/
	);
	await refuses(
		'canonical-build',
		build((world) => fs.writeFileSync(payload(world, BACKEND), 'text'))
	);
	await refuses(
		'canonical-build',
		build((world) => fs.symlinkSync('elsewhere', payload(world, 'link')))
	);
	for (const act of [
		(world) => fs.appendFileSync(payload(world, BACKEND), 'more'),
		(world) => fs.chmodSync(payload(world, BACKEND), 0o700),
		(world) => fs.writeFileSync(payload(world, 'new'), '')
	])
		await refuses('archive', { changes: { archive: (_phase, world) => void act(world) } });
});

linux('the interpreter of the proof is a program found by an absolute path', async () => {
	for (const prepare of [
		({ tools }) => fs.rmSync(path.join(tools, 'luajit')),
		({ tools }) => fs.writeFileSync(path.join(tools, 'luajit'), '#!/bin/sh\n'),
		({ tools }) => fs.chmodSync(path.join(tools, 'luajit'), 0o644),
		(world) => (world.environment.PATH = path.relative(process.cwd(), world.tools))
	])
		await refuses('archive', { prepare });
});

linux('a stop ends the run at once, and what is held stays', async () => {
	for (const name of ['SIGTERM', 'SIGINT'])
		await refuses('prerequisites', {
			changes: { head: () => void process.emit(name) },
			act(world) {
				assert.equal(world.stopped, 1);
				assert.equal(world.started.length, 1);
				assert.ok(!process.listeners(name).some((one) => one.name === 'cancel'));
			}
		});
	await refuses('certificate', {
		changes: {
			certificate(_phase, world) {
				world.retained = true;
				process.emit('SIGTERM');
			}
		},
		act(world) {
			assert.ok(
				fs.existsSync(path.join(world.work(), 'repository')),
				'a held phase keeps its files'
			);
			assert.ok(process.listeners('SIGTERM').some((one) => one.name === 'cancel'));
		}
	});
});

test('another system defers the qualification', async () => {
	const { platform } = process;
	const said = [];
	Object.defineProperty(process, 'platform', { value: 'darwin' });
	try {
		assert.equal(await require(RUNNER).run({ log: (line) => said.push(line) }), 0);
	} finally {
		Object.defineProperty(process, 'platform', { value: platform });
	}
	assert.deepEqual(said, ['[DEFERRED] Updater archive native qualification requires Linux.']);
});

linux('the command ends with the status of the run', () => {
	const env = { ...process.env, ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: '' };
	const answer = spawnSync(process.execPath, [RUNNER], { encoding: 'utf8', env });
	assert.deepEqual([answer.status, answer.stdout], [1, '']);
	assert.match(answer.stderr, /^\[FAIL\] Linux updater archive native prerequisites: /);
});

test('the cause of a refusal names its check, on one line', () => {
	const { refusalSite } = require(RUNNER);
	const error = (message, ...frames) =>
		Object.assign(new Error(message), { stack: [`Error: ${message}`, ...frames].join('\n') });
	const place = (name) => `    at check (/r/tools/test/${name}:12:3)`;
	const thrower = '    at refused (/r/tools/test/a.cjs:1:1)';
	assert.equal(
		refusalSite(error('no', thrower, '    at other (/x/y.cjs:1:1)', place('b.cjs'))),
		'no at b.cjs:12'
	);
	assert.equal(refusalSite(error('no', '    at C:\\r\\tools\\test\\c.cjs:9:3')), 'no at c.cjs:9');
	assert.equal(refusalSite(error('one\r\ntwo')), 'one two');
	assert.equal(refusalSite(error('x'.repeat(300))), 'x'.repeat(200));
	assert.equal(refusalSite(Object.assign(error('no'), { stack: undefined })), 'no');
	for (const reason of ['text', undefined]) assert.equal(refusalSite(reason), 'non-Error refusal');
});

test('the inventory of a payload names every file, its rights and its content', () => {
	const { payloadInventory } = require(RUNNER);
	const { mkdtempSync, rmSync } = fs;
	const folder = mkdtempSync(path.join(require('node:os').tmpdir(), 'ergopti-payload-'));
	try {
		const at = (...names) => path.join(folder, ...names);
		fs.mkdirSync(at('b'));
		for (const [name, mode] of [
			['b/x.lua', 0o755],
			['b.txt', 0o644],
			['é\u007f.txt', 0o600]
		]) {
			fs.writeFileSync(at(name), name);
			fs.chmodSync(at(name), mode);
		}
		let asked = 0;
		const text =
			`[["b.txt",420,"${sha256('b.txt')}"],["b/x.lua",493,"${sha256('b/x.lua')}"],` +
			`["\\u00e9\\u007f.txt",384,"${sha256('é\u007f.txt')}"]]`;
		assert.equal(
			payloadInventory(folder, () => (asked += 1)),
			sha256(text)
		);
		assert.equal(asked, 6, 'the time is looked at for each folder and each file');
		const refusal = { message: 'Native archive admission or physical closure refused.' };
		assert.throws(() => payloadInventory(at('b.txt'), () => {}), refusal);
		fs.symlinkSync(at('b'), at('link'));
		assert.throws(() => payloadInventory(folder, () => {}), refusal);
		assert.throws(() => payloadInventory(at('link'), () => {}), refusal);
		fs.unlinkSync(at('link'));
		fs.writeFileSync(at('big'), '');
		fs.truncateSync(at('big'), 32 * 1024 * 1024);
		assert.match(
			payloadInventory(folder, () => {}),
			/^[0-9a-f]{64}$/
		);
		fs.truncateSync(at('big'), 32 * 1024 * 1024 + 1);
		assert.throws(() => payloadInventory(folder, () => {}), refusal);
	} finally {
		rmSync(folder, { recursive: true, force: true });
	}
});
