// tools/test/outside_lots/support/updater_archive_world.cjs

/**
 * ==============================================================================
 * MODULE: World Of The Updater Archive Run
 * DESCRIPTION:
 * What each program of the native run of an archive update answers and lays down when
 * it passed: a case changes one of them and sees the run stop.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { ROOT, copyInputs, inWorld, program, repo, sha256 } = require('./native_run_world.cjs');

const RUNNER = require.resolve('../../run-linux-updater-archive-native.cjs');

const HEAD = 'a'.repeat(40);

const BUILDER = repo('{tools.build}/build-linux-driver.sh');

const HARDWARE = repo('{ergoptia.linux}/tests/hardware');

const FIXTURES = ['updater/run_updater_archive_pipeline.py', 'updater/run_archive_pipeline.lua'];

const GUARDIAN = 'core/run_native_subreaper.py';

const BACKEND = 'linux/bin/libergopti_archive_publication.so';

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

module.exports = {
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
};
