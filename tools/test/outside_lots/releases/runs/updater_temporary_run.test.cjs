// tools/test/outside_lots/releases/runs/updater_temporary_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Updater Temporary Files Run Test
 * DESCRIPTION:
 * An update writes temporary files beside the user's own: the native run proves,
 * in both Lua, that it owns what it removes. This goes through the whole run with
 * doubles in place of the programs: what each is asked, what is kept, and that
 * nothing passes once an input, a tool or an answer is not the one expected.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const {
	ELF,
	ROOT,
	WRONG_SHELLS,
	altered,
	atTheEnd,
	changingOnce,
	copyInputs,
	inWorld,
	linked,
	moving,
	program,
	sha256
} = require('../../support/native_run_world.cjs');
const { bashExecutable } = require('../../../../lib/host/git-bash.cjs');
const { payloadInventory } = require('../../../run-linux-updater-archive-native.cjs');
const provider = require('../../../prepare-linux-lua54-native-provider.cjs');

const RUNNER = require.resolve('../../../run-linux-updater-temp-native.cjs');
const CANONICAL = '/var/tmp/ergopti-cloud-validation';
const HEAD = 'a'.repeat(40);
const DRIVER = 'apps/ergoptia/src/linux';
const HARDWARE = `${DRIVER}/tests/hardware`;
const NAMESPACE = 'core/run_native_artifact_cleanup_retry.py';
const CAPTURE = 'core/run_native_artifact_capture_completion.c';
const CRYPTO = 'run_openssl_byte_input_native.lua';
const DIGEST = `${DRIVER}/core/network/engine/openssl_digest.lua`;
const FIXTURES = {
	ownership: 'updater/run_updater_temp_ownership_receipts.py',
	allocation: 'updater/run_updater_temp_allocation_receipts.py'
};
const INPUTS = [
	'tools/build/stage-linux-network-runtime.py',
	'tools/lib/host/git_bash.py',
	'tools/test/run-linux-managed-http-phase.py',
	'tools/__init__.py',
	'tools/test/prepare-linux-updater-archive-snapshot.py',
	'tools/lib/host/git-bash.cjs',
	'tools/build/build-linux-native-output.sh',
	'tools/test/run-linux-managed-http-native.cjs',
	'tools/test/run-linux-updater-archive-native.cjs',
	'tools/test/run-linux-updater-temp-native.cjs',
	`${DRIVER}/updater/native/archive_publication.c`,
	`${DRIVER}/updater/native/archive_publication.h`,
	...[NAMESPACE, CAPTURE, CRYPTO].map((name) => `${HARDWARE}/${name}`),
	DIGEST,
	'tools/test/prepare-linux-lua54-native-provider.cjs',
	'tools/test/fixtures/lua54-provider-entry.c',
	...Object.values(FIXTURES).map((name) => `${HARDWARE}/${name}`)
];
const LIBRARY = `${DRIVER}/bin/libergopti_archive_publication.so`;
const BASH = bashExecutable();
const digestOf = (file) => sha256(fs.readFileSync(file));
const REFUSED = 'Temporary updater native admission or physical closure refused.';
const lines = (...all) => `${all.join('\n')}\n`;

