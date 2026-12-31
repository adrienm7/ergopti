// tools/test/outside_lots/releases/runs/linux_source_controls.test.cjs

/**
 * ==============================================================================
 * MODULE: Archive Source Controls Run Test
 * DESCRIPTION:
 * Four groups of controls guard the sources of the Linux updater before its
 * native proofs. This goes through their run with a double in place of the
 * process owner: each group is asked with the admitted copies, and no other
 * answer, source or shell than the admitted ones gives credit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const {
	ROOT,
	atTheEnd,
	inWorld,
	linux,
	movedPlaces,
	pipe,
	planting,
	program,
	repo,
	sha256,
	whenTouched
} = require('../../support/native_run_world.cjs');
const host = require('../../../../lib/host/git-bash.cjs');
const { elsewhere } = require('../../support/updater_run_cases.cjs');

const RUNNER = require.resolve('../../../run-linux-archive-source-controls.cjs');
const { receipt } = require(RUNNER);
const OWNER = repo('{tools.build}/stage-linux-network-runtime.py');
const WORKER = repo('{tools.test}/run-linux-managed-http-phase.py');
const FIXTURES = repo('{tools.test}/fixtures');
const GROUPS = {
	crypto: [`${FIXTURES}/linux-explicit-crypto-staging.py`, OWNER],
	parents: [`${FIXTURES}/linux-native-bin-parents.py`, repo('{ergoptia.linux}/install.sh')],
	snapshot: [
		repo('{tools.test}/test-linux-updater-archive-snapshot.py'),
		repo('{tools.test}/prepare-linux-updater-archive-snapshot.py')
	],
	connect: [
		`${FIXTURES}/linux-connect-terminal-protocol.py`,
		repo('{ergoptia.linux}/tests/hardware/core/run_managed_http_native.py')
	]
};
const INPUTS = [
	...new Set([
		repo('{tools.lib}/host/git_bash.py'),
		repo('{tools}/__init__.py'),
		WORKER,
		...Object.values(GROUPS).flat()
	])
];
const digestOf = (file) => sha256(fs.readFileSync(path.join(ROOT, file)));
const TOLD = {
	crypto: [
		'PASS missing descriptor refuses',
		'PASS invalid descriptor refuses',
		'PASS implicit transitive crypto is insufficient',
		'PASS relative metadata library path refuses',
		'PASS wrong native SONAME refuses',
		'PASS absent SONAME refuses',
		'PASS ambiguous SONAME refuses',
		'PASS explicit actual-metadata root is retained independently of curl',
		'8 PASS, 0 FAIL, 0 SKIP; controlled metadata only'
	],
	parents: [
		'PASS checkout source bin symlink',
		'PASS release payload bin symlink',
		'PASS installed bin symlink',
		'PASS ordinary recovery',
		'4 PASS, 0 FAIL, 0 SKIP; filesystem guard only'
	],
	snapshot: ['Archive snapshot controls: 5 passed; 0 skipped.'],
	connect: ['CONNECT terminal protocol controls: 9 passed; 0 skipped; modeled socket/select only.']
};
const told = (kind) => `${TOLD[kind].join('\n')}\n`;
const SAID = [
	'[OK] Linux archive source crypto: 8 controls passed; 0 skipped; controlled metadata only.',
	'[OK] Linux archive source bin parents: 4 controls passed; 0 skipped; filesystem guards only.',
	'[OK] Linux archive snapshot: 5 controls passed; 0 skipped; actual private Git snapshots only.',
	'[OK] Linux CONNECT terminal protocol: 9 controls passed; 0 skipped; modeled socket/select only.'
];
const REFUSED = '[FAIL] Archive source controls refused; private source/phase evidence retained.';

/** Runs the controls in their world; `changes` replaces what a group does. */
async function control(given = {}, act = () => {}) {
	const { changes = {}, environment = { KEPT: 'yes' }, prepare = () => {}, options = {} } = given;
	const { bashExecutable } = host;
	let outcome;
	const answer = (phase, world) =>
		changes[phase.label]?.(phase, world) ?? { stdout: told(phase.label) };
	await inWorld(RUNNER, answer, async (world) => {
		world.bash = program(path.join(world.temporary, 'shell'), 'bash', 'shell');
		host.bashExecutable = () => world.bash;
		// Loaded anew, so that it takes the shell of the case.
		delete require.cache[RUNNER];
		const { run } = require(RUNNER);
		world.moved = {};
		const back = movedPlaces((name) => world.moved[name] ?? name);
		try {
			await prepare(world);
			const status = await run({
				environment,
				log: (line) => world.said.push(line),
				error: (line) => world.failed.push(line),
				...options
			});
			outcome = { status, said: world.said, failed: world.failed };
		} finally {
			back();
			host.bashExecutable = bashExecutable;
		}
		await act(world);
	});
	return outcome;
}
/** No group gives credit; as many as told were started. */
const refuses = async (given, started) =>
	assert.deepEqual(
		await control(given, (world) => {
			if (started !== undefined) assert.equal(world.started.length, started);
			given.act?.(world);
		}),
		{ status: 1, said: [], failed: [REFUSED] }
	);

