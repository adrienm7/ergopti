// tools/test/outside_lots/releases/runs/updater_temporary_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Updater Temporary Files Run Test
 * DESCRIPTION:
 * An update writes temporary files beside the user's own: the native run proves, in
 * both Lua, that it owns what it removes. This goes through the whole run: what each
 * program is asked, what is kept, and that nothing passes once an input, a tool or an
 * answer is not the one expected.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { ELF, ROOT, linux, repo, sha256 } = require('../../support/native_run_world.cjs');
const { bashExecutable } = require('../../../../lib/host/git-bash.cjs');
const { payloadInventory } = require('../../../run-linux-updater-archive-native.cjs');
const {
	CANONICAL,
	CAPTURE,
	CAPTURED,
	CLEANED,
	CRYPTO,
	DIGEST,
	DIGESTED,
	DRIVER,
	FIXTURES,
	HARDWARE,
	HEAD,
	INPUTS,
	LIBRARY,
	NAMESPACE,
	RECEIPTS,
	RUNNER,
	lent,
	proved,
	qualify,
	refuses,
	stepOf
} = require('../../support/updater_temporary_world.cjs');
const { elsewhere } = require('../../support/updater_run_cases.cjs');

const BASH = bashExecutable();

const digestOf = (file) => sha256(fs.readFileSync(file));

/** The names of a run: its places, its tools and its library. */
function namesOf(world) {
	const work = world.work();
	const at = (...names) => path.join(work, ...names);
	const inClone = (...names) => at('repository', ...names);
	const [source, bin] = ['updater/native', 'bin'].map((name) => inClone(DRIVER, name));
	const [cc, luajit, lua] = ['cc', 'luajit', 'lua5.4'].map((name) =>
		fs.realpathSync(path.join(world.tools, name))
	);
	const library = sha256(Buffer.concat([ELF, Buffer.from('x')]));
	return { work, at, inClone, source, bin, cc, luajit, lua, library };
}

/** The sources are copied, then the library and its witness are built. */
function buildsInItsCopies({ started }, { work, at, inClone, source, bin, cc }) {
	assert.deepEqual(started.map(stepOf), [
		...['head', 'clone', 'checkout', 'snapshot', 'build', 'compile', 'capture', 'namespace'],
		...['digest', 'digest'],
		...['ownership', 'allocation'].flatMap((family) => ['version', family, 'version', family])
	]);
	const [head, clone, checkout, snapshot, build, compile, capture] = started;
	assert.deepEqual(head.args, ['-C', ROOT, 'rev-parse', 'HEAD']);
	assert.deepEqual(clone.args, [
		...['clone', '--no-local', '--no-hardlinks', '--no-checkout'],
		...[ROOT, at('repository')]
	]);
	assert.deepEqual(checkout.args, ['-C', at('repository'), 'checkout', '--detach', HEAD]);
	assert.deepEqual(snapshot.args, [
		...['-B', at('owner/tools/test/prepare-linux-updater-archive-snapshot.py')],
		...['--repository', ROOT, '--clone', at('repository'), '--output', at('snapshot')],
		...['--expected-head', HEAD]
	]);
	assert.deepEqual(
		[build.command, build.args],
		[
			BASH,
			[
				inClone(repo('{tools.build}/build-linux-native-output.sh')),
				...['--source-directory', source, '--output-directory', bin]
			]
		]
	);
	assert.deepEqual([build.env.CC, compile.env.CC, head.env.CC], [cc, cc, undefined]);
	assert.deepEqual(
		[compile.command, compile.args],
		[
			cc,
			[
				...['-std=c11', '-I', source, inClone(HARDWARE, CAPTURE), inClone(LIBRARY)],
				...[`-Wl,-rpath,${bin}`, '-o', at('native-capture-completion')]
			]
		]
	);
	assert.deepEqual([capture.command, capture.args], [at('native-capture-completion'), [work]]);
	assert.deepEqual(
		[capture.env.LD_LIBRARY_PATH, capture.env.LD_PRELOAD, capture.env.LD_AUDIT],
		[bin, undefined, undefined]
	);
}

