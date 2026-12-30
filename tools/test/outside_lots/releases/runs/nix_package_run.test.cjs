// tools/test/outside_lots/releases/runs/nix_package_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Nix Package Run Test
 * DESCRIPTION:
 * The Nix package is what a NixOS user installs. The native run builds it from
 * the commit and the pinned nixpkgs, then starts the installed driver. This goes
 * through the whole run with doubles in place of Nix: what it is asked, what is
 * kept, and that nothing passes once an input or an answer is not the one expected.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const world = require('../../support/native_run_world.cjs');
const { ROOT, atTheEnd, changingOnce, inWorld, linked, movedPlaces, program, sha256 } = world;
const repoPaths = require('../../../../lib/repo-paths.cjs');

const RUNNER = require.resolve('../../../run-linux-nix-native.cjs');
const { COMMAND, HELP, LABELS, SUMMARY } = require(RUNNER);
const HEAD = 'a'.repeat(40);
const PROBE = 'tools/test/fixtures/linux-nix-installed-runtime.lua';
const INVENTORY = 'tools/test/run-linux-nix-git-inventory.py';
const NODE_OWNER = 'tools/test/run-linux-managed-http-native.cjs';
const WORKER = 'tools/test/run-linux-managed-http-phase.py';
const OWNER = 'tools/build/stage-linux-network-runtime.py';
const INPUTS = [WORKER, OWNER, 'tools/lib/host/git_bash.py', 'tools/__init__.py', PROBE, INVENTORY];
const TRACKED = [...INPUTS, NODE_OWNER, 'package.json'];
const PIN = JSON.parse(
	fs.readFileSync(path.join(repoPaths.abs('tools.build'), 'nix/nixpkgs-pin.json'), 'utf8')
);
const OUT = `/nix/store/${'b'.repeat(32)}-ergopti-1.0`;
const DERIVATION = `/nix/store/${'c'.repeat(32)}-ergopti-1.0.drv`;
const FLAKE = `git+file://${ROOT}?dir=tools/build/nix&rev=${HEAD}&shallow=1`;
const RUNTIME = LABELS.map((label) => `PASS ${label}\n`).join('');
const REFUSED =
	'[FAIL] Nix native source/build/runtime or physical closure refused; private inputs retained.';
const digestOf = (file) => sha256(fs.readFileSync(path.join(ROOT, file)));

const metadata = (change = {}) => ({
	locked: { rev: HEAD },
	locks: {
		root: 'root',
		nodes: {
			root: { inputs: { nixpkgs: 'pinned' } },
			pinned: { locked: { type: 'tarball', ...PIN } }
		}
	},
	...change
});

/** The step of the run a started program is. */
function stepOf({ command, args, env }) {
	if (command === '/usr/bin/git') return args.includes('status') ? 'status' : 'head';
	if (command === '/usr/bin/python3') return 'inventory';
	if (command.endsWith(COMMAND)) return env.LUA_INIT ? 'runtime' : 'help';
	if (args.includes('--version')) return 'version';
	return args.includes('build') ? 'build' : 'metadata';
}

/** Spools the followed files as the helper does. */
function spool({ args }, files = TRACKED) {
	fs.writeFileSync(args[3], files.map((file) => `${file}\0`).join(''), { mode: 0o600 });
	const { dev, ino, uid } = fs.lstatSync(args[3], { bigint: true });
	const receipt = {
		schema: 1,
		...{ dev: String(dev), ino: String(ino), uid: String(uid) },
		...{ mode: 0o600, nlink: 1 }
	};
	return { stdout: `${JSON.stringify(receipt)}\n` };
}

/** What each program answers; `changes` replaces a step, given how often it ran. */
function programs(changes = {}) {
	const steps = {
		head: () => ({ stdout: `${HEAD}\n` }),
		status: () => {},
		inventory: (phase) => spool(phase),
		version: () => ({ stdout: 'nix (Nix) 2.18.1\n' }),
		metadata: () => ({ stdout: JSON.stringify(metadata()) }),
		build: () => ({ stdout: JSON.stringify([{ drvPath: DERIVATION, outputs: { out: OUT } }]) }),
		help: () => ({ stdout: `started\n${HELP}` }),
		runtime: () => ({ stdout: RUNTIME })
	};
	const times = {};
	return (phase, inside) => {
		const step = stepOf(phase);
		times[step] = (times[step] ?? 0) + 1;
		return changes[step]?.(phase, inside, times[step]) ?? steps[step](phase, inside);
	};
}

