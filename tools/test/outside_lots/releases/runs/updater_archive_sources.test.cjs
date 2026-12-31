// tools/test/outside_lots/releases/runs/updater_archive_sources.test.cjs

/**
 * ==============================================================================
 * MODULE: Updater Archive Sources Test
 * DESCRIPTION:
 * The native run of an archive update trusts files and nothing in their place: no
 * link, no source that moves between two programs, no other repository or shell, no
 * proof already there, and no second after its end.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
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
	FIXTURES,
	GUARDIAN,
	HARDWARE,
	RUNNER,
	qualify,
	refuses,
	stepOf
} = require('../../support/updater_archive_world.cjs');
const {
	holdsItsRepository,
	refusesOtherSnapshots,
	refusesWrongShells
} = require('../../support/updater_run_cases.cjs');

/** The run stops before it trusts the copies of the commit. */
const refusedSnapshot = (given, reason) => refuses('working-tree-snapshot', given, reason);

linux('the copied sources are the ones of the commit, to the end', async () => {
	await refusesOtherSnapshots(refusedSnapshot);
	const inClone = (step, file) => ({
		[step]: (_phase, world) =>
			fs.appendFileSync(path.join(world.work(), 'repository', file), 'more')
	});
	for (const file of ['package.json', repo('{tools}/__init__.py')])
		await refuses('working-tree-snapshot', { changes: inClone('snapshot', file) });
	await refuses('canonical-build', { changes: inClone('curl', 'package.json') });
	for (const step of ['build', 'archive'])
		await refuses(step === 'build' ? 'canonical-build' : 'archive', {
			changes: inClone(step, repo('{tools.build}/write_build_stamp.sh'))
		});
});

linux('the interpreter of the proof is a program found by an absolute path', async () => {
	for (const prepare of [
		({ tools }) => fs.rmSync(path.join(tools, 'luajit')),
		({ tools }) => fs.writeFileSync(path.join(tools, 'luajit'), '#!/bin/sh\n'),
		({ tools }) => fs.chmodSync(path.join(tools, 'luajit'), 0o644),
		(world) => (world.environment.PATH = path.relative(process.cwd(), world.tools))
	])
		await refuses('archive', { prepare });
});

linux('a stop ends the run at once, and what is held stays', async () => {
	for (const name of ['SIGTERM', 'SIGINT'])
		await refuses('prerequisites', {
			changes: { head: () => void process.emit(name) },
			act(world) {
				assert.equal(world.stopped, 1);
				assert.equal(world.started.length, 1);
				assert.ok(!process.listeners(name).some((one) => one.name === 'cancel'));
			}
		});
	await refuses('certificate', {
		changes: {
			certificate(_phase, world) {
				world.retained = true;
				process.emit('SIGTERM');
			}
		},
		act(world) {
			assert.ok(
				fs.existsSync(path.join(world.work(), 'repository')),
				'a held phase keeps its files'
			);
			assert.ok(process.listeners('SIGTERM').some((one) => one.name === 'cancel'));
		}
	});
});

linux('a link never stands for a file of the run', async () => {
	const inWork = (step, ...names) => ({
		changes: { [step]: (_phase, world) => void linked(path.join(world.work(), ...names)) }
	});
	const inClone = (step, file) => inWork(step, 'repository', file);
	await refuses('working-tree-snapshot', inClone('snapshot', repo('{tools}/__init__.py')));
	await refuses('canonical-build', inClone('curl', 'package.json'));
	await refuses('canonical-build', inClone('build', 'build/linux/_shared/build_stamp.txt'));
	for (const name of ['certificate.pem', 'key.pem'])
		await refuses('certificate', inWork('certificate', name));
	for (const name of [...FIXTURES, GUARDIAN])
		await refuses('archive', inClone('certificate', `${HARDWARE}/${name}`));
	await refuses('certificate', {
		changes: {
			certificate(_phase, world) {
				const file = path.join(world.work(), 'certificate.pem');
				fs.rmSync(file);
				fs.mkdirSync(file);
			}
		}
	});
	// Another interpreter of the path is taken when the first is a link.
	const { status } = await qualify(
		{
			prepare(world) {
				const first = path.join(world.temporary, 'first');
				linked(program(first, 'luajit'));
				world.environment.PATH = `${first}:${world.tools}`;
			}
		},
		({ started, tools }) => assert.ok(started.at(-1).args.includes(path.join(tools, 'luajit')))
	);
	assert.equal(status, 0);
	for (const [file, step, phase] of [
		[repo('{tools}/__init__.py'), undefined, 'prerequisites'],
		[repo('{tools.lib}/host/git-bash.cjs'), 'snapshot', 'working-tree-snapshot'],
		['package.json', 'curl', 'canonical-build']
	])
		await moving(file, async (other) => {
			const link = (world) => {
				const place = path.join(world.temporary, 'link');
				fs.symlinkSync(path.join(ROOT, file), place);
				other.file = place;
			};
			await refuses(
				phase,
				step ? { changes: { [step]: (_phase, world) => void link(world) } } : { prepare: link }
			);
		});
});

linux('a source that moves in the repository stops the run before its next program', async () => {
	for (const [file, step, phase] of [
		[repo('{tools.lib}/host/git-bash.cjs'), 'snapshot', 'working-tree-snapshot'],
		[repo('{tools.lib}/host/git-bash.cjs'), 'certificate', 'archive'],
		[repo('{tools.lib}/host/git-bash.cjs'), 'archive', 'archive'],
		['package.json', 'certificate', 'archive'],
		['package.json', 'archive', 'archive']
	])
		await moving(file, (other) =>
			refuses(phase, {
				changes: { [step]: (_phase, world) => void (other.file = altered(file, world)) },
				act: ({ started }) => assert.equal(stepOf(started.at(-1)), step)
			})
		);
	// It moves while it is copied: read once as it was, then otherwise.
	await changingOnce(repo('{tools}/__init__.py'), () =>
		refuses('prerequisites', { act: ({ started }) => assert.equal(started.length, 0) })
	);
});

linux('the run is the one of its own repository, by default', () =>
	holdsItsRepository(qualify, refusedSnapshot, require(RUNNER).OWNER_INPUTS)
);

linux('the shell of the build is a program found by an absolute path', async () => {
	await refusesWrongShells(refusedSnapshot);
});

linux('a package file has a size that is read whole', async () => {
	const size = 1048576;
	for (const [bytes, passes] of [
		[size, true],
		[size + 1, false]
	])
		await moving('package.json', async (other) => {
			const given = {
				prepare(world) {
					other.file = path.join(world.temporary, 'package.json');
					fs.writeFileSync(other.file, JSON.stringify({ version: '1.2.3' }).padEnd(bytes));
				},
				changes: {
					clone: ({ args }) =>
						void fs.copyFileSync(other.file, path.join(args.at(-1), 'package.json'))
				}
			};
			if (passes) assert.equal((await qualify(given)).status, 0);
			else await refuses('canonical-build', given);
		});
});

linux('proofs already there are not the ones of the run', async () => {
	for (const [step, name, phase] of [
		['build', 'BUILD-ADMISSION.json', 'canonical-build'],
		['archive', 'QUALIFICATION.json', 'archive']
	])
		await refuses(
			phase,
			{
				changes: {
					[step]: (_phase, world) => void fs.writeFileSync(path.join(world.work(), name), '')
				}
			},
			/^EEXIST/
		);
});

linux('the time of the run ends at its very last instant', async () => {
	await atTheEnd((late) =>
		refuses('prerequisites', { changes: { head: () => void late(1800000000000n) } })
	);
});