/** The conflicts, the digest and both families are proved in each Lua. */
function provesInEachLua({ started }, { at, inClone, luajit, lua, library }) {
	const [namespace, ...rest] = started.slice(7);
	assert.deepEqual(namespace.args, [
		...['-B', inClone(HARDWARE, NAMESPACE), '--library', inClone(LIBRARY)],
		...['--library-sha256', library, '--source-root', at('repository')]
	]);
	const [first, second, ...proofs] = rest;
	for (const [phase, interpreter, modules] of [
		[first, luajit, [undefined, undefined]],
		[second, lua, [lent.cpath, lent.cpath]]
	]) {
		assert.equal(phase.command, interpreter);
		assert.deepEqual(phase.args, [inClone(HARDWARE, CRYPTO), inClone(DIGEST)]);
		assert.deepEqual([phase.env.LUA_CPATH, phase.env.LUA_CPATH_5_4], modules);
	}
	['ownership', 'ownership', 'allocation', 'allocation'].forEach((family, index) => {
		const [version, proof] = proofs.slice(index * 2, index * 2 + 2);
		const interpreter = index % 2 ? lua : luajit;
		const modules = index % 2 ? lent.cpath : undefined;
		assert.deepEqual([version.command, version.args], [interpreter, ['-v']]);
		assert.deepEqual(proof.args, ['-B', inClone(HARDWARE, FIXTURES[family])]);
		assert.deepEqual(
			[proof.env.ERGOPTI_HTTP_TEST_LUA, proof.env.LUA_CPATH, proof.env.LUA_CPATH_5_4],
			[interpreter, modules, modules]
		);
	});
}

/** Each program has its place, its time, its number and its owner. */
function ownsEachProgram(world, { work, at }) {
	const { started } = world;
	const [head] = started;
	// How each is owned: its place, its time and its number.
	const minute = 60000;
	const budgets = { snapshot: 3 * minute, capture: 10000, digest: 10000, ownership: 200000 };
	const places = {
		build: 'repository',
		...Object.fromEntries(
			['namespace', 'digest', 'ownership', 'allocation'].map((step) => [
				step,
				`repository/${DRIVER}`
			])
		)
	};
	started.forEach((phase, index) => {
		const step = stepOf(phase);
		assert.equal(phase.label, String(index + 1).padStart(2, '0'));
		assert.equal(phase.budgetMs, budgets[step] ?? 2 * minute, step);
		assert.equal(path.relative(work, phase.cwd), places[step] ?? '', step);
		assert.equal(phase.kind, 'command');
		assert.equal(phase.work, work);
		assert.equal(phase.worker, at('owner', INPUTS[2]));
		assert.equal(phase.owner, at('owner', INPUTS[0]));
		assert.equal(phase.ownerSha, digestOf(path.join(ROOT, INPUTS[0])));
		assert.equal(phase.gateDeadline, head.gateDeadline);
		const { env } = phase;
		assert.deepEqual(
			[env.GIT_DIR, env.LUA_PATH, env.KEPT, env.LC_ALL, env.PYTHONDONTWRITEBYTECODE, env.TMPDIR],
			[undefined, undefined, 'yes', 'C.UTF-8', '1', CANONICAL]
		);
		assert.deepEqual(
			[env.GIT_CONFIG_GLOBAL, env.GIT_CONFIG_NOSYSTEM, env.GIT_OPTIONAL_LOCKS],
			['/dev/null', '1', '0']
		);
	});
	assert.equal(head.env.LUA_CPATH, undefined);
	// The fixtures work in the canonical folder, made for us alone.
	assert.equal(fs.statSync(CANONICAL).mode & 0o777, 0o700);
	const left = Number(head.gateDeadline - process.hrtime.bigint()) / 1e9;
	assert.ok(left > 1100 && left <= 1200, 'the whole run has twenty minutes');
}

/** The modules of Lua 5.4 are lent by their own build, and held to it. */
function asksForTheModules(world, { work, lua, cc, at }) {
	const { child, current, env, ...asked } = world.asked;
	assert.deepEqual(asked, { work, lua54: lua, compiler: cc, sourceRoot: at('repository') });
	assert.deepEqual([typeof child, typeof current, env.KEPT], ['function', 'function', 'yes']);
	// Once as they are lent, then after each of the nine proofs that follow.
	assert.equal(world.checked, 10, 'the lent modules are held to their digest throughout');
}