/** Runs the whole admission in its world, with a store of its own. */
async function admit(given = {}, act = () => {}) {
	const { changes, environment = {}, options = {}, prepare = () => {} } = given;
	let outcome;
	await inWorld(RUNNER, programs(changes), async (inside) => {
		const system = path.join(inside.temporary, 'system');
		const place = (name) => path.join(system, name);
		for (const name of ['nix/store', 'nix/var/nix']) fs.mkdirSync(place(name), { recursive: true });
		program(place('usr/bin'), 'nix');
		program(place(`${OUT}/bin`), COMMAND);
		Object.assign(inside, { place, nix: place('usr/bin/nix') });
		inside.environment = {
			ERGOPTI_NIX_EXPECTED_HEAD: HEAD,
			TMPDIR: inside.temporary,
			LD_PRELOAD: '/nowhere',
			HTTPS_PROXY: 'private',
			...environment
		};
		const back = movedPlaces((name) =>
			/^\/(nix\/|usr\/bin\/nix$)/.test(name) ? place(name) : name
		);
		try {
			await prepare(inside);
			const status = await inside.runner.run({
				environment: inside.environment,
				log: (line) => inside.said.push(line),
				error: (line) => inside.failed.push(line),
				...options
			});
			outcome = { status, said: inside.said, failed: inside.failed };
		} finally {
			back();
		}
		await act(inside);
	});
	return outcome;
}

const linux = (name, act) => test(name, { skip: process.platform !== 'linux' }, act);

/** The annotation of the last program started, as the run tells it. */
function observed(checkpoint, boundary, facts = {}) {
	const { status = 0, signal = 'none', owner = 'none', retained = false } = facts;
	const line = `NIX_OWNED_PHASE_OBSERVATION checkpoint=${checkpoint} boundary=${boundary} status=${status} signal=${signal} owner_error=${owner} retained=${retained}`;
	return [line, `::error title=Nix native owned phase::${line}`];
}

/** The run stops at this checkpoint; `last` is what it tells of the last program. */
async function refuses(checkpoint, given = {}, last = []) {
	const { status, said, failed } = await admit(given, given.act);
	assert.deepEqual([status, said], [1, []]);
	assert.deepEqual(failed, [
		...last,
		REFUSED,
		`::error::Nix native admission failed at checkpoint=${checkpoint}; no native credit.`
	]);
}
const GATE = 'result_or_physical_debt_gate';
const accepted = (checkpoint) => observed(checkpoint, 'accepted');
const answered = (step, answer) => ({ changes: { [step]: () => answer } });

