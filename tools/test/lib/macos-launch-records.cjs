// tools/test/lib/macos-launch-records.cjs

/**
 * ==============================================================================
 * MODULE: Launch Records By macOS Cell
 * DESCRIPTION:
 * Says which launch, cold bootstrap and guardian records the Install and launch
 * cells of the macOS lane leave, so that the verdict of the stage and the one of
 * the Apple silicon cells beside it each judge their own.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const macRoles = require('../../ci/verdicts/macos-stage-roles.cjs');

/** The keys of the records each kind of cell leaves. */
function recordKeys(cells) {
	const launches = cells.filter((cell) => cell.role === 'launch');
	return {
		evidence: launches.flatMap((cell) =>
			macRoles.lotScenarios(cell.scenario).map((scenario) => `${cell.runner}/${scenario}`)
		),
		coldBootstrap: cells.filter(macRoles.receivesColdBootstrap).map((cell) => cell.runner),
		guardian: launches.map((cell) => `${cell.runner}/${cell.scenario}`)
	};
}

/** Splits records into those some cells left and the others. */
function partitionRecords(cells, { evidence, coldBootstrap, guardian }) {
	const keys = recordKeys(cells);
	const split = (records, known, keyOf) => [
		records.filter((record) => known.includes(keyOf(record))),
		records.filter((record) => !known.includes(keyOf(record)))
	];
	const launches = split(evidence, keys.evidence, (one) => `${one?.runner}/${one?.scenario}`);
	const cold = split(coldBootstrap, keys.coldBootstrap, (one) => one?.runner);
	const guardians = split(guardian, keys.guardian, (one) => `${one?.runner}/${one?.lot}`);
	const [own, others] = [0, 1].map((side) => ({
		evidence: launches[side],
		coldBootstrap: cold[side],
		guardian: guardians[side]
	}));
	return { own, others };
}

/** Reads the records of one name without merging identically named files from matrix artifacts. */
function readRecords(directory, name) {
	return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
		const file = path.join(directory, entry.name);
		if (entry.isDirectory()) return readRecords(file, name);
		return entry.name === name ? [JSON.parse(fs.readFileSync(file, 'utf8'))] : [];
	});
}

module.exports = { partitionRecords, readRecords, recordKeys };