/** What the run says it proved, in the order it proved it. */
function qualificationOf(world, { at, luajit, lua, library }) {
	const proofOf = (fixture, abi, more) => ({
		fixture,
		abi,
		status: 'passed',
		exit: 0,
		signal: null,
		...more,
		skipped: 0,
		physical_phase_closed: true
	});
	const input = (name) => digestOf(path.join(ROOT, name));
	const each = (act) =>
		[
			['luajit', digestOf(luajit)],
			['lua5.4', digestOf(lua)]
		].map(([abi, digest]) => act(abi, digest));
	return {
		schema: 1,
		component_status: 'passed',
		gate_publication: 'requires_final_original_deadline_admission',
		source_head: HEAD,
		source_phase: 'working-tree-snapshot',
		source_inventory_sha256: '1'.repeat(64),
		identities: Object.fromEntries(INPUTS.map((name) => [name, input(name)])),
		native_sha256: library,
		lua54_provider: {
			commit: lent.commit,
			tree: lent.tree,
			sha256: lent.sha256,
			vendor: lent.vendor,
			product_skip_credit: 0
		},
		driver_inventory_sha256: world.inventories.driver,
		shared_inventory_sha256: world.inventories.shared,
		phases: [
			proofOf('capture-completion', 'native-C', {
				source_sha256: input(`${HARDWARE}/${CAPTURE}`),
				library_sha256: library,
				executable_sha256: digestOf(at('native-capture-completion')),
				admitted_checks: 4
			}),
			proofOf('namespace', 'native-C', { admitted_checks: 5 }),
			...each((abi, digest) =>
				proofOf('openssl-byte-input', abi, {
					source_sha256: input(`${HARDWARE}/${CRYPTO}`),
					module_sha256: input(DIGEST),
					interpreter_sha256: digest,
					admitted_checks: 3
				})
			),
			...Object.keys(FIXTURES).flatMap((family) =>
				each((abi, digest) =>
					proofOf(family, abi, {
						source_sha256: input(`${HARDWARE}/${FIXTURES[family]}`),
						interpreter_sha256: digest,
						admitted_checks: 12
					})
				)
			)
		],
		skipped: 0,
		physical_phase_closed: true
	};
}

/** The proofs are kept for us alone; both copies of the source are gone. */
function keepsItsProofs(world, names) {
	const { at } = names;
	const wanted = qualificationOf(world, names);
	assert.equal(
		fs.readFileSync(at('QUALIFICATION.json'), 'utf8'),
		`${JSON.stringify(wanted, null, 2)}\n`
	);
	for (const [name, mode] of [
		['', 0o700],
		['owner/tools/test', 0o700],
		['QUALIFICATION.json', 0o600],
		['owner/tools/__init__.py', 0o600]
	])
		assert.equal(fs.statSync(at(name)).mode & 0o777, mode, name);
	assert.deepEqual(
		[fs.existsSync(at('repository')), fs.existsSync(at('snapshot'))],
		[false, false]
	);
}

linux('a green run proves both families in both Lua, and keeps its proofs', async () => {
	const watched = {
		namespace(_phase, world) {
			const inventory = (name) =>
				payloadInventory(
					path.join(world.work(), 'repository', repo(`{ergoptia}/src/${name}`)),
					() => {}
				);
			world.inventories = { driver: inventory('linux'), shared: inventory('common') };
		}
	};
	const outcome = await qualify({ changes: watched }, (world) => {
		const names = namesOf(world);
		for (const holds of [
			buildsInItsCopies,
			provesInEachLua,
			ownsEachProgram,
			asksForTheModules,
			keepsItsProofs
		])
			holds(world, names);
	});
	assert.deepEqual(outcome, { status: 0, said: RECEIPTS, failed: [] });
});

linux('one family may be proved alone, another name is none', async () => {
	for (const [family, line] of [
		['ownership', RECEIPTS[1]],
		['allocation', RECEIPTS[2]]
	]) {
		const { said } = await qualify({ options: { family } }, ({ started }) =>
			assert.equal(started.filter((phase) => FIXTURES[stepOf(phase)]).length, 2)
		);
		assert.deepEqual(said, [RECEIPTS[0], line]);
	}
	for (const family of ['other', 'toString', null])
		await refuses('source-admission', { options: { family } });
});

linux('a run without its commit, its root or its private place starts nothing', async () => {
	const nothing = ({ started }) => assert.equal(started.length, 0);
	for (const environment of [
		{ ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: undefined },
		{ ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: `${HEAD}0` },
		{ ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: `x${HEAD}` }
	])
		await refuses('source-admission', { environment, act: nothing });
	const given = { act: nothing };
	for (const root of ['relative', path.join(ROOT, 'package.json')])
		await refuses('source-admission', { ...given, options: { root } });
	const link = {};
	await refuses('source-admission', {
		...given,
		prepare: ({ temporary }) => fs.symlinkSync(ROOT, (link.root = path.join(temporary, 'link'))),
		options: {
			get root() {
				return link.root;
			}
		}
	});
	await refuses('source-admission', {
		...given,
		prepare: ({ temporary }) => fs.chmodSync(temporary, 0o750)
	});
});