linux('a green run builds the pinned package of the commit, and starts it', async () => {
	const outcome = await admit({}, (inside) => {
		const { nix, started } = inside;
		const work = inside.work();
		const at = (name) => path.join(work, name);
		const pinned = [
			...['--override-input', 'nixpkgs'],
			`${PIN.url}?narHash=${encodeURIComponent(PIN.narHash)}`,
			'--no-write-lock-file'
		];
		const status = ['-C', ROOT, 'status', '--porcelain=v1', '--untracked-files=all'];
		const head = ['-C', ROOT, 'rev-parse', 'HEAD'];
		const driver = `${OUT}/bin/${COMMAND}`;
		assert.deepEqual(
			started.map(({ command, args }) => [command, args]),
			[
				['/usr/bin/git', head],
				['/usr/bin/git', status],
				[
					'/usr/bin/python3',
					['-B', at(`execution-source/${INVENTORY}`), ROOT, at('git-inventory.nul')]
				],
				[nix, ['--version']],
				[nix, ['--store', 'local', 'flake', 'metadata', FLAKE, ...pinned, '--json']],
				[
					nix,
					[
						...['--store', 'local', 'build', `${FLAKE}#packages.x86_64-linux.ergopti`],
						...[...pinned, '--json', '--out-link', at('result')]
					]
				],
				[driver, ['--help']],
				[driver, ['--help']],
				['/usr/bin/git', status],
				['/usr/bin/git', head]
			]
		);
		const environment = {
			PATH: '/usr/bin:/bin',
			HOME: at('home'),
			USER: 'ergopti-nix-native',
			XDG_CONFIG_HOME: at('home/.config'),
			XDG_CACHE_HOME: at('home/.cache'),
			NIX_CONF_DIR: at('config'),
			TMPDIR: at('tmp'),
			LC_ALL: 'C.UTF-8',
			PYTHONDONTWRITEBYTECODE: '1'
		};
		const more = {
			...Object.fromEntries(
				['head', 'status', 'inventory'].map((step) => [step, { GIT_OPTIONAL_LOCKS: '0' }])
			),
			runtime: {
				LUA_INIT: `@${at(`execution-source/${PROBE}`)}`,
				ERGOPTI_NIX_PACKAGE_ROOT: OUT
			}
		};
		const budgets = { metadata: 180000, build: 1200000 };
		started.forEach((phase, index) => {
			const step = stepOf(phase);
			assert.deepEqual(phase.env, { ...environment, ...more[step] }, step);
			assert.equal(phase.label, String(index + 1).padStart(2, '0'));
			assert.equal(phase.budgetMs, budgets[step] ?? 60000, step);
			assert.deepEqual([phase.kind, phase.cwd, phase.work], ['command', work, work]);
			assert.equal(phase.worker, at(`execution-source/${WORKER}`));
			assert.equal(phase.owner, at(`execution-source/${OWNER}`));
			assert.equal(phase.ownerSha, digestOf(OWNER));
			assert.equal(phase.gateDeadline, started[0].gateDeadline);
		});
		const left = Number(started[0].gateDeadline - process.hrtime.bigint()) / 1e9;
		assert.ok(left > 1700 && left <= 1800, 'the whole run has thirty minutes');

		for (const name of ['', 'home', 'config', 'tmp', 'execution-source'])
			assert.equal(fs.statSync(at(name)).mode & 0o777, 0o700, name);
		for (const name of ['config/nix.conf', 'SOURCE.json', 'ADMISSION.json'])
			assert.equal(fs.statSync(at(name)).mode & 0o777, 0o600, name);
		for (const name of INPUTS) {
			assert.equal(fs.statSync(at(`execution-source/${name}`)).mode & 0o777, 0o600);
			assert.equal(fs.statSync(path.dirname(at(`execution-source/${name}`))).mode & 0o777, 0o700);
		}
		assert.equal(
			fs.readFileSync(at('config/nix.conf'), 'utf8'),
			'experimental-features = nix-command flakes\nbuild-users-group =\nsandbox = false\nrequire-sigs = true\naccept-flake-config = false\n'
		);
		const source = JSON.parse(fs.readFileSync(at('SOURCE.json'), 'utf8'));
		assert.deepEqual([source.head, Object.keys(source.files)], [HEAD, TRACKED]);
		const mode = fs.statSync(path.join(ROOT, PROBE)).mode & 0o777;
		assert.deepEqual(source.files[PROBE], { kind: 'file', sha256: digestOf(PROBE), mode });
		const program = sha256(Buffer.concat([world.ELF, Buffer.from('x')]));
		assert.equal(
			fs.readFileSync(at('ADMISSION.json'), 'utf8'),
			`${JSON.stringify({
				schema: 1,
				head: HEAD,
				nix_sha256: program,
				nix_version: 'nix (Nix) 2.18.1',
				nixpkgs: { url: PIN.url, narHash: PIN.narHash },
				out: OUT,
				wrapper_sha256: program,
				probe_sha256: digestOf(PROBE),
				checks: 7,
				skipped: 0,
				physical_closed: true
			})}\n`
		);
		for (const name of ['SIGTERM', 'SIGINT'])
			assert.ok(!process.listeners(name).some((one) => one.name === 'cancel'));
	});
	assert.deepEqual(outcome, {
		status: 0,
		said: [`Nix native source: ${HEAD}`, SUMMARY],
		failed: []
	});
});

linux('the commit is the one asked, or the one of the hosted run', async () => {
	const named = (one, other) => ({
		environment: { ERGOPTI_NIX_EXPECTED_HEAD: one, GITHUB_SHA: other }
	});
	assert.equal((await admit(named('', HEAD))).status, 0);
	assert.equal((await admit(named(HEAD, 'b'.repeat(40)))).status, 0);
	const act = ({ started }) => assert.equal(started.length, 0);
	for (const given of [named(), named(`${HEAD}0`), named(`x${HEAD}`)])
		await refuses('source-admission', { ...given, act });
	await refuses('workspace', { environment: { TMPDIR: 'relative' }, act });
	assert.equal((await admit({ environment: { TMPDIR: '' } })).status, 0);
});

linux('the store is a local one of ours, and Nix a program', async () => {
	const act = ({ started }) => assert.equal(started.length, 0);
	for (const name of ['/nix/store', '/nix/var/nix'])
		for (const spoil of [
			(place) => fs.chmodSync(place, 0o707),
			(place) => {
				fs.rmSync(place, { recursive: true });
				fs.writeFileSync(place, '');
			},
			(place) => {
				fs.renameSync(place, `${place}-real`);
				fs.symlinkSync(`${place}-real`, place);
			},
			(place) => fs.rmSync(place, { recursive: true })
		])
			await refuses('local-store', { act, prepare: ({ place }) => spoil(place(name)) });
	const { getuid } = process;
	const other = () => (process.getuid = () => getuid.call(process) + 1);
	try {
		await refuses('local-store', { act, prepare: other });
	} finally {
		process.getuid = getuid;
	}
	for (const spoil of [
		({ nix }) => fs.writeFileSync(nix, 'text'),
		({ nix }) => fs.chmodSync(nix, 0o644),
		({ nix }) => fs.rmSync(nix)
	])
		await refuses('native-cli', { act, prepare: spoil });
	await refuses('native-cli', { act, options: { root: os.tmpdir() } });
});