const CAPTURED = lines(
	'PASS invalid literal component refuses before any native owner acquisition',
	'PASS missing component retains then closes exact acquired descriptors',
	'PASS non-directory component retains then closes exact acquired descriptors',
	'PASS completed reserve still refuses actual foreign namespace noise',
	'Native capture completion: 4 passed; 0 skipped; exact native retirement complete.'
);
const DIGESTED = lines(
	'PASS actual native SHA256 abc',
	'PASS actual native SHA256 one zero byte',
	'PASS actual native SHA256 empty',
	'SUMMARY 3 passed, 0 failed, 0 skipped'
);
const CLEANED = lines(
	JSON.stringify({
		schema_version: 1,
		state: 'native_namespace_conflicts_passed',
		passed: 5,
		failed: 0,
		skipped: 0,
		fixture_debt: 0,
		native_owner_debt: 0,
		cases: ['regular', 'hardlink', 'symlink', 'dangling', 'unexpected-basename'].map((name) => ({
			case: name,
			passed: true,
			same_owner: true,
			conflicts: 2,
			fixture_competitor_removed: true,
			native_descriptors_closed: true,
			native_disposed_once: true,
			sentinel_preserved: true,
			fixture_debt: 0
		}))
	})
);
const KINDS = ['regular', 'hardlink', 'symlink', 'dangling'];
const LABELS = {
	ownership: [
		...['checksum-http', 'publication-collision'].flatMap((step) =>
			KINDS.map((kind) => `${step} preserves ${kind} ownership`)
		),
		...['invalid-checksum', 'digest-mismatch', 'archive-http', 'healthy'].map(
			(step) => `${step} preserves regular ownership`
		)
	],
	allocation: ['update', 'release'].flatMap((step) =>
		['0', '3', 'None'].flatMap((limit) =>
			['True', 'False'].map((callback) => `${step}-limit-${limit}-callback-${callback}`)
		)
	)
};
const proved = (family) =>
	lines(
		...LABELS[family].map((label) => `PASS native ${label}`),
		`Native updater temporary ${family} receipts: 12 checks, 0 failures`
	);

/** The step of the run a started program is. */
function stepOf({ command, args }) {
	const name = path.basename(command);
	if (name === 'git')
		return args.includes('rev-parse') ? 'head' : args.includes('clone') ? 'clone' : 'checkout';
	if (name === 'cc') return 'compile';
	if (name === 'native-capture-completion') return 'capture';
	if (name === 'python3') {
		const script = path.basename(args[1]);
		if (script.startsWith('prepare-')) return 'snapshot';
		if (script === path.basename(NAMESPACE)) return 'namespace';
		return Object.keys(FIXTURES).find((family) => FIXTURES[family].endsWith(script));
	}
	if (name === 'luajit' || name === 'lua5.4') return args[0] === '-v' ? 'version' : 'digest';
	return 'build';
}

/** What each program lays down; `changes` replaces or completes a step. */
function programs(changes = {}) {
	const steps = {
		head: () => ({ stdout: `${HEAD}\n` }),
		clone({ args }) {
			copyInputs(INPUTS, args.at(-1));
			const shared = path.join(args.at(-1), 'apps/ergoptia/src/common');
			fs.mkdirSync(shared);
			fs.writeFileSync(path.join(shared, 'shared.lua'), 'return {}\n');
		},
		checkout() {},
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
		build: ({ cwd }) => void program(path.join(cwd, path.dirname(LIBRARY)), path.basename(LIBRARY)),
		compile({ args }) {
			const output = args[args.indexOf('-o') + 1];
			program(path.dirname(output), path.basename(output), 'capture');
		},
		capture: () => ({ stdout: CAPTURED }),
		namespace: () => ({ stdout: CLEANED }),
		digest: () => ({ stdout: DIGESTED }),
		version: ({ command }) =>
			command.endsWith('luajit') ? { stdout: 'LuaJIT 2.1\n' } : { stderr: 'Lua 5.4.6\n' },
		ownership: () => ({ stdout: proved('ownership') }),
		allocation: () => ({ stdout: proved('allocation') })
	};
	return (phase, world) => {
		const step = stepOf(phase);
		const answer = steps[step](phase, world);
		return changes[step] ? (changes[step](phase, world, answer) ?? answer) : answer;
	};
}

/** The provider of the native modules of Lua 5.4, which has its own tests. */
const lent = {
	cpath: '/provider/?.so',
	commit: 'c'.repeat(40),
	tree: 'd'.repeat(40),
	sha256: '2'.repeat(64),
	vendor: 'vendor'
};

