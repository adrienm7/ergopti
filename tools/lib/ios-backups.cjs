// tools/lib/ios-backups.cjs

/**
 * ==============================================================================
 * MODULE: iOS Keyboard Backups
 * DESCRIPTION:
 * Reads in the log of the iOS keyboard whether iOS leaves its folders out of the
 * backups: what is learned from the user stays on the device (Store.swift).
 *
 * FEATURES & RATIONALE:
 * 1. The keyboard asks iOS again after it set the value, and a debug build says the
 *    answer: only a simulator or a device can tell.
 * 2. A folder the log does not name counts as saved: silence is not a proof.
 * ==============================================================================
 */

'use strict';

/** The folders of the keyboard, as Store.swift names them: its own, and the one it shares with the app. */
const FOLDERS = ['own', 'group'];
const SAID = /backups leave out (\w+): (true|false)/g;

/**
 * Names the folders that a backup would take.
 * @param {string} log What the keyboard wrote.
 * @returns {string[]} Those said to be saved once at least, and those never named.
 */
function savedFolders(log) {
	const said = [...log.matchAll(SAID)].map(([, name, isLeftOut]) => ({
		name,
		isLeftOut: isLeftOut === 'true'
	}));
	return FOLDERS.filter((folder) => {
		const answers = said.filter(({ name }) => name === folder);
		return answers.length === 0 || answers.some(({ isLeftOut }) => !isLeftOut);
	});
}

module.exports = { savedFolders };
