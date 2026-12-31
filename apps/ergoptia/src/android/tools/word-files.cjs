// apps/ergoptia/src/android/tools/word-files.cjs

/**
 * ==============================================================================
 * MODULE: Where The App Finds Its Words
 * DESCRIPTION:
 * An app of a release downloads the words of its languages from that release. An
 * app built by hand has no release to ask, and would correct nothing: it may carry
 * the same files instead, which the app then checks and keeps as if they had come
 * from the network.
 *
 * FEATURES & RATIONALE:
 * 1. ANDROID_CARRY_WORDS=1 makes the app carry them, and weigh several times more.
 *    Together with ANDROID_RELEASE_TAG it is refused: no release is that heavy.
 * 2. The suites and the budgets refuse it: they measure the app that is published.
 * 3. A carried file loses its « .gz »: aapt would unpack it and drop the ending, and
 *    its digest would no longer be the one of the list.
 * ==============================================================================
 */

'use strict';

/** Where the app looks for a file it carries, as Languages.java reads it. */
const CARRIED_ANY = 'asset:';
const CARRIED = `${CARRIED_ANY}words/`;
const PACKED = /\.gz$/;
const CARRIED_ENDING = '.packed';

/** Whether this build carries the words. */
function carries(env = process.env) {
	const asked = env.ANDROID_CARRY_WORDS;
	if (asked !== undefined && asked !== '' && asked !== '1')
		throw new Error('ANDROID_CARRY_WORDS is 1, or not set');
	if (asked === '1' && env.ANDROID_RELEASE_TAG)
		throw new Error('ANDROID_CARRY_WORDS with ANDROID_RELEASE_TAG: a release downloads its words');
	return asked === '1';
}

/**
 * The first line of the list the app holds: where its files are.
 * @param {string} releases The address of a file of a release, with {tag} and {asset}.
 * @returns {string} An address to end with the name of a file, or « none ».
 */
function placeOf(releases, env = process.env) {
	if (carries(env)) return CARRIED;
	const tag = env.ANDROID_RELEASE_TAG;
	return tag ? releases.replace('{tag}', tag).replace('{asset}', '') : 'none';
}

/** The name of a file in the app. */
const carriedName = (file) => file.replace(PACKED, CARRIED_ENDING);

/** Stops a tool that measures or tests the published app. */
function refuse(env = process.env) {
	if (carries(env))
		throw new Error('ANDROID_CARRY_WORDS: the app is tested and measured without it');
}

module.exports = Object.freeze({ CARRIED, CARRIED_ANY, carriedName, carries, placeOf, refuse });
