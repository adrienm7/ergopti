// tools/test/outside_lots/releases/runs/updater_temporary_sources.test.cjs

/**
 * ==============================================================================
 * MODULE: Updater Temporary Sources Test
 * DESCRIPTION:
 * The native run of the temporary files trusts files and nothing in their place: no
 * link, no source or tool that moves between two programs, no other repository, shell
 * or work folder, no proof already there, and no second after its end.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const {
	ROOT,
	WRONG_SHELLS,
	altered,
	atTheEnd,
	changingOnce,
	copyInputs,
	linked,
	linux,
	moving,
	program,
	repo
} = require('../../support/native_run_world.cjs');
const {
	CANONICAL,
	CRYPTO,
	HARDWARE,
	INPUTS,
	LIBRARY,
	REFUSED,
	RUNNER,
	lent,
	qualify,
	refuses,
	stepOf
} = require('../../support/updater_temporary_world.cjs');
const {
	holdsItsRepository,
	refusesOtherSnapshots,
	refusesWrongShells
} = require('../../support/updater_run_cases.cjs');

/** The run stops before it trusts the copies of the commit. */
const refusedSnapshot = (given, reason) =>
	refuses('working-tree-snapshot', given, reason && { reason });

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

linux('the sources are the ones of the commit, to the end', async () => {
	await refusesOtherSnapshots(refusedSnapshot);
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
		for (const file of [LIBRARY, repo('{ergoptia.shared}/shared.lua'), `${HARDWARE}/${CRYPTO}`])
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

linux('the run is the one of its own repository, by default', () =>
	holdsItsRepository(qualify, refusedSnapshot, INPUTS)
);

linux('the shell, the compiler and the modules named are ones that exist', async () => {
	await refusesWrongShells(refusedSnapshot);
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

linux('the canonical folder of the fixtures is made for us alone, when it is missing', async () => {
	const { temporaryWorkRoot } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'ergopti-canonical-'));
	const place = path.join(folder, 'made');
	const names = ['existsSync', 'mkdirSync', 'lstatSync', 'rmdirSync'];
	const real = Object.fromEntries(names.map((name) => [name, fs[name]]));
	for (const name of names)
		fs[name] = (given, ...rest) => real[name](given === CANONICAL ? place : given, ...rest);
	try {
		assert.equal(temporaryWorkRoot({}), CANONICAL);
		assert.equal(fs.statSync(place).mode & 0o777, 0o700);
		assert.equal(temporaryWorkRoot({}), CANONICAL, 'the one that is there is taken');
		fs.rmdirSync(place);
		await qualify({}, () => assert.ok(fs.existsSync(place), 'a run makes it for its fixtures'));
		real.mkdirSync(place);
		fs.chmodSync(place, 0o750);
		await refuses('source-admission', {});
	} finally {
		Object.assign(fs, real);
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

linux('a tool that changes once the library is built is seen before the next program', () =>
	refuses('actual-native-capture-completion', {
		changes: { capture: (_phase, { tools }) => fs.appendFileSync(path.join(tools, 'cc'), 'more') }
	})
);