/** Runs the whole qualification in its world. */
async function qualify(given = {}, act = () => {}) {
	const { changes, environment = {}, options = {}, prepare = () => {} } = given;
	let outcome;
	const canonical = fs.existsSync(CANONICAL);
	const { prepareLua54Provider: real } = provider;
	try {
		await inWorld(RUNNER, programs(changes), async (world) => {
			fs.chmodSync(world.temporary, 0o700);
			const tools = path.join(world.temporary, 'tools');
			for (const name of ['luajit', 'lua5.4', 'cc']) program(tools, name, name);
			Object.assign(world, { tools, checked: 0 });
			provider.prepareLua54Provider = async (asked) => {
				world.asked = asked;
				return { ...lent, current: () => (world.checked += 1), ...given.provider?.(world) };
			};
			world.environment = {
				PATH: `relative${path.delimiter}${tools}`,
				ERGOPTI_UPDATER_TEMP_NATIVE_WORK_ROOT: world.temporary,
				ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: HEAD,
				GIT_DIR: '/nowhere',
				LUA_PATH: '/nowhere',
				LUA_CPATH: '/nowhere',
				LD_PRELOAD: '/nowhere',
				LD_AUDIT: '/nowhere',
				KEPT: 'yes',
				...environment
			};
			prepare(world);
			const status = await world.runner.run({
				root: ROOT,
				environment: world.environment,
				log: (line) => world.said.push(line),
				error: (line) => world.failed.push(line),
				...options
			});
			outcome = { status, said: world.said, failed: world.failed };
			await act(world);
		});
	} finally {
		provider.prepareLua54Provider = real;
		if (!canonical && fs.existsSync(CANONICAL)) fs.rmdirSync(CANONICAL);
	}
	return outcome;
}

const RECEIPTS = [
	['namespace cleanup', 5],
	['temporary ownership', 24],
	['temporary allocation', 24]
].map(
	([name, count]) =>
		`[OK] Linux updater ${name}: SHA=${HEAD}; ${count} actual checks; 0 skipped; closure complete.`
);
const linux = (name, act) => test(name, { skip: process.platform !== 'linux' }, act);

/** The run stops in this phase, for this reason when one is told. */
async function refuses(phase, given, { reason = REFUSED, command = '' } = {}) {
	const { status, said, failed } = await qualify(given, given.act);
	assert.deepEqual([status, said, failed.length], [1, [], 1], failed.join());
	const start = `[FAIL] Linux updater temporary native ${phase}: admission or physical closure refused; private evidence retained.${command && ` Refused command: ${command}`} Refusal: `;
	assert.ok(failed[0].startsWith(start), failed[0]);
	const told = failed[0].slice(start.length).replace(/ at [\w.-]+\.cjs:\d+$/, '');
	if (reason instanceof RegExp) assert.match(told, reason);
	else assert.equal(told, reason);
}