/** Holds a read of the repository to other bytes from the given time on. */
function rewritten(file, from) {
	const real = fs.readFileSync;
	let reads = 0;
	const wanted = path.join(ROOT, file);
	fs.readFileSync = (place, ...rest) => {
		const bytes = real(place, ...rest);
		return place === wanted && ++reads >= from ? Buffer.concat([bytes, Buffer.from(' ')]) : bytes;
	};
	return () => (fs.readFileSync = real);
}

linux('the sources of the run stay the ones of the commit', async () => {
	const real = fs.readFileSync;
	const moved = async (checkpoint, file, step, last) => {
		let back = () => {};
		try {
			await refuses(
				checkpoint,
				{ changes: { [step]: () => void (back = rewritten(file, 1)) } },
				last
			);
		} finally {
			back();
			fs.readFileSync = real;
		}
	};
	for (const file of [NODE_OWNER, ...INPUTS])
		await moved('checkout', file, 'head', observed('checkout', 'execution_source_fence'));
	await moved(
		'installed-help',
		PROBE,
		'help',
		observed('installed-help', 'execution_source_fence')
	);
	await moved('final-source-and-closure', 'package.json', 'runtime', accepted('installed-runtime'));
	for (const file of INPUTS)
		await refuses(
			'checkout',
			{
				changes: {
					head: (_phase, inside) =>
						fs.appendFileSync(path.join(inside.work(), 'execution-source', file), ' ')
				}
			},
			observed('checkout', 'execution_source_fence')
		);
	await refuses(
		'cli-version',
		{ changes: { version: (_phase, { nix }) => fs.appendFileSync(nix, 'more') } },
		observed('cli-version', 'native_identity_fence')
	);
	const wrapper = ({ place }) => fs.appendFileSync(place(`${OUT}/bin/${COMMAND}`), 'more');
	await refuses(
		'final-source-and-closure',
		{ changes: { runtime: (_phase, inside) => void wrapper(inside) } },
		accepted('final-source-and-closure')
	);
});

linux('the checkout is clean, at the commit, and holds the proofs', async () => {
	for (const [step, answer] of [
		['head', { stdout: HEAD }],
		['head', { stdout: `${'b'.repeat(40)}\n` }],
		['status', { stdout: '?? new\n' }]
	]) {
		await refuses('checkout', answered(step, answer), accepted('checkout'));
		const later = {
			changes: { [step]: (_phase, _inside, time) => (time > 1 ? answer : undefined) }
		};
		await refuses('final-source-and-closure', later, accepted('final-source-and-closure'));
	}
	// The list was read: the run last looked at its own sources.
	const last = observed('checkout', 'execution_source_fence');
	for (const missing of [...INPUTS, NODE_OWNER]) {
		const files = TRACKED.filter((file) => file !== missing);
		await refuses('checkout', { changes: { inventory: (phase) => spool(phase, files) } }, last);
	}
	await refuses(
		'checkout',
		{ changes: { inventory: (phase) => spool(phase, [...TRACKED, 'tools']) } },
		last
	);
});

linux('Nix is one that knows flakes', async () => {
	for (const version of ['2.4', '2.9.1', '2.10', '2.34.7', '3.0', '9.12.1'])
		assert.equal(
			(await admit(answered('version', { stdout: `nix (Nix) ${version}\n` }))).status,
			0
		);
	for (const stdout of [
		'nix (Nix) 2.3\n',
		'nix (Nix) 2.18',
		'a nix (Nix) 2.18\n',
		'nix (Nix) 2.18.\n'
	])
		await refuses('cli-version', answered('version', { stdout }), accepted('cli-version'));
	const warned = { stdout: 'nix (Nix) 2.18.1\n', stderr: 'warning' };
	await refuses('cli-version', answered('version', warned), accepted('cli-version'));
});