linux('each group is asked with the copies of the run', async () => {
	const outcome = await control({}, (world) => {
		const work = world.work();
		const copy = (file) => path.join(work, 'source', file);
		const [bash, bashSha] = [path.join(work, 'bin/bash'), sha256(fs.readFileSync(world.bash))];
		const [, archive] = GROUPS.snapshot;
		const [connect, http] = GROUPS.connect;
		assert.deepEqual(
			world.started.map(({ label, args }) => [label, args]),
			[
				['crypto', ['-B', ...GROUPS.crypto.map(copy)]],
				['parents', ['-B', ...GROUPS.parents.map(copy), bash, bashSha]],
				['snapshot', ['-B', ...GROUPS.snapshot.map(copy), digestOf(archive)]],
				[
					'connect',
					[
						...['-B', copy(connect), '--fixture', copy(http)],
						...['--expected-fixture-sha256', digestOf(http)]
					]
				]
			]
		);
		for (const phase of world.started) {
			const { gateDeadline, env, ...owned } = phase;
			assert.deepEqual(env, {
				KEPT: 'yes',
				PYTHONDONTWRITEBYTECODE: '1',
				LC_ALL: 'C.UTF-8'
			});
			assert.deepEqual(owned, {
				command: 'python3',
				args: phase.args,
				cwd: path.join(work, 'source'),
				work,
				label: phase.label,
				worker: copy(WORKER),
				owner: copy(OWNER),
				ownerSha: digestOf(OWNER),
				kind: 'command',
				budgetMs: phase.label === 'snapshot' ? 60000 : 30000
			});
			const left = Number(gateDeadline - process.hrtime.bigint()) / 1e9;
			assert.ok(left > 60 && left <= 90, 'the whole run has ninety seconds');
		}
		for (const [name, mode] of [
			['', 0o700],
			['bin', 0o700],
			['bin/bash', 0o700],
			['source/tools/test', 0o700],
			...INPUTS.map((file) => [`source/${file}`, 0o600])
		])
			assert.equal(fs.statSync(path.join(work, name)).mode & 0o777, mode, name);
		for (const file of INPUTS) assert.equal(sha256(fs.readFileSync(copy(file))), digestOf(file));
		for (const name of ['SIGTERM', 'SIGINT'])
			assert.ok(!process.listeners(name).some((one) => one.name === 'cancel'));
	});
	assert.deepEqual(outcome, { status: 0, said: SAID, failed: [] });
});

test('a group gives credit by its exact words, and nothing else', () => {
	const result = (stdout, more) => ({ status: 0, signal: null, stdout, stderr: '', ...more });
	for (const kind of Object.keys(TOLD)) {
		assert.equal(receipt(kind, result(told(kind))), true, kind);
		assert.equal(receipt(kind, result(told(kind), { signal: undefined })), true);
		for (const odd of [
			undefined,
			result(told(kind).trimEnd()),
			result(`${told(kind)}more\n`),
			result([told(kind)]),
			result(told(kind), { status: 1 }),
			result(told(kind), { signal: 'SIGTERM' }),
			result(told(kind), { stderr: 'x' }),
			result(told(kind), { error: 'late' })
		])
			assert.equal(receipt(kind, odd), false);
	}
	assert.equal(receipt('toString', result('')), false);
	assert.equal(receipt('other', result('')), false);
});

linux('a group that refuses stops the run', async () => {
	for (const [index, label] of Object.keys(TOLD).entries())
		await refuses({ changes: { [label]: () => ({ stdout: 'other\n' }) } }, index + 1);
});

