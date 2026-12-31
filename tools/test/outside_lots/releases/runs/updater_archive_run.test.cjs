// tools/test/outside_lots/releases/runs/updater_archive_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Updater Archive Run Test
 * DESCRIPTION:
 * The Linux updater is proved on a build of the very sources of the commit, with the
 * pinned curl, in a clone. This goes through the whole run: what each program is
 * asked, what is kept, and that a version, a curl or a build that is not the expected
 * one stops it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { ELF, ROOT, linux, repo, sha256 } = require('../../support/native_run_world.cjs');
const { bashExecutable } = require('../../../../lib/host/git-bash.cjs');
const {
	BACKEND,
	BUILDER,
	FIXTURES,
	GUARDIAN,
	HARDWARE,
	HEAD,
	RUNNER,
	digestOf,
	qualify,
	refuses,
	stepOf,
	transcript
} = require('../../support/updater_archive_world.cjs');
const { elsewhere } = require('../../support/updater_run_cases.cjs');

const VERSION = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8')).version;

const BASH = bashExecutable();

const GREEN =
	'[OK] Linux updater archive pipeline: 3 actual native cases; 15 checks; 0 skipped; closure complete.';

/** The names of a run: its places and what its proof recorded. */
function namesOf(world) {
	const work = world.work();
	const at = (...names) => path.join(work, ...names);
	const { payload_inventory_sha256: inventory } = JSON.parse(
		fs.readFileSync(at('QUALIFICATION.json'), 'utf8')
	);
	const source = {
		source_head: HEAD,
		source_phase: 'working-tree-snapshot',
		source_inventory_sha256: '1'.repeat(64),
		build_purpose: 'source_validation',
		build_version: VERSION,
		version_source: 'admitted_package_json'
	};
	return { work, at, inventory, source };
}

/** Each program up to the certificate is asked its part, once. */
function asksEachProgram({ started }, { at }) {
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
	const [head, clone, checkout, snapshot, curl, build, certificate] = started;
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
}

/** The proof is given the build, its inventory and the digest of each tool. */
function asksForTheProof({ started, tools }, { at, inventory }) {
	const archive = started.at(-1);
	const payload = at('repository/build/linux');
	const [fixture, lua, guardian] = [...FIXTURES, GUARDIAN].map((name) =>
		at('repository', HARDWARE, name)
	);
	assert.match(inventory, /^[0-9a-f]{64}$/);
	assert.deepEqual(archive.args, [
		...['-B', fixture, '--payload', payload, '--expected-payload-inventory', inventory],
		...['--work', at('cases'), '--luajit', path.join(tools, 'luajit')],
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
}

/** Each program has its place, its kind, its time and its owner. */
function ownsEachProgram(world, { work, at }) {
	const { started } = world;
	const [head, , , , curl, build, , archive] = started;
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
			digestOf(path.join(ROOT, repo('{tools.build}/stage-linux-network-runtime.py')))
		);
		assert.equal(phase.gateDeadline, head.gateDeadline);
		const { env } = phase;
		assert.deepEqual(
			[env.GIT_DIR, env.LUA_PATH, env.LUA_CPATH, env.KEPT, env.LC_ALL, env.PYTHONDONTWRITEBYTECODE],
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
}

/** What was built, and what was proved, is written down whole. */
function writesWhatItProved({ started, runner }, { at, inventory, source }) {
	const archive = started.at(-1);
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
		runner.OWNER_INPUTS.map((file) => [file, digestOf(path.join(ROOT, file))])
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
}

/** What is kept is ours alone, and both copies of the source are gone. */
function keepsItsProofs(world, { at }) {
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
}

linux('a green run asks each program its part, once, and keeps its proofs', async () => {
	const outcome = await qualify({}, (world) => {
		const names = namesOf(world);
		for (const holds of [
			asksEachProgram,
			asksForTheProof,
			ownsEachProgram,
			writesWhatItProved,
			keepsItsProofs
		])
			holds(world, names);
	});
	assert.deepEqual(outcome, { status: 0, said: [GREEN], failed: [] });
});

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

test('another system defers the qualification', async () => {
	assert.deepEqual(await elsewhere(RUNNER), {
		status: 0,
		said: ['[DEFERRED] Updater archive native qualification requires Linux.']
	});
});

linux('the command ends with the status of the run', () => {
	const env = { ...process.env, ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: '' };
	const answer = spawnSync(process.execPath, [RUNNER], { encoding: 'utf8', env });
	assert.deepEqual([answer.status, answer.stdout], [1, '']);
	assert.match(answer.stderr, /^\[FAIL\] Linux updater archive native prerequisites: /);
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
