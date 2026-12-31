// tools/lib/ios-backups.cjs

/**
 * ==============================================================================
 * MODULE: iOS Keyboard Backups
 * DESCRIPTION:
 * Reads in the log of the iOS keyboard and of its app what iOS will take in its
 * backups: all that was learned and chosen, unless the user said no, and never the
 * private copies nor what can be downloaded again (Store.swift, SystemBackup.swift).
 *
 * FEATURES & RATIONALE:
 * 1. Each program asks iOS again after it set the value, and a debug build says the
 *    answer: only a simulator or a device can tell.
 * 2. Each choice must have been seen with its answer: silence is not a proof.
 * ==============================================================================
 */

'use strict';

/** What a run must see of each folder, as SystemBackup.Folder names it: taken, and left out. */
const EXPECTED = { own: [true, false], group: [true, false], apart: [false], again: [false] };
/** « backup.folder.taken.asked ». */
const SAID = /backup\.(\w+)\.(true|false)\.(true|false)/g;

/**
 * Names what the log fails to prove.
 * @param {string} log What the keyboard and the app wrote.
 * @returns {string[]} One line for each folder iOS treats otherwise than asked, or that was not seen both ways.
 */
function backupFaults(log) {
	const said = [...log.matchAll(SAID)].map(([, folder, is, asked]) => ({ folder, is, asked }));
	const faults = said
		.filter(({ is, asked }) => is !== asked)
		.map(({ folder, is, asked }) => `${folder}: taken is ${is}, asked ${asked}`);
	for (const [folder, choices] of Object.entries(EXPECTED))
		for (const choice of choices)
			if (!said.some((one) => one.folder === folder && one.asked === String(choice)))
				faults.push(`${folder}: never asked ${choice}`);
	return [...new Set(faults)];
}

module.exports = { backupFaults };
