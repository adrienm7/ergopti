// tools/test/outside_lots/support/nix_package_world.cjs

/**
 * ==============================================================================
 * MODULE: World Of The Nix Package Run
 * DESCRIPTION:
 * A store of the case's own and a double for Nix: what each program of the run answers
 * when it passed, and what the run tells of the last one when it stops.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { inWorld, movedPlaces, program, repo } = require('./native_run_world.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const RUNNER = require.resolve('../../run-linux-nix-native.cjs');

const { COMMAND, HELP, LABELS, SUMMARY } = require(RUNNER);

const HEAD = 'a'.repeat(40);

const PROBE = repo('{tools.test}/fixtures/linux-nix-installed-runtime.lua');

const INVENTORY = repo('{tools.test}/run-linux-nix-git-inventory.py');

const NODE_OWNER = repo('{tools.test}/run-linux-managed-http-native.cjs');

const WORKER = repo('{tools.test}/run-linux-managed-http-phase.py');

const OWNER = repo('{tools.build}/stage-linux-network-runtime.py');

const INPUTS = [
	WORKER,
	OWNER,
	repo('{tools.lib}/host/git_bash.py'),
	repo('{tools}/__init__.py'),
	PROBE,
	INVENTORY
];

const TRACKED = [...INPUTS, NODE_OWNER, 'package.json'];

const PIN = JSON.parse(
	fs.readFileSync(path.join(repoPaths.abs('tools.build'), 'nix/nixpkgs-pin.json'), 'utf8')
);

const OUT = `/nix/store/${'b'.repeat(32)}-ergopti-1.0`;

const DERIVATION = `/nix/store/${'c'.repeat(32)}-ergopti-1.0.drv`;

const RUNTIME = LABELS.map((label) => `PASS ${label}\n`).join('');

const REFUSED =
	'[FAIL] Nix native source/build/runtime or physical closure refused; private inputs retained.';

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

const accepted = (checkpoint) => observed(checkpoint, 'accepted');

const answered = (step, answer) => ({ changes: { [step]: () => answer } });

module.exports = {
	COMMAND,
	DERIVATION,
	HEAD,
	HELP,
	INPUTS,
	INVENTORY,
	NODE_OWNER,
	OUT,
	OWNER,
	PIN,
	PROBE,
	REFUSED,
	RUNNER,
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
};