linux('what Nix resolved is the pinned nixpkgs, for the commit', async () => {
	const nodes = metadata().locks.nodes;
	const locked = (change) => ({
		locks: {
			root: 'root',
			nodes: { ...nodes, pinned: { locked: { type: 'tarball', ...PIN, ...change } } }
		}
	});
	const root = (value) => ({ locks: { root: 'root', nodes: { ...nodes, root: value } } });
	const last = accepted('pinned-source-metadata');
	const given = (change) => answered('metadata', { stdout: JSON.stringify(metadata(change)) });
	await refuses('pinned-source-json', answered('metadata', { stdout: 'text' }), last);
	for (const change of [
		{ locks: null },
		{ locks: {} },
		{ locks: { root: 'other', nodes } },
		root({}),
		root({ inputs: {} }),
		root({ inputs: { nixpkgs: ['pinned'] } }),
		root({ inputs: { nixpkgs: 'other' } })
	])
		await refuses('pinned-source-routing', given(change), last);
	await refuses('pinned-source-input-lock', given(locked({ type: 'github' })), last);
	for (const change of [
		locked({ url: PIN.url.replace(/[0-9a-f]{12}\//, `${'0'.repeat(12)}/`) }),
		locked({ narHash: `sha256-${'A'.repeat(43)}=` }),
		{ locked: null },
		{ locked: { rev: 'b'.repeat(40) } }
	])
		await refuses('pinned-source-pin-agreement', given(change), last);
});

linux('the installed driver is the one that answers', async () => {
	const last = accepted('native-build');
	await refuses('native-build', answered('build', { stdout: '[]' }), last);
	const spoiled = (spoil) => ({
		prepare: ({ place }) => spoil(place(`${OUT}/bin/${COMMAND}`))
	});
	await refuses(
		'native-build',
		spoiled((file) => fs.rmSync(file)),
		last
	);
	await refuses(
		'native-build',
		spoiled((file) => fs.chmodSync(file, 0o644)),
		last
	);
	await refuses(
		'installed-help',
		answered('help', { stdout: 'other' }),
		accepted('installed-help')
	);
	for (const answer of [{ stdout: 'other' }, { stdout: RUNTIME, stderr: 'warning' }])
		await refuses('installed-runtime', answered('runtime', answer), accepted('installed-runtime'));
});

linux('a program that fails is told by fixed words only', async () => {
	for (const [answer, facts] of [
		[{ status: 1 }, { status: 1 }],
		[{ status: 255 }, { status: 255 }],
		[{ status: 256 }, { status: 'unknown' }],
		[{ status: -1 }, { status: 'unknown' }],
		[
			{ status: null, signal: 'SIGHUP' },
			{ status: 'unknown', signal: 'other' }
		],
		[
			{ status: undefined, signal: 'private' },
			{ status: 'unknown', signal: 'other' }
		],
		[
			{ status: 1, signal: undefined },
			{ status: 1, signal: 'unknown' }
		],
		[
			{ status: 1, error: undefined },
			{ status: 1, owner: 'unknown' }
		],
		[{ error: 'private' }, { owner: 'other' }],
		...['SIGTERM', 'SIGKILL', 'SIGINT', 'SIGABRT', 'SIGSEGV'].map((signal) => [
			{ status: null, signal },
			{ status: 'unknown', signal }
		]),
		...[
			...['owned_cleanup_pending', 'deadline', 'caller_cancelled', 'cancel_refused'],
			...['capture_bound', 'capture_observation_refused', 'spawn_refused', 'acquisition_refused'],
			...['native_closure_unknown', 'sink_closure_unknown']
		].map((error) => [{ error }, { owner: error }])
	])
		await refuses('cli-version', answered('version', answer), observed('cli-version', GATE, facts));
});

linux('a build that fails is classed, and none of its words is told', async () => {
	const told = (kinds) => [
		`NIX_NATIVE_BUILD_ERROR_KINDS kinds=${kinds}`,
		`::error title=Nix native build classification::NIX_NATIVE_BUILD_ERROR_KINDS kinds=${kinds}`
	];
	const failed = (stderr, more) => answered('build', { status: 1, stderr, ...more });
	const gate = (facts) => observed('native-build', GATE, { status: 1, ...facts });
	const drv = "'/nix/store/x.drv'";
	const lines = {
		evaluation: [
			" \terror: attribute 'luv' missing; more",
			"error: undefined variable 'luv'",
			'error: cannot coerce a set to a string'
		],
		'nixpkgs-requirements': [
			'\t This version of Nixpkgs requires an implementation of Nix with the following features: x'
		],
		fetch: [
			"error: unable to download 'https://private'",
			"\terror: failed to fetch 'x' again",
			"error: unable to fetch 'x'"
		],
		builder: [
			`error: builder for ${drv} failed with exit code 1`,
			`  error: builder for ${drv} failed with exit code 127; last lines`
		],
		dependency: [
			`error: 1 dependencies of derivation ${drv} failed to build`,
			`\terror: 123456 dependencies of derivation ${drv} failed to build; more`
		],
		'disk-space': [
			'error: No space left on device',
			' error: writing to file: No space left on device; more'
		],
		unknown: [
			'',
			"an error: attribute 'luv' missing",
			"error: attribute 'luv' missing here",
			'the This version of Nixpkgs requires an implementation of Nix with the following features:',
			"an error: unable to fetch 'x'",
			`error: builder for ${drv} failed with exit code 0`,
			`error: builder for ${drv} failed with exit code 1a`,
			`error: 0 dependencies of derivation ${drv} failed to build`,
			`error: 1 dependencies of derivation ${drv} failed to build it`,
			'error: No space left on device sda'
		],
		unavailable: ['\0', '\u001b[31m', '\ufffd', 'a\rb', 'x'.repeat(1024 * 1024 + 1), 7]
	};
	for (const [kind, texts] of Object.entries(lines))
		for (const text of texts) {
			const body = typeof text === 'string' && !/[\0\r]/.test(text) ? `before\n${text}` : text;
			await refuses('native-build', failed(body), [...gate(), ...told(kind)]);
		}
	await refuses('native-build', failed('x'.repeat(1024 * 1024)), [...gate(), ...told('unknown')]);
	await refuses(
		'native-build',
		failed(`${lines.evaluation[1]}\n${lines.fetch[2]}\n${lines['disk-space'][0]}\n`),
		[...gate(), ...told('evaluation,fetch,disk-space')]
	);
	await refuses('native-build', failed('x', { status: 255 }), [
		...gate({ status: 255 }),
		...told('unknown')
	]);
	// A build stopped from outside says nothing of the package.
	for (const [more, facts] of [
		[{ signal: 'SIGKILL' }, { signal: 'SIGKILL' }],
		[{ error: 'deadline' }, { owner: 'deadline' }],
		[
			{ status: 0, error: 'deadline' },
			{ status: 0, owner: 'deadline' }
		],
		[{ status: 256 }, { status: 'unknown' }],
		[{ status: 1.5 }, { status: 'unknown' }]
	])
		await refuses('native-build', failed('x', more), gate(facts));
	await refuses(
		'native-build',
		{ changes: { build: (_phase, inside) => void (inside.retained = true) } },
		observed('native-build', GATE, { retained: true })
	);
});

linux('a stop ends the run at once', async () => {
	for (const name of ['SIGTERM', 'SIGINT'])
		await refuses(
			'checkout',
			{
				changes: { head: () => void process.emit(name) },
				act(inside) {
					assert.deepEqual([inside.stopped, inside.started.length], [1, 1]);
					assert.ok(!process.listeners(name).some((one) => one.name === 'cancel'));
				}
			},
			observed('checkout', 'clock_or_cancel_fence')
		);
	await atTheEnd((late) =>
		refuses(
			'checkout',
			{ changes: { head: () => void late(1800000000000n) } },
			observed('checkout', 'clock_or_cancel_fence')
		)
	);
});

test('another system gives no credit', async () => {
	const { platform } = process;
	const failed = [];
	Object.defineProperty(process, 'platform', { value: 'darwin' });
	try {
		assert.equal(await require(RUNNER).run({ error: (line) => failed.push(line) }), 1);
	} finally {
		Object.defineProperty(process, 'platform', { value: platform });
	}
	assert.deepEqual(failed, ['[FAIL] Genuine Nix native admission requires Linux; no credit.']);
});

linux('the command counts a receipt, or runs alone', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-nix-evidence-'));
	const at = (name) => path.join(folder, name);
	const env = { ...process.env, ERGOPTI_NIX_EXPECTED_HEAD: '', GITHUB_SHA: '' };
	const command = (...words) => {
		const answer = spawnSync(process.execPath, [RUNNER, ...words], { encoding: 'utf8', env });
		return [answer.status, answer.stdout, answer.stderr];
	};
	try {
		const receipt = `Nix native source: ${HEAD}\n${SUMMARY}\n`;
		fs.writeFileSync(at('good'), receipt);
		fs.writeFileSync(at('long'), receipt.padEnd(4097));
		fs.symlinkSync(at('good'), at('link'));
		assert.deepEqual(command('--evidence', at('good'), HEAD), [0, '7\n', '']);
		const refused = [1, '', '[FAIL] Nix native evidence refused.\n'];
		for (const [name, head] of [
			['good', 'b'.repeat(40)],
			['long', HEAD],
			['link', HEAD],
			['none', HEAD]
		])
			assert.deepEqual(command('--evidence', at(name), head), refused, name);
		const wrong = [1, '', '[FAIL] Nix native arguments refused.\n'];
		for (const words of [
			['--evidence', at('good')],
			['--evidence', at('good'), HEAD, 'more'],
			['--other', at('good'), HEAD],
			['x']
		])
			assert.deepEqual(command(...words), wrong, words.join(' '));
		assert.deepEqual(command(), [
			1,
			'',
			`${REFUSED}\n::error::Nix native admission failed at checkpoint=source-admission; no native credit.\n`
		]);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

linux('a certificate of the caller is a plain file it names whole', async () => {
	const { cleanEnvironment } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-nix-certificate-'));
	const file = path.join(folder, 'ca.pem');
	const made = (name) => cleanEnvironment({ SSL_CERT_FILE: name }, '/h', '/c', '/t').SSL_CERT_FILE;
	const refusal = { message: 'Nix native admission refused' };
	try {
		fs.writeFileSync(file, 'x');
		assert.equal(made(file), file);
		assert.equal(made(''), undefined);
		assert.throws(() => made(path.relative(process.cwd(), file)), refusal);
		const bound = 8 * 1024 * 1024;
		fs.truncateSync(file, bound);
		assert.equal(made(file), file);
		fs.truncateSync(file, bound + 1);
		assert.throws(() => made(file), refusal);
		fs.truncateSync(file, 1);
		linked(file);
		assert.throws(() => made(file), refusal);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

linux('what is followed is a file or a link below the repository', () => {
	const { inspectSource } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-nix-source-'));
	const at = (name) => path.join(folder, name);
	const refusal = { message: 'Nix native admission refused' };
	try {
		fs.writeFileSync(at('one'), 'x');
		fs.chmodSync(at('one'), 0o755);
		fs.symlinkSync('one', at('link'));
		fs.mkdirSync(at('more'));
		assert.deepEqual(inspectSource(folder, ['one', 'link']), {
			one: { kind: 'file', sha256: sha256('x'), mode: 0o755 },
			link: { kind: 'link', target: 'one' }
		});
		for (const name of ['', at('one'), 'more/../one', './one', 'more/./../one', 'more'])
			assert.throws(() => inspectSource(folder, [name]), refusal, name);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

linux('the spool is told by its creator, field by field', () => {
	const { gitInventoryReceipt } = require(RUNNER);
	const uid = String(process.getuid());
	const good = { schema: 1, dev: '1', ino: '0', uid, mode: 0o600, nlink: 1 };
	const told = (value, more) =>
		gitInventoryReceipt({
			status: 0,
			signal: null,
			stdout: typeof value === 'string' ? value : `${JSON.stringify(value)}\n`,
			stderr: '',
			...more
		});
	assert.deepEqual(told(good), good);
	const refusal = { message: 'Nix native admission refused' };
	for (const value of [
		null,
		{ ...good, more: 1 },
		{ ...good, schema: 2 },
		{ ...good, mode: 0o640 },
		{ ...good, nlink: 2 },
		{ ...good, uid: `${uid}1` },
		{ ...good, dev: 1 },
		{ ...good, dev: '01' },
		{ ...good, dev: 'x1' },
		{ ...good, ino: '1x' },
		`${JSON.stringify(good)} \n`,
		JSON.stringify(good)
	])
		assert.throws(() => told(value), refusal, JSON.stringify(value));
	assert.throws(() => told(good, { status: 1 }), refusal);
	assert.throws(() => told(good, { stderr: 'x' }), refusal);
	const long = `${JSON.stringify(good)}\n`;
	assert.throws(() => told(long.padEnd(1025)), refusal);
});

linux('one package is built, and it is ours', () => {
	const { outputReceipt } = require(RUNNER);
	const row = (change) => [{ drvPath: DERIVATION, outputs: { out: OUT }, ...change }];
	assert.equal(outputReceipt(row()), OUT);
	const refusal = { message: 'Nix native admission refused' };
	for (const value of [
		row()[0],
		[],
		[...row(), ...row()],
		row({ drvPath: 7 }),
		row({ drvPath: [DERIVATION] }),
		row({ drvPath: `x${DERIVATION}` }),
		row({ drvPath: `${DERIVATION}x` }),
		row({ outputs: null }),
		row({ outputs: { out: OUT, dev: OUT } }),
		row({ outputs: { o: 1, ut: 2, out: OUT } }),
		row({ outputs: { out: [OUT] } }),
		row({ outputs: { out: `x${OUT}` } }),
		row({ outputs: { out: OUT.replace('ergopti', 'other') } }),
		row({ outputs: { out: `${OUT}/bin` } })
	])
		assert.throws(() => outputReceipt(value), refusal, JSON.stringify(value));
});

linux('what is held or already there gives no credit', async () => {
	const inventory = (phase, inside) => {
		inside.retained = true;
		return spool(phase);
	};
	await refuses(
		'checkout',
		{ changes: { inventory } },
		observed('checkout', GATE, { retained: true })
	);
	for (const [step, name, checkpoint, last] of [
		['inventory', 'SOURCE.json', 'checkout', observed('checkout', 'execution_source_fence')],
		['runtime', 'ADMISSION.json', 'receipt-publication', accepted('final-source-and-closure')]
	])
		await refuses(
			checkpoint,
			{
				changes: {
					[step](phase, inside) {
						fs.writeFileSync(path.join(inside.work(), name), '');
						return undefined;
					}
				}
			},
			last
		);
	await changingOnce(INPUTS[3], () =>
		refuses('execution-source', { act: ({ started }) => assert.equal(started.length, 0) })
	);
	// The store must also let us in.
	const { accessSync } = fs;
	fs.accessSync = (name, ...rest) => {
		if (String(name).endsWith('nix/store')) throw new Error('closed');
		return accessSync(name, ...rest);
	};
	try {
		await refuses('local-store');
	} finally {
		fs.accessSync = accessSync;
	}
});

linux('the pin that is read is one of a published release', async () => {
	const pin = path.join(repoPaths.abs('tools.build'), 'nix/nixpkgs-pin.json');
	const { readFileSync } = fs;
	fs.readFileSync = (name, ...rest) =>
		name === pin ? Buffer.from('{}') : readFileSync(name, ...rest);
	try {
		await refuses('nixpkgs-pin', {}, accepted('cli-version'));
	} finally {
		fs.readFileSync = readFileSync;
	}
});

/** Reads a file while its facts change at one look, by its name or once open. */
function withFacts(change, act) {
	const { lstatSync, fstatSync } = fs;
	const seen = { lstat: 0, fstat: 0 };
	const other =
		(name, real) =>
		(...given) => {
			const fact = real(...given);
			seen[name] += 1;
			const [at, time, facts] = change;
			if (name !== at || seen[name] !== time) return fact;
			return Object.assign(Object.create(Object.getPrototypeOf(fact)), fact, facts(fact));
		};
	fs.lstatSync = other('lstat', lstatSync);
	fs.fstatSync = other('fstat', fstatSync);
	try {
		return act();
	} finally {
		Object.assign(fs, { lstatSync, fstatSync });
	}
}

linux('a program or a spool that moves while it is read is refused', () => {
	const { nativeExecutableHash, readGitInventory } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-nix-facts-'));
	const refusal = { message: 'Nix native admission refused' };
	const touched = ({ mtimeNs }) => ({ mtimeNs: mtimeNs + 1n });
	try {
		const file = program(folder, 'nix');
		const none = ['lstat', 0, () => ({})];
		assert.equal(
			withFacts(none, () => nativeExecutableHash(file)),
			sha256(fs.readFileSync(file))
		);
		for (const [look, time] of [
			['fstat', 1],
			['fstat', 2],
			['lstat', 2]
		])
			assert.throws(
				() => withFacts([look, time, touched], () => nativeExecutableHash(file)),
				refusal,
				`${look} ${time}`
			);
		const spooled = path.join(folder, 'spool');
		const names = ['one', '\ufeffmarked', 'a/b'];
		fs.writeFileSync(spooled, names.map((name) => `${name}\0`).join(''), { mode: 0o600 });
		const { dev, ino, uid } = fs.lstatSync(spooled, { bigint: true });
		const receipt = { dev: String(dev), ino: String(ino), uid: String(uid) };
		const read = (change = none) =>
			withFacts(change, () => readGitInventory(spooled, receipt, () => {}));
		assert.deepEqual(read(), names);
		for (const [look, time] of [
			['fstat', 1],
			['fstat', 2],
			['lstat', 2],
			['lstat', 3]
		])
			assert.throws(() => read([look, time, touched]), refusal, `${look} ${time}`);
		fs.writeFileSync(spooled, '\ufeffone\0');
		assert.deepEqual(read(), ['\ufeffone']);
		for (const name of ['/one', '', 'a//b', '../a', './a', 'a/..']) {
			fs.writeFileSync(spooled, `one\0${name}\0`);
			assert.throws(() => read(), refusal, name);
		}
		fs.writeFileSync(path.join(folder, 'short'), Buffer.from([127, 69, 76]));
		assert.throws(() => nativeExecutableHash(path.join(folder, 'short')), refusal);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('the help of the driver is said once, whole, after what it logs', () => {
	const { helpReceipt } = require(RUNNER);
	const said = (stdout) => helpReceipt({ status: 0, signal: null, stdout, stderr: '' });
	assert.equal(said(`log\n${HELP}`), true);
	for (const text of [`${HELP}${HELP}`, `${HELP}more\n`, HELP.trimEnd(), `x${HELP}`, ''])
		assert.equal(said(text), false);
});
