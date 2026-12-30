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
	movedPlaces,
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
			assert.equal('LUA_CPATH' in head.env, false);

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
			const modes = {
				'': 0o700,
				bin: 0o700,
				'owner/tools/test': 0o700,
				'bin/curl': 0o700,
				'key.pem': 0o600
			};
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
			'child 01 (git) ended status=1 signal=null error=null; transcript kept in 01.stderr'
		],
		[
			'prerequisites',
			'clone',
			{ signal: 'SIGKILL', status: null },
			'child 02 (git) ended status=null signal=SIGKILL error=null; transcript kept in 02.stderr'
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

/** Runs a case while a file of the repository is answered by another one. */
async function moving(file, act) {
	const place = path.join(ROOT, file);
	const other = {};
	const back = movedPlaces((name) => (name === place && other.file ? other.file : name));
	try {
		await act(other);
	} finally {
		back();
	}
}

linux('a link never stands for a file of the run', async () => {
	/** Replaces a file by a link to the same bytes. */
	const linked = (file) => {
		fs.renameSync(file, `${file}-real`);
		fs.symlinkSync(`${file}-real`, file);
	};
	const inWork = (step, ...names) => ({
		changes: { [step]: (_phase, world) => void linked(path.join(world.work(), ...names)) }
	});
	const inClone = (step, file) => inWork(step, 'repository', file);
	await refuses('working-tree-snapshot', inClone('snapshot', 'tools/__init__.py'));
	await refuses('canonical-build', inClone('curl', 'package.json'));
	await refuses('canonical-build', inClone('build', 'build/linux/_shared/build_stamp.txt'));
	for (const name of ['certificate.pem', 'key.pem'])
		await refuses('certificate', inWork('certificate', name));
	for (const name of [...FIXTURES, GUARDIAN])
		await refuses('archive', inClone('certificate', `${HARDWARE}/${name}`));
	await refuses('certificate', {
		changes: {
			certificate(_phase, world) {
				const file = path.join(world.work(), 'certificate.pem');
				fs.rmSync(file);
				fs.mkdirSync(file);
			}
		}
	});
	// Another interpreter of the path is taken when the first is a link.
	const { status } = await qualify(
		{
			prepare(world) {
				const first = path.join(world.temporary, 'first');
				linked(program(first, 'luajit'));
				world.environment.PATH = `${first}:${world.tools}`;
			}
		},
		({ started, tools }) => assert.ok(started.at(-1).args.includes(path.join(tools, 'luajit')))
	);
	assert.equal(status, 0);
	for (const [file, step, phase] of [
		['tools/__init__.py', undefined, 'prerequisites'],
		['tools/lib/host/git-bash.cjs', 'snapshot', 'working-tree-snapshot'],
		['package.json', 'curl', 'canonical-build']
	])
		await moving(file, async (other) => {
			const link = (world) => {
				const place = path.join(world.temporary, 'link');
				fs.symlinkSync(path.join(ROOT, file), place);
				other.file = place;
			};
			await refuses(
				phase,
				step ? { changes: { [step]: (_phase, world) => void link(world) } } : { prepare: link }
			);
		});
});

linux('a source that moves in the repository stops the run before its next program', async () => {
	const altered = (file, world) => {
		const place = path.join(world.temporary, 'altered');
		fs.writeFileSync(place, `${fs.readFileSync(path.join(ROOT, file), 'utf8')}\n`);
		return place;
	};
	for (const [file, step, phase] of [
		['tools/lib/host/git-bash.cjs', 'snapshot', 'working-tree-snapshot'],
		['tools/lib/host/git-bash.cjs', 'certificate', 'archive'],
		['tools/lib/host/git-bash.cjs', 'archive', 'archive'],
		['package.json', 'certificate', 'archive'],
		['package.json', 'archive', 'archive']
	])
		await moving(file, (other) =>
			refuses(phase, {
				changes: { [step]: (_phase, world) => void (other.file = altered(file, world)) },
				act: ({ started }) => assert.equal(stepOf(started.at(-1)), step)
			})
		);
	// It moves while it is copied: read once as it was, then otherwise.
	const { readFileSync } = fs;
	const wanted = path.join(ROOT, 'tools/__init__.py');
	let reads = 0;
	fs.readFileSync = (place, ...rest) =>
		place === wanted && ++reads > 1 ? Buffer.from('other') : readFileSync(place, ...rest);
	try {
		await refuses('prerequisites', { act: ({ started }) => assert.equal(started.length, 0) });
	} finally {
		fs.readFileSync = readFileSync;
	}
});

linux('the run is the one of its own repository, by default', async () => {
	const { status } = await qualify({ options: { root: undefined } }, ({ started }) =>
		assert.equal(started[0].args[1], ROOT)
	);
	assert.equal(status, 0);
	const other = {};
	await refuses('working-tree-snapshot', {
		prepare(world) {
			other.root = path.join(world.temporary, 'other');
			copyInputs(world.runner.OWNER_INPUTS, other.root);
		},
		options: {
			get root() {
				return other.root;
			}
		}
	});
});

linux('the shell of the build is a program found by an absolute path', async () => {
	const host = require('../../../lib/host/git-bash.cjs');
	const real = host.bashExecutable;
	const shells = {
		none: () => undefined,
		bare: () => 'bash',
		link(folder) {
			fs.symlinkSync(BASH, path.join(folder, 'link'));
			return path.join(folder, 'link');
		},
		text(folder) {
			fs.writeFileSync(path.join(folder, 'text'), '#!/bin/sh', { mode: 0o755 });
			return path.join(folder, 'text');
		},
		still(folder) {
			const file = program(folder, 'still');
			fs.chmodSync(file, 0o644);
			return file;
		}
	};
	try {
		for (const [name, shell] of Object.entries(shells))
			await refuses(
				'working-tree-snapshot',
				{ prepare: ({ temporary }) => (host.bashExecutable = () => shell(temporary)) },
				name === 'still' ? /^EACCES/ : undefined
			);
	} finally {
		host.bashExecutable = real;
	}
});

linux('the pinned curl keeps its name, and says both versions on its first line', async () => {
	await refuses('actual-curl', {
		prepare(world) {
			const file = `${world.curl}-other`;
			fs.renameSync(world.curl, file);
			world.environment.ERGOPTI_MANAGED_NATIVE_MODERN_CURL = file;
		}
	});
	const split = { stdout: 'curl 8.14.1 (x)\nmore libcurl/8.14.1\n' };
	await refuses('actual-curl', { changes: { curl: () => split } });
	await qualify({ environment: { PATH: '' } }, ({ started, work }) =>
		assert.equal(started[4].env.PATH, `${path.join(work(), 'bin')}:/usr/bin:/bin`)
	);
});

linux('a package file has a size that is read whole', async () => {
	const size = 1048576;
	for (const [bytes, passes] of [
		[size, true],
		[size + 1, false]
	])
		await moving('package.json', async (other) => {
			const given = {
				prepare(world) {
					other.file = path.join(world.temporary, 'package.json');
					fs.writeFileSync(other.file, JSON.stringify({ version: '1.2.3' }).padEnd(bytes));
				},
				changes: {
					clone: ({ args }) =>
						void fs.copyFileSync(other.file, path.join(args.at(-1), 'package.json'))
				}
			};
			if (passes) assert.equal((await qualify(given)).status, 0);
			else await refuses('canonical-build', given);
		});
});

linux('proofs already there are not the ones of the run', async () => {
	for (const [step, name, phase] of [
		['build', 'BUILD-ADMISSION.json', 'canonical-build'],
		['archive', 'QUALIFICATION.json', 'archive']
	])
		await refuses(
			phase,
			{
				changes: {
					[step]: (_phase, world) => void fs.writeFileSync(path.join(world.work(), name), '')
				}
			},
			/^EEXIST/
		);
});

linux('the time of the run ends at its very last instant', async () => {
	const { bigint } = process.hrtime;
	process.hrtime.bigint = () => 0n;
	try {
		await refuses('prerequisites', {
			changes: { head: () => void (process.hrtime.bigint = () => 1800000000000n) }
		});
	} finally {
		process.hrtime.bigint = bigint;
	}
});

test('only the fifteen checks of the three cases, all closed, give credit', () => {
	const { pipelineReceipt } = require(RUNNER);
	const told = (stdout, more) =>
		pipelineReceipt({ status: 0, signal: null, error: null, stdout, stderr: '', ...more });
	const good = transcript();
	assert.equal(told(good), true);
	const lines = good.split('\n');
	const first = lines.findIndex((line) => line.startsWith('Native subreaper: '));
	const without = (...indexes) => lines.filter((_, index) => !indexes.includes(index)).join('\n');
	const swapped = [lines[1], lines[0], ...lines.slice(2)].join('\n');
	const closure = lines[first + 1];
	for (const stdout of [
		swapped,
		without(0),
		`${lines[0]}\n${good}`,
		without(first),
		without(first + 1),
		without(first, first + 1),
		good.replace('physically reaped', 'reaped'),
		good.replace('"pending":0', '"pending":1'),
		good.replace('"rescue":0', '"rescue":1'),
		good.replace('"rescue":0', '"rescue":0,"more":0'),
		good.replace('"adopted":2', '"adopted":3'),
		good.replace(closure, closure.replace('2', '"2"')),
		good.replace('{"adopted"', '{adopted'),
		good.trimEnd()
	])
		assert.equal(told(stdout), false, stdout.slice(0, 300));
	assert.equal(told(good, { stderr: 'x' }), false);
});

test('a payload has bounds: its bytes, its files', () => {
	const { payloadInventory } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'ergopti-bounds-'));
	const { readdirSync, lstatSync, readFileSync } = fs;
	const refusal = { message: 'Native archive admission or physical closure refused.' };
	const megabytes = 1024 * 1024;
	/** Inventories a folder that would hold files of these sizes. */
	const inventory = (sizes) => {
		fs.readdirSync = () => sizes.map((_, index) => String(index).padStart(6, '0'));
		fs.lstatSync = (place) => {
			if (place === folder) return lstatSync(place);
			const size = sizes[Number(path.basename(place))];
			return {
				isSymbolicLink: () => false,
				isDirectory: () => false,
				isFile: () => true,
				mode: 0o644,
				size
			};
		};
		fs.readFileSync = () => Buffer.alloc(0);
		try {
			return payloadInventory(folder, () => {});
		} finally {
			Object.assign(fs, { readdirSync, lstatSync, readFileSync });
		}
	};
	try {
		const full = Array(8).fill(32 * megabytes);
		assert.match(inventory(full), /^[0-9a-f]{64}$/);
		assert.throws(() => inventory([...full, 1]), refusal);
		assert.match(inventory(Array(20000).fill(0)), /^[0-9a-f]{64}$/);
		assert.throws(() => inventory(Array(20001).fill(0)), refusal);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
