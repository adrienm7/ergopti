// tools/test/outside_lots/releases/runs/updater_temporary_moments.test.cjs

/**
 * ==============================================================================
 * MODULE: Updater Temporary Moments Test
 * DESCRIPTION:
 * What the native run of the temporary files does when it is stopped, when a tool is
 * no plain program, and what its evidence is when it is no plain file: it answers at
 * once, in its own words, and waits for nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
	ROOT,
	atTheEnd,
	linked,
	linux,
	moving,
	pipe,
	movedPlaces,
	whenTouched
} = require('../../support/native_run_world.cjs');
const {
	HEAD,
	INPUTS,
	LIBRARY,
	REFUSED,
	RUNNER,
	qualify,
	refuses
} = require('../../support/updater_temporary_world.cjs');

linux('a run whose time is over before it starts makes no folder', () =>
	atTheEnd(async (late) => {
		const { bigint } = process.hrtime;
		process.hrtime.bigint = () => {
			late(1200000000000n);
			return bigint();
		};
		await refuses('source-admission', {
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
			() => late(1200000000000n),
			() => refuses('actual-allocation-lua5.4', {})
		)
	)
);

linux(
	'the maker of the lent modules may ask whether all is as it was before they are there',
	async () => {
		let answered = false;
		const { status } = await qualify({
			provider({ asked }) {
				asked.current();
				answered = true;
				return {};
			}
		});
		assert.deepEqual([status, answered], [0, true]);
	}
);

linux('a stop during a program is told as a stop, not as its failure', () =>
	refuses('source-admission', {
		changes: {
			head() {
				process.emit('SIGTERM');
				return { status: null, error: 'caller_cancelled' };
			}
		}
	})
);

linux('a folder is no source and no witness, in the same words', async () => {
	await moving(INPUTS[3], (other) =>
		refuses('source-admission', { prepare: ({ temporary }) => (other.file = temporary) })
	);
	const witness = (world) => path.join(world.work(), 'native-capture-completion');
	await refuses('native-capture-completion-build', {
		changes: {
			compile(_phase, world) {
				fs.rmSync(witness(world));
				fs.mkdirSync(witness(world));
			}
		}
	});
	// A link to the very same program or library is refused as well.
	await refuses('actual-native-capture-completion', {
		changes: { capture: (_phase, world) => void linked(witness(world)) }
	});
	await refuses('native-capture-completion-build', {
		changes: {
			compile: (_phase, world) => void linked(path.join(world.work(), 'repository', LIBRARY))
		}
	});
});

linux('the tools are the ones of the system without a path, and a pipe is none', async () => {
	const place = {};
	const back = movedPlaces((name) =>
		place.tools && /^\/usr\/bin\/(cc|luajit|lua5\.4)$/.test(name)
			? path.join(place.tools, path.basename(name))
			: name
	);
	try {
		const { status } = await qualify({
			environment: { PATH: undefined },
			prepare: ({ tools }) => (place.tools = tools)
		});
		assert.equal(status, 0);
	} finally {
		back();
	}
	const piped = await qualify({
		prepare(world) {
			const first = path.join(world.temporary, 'pipes');
			fs.mkdirSync(first);
			pipe(path.join(first, 'cc'), 0o755);
			world.environment.PATH = `${first}:${world.tools}`;
		}
	});
	assert.equal(piped.status, 0);
});

linux('a work folder is named by an absolute path, and the canonical one is private', async () => {
	const { temporaryWorkRoot } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'ergopti-relative-'));
	const cwd = process.cwd();
	try {
		fs.mkdirSync(path.join(folder, 'work'), { mode: 0o700 });
		process.chdir(folder);
		const named = (place) => temporaryWorkRoot({ ERGOPTI_UPDATER_TEMP_NATIVE_WORK_ROOT: place });
		assert.throws(() => named('work'), { message: REFUSED });
		assert.throws(() => named(7), { message: REFUSED });
	} finally {
		process.chdir(cwd);
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

linux('evidence that is a pipe is refused at once', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-piped-evidence-'));
	try {
		const words = [RUNNER, '--evidence', 'ownership', pipe(path.join(folder, 'pipe')), HEAD];
		const { status, stderr } = spawnSync(process.execPath, words, { cwd: ROOT, encoding: 'utf8' });
		assert.deepEqual([status, stderr], [1, '[FAIL] Temporary updater evidence refused.\n']);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
