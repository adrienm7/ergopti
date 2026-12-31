// tools/test/outside_lots/releases/runs/nix_package_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Nix Package Run Test
 * DESCRIPTION:
 * The Nix package is what a NixOS user installs. The native run builds it from the
 * commit and the pinned nixpkgs, then starts the installed driver. This goes through
 * the whole run: what Nix is asked, what is kept, and that nothing passes once an
 * input or an answer is not the one expected.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
	ELF,
	ROOT,
	copyInputs,
	linux,
	program,
	repo,
	sha256
} = require('../../support/native_run_world.cjs');
const {
	COMMAND,
	HEAD,
	INPUTS,
	INVENTORY,
	NODE_OWNER,
	OUT,
	OWNER,
	PIN,
	PROBE,
	RUNTIME,
	SUMMARY,
	TRACKED,
	WORKER,
	accepted,
	admit,
	answered,
	metadata,
	observed,
	refuses,
	spool,
	stepOf
} = require('../../support/nix_package_world.cjs');

const FLAKE = `git+file://${ROOT}?dir=${repo('{tools.build}')}/nix&rev=${HEAD}&shallow=1`;

const digestOf = (file) => sha256(fs.readFileSync(path.join(ROOT, file)));

/** Each program is asked its part, for the commit and the pinned nixpkgs. */
function asksEachProgram({ nix, started, work }) {
	const at = (name) => path.join(work(), name);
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
}

/** Each program sees the environment of the run and nothing of the caller's. */
function ownsEachProgram({ started, work: made }) {
	const work = made();
	const at = (name) => path.join(work, name);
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
}

/** Nix is set by the run, and its proofs are kept for us alone. */
function keepsItsProofs({ work }) {
	const at = (name) => path.join(work(), name);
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
	const program = sha256(Buffer.concat([ELF, Buffer.from('x')]));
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
}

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

linux('a green run builds the pinned package of the commit, and starts it', async () => {
	const outcome = await admit({}, (inside) => {
		for (const holds of [asksEachProgram, ownsEachProgram, keepsItsProofs]) holds(inside);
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
	await refuses('workspace', {
		act,
		prepare: ({ temporary, environment }) =>
			void (environment.TMPDIR = path.relative(process.cwd(), temporary))
	});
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
	const copy = {};
	await refuses('native-cli', {
		act,
		prepare({ temporary }) {
			copy.root = path.join(temporary, 'other');
			copyInputs([NODE_OWNER], copy.root);
		},
		options: {
			get root() {
				return copy.root;
			}
		}
	});
});

linux('the sources of the run stay the ones of the commit', async () => {
	const real = fs.readFileSync;
	const moved = async (checkpoint, file, step, last) => {
		let back = () => {};
		try {
			await refuses(
				checkpoint,
				{
					changes: { [step]: () => void (back = rewritten(file, 1)) },
					act: ({ started }) => assert.equal(stepOf(started.at(-1)), step)
				},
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
