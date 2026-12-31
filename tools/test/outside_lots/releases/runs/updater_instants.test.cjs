// tools/test/outside_lots/releases/runs/updater_instants.test.cjs

/**
 * ==============================================================================
 * MODULE: Updater Runs Instants Test
 * DESCRIPTION:
 * Something moves at one exact instant of the two native runs of the updater: once the
 * last source is copied, as the shell is looked for, as the work folder is made. The
 * run starts no program after it, rather than find it out once the program ran.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const host = require('../../../../lib/host/git-bash.cjs');
const {
	altered,
	atTheEnd,
	linux,
	moving,
	planting,
	repo,
	whenTouched
} = require('../../support/native_run_world.cjs');
const archive = require('../../support/updater_archive_world.cjs');
const temporary = require('../../support/updater_temporary_world.cjs');

const FINDER = repo('{tools.lib}/host/git-bash.cjs');
const STAMP = repo('{tools.build}/write_build_stamp.sh');
const nothingStarted = ({ started }) => assert.deepEqual(started, []);

/** Runs a case once this copy of a source is written. */
const onceCopied = (file, happens, act) =>
	whenTouched('writeFileSync', (place) => place.endsWith(`/owner/${file}`), happens, act);

/** Runs a case with this in place of what finds the shell. */
async function findingTheShell(double, act) {
	const real = host.bashExecutable;
	host.bashExecutable = double(real);
	try {
		await act();
	} finally {
		host.bashExecutable = real;
	}
}

linux('a source that moves once all are copied stops the run before its first program', () => {
	const { INPUTS, refuses } = temporary;
	const seen = {};
	return moving(INPUTS[0], (other) =>
		onceCopied(
			INPUTS.at(-1),
			() => (other.file = altered(INPUTS[0], seen.world)),
			() =>
				refuses('source-admission', {
					prepare: (world) => void (seen.world = world),
					act: nothingStarted
				})
		)
	);
});

linux('a finder of the shell that moves as it answers is refused where it answered', () =>
	moving(FINDER, (other) => {
		const seen = {};
		const double = (real) => () => {
			other.file = altered(FINDER, seen.world);
			return real();
		};
		return findingTheShell(double, () =>
			temporary.refuses('working-tree-snapshot', {
				prepare: (world) => void (seen.world = world)
			})
		);
	})
);

linux(
	'the work folder is ours to write in, whatever this account takes away by default',
	async () => {
		const { mkdtempSync } = fs;
		fs.mkdtempSync = (prefix, ...rest) => {
			if (!prefix.includes('ergopti-updater-temp-native-')) return mkdtempSync(prefix, ...rest);
			const mask = process.umask(0o277);
			try {
				return mkdtempSync(prefix, ...rest);
			} finally {
				process.umask(mask);
			}
		};
		try {
			const { status } = await temporary.qualify({}, (world) =>
				assert.equal(fs.statSync(world.work()).mode & 0o7777, 0o700)
			);
			assert.equal(status, 0);
		} finally {
			fs.mkdtempSync = mkdtempSync;
		}
	}
);

linux('a run whose time ends once its sources are copied starts no program', () => {
	const { OWNER_INPUTS } = require(archive.RUNNER);
	return atTheEnd((late) =>
		onceCopied(
			OWNER_INPUTS.at(-1),
			() => late(1800000000000n),
			() => archive.refuses('prerequisites', { act: nothingStarted })
		)
	);
});

linux('a finder of the shell that moved is not even asked', async () => {
	let asked = 0;
	const double = (real) => () => {
		asked += 1;
		return real();
	};
	await moving(FINDER, (other) =>
		findingTheShell(double, () =>
			archive.refuses('working-tree-snapshot', {
				changes: { snapshot: (_phase, world) => void (other.file = altered(FINDER, world)) }
			})
		)
	);
	assert.equal(asked, 0);
});

linux('a file planted where a copy goes is not taken for it', async () => {
	await planting(
		(place) => place.endsWith(`/owner/${temporary.INPUTS[0]}`),
		() => temporary.refuses('source-admission', { act: nothingStarted }, { reason: /^EEXIST/ })
	);
	const { OWNER_INPUTS } = require(archive.RUNNER);
	await planting(
		(place) => place.endsWith(`/owner/${OWNER_INPUTS[0]}`),
		() => archive.refuses('prerequisites', { act: nothingStarted }, /^EEXIST/)
	);
	await planting(
		(place) => /ergopti-updater-archive-native-[^/]+\/bin\/curl$/.test(place),
		() => archive.refuses('actual-curl', {}, /^EEXIST/)
	);
});

linux('a builder that moves as the version is read builds nothing', () => {
	const seen = {};
	return moving(STAMP, (other) =>
		whenTouched(
			'readFileSync',
			(place) => place.endsWith('/owner/package.json'),
			// Once held to its digest, then read for its version.
			(time) => time === 2 && (other.file = altered(STAMP, seen.world)),
			() =>
				archive.refuses('canonical-build', {
					prepare: (world) => void (seen.world = world),
					act: ({ started }) => assert.equal(archive.stepOf(started.at(-1)), 'curl')
				})
		)
	);
});
