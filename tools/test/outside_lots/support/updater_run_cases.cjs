// tools/test/outside_lots/support/updater_run_cases.cjs

/**
 * ==============================================================================
 * MODULE: Cases Of The Native Runs
 * DESCRIPTION:
 * What every native run must hold the same way: its own repository, its shell,
 * the snapshot of its commit, and its silence on another system. Each run gives
 * its own way to go through a case and to be refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { ROOT, WRONG_SHELLS, copyInputs } = require('./native_run_world.cjs');
const host = require('../../../lib/host/git-bash.cjs');

/** What a run answers, and says, where it is not Linux. */
async function elsewhere(runner) {
	const { platform } = process;
	const said = [];
	Object.defineProperty(process, 'platform', { value: 'darwin' });
	try {
		return { status: await require(runner).run({ log: (line) => said.push(line) }), said };
	} finally {
		Object.defineProperty(process, 'platform', { value: platform });
	}
}

/** Rewrites fields of the receipt a snapshot has just written. */
const receiptWith =
	(change) =>
	({ args }) => {
		const file = path.join(args[args.indexOf('--output') + 1], 'ADMISSION.json');
		const receipt = JSON.parse(fs.readFileSync(file, 'utf8'));
		fs.writeFileSync(file, JSON.stringify({ ...receipt, ...change }));
	};

/** Only the snapshot of the working tree of the commit is taken. */
async function refusesOtherSnapshots(refused) {
	for (const change of [
		{ phase: 'other' },
		{ source_head: 'b'.repeat(40) },
		{ inventory_sha256: undefined },
		{ inventory_sha256: '1'.repeat(65) },
		{ inventory_sha256: `x${'1'.repeat(64)}` }
	])
		await refused({ changes: { snapshot: receiptWith(change) } });
}

/** By default the run is the one of its repository; a copy elsewhere is not. */
async function holdsItsRepository(qualify, refused, inputs) {
	const { status } = await qualify({ options: { root: undefined } }, ({ started }) =>
		assert.equal(started[0].args[1], ROOT)
	);
	assert.equal(status, 0);
	const other = {};
	await refused({
		prepare(world) {
			other.root = path.join(world.temporary, 'other');
			copyInputs(inputs, other.root);
		},
		options: {
			get root() {
				return other.root;
			}
		}
	});
}

/** The shell of the build is a program found by an absolute path. */
async function refusesWrongShells(refused) {
	const real = host.bashExecutable;
	try {
		for (const [shell, reason] of WRONG_SHELLS)
			await refused(
				{ prepare: ({ temporary }) => (host.bashExecutable = () => shell(temporary)) },
				reason
			);
	} finally {
		host.bashExecutable = real;
	}
}

module.exports = { elsewhere, holdsItsRepository, refusesOtherSnapshots, refusesWrongShells };
