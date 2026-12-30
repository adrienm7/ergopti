// tools/test/outside_lots/support/updater_temporary_world.cjs

/**
 * ==============================================================================
 * MODULE: World Of The Temporary Files Run
 * DESCRIPTION:
 * What each program of the native run of the temporary files answers and lays down when
 * it passed: a case changes one of them and sees the run stop.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { ROOT, copyInputs, inWorld, program, repo } = require('./native_run_world.cjs');
const provider = require('../../prepare-linux-lua54-native-provider.cjs');

const RUNNER = require.resolve('../../run-linux-updater-temp-native.cjs');

const CANONICAL = '/var/tmp/ergopti-cloud-validation';

const HEAD = 'a'.repeat(40);

const DRIVER = repo('{ergoptia.linux}');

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
	repo('{tools.build}/stage-linux-network-runtime.py'),
	repo('{tools.lib}/host/git_bash.py'),
	repo('{tools.test}/run-linux-managed-http-phase.py'),
	repo('{tools}/__init__.py'),
	repo('{tools.test}/prepare-linux-updater-archive-snapshot.py'),
	repo('{tools.lib}/host/git-bash.cjs'),
	repo('{tools.build}/build-linux-native-output.sh'),
	repo('{tools.test}/run-linux-managed-http-native.cjs'),
	repo('{tools.test}/run-linux-updater-archive-native.cjs'),
	repo('{tools.test}/run-linux-updater-temp-native.cjs'),
	`${DRIVER}/updater/native/archive_publication.c`,
	`${DRIVER}/updater/native/archive_publication.h`,
	...[NAMESPACE, CAPTURE, CRYPTO].map((name) => `${HARDWARE}/${name}`),
	DIGEST,
	repo('{tools.test}/prepare-linux-lua54-native-provider.cjs'),
	repo('{tools.test}/fixtures/lua54-provider-entry.c'),
	...Object.values(FIXTURES).map((name) => `${HARDWARE}/${name}`)
];

const LIBRARY = `${DRIVER}/bin/libergopti_archive_publication.so`;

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
			const shared = path.join(args.at(-1), repo('{ergoptia.shared}'));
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

module.exports = {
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
	REFUSED,
	RUNNER,
	lent,
	proved,
	qualify,
	refuses,
	stepOf
};