linux('a program that fails stops the run, and is named with its last words', async () => {
	const answered = (step, answer) => ({ changes: { [step]: () => answer } });
	for (const [phase, step, answer, command] of [
		[
			'source-admission',
			'head',
			{ status: 1, stderr: ' no\n  repository \n' },
			'git exit 1; stderr: no | repository'
		],
		['source-admission', 'clone', { status: null, signal: 'SIGKILL' }, 'git signal SIGKILL'],
		['working-tree-snapshot', 'snapshot', { error: { code: 'late' } }, 'python3 error late'],
		['canonical-native-build', 'build', { status: 2 }, `${path.basename(BASH)} exit 2`],
		['native-capture-completion-build', 'compile', { status: 1 }, 'cc exit 1'],
		[
			'actual-native-capture-completion',
			'capture',
			{ status: null },
			'native-capture-completion exit null'
		],
		['actual-ownership-luajit', 'version', { status: 1 }, 'luajit exit 1']
	])
		await refuses(phase, answered(step, answer), { command });
	for (const answer of [{ stdout: HEAD }, { stdout: `${HEAD}\n`, stderr: 'x' }])
		await refuses('source-admission', answered('head', answer));
	// These end by themselves with a failure: their own words are then refused.
	for (const [phase, step, stdout] of [
		['actual-native-capture-completion', 'capture', CAPTURED],
		['actual-native-namespace-cleanup', 'namespace', CLEANED],
		['actual-native-openssl-byte-input-luajit', 'digest', DIGESTED]
	]) {
		await refuses(phase, answered(step, { status: 1, stdout }));
		await refuses(phase, answered(step, { stdout: 'other\n' }));
		await refuses(phase, answered(step, { stdout, stderr: 'warning' }));
	}
	for (const version of [{ stdout: 'Lua 5.4.6\n' }, { stdout: 'a LuaJIT 2.1\n' }])
		await refuses('actual-ownership-luajit', answered('version', version));
	const other = ({ command }) =>
		command.endsWith('lua5.4') ? { stdout: 'Lua 5.3.6\n' } : undefined;
	await refuses('actual-ownership-lua5.4', { changes: { version: other } });
});

linux('a family that fails is told, and the others are still proved', async () => {
	const broken = proved('ownership').replace('PASS native healthy', 'FAIL native healthy');
	const outcome = await qualify(
		{
			changes: {
				ownership: ({ env }) =>
					env.ERGOPTI_HTTP_TEST_LUA.endsWith('luajit') ? { status: 1, stdout: broken } : undefined
			}
		},
		(world) => {
			const kept = JSON.parse(
				fs.readFileSync(path.join(world.work(), 'QUALIFICATION.json'), 'utf8')
			);
			assert.equal(kept.component_status, 'failed');
			const told = kept.phases
				.filter(({ fixture }) => FIXTURES[fixture])
				.map(({ status, exit, admitted_checks }) => [status, exit, admitted_checks]);
			assert.deepEqual(told, [
				['failed', 1, 0],
				['passed', 0, 12],
				['passed', 0, 12],
				['passed', 0, 12]
			]);
		}
	);
	assert.deepEqual([outcome.status, outcome.said], [1, [RECEIPTS[0], RECEIPTS[2]]]);
	assert.equal(outcome.failed.length, 1);
	assert.ok(
		outcome.failed[0].startsWith(
			'[FAIL] Linux updater temporary ownership luajit: native prerequisites or original assertions failed; private evidence retained. exit 1; failed: healthy preserves regular ownership ('
		),
		outcome.failed[0]
	);
});

linux('a stop ends the run at once, and what is held stays', async () => {
	for (const name of ['SIGTERM', 'SIGINT'])
		await refuses('source-admission', {
			changes: { head: () => void process.emit(name) },
			act(world) {
				assert.deepEqual([world.stopped, world.started.length], [1, 1]);
				assert.ok(!process.listeners(name).some((one) => one.name === 'cancel'));
			}
		});
	await refuses('canonical-native-build', {
		changes: {
			build(_phase, world) {
				world.retained = true;
				process.emit('SIGTERM');
			}
		},
		act: (world) => assert.ok(fs.existsSync(path.join(world.work(), 'repository')))
	});
});

test('another system defers the qualification', async () => {
	assert.deepEqual(await elsewhere(RUNNER), {
		status: 0,
		said: ['[DEFERRED] Temporary updater native qualification requires Linux; no native receipt.']
	});
});
