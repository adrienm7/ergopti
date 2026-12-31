// tools/test/outside_lots/releases/runs/updater_archive_moments.test.cjs

/**
 * ==============================================================================
 * MODULE: Updater Archive Moments Test
 * DESCRIPTION:
 * When something goes wrong during the native run of an archive update matters: the
 * run stops before its next program, says so the same way, and never calls a proof
 * passed once its time is over.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const host = require('../../../../lib/host/git-bash.cjs');
const {
	altered,
	atTheEnd,
	linux,
	moving,
	pipe,
	repo,
	whenTouched
} = require('../../support/native_run_world.cjs');
const { RUNNER, qualify, refuses, stepOf } = require('../../support/updater_archive_world.cjs');

const LIMIT = 1800000000000n;
const FINDER = repo('{tools.lib}/host/git-bash.cjs');
/** The last program the run started. */
const last =
	(step) =>
	({ started }) =>
		assert.equal(stepOf(started.at(-1)), step);

linux('a run whose time is over before it starts makes no folder', () =>
	atTheEnd(async (late) => {
		const { bigint } = process.hrtime;
		process.hrtime.bigint = () => {
			late(LIMIT);
			return bigint();
		};
		await refuses('prerequisites', {
			act: ({ temporary }) =>
				assert.ok(!fs.readdirSync(temporary).some((name) => name.startsWith('ergopti-updater')))
		});
	})
);

linux('a proof written as the time ends is not called passed', () =>
	atTheEnd((late) =>
		whenTouched(
			'writeFileSync',
			(place) => place.endsWith('QUALIFICATION.json'),
			() => late(LIMIT),
			() => refuses('archive', {})
		)
	)
);

linux('the work folder has the rights of a private one, whatever its parent has', async () => {
	const { status } = await qualify(
		{ prepare: ({ temporary }) => fs.chmodSync(temporary, 0o2700) },
		(world) => assert.equal(fs.statSync(world.work()).mode & 0o7777, 0o700)
	);
	assert.equal(status, 0);
});

linux('a finder of the shell that moves is not used for the next program', async () => {
	await moving(FINDER, (other) =>
		refuses('canonical-build', {
			changes: { curl: (_phase, world) => void (other.file = altered(FINDER, world)) },
			act: last('curl')
		})
	);
	const real = host.bashExecutable;
	try {
		await moving(FINDER, (other) =>
			refuses('working-tree-snapshot', {
				prepare(world) {
					host.bashExecutable = () => {
						other.file = altered(FINDER, world);
						return real();
					};
				},
				act: last('snapshot')
			})
		);
	} finally {
		host.bashExecutable = real;
	}
});

linux(
	'a copy that is spoiled, or a build that is a folder, is refused in the same words',
	async () => {
		await refuses('canonical-build', {
			changes: {
				curl: (_phase, world) =>
					fs.writeFileSync(path.join(world.work(), 'owner/package.json'), 'text')
			},
			act: last('curl')
		});
		const built = (world, name) => path.join(world.work(), 'repository/build/linux', name);
		for (const name of ['_shared/build_stamp.txt', 'linux/bin/libergopti_archive_publication.so'])
			await refuses('canonical-build', {
				changes: {
					build(_phase, world) {
						fs.rmSync(built(world, name));
						fs.mkdirSync(built(world, name));
					}
				}
			});
	}
);

linux('a pipe is no program, and is never waited for', async () => {
	const { status } = await qualify({
		prepare(world) {
			const first = path.join(world.temporary, 'pipes');
			fs.mkdirSync(first);
			pipe(path.join(first, 'luajit'), 0o755);
			world.environment.PATH = `${first}:${world.tools}`;
		}
	});
	assert.equal(status, 0);
});

test('six owners are counted, no more, and by exact numbers', () => {
	const { pipelineReceipt } = require(RUNNER);
	const { transcript } = require('../../support/updater_archive_world.cjs');
	const good = transcript();
	const told = (stdout) => pipelineReceipt({ status: 0, signal: null, stdout, stderr: '' });
	const summary = 'Native subreaper: 0 adopted descendants physically reaped\n';
	const closure = 'Native subreaper closure: {"adopted":0,"pending":0,"rescue":0}\n';
	assert.equal(told(good), true);
	const end = 'PIPELINE_NATIVE_RESULT';
	for (const more of [summary + closure, summary, closure])
		assert.equal(told(good.replace(end, more + end)), false, more);
	const huge = '9007199254740993';
	const odd = good
		.replace('Native subreaper: 2 ', `Native subreaper: ${huge} `)
		.replace('"adopted":2', `"adopted":${huge}`);
	assert.equal(told(odd), false);
});