linux('a green run proves both families in both Lua, and keeps its proofs', async () => {
	const watched = {
		namespace(_phase, world) {
			const inventory = (name) =>
				payloadInventory(path.join(world.work(), 'repository/apps/ergoptia/src', name), () => {});
			world.inventories = { driver: inventory('linux'), shared: inventory('common') };
		}
	};
	const outcome = await qualify({ changes: watched }, (world) => {
		const work = world.work();
		const at = (...names) => path.join(work, ...names);
		const inClone = (...names) => at('repository', ...names);
		const { started } = world;
		assert.deepEqual(started.map(stepOf), [
			...['head', 'clone', 'checkout', 'snapshot', 'build', 'compile', 'capture', 'namespace'],
			...['digest', 'digest'],
			...['ownership', 'allocation'].flatMap((family) => ['version', family, 'version', family])
		]);
		const [head, clone, checkout, snapshot, build, compile, capture, namespace, ...rest] = started;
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
		const [source, bin] = ['updater/native', 'bin'].map((name) => inClone(DRIVER, name));
		const [cc, luajit, lua] = ['cc', 'luajit', 'lua5.4'].map((name) =>
			fs.realpathSync(path.join(world.tools, name))
		);
		assert.deepEqual(
			[build.command, build.args],
			[
				BASH,
				[
					inClone('tools/build/build-linux-native-output.sh'),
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
		const library = sha256(Buffer.concat([ELF, Buffer.from('x')]));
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
		const { child, current, env, ...asked } = world.asked;
		assert.deepEqual(asked, { work, lua54: lua, compiler: cc, sourceRoot: at('repository') });
		assert.deepEqual([typeof child, typeof current, env.KEPT], ['function', 'function', 'yes']);
		assert.ok(world.checked > 10, 'the lent modules are held to their digest throughout');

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
		const wanted = {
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

linux('the modules of LuaJIT are the ones given', async () => {
	const { status } = await qualify(
		{ environment: { ERGOPTI_NATIVE_LUA_CPATH: '/jit/?.so' } },
		({ started }) => {
			const uses = (step) =>
				started.filter((phase) => stepOf(phase) === step).map(({ env }) => env.LUA_CPATH);
			for (const step of ['digest', 'ownership', 'allocation'])
				assert.deepEqual(uses(step), ['/jit/?.so', lent.cpath], step);
			assert.deepEqual(uses('namespace'), [undefined]);
		}
	);
	assert.equal(status, 0);
	for (const odd of ['/a\nb', '/a\rb', '/a\0b', 7])
		await refuses('actual-native-openssl-byte-input-luajit', {
			environment: { ERGOPTI_NATIVE_LUA_CPATH: odd }
		});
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

test(
	'the place of a run is ours alone, and never made for the caller',
	{ skip: process.platform !== 'linux' },
	() => {
		const { temporaryWorkRoot } = require(RUNNER);
		const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'ergopti-work-root-'));
		const select = (place) => temporaryWorkRoot({ ERGOPTI_UPDATER_TEMP_NATIVE_WORK_ROOT: place });
		const refusal = { message: REFUSED };
		try {
			assert.equal(select(folder), folder);
			assert.equal(select(`${folder}/`), folder);
			for (const mode of [0o710, 0o701, 0o1700, 0o500]) {
				fs.chmodSync(folder, mode);
				assert.throws(() => select(folder), refusal, mode.toString(8));
			}
			fs.chmodSync(folder, 0o700);
			fs.writeFileSync(path.join(folder, 'file'), '', { mode: 0o700 });
			assert.throws(() => select(path.join(folder, 'file')), refusal);
			fs.symlinkSync(folder, path.join(folder, 'link'));
			assert.throws(() => select(path.join(folder, 'link')), refusal);
			assert.throws(() => select(`${folder}\0`), refusal);
			const { getuid } = process;
			process.getuid = () => getuid.call(process) + 1;
			try {
				assert.throws(() => select(folder), refusal);
			} finally {
				process.getuid = getuid;
			}
		} finally {
			fs.rmSync(folder, { recursive: true, force: true });
		}
	}
);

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

linux('the sources are the ones of the commit, to the end', async () => {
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
	const more = (step, ...file) => ({
		changes: {
			[step]: (_phase, world) =>
				fs.appendFileSync(path.join(world.work(), 'repository', ...file), '/* */')
		}
	});
	await refuses('working-tree-snapshot', more('snapshot', INPUTS[0]));
	// Whatever moves in the clone, the next step sees it.
	for (const [phase, step] of [
		['native-capture-completion-build', 'compile'],
		['actual-native-capture-completion', 'capture'],
		['actual-native-namespace-cleanup', 'namespace'],
		['actual-native-openssl-byte-input-luajit', 'digest'],
		['actual-ownership-luajit', 'ownership']
	])
		for (const file of [LIBRARY, 'apps/ergoptia/src/common/shared.lua', `${HARDWARE}/${CRYPTO}`])
			await refuses(phase, more(step, file));
	await refuses('working-tree-snapshot', {
		changes: {
			snapshot: (_phase, world) =>
				void program(
					path.join(world.work(), 'repository', path.dirname(LIBRARY)),
					path.basename(LIBRARY)
				)
		}
	});
});

linux('the tools of the run are programs, and stay the same', async () => {
	const tool = (name, act) => ({ prepare: ({ tools }) => act(path.join(tools, name)) });
	for (const name of ['cc', 'luajit', 'lua5.4']) {
		await refuses(
			'working-tree-snapshot',
			tool(name, (file) => fs.rmSync(file))
		);
		await refuses(
			'working-tree-snapshot',
			tool(name, (file) => fs.writeFileSync(file, 'text'))
		);
		await refuses(
			'working-tree-snapshot',
			tool(name, (file) => fs.chmodSync(file, 0o644))
		);
		await refuses('canonical-native-build', {
			changes: { build: (_phase, { tools }) => fs.appendFileSync(path.join(tools, name), 'more') }
		});
	}
	await refuses('canonical-native-build', {
		changes: { build: ({ cwd }) => fs.writeFileSync(path.join(cwd, LIBRARY), 'text') }
	});
	await refuses('native-capture-completion-build', {
		changes: { compile: ({ args }) => fs.writeFileSync(args.at(-1), 'text') }
	});
	await refuses('actual-native-capture-completion', {
		changes: { capture: ({ command }) => fs.appendFileSync(command, 'more') }
	});
	for (const CC of ['c\nc', 'missing', '/nowhere/cc'])
		await refuses('working-tree-snapshot', { environment: { CC } });
	const named = await qualify({
		prepare: (world) => (world.environment.CC = path.join(world.tools, 'cc'))
	});
	assert.equal(named.status, 0, 'a compiler may be named by its path');
});

linux('lent modules that changed stop the run', async () => {
	await refuses(
		'genuine-lua54-provider-preparation',
		{
			provider: () => ({
				current() {
					throw new Error('the modules moved');
				}
			})
		},
		{ reason: 'the modules moved' }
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
	const { platform } = process;
	const said = [];
	Object.defineProperty(process, 'platform', { value: 'darwin' });
	try {
		assert.equal(await require(RUNNER).run({ log: (line) => said.push(line) }), 0);
	} finally {
		Object.defineProperty(process, 'platform', { value: platform });
	}
	assert.deepEqual(said, [
		'[DEFERRED] Temporary updater native qualification requires Linux; no native receipt.'
	]);
});

test(
	'the command counts a receipt, or runs one family',
	{ skip: process.platform !== 'linux' },
	() => {
		const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-temporary-evidence-'));
		const at = (name) => path.join(folder, name);
		const command = (...words) => {
			const env = { ...process.env, ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: '' };
			const answer = spawnSync(process.execPath, [RUNNER, ...words], { encoding: 'utf8', env });
			return [answer.status, answer.stdout, answer.stderr];
		};
		const [cleanup, ownership, allocation] = RECEIPTS.map((line) => `${line}\n`);
		try {
			fs.writeFileSync(at('ownership'), cleanup + ownership);
			fs.writeFileSync(at('allocation'), cleanup + allocation);
			fs.symlinkSync(at('ownership'), at('link'));
			fs.writeFileSync(at('long'), (cleanup + ownership).padEnd(4097));
			for (const [family, name, count] of [
				['namespace', 'ownership', 5],
				['ownership', 'ownership', 24],
				['allocation', 'allocation', 24]
			])
				assert.deepEqual(command('--evidence', family, at(name), HEAD), [0, `${count}\n`, '']);
			const refused = [1, '', '[FAIL] Temporary updater evidence refused.\n'];
			for (const words of [
				['allocation', at('ownership'), HEAD],
				['ownership', at('ownership'), 'b'.repeat(40)],
				['ownership', at('ownership'), HEAD, 'more'],
				['ownership', at('link'), HEAD],
				['ownership', at('long'), HEAD],
				['ownership', at('none'), HEAD],
				['ownership', folder, HEAD]
			])
				assert.deepEqual(command('--evidence', ...words), refused, words.join(' '));
			const wrong = [1, '', '[FAIL] Temporary updater native arguments refused.\n'];
			for (const words of [
				['--fixture'],
				['--other', 'ownership'],
				['--fixture', 'ownership', 'more'],
				['x']
			])
				assert.deepEqual(command(...words), wrong, words.join(' '));
			for (const words of [[], ['--fixture', 'ownership']]) {
				const [status, stdout, stderr] = command(...words);
				assert.deepEqual([status, stdout], [1, '']);
				assert.match(stderr, /^\[FAIL\] Linux updater temporary native source-admission: /);
			}
		} finally {
			fs.rmSync(folder, { recursive: true, force: true });
		}
	}
);

linux('a link never stands for a file of the run', async () => {
	const inWork = (step, ...names) => ({
		changes: { [step]: (_phase, world) => void linked(path.join(world.work(), ...names)) }
	});
	await refuses('working-tree-snapshot', inWork('snapshot', 'repository', INPUTS[0]));
	await refuses('native-capture-completion-build', inWork('compile', 'native-capture-completion'));
	await refuses('canonical-native-build', inWork('build', 'repository', LIBRARY));
	for (const name of ['cc', 'luajit', 'lua5.4'])
		await refuses('canonical-native-build', {
			changes: { build: (_phase, { tools }) => void linked(path.join(tools, name)) }
		});
	for (const [name, spoil] of [
		['cc', (file) => fs.chmodSync(file, 0o644)],
		['luajit', (file) => fs.chmodSync(file, 0o644)]
	])
		await refuses(
			'canonical-native-build',
			{ changes: { build: (_phase, { tools }) => void spoil(path.join(tools, name)) } },
			{ reason: /^EACCES/ }
		);
	await refuses(
		'native-capture-completion-build',
		{
			changes: {
				compile: (_phase, world) =>
					void fs.chmodSync(path.join(world.work(), 'native-capture-completion'), 0o644)
			}
		},
		{ reason: /^EACCES/ }
	);
	// A tool that is a link is the program it leads to.
	const { status } = await qualify(
		{
			prepare({ tools }) {
				const real = program(path.join(tools, 'real'), 'luajit', 'luajit');
				fs.rmSync(path.join(tools, 'luajit'));
				fs.symlinkSync(real, path.join(tools, 'luajit'));
			}
		},
		({ started }) => assert.ok(started.some(({ command }) => command.endsWith('real/luajit')))
	);
	assert.equal(status, 0);
	for (const step of [undefined, 'head'])
		await moving(INPUTS[3], async (other) => {
			const link = (world) => {
				other.file = path.join(world.temporary, 'link');
				fs.symlinkSync(path.join(ROOT, INPUTS[3]), other.file);
			};
			await refuses(
				'source-admission',
				step ? { changes: { [step]: (_phase, world) => void link(world) } } : { prepare: link }
			);
		});
});

linux('a source that moves in the repository stops the run before its next program', async () => {
	for (const [step, phase] of [
		['head', 'source-admission'],
		['snapshot', 'working-tree-snapshot'],
		['namespace', 'actual-native-namespace-cleanup'],
		['ownership', 'actual-ownership-luajit']
	])
		await moving(INPUTS[1], (other) =>
			refuses(phase, {
				changes: { [step]: (_phase, world) => void (other.file = altered(INPUTS[1], world)) },
				act: ({ started }) => assert.equal(stepOf(started.at(-1)), step)
			})
		);
	await changingOnce(INPUTS[3], () =>
		refuses('source-admission', { act: ({ started }) => assert.equal(started.length, 0) })
	);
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
			copyInputs(INPUTS, other.root);
		},
		options: {
			get root() {
				return other.root;
			}
		}
	});
});

linux('the shell, the compiler and the modules named are ones that exist', async () => {
	const host = require('../../../../lib/host/git-bash.cjs');
	const real = host.bashExecutable;
	try {
		for (const [shell, reason = REFUSED] of WRONG_SHELLS)
			await refuses(
				'working-tree-snapshot',
				{ prepare: ({ temporary }) => (host.bashExecutable = () => shell(temporary)) },
				{ reason }
			);
	} finally {
		host.bashExecutable = real;
	}
	// A name with a line end is refused even when such a program exists.
	for (const end of ['\n', '\r'])
		await refuses('working-tree-snapshot', {
			prepare(world) {
				program(world.tools, `cc${end}`);
				world.environment.CC = `cc${end}`;
			}
		});
	await qualify({ environment: { PATH: '' } }, ({ failed, started }) => {
		assert.ok(started.length > 3);
		assert.ok(failed.length <= 1);
	});
});

linux('proofs already there are not the ones of the run', () =>
	refuses(
		'actual-allocation-lua5.4',
		{
			changes: {
				allocation: (_phase, world) =>
					void fs.writeFileSync(path.join(world.work(), 'QUALIFICATION.json'), '')
			}
		},
		{ reason: /^EEXIST/ }
	)
);

linux('the time of the run ends at its very last instant', () =>
	atTheEnd((late) =>
		refuses('source-admission', { changes: { head: () => void late(1200000000000n) } })
	)
);

linux('the evidence is one plain file that stays as it was read', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-temporary-facts-'));
	const at = (name) => path.join(folder, name);
	const [cleanup, ownership] = RECEIPTS.map((line) => `${line}\n`);
	fs.writeFileSync(at('log'), cleanup + ownership);
	/** Counts the log while its facts change between its two looks at it. */
	const count = (change) => {
		fs.writeFileSync(
			at('change.cjs'),
			`const fs = require('node:fs');
const { lstatSync } = fs;
let seen = 0;
fs.lstatSync = (name, ...rest) => {
	const fact = lstatSync(name, ...rest);
	if (name !== ${JSON.stringify(at('log'))}) return fact;
	seen += 1;
	const made = Object.assign(Object.create(Object.getPrototypeOf(fact)), fact);
	(${change})(made, seen);
	return made;
};
`
		);
		const words = [
			'--require',
			at('change.cjs'),
			RUNNER,
			'--evidence',
			'ownership',
			at('log'),
			HEAD
		];
		return spawnSync(process.execPath, words, { encoding: 'utf8' }).stdout;
	};
	try {
		assert.equal(count('() => {}'), '24\n');
		for (const field of ['dev', 'ino', 'size', 'mode', 'uid', 'nlink'])
			assert.equal(count(`(fact, seen) => { if (seen === 2) fact.${field} += 1n; }`), '', field);
		assert.equal(count('(fact, seen) => { if (seen === 2) fact.isFile = () => false; }'), '');
		assert.equal(count('(fact) => { fact.size += 1n; }'), '', 'all of it was read');
		assert.equal(count('(fact) => { fact.isFile = () => false; }'), '');
		fs.writeFileSync(at('other'), `${ownership}${cleanup}`);
		const { evidenceCount } = require(RUNNER);
		const text = cleanup + ownership;
		assert.equal(evidenceCount('namespace', text, HEAD), 5);
		for (const [family, words, head] of [
			['namespace', ownership + cleanup, HEAD],
			['namespace', cleanup, HEAD],
			['other', text, HEAD],
			['toString', text, HEAD],
			['ownership', text.replaceAll(HEAD, 'undefined'), undefined],
			['ownership', text.replaceAll(HEAD, `${HEAD}a`), `${HEAD}a`],
			['ownership', text.replaceAll(HEAD, `x${HEAD}`), `x${HEAD}`]
		])
			assert.throws(() => evidenceCount(family, words, head), { message: REFUSED });
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('only the five conflicts, each settled, give credit', () => {
	const { namespaceReceipt } = require(RUNNER);
	const told = (row) =>
		namespaceReceipt({
			status: 0,
			signal: null,
			error: null,
			stdout: typeof row === 'string' ? row : `${JSON.stringify(row)}\n`,
			stderr: ''
		});
	const good = JSON.parse(CLEANED);
	assert.equal(told(good), true);
	for (const field of ['schema_version', 'state', 'passed', 'failed', 'skipped', 'fixture_debt'])
		assert.equal(told({ ...good, [field]: 9 }), false, field);
	const [first, ...others] = good.cases;
	for (const row of [
		{ ...good, native_owner_debt: 1 },
		{ ...good, more: 1 },
		{ ...good, cases: {} },
		{ ...good, cases: others },
		{ ...good, cases: [...good.cases, first] },
		{ ...good, cases: [null, ...others] },
		{ ...good, cases: [[], ...others] },
		{ ...good, cases: ['x', ...others] },
		{ ...good, cases: [{ ...first, more: 1 }, ...others] },
		...Object.keys(first).map((field) => ({
			...good,
			cases: [{ ...first, [field]: 'other' }, ...others]
		})),
		null,
		7,
		[],
		`${CLEANED}\n`,
		CLEANED.trimEnd(),
		`{\n${CLEANED.slice(1)}`,
		'text\n'
	])
		assert.equal(told(row), false, JSON.stringify(row));
	assert.equal(namespaceReceipt({ status: 0, signal: null, stdout: 7, stderr: '' }), false);
});