linux('the sources are the admitted ones, before and after', async () => {
	const written = (world, name, bytes) => {
		const file = path.join(world.temporary, name);
		fs.writeFileSync(file, bytes);
		return file;
	};
	for (const file of INPUTS) {
		const place = path.join(ROOT, file);
		const bytes = Buffer.concat([fs.readFileSync(place), Buffer.from('\n')]);
		await refuses(
			{
				changes: {
					connect(_phase, world) {
						world.moved[place] = written(world, 'moved', bytes);
					}
				}
			},
			4
		);
		await refuses(
			{
				changes: {
					connect: (_phase, world) =>
						void fs.appendFileSync(path.join(world.work(), 'source', file), 'more')
				}
			},
			4
		);
	}
	const first = path.join(ROOT, INPUTS[0]);
	await refuses(
		{
			prepare({ temporary, moved }) {
				moved[first] = path.join(temporary, 'link');
				fs.symlinkSync(first, moved[first]);
			}
		},
		0
	);
	await refuses({ prepare: ({ temporary, moved }) => void (moved[first] = temporary) }, 0);
	const bound = 8 * 1024 * 1024;
	const sized = (size) => ({
		prepare: (world) => void (world.moved[first] = written(world, 'big', Buffer.alloc(size)))
	});
	assert.equal((await control(sized(bound))).status, 0);
	await refuses(sized(bound + 1), 0);
	// Both proofs are of a known fixture and of a known snapshot helper.
	for (const [label, started] of [
		['snapshot', 2],
		['connect', 3]
	]) {
		const place = path.join(ROOT, GROUPS[label][1]);
		await refuses(
			{ prepare: (world) => void (world.moved[place] = written(world, 'other', 'other')) },
			started
		);
	}
	// It moves while it is copied.
	const { readFileSync } = fs;
	let reads = 0;
	try {
		await refuses(
			{
				prepare() {
					fs.readFileSync = (name, ...rest) =>
						name === first && ++reads > 1 ? Buffer.from('other') : readFileSync(name, ...rest);
				},
				act: () => (fs.readFileSync = readFileSync)
			},
			0
		);
	} finally {
		fs.readFileSync = readFileSync;
	}
});

linux('the shell the fixtures receive is one program, to the end', async () => {
	for (const spoil of [
		(world) => (world.bash = 'bash'),
		({ bash }) => fs.writeFileSync(bash, '#!/bin/sh'),
		({ bash }) => fs.chmodSync(bash, 0o644),
		({ bash }) => fs.rmSync(bash)
	])
		await refuses({ prepare: spoil }, 0);
	for (const place of [({ bash }) => bash, (world) => path.join(world.work(), 'bin/bash')])
		await refuses(
			{ changes: { connect: (_phase, world) => void fs.appendFileSync(place(world), 'more') } },
			4
		);
});

linux('a stop, a late end or a held program gives no credit', async () => {
	for (const name of ['SIGTERM', 'SIGINT'])
		await refuses(
			{
				changes: { crypto: () => void process.emit(name) },
				act: ({ stopped }) => assert.equal(stopped, 1)
			},
			1
		);
	await refuses({
		changes: { connect: (_phase, world) => void (world.retained = true) },
		act: () => assert.ok(process.listeners('SIGTERM').some((one) => one.name === 'cancel'))
	});
	const { bigint } = process.hrtime;
	process.hrtime.bigint = () => 0n;
	try {
		await refuses(
			{ changes: { crypto: () => void (process.hrtime.bigint = () => 90000000000n) } },
			1
		);
	} finally {
		process.hrtime.bigint = bigint;
	}
});

test('another system defers the controls', async () => {
	assert.deepEqual(await elsewhere(RUNNER), {
		status: 0,
		said: ['[DEFERRED] Archive source controls require Linux.']
	});
});

linux('the command ends as its run does', () => {
	const env = { ...process.env, PATH: '/nowhere' };
	const { status, stdout, stderr } = spawnSync(process.execPath, [RUNNER], {
		encoding: 'utf8',
		env
	});
	assert.deepEqual([status, stdout, stderr], [1, '', `${REFUSED}\n`]);
});

linux('a shell named from here is no absolute one', () =>
	refuses({ prepare: (world) => void (world.bash = path.relative(process.cwd(), world.bash)) }, 0)
);

linux('a pipe is no source, and a run that is over before it starts makes nothing', async () => {
	const place = path.join(ROOT, INPUTS[0]);
	await refuses(
		{
			prepare: ({ temporary, moved }) => void (moved[place] = pipe(path.join(temporary, 'pipe')))
		},
		0
	);
	const made = ({ temporary }) =>
		fs.readdirSync(temporary).filter((name) => name.startsWith('ergopti-archive-source'));
	await atTheEnd((late) => {
		const { bigint } = process.hrtime;
		process.hrtime.bigint = () => {
			late(90000000000n);
			return bigint();
		};
		return refuses({ act: (world) => assert.deepEqual(made(world), []) }, 0);
	});
	const { status } = await control(
		{ prepare: ({ temporary }) => fs.chmodSync(temporary, 0o2700) },
		(world) => assert.equal(fs.statSync(world.work()).mode & 0o7777, 0o700)
	);
	assert.equal(status, 0);
});

linux('a file planted where a copy goes is not taken for it', async () => {
	for (const name of [`source/${INPUTS[0]}`, 'bin/bash'])
		await planting(
			(place) => place.includes('ergopti-archive-source') && place.endsWith(`/${name}`),
			() => refuses({}, 0)
		);
});

linux('a time that ends before the first group, or during the last, gives no credit', async () => {
	const limit = 90000000000n;
	await atTheEnd((late) =>
		whenTouched(
			'writeFileSync',
			(place) => place.endsWith('/bin/bash'),
			() => late(limit),
			() => refuses({}, 0)
		)
	);
	await atTheEnd((late) => refuses({ changes: { connect: () => void late(limit) } }, 4));
});
