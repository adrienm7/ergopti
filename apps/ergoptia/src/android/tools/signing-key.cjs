// apps/ergoptia/src/android/tools/signing-key.cjs

/**
 * ==============================================================================
 * MODULE: Android Signing Key
 * DESCRIPTION:
 * Opens the keystore of the published app and names its one key, or says in plain
 * words why it cannot sign. The secrets of a repository cannot be read back, so a
 * wrong one was only found at the end of a build.
 *
 * FEATURES & RATIONALE:
 * 1. A second key is refused: which one signs would be a guess, and Android refuses
 *    every later update of an app once it is signed with another key.
 * 2. The key signs something here: it can have a password of its own, which opening
 *    the keystore does not tell.
 * 3. What keytool says is read and never shown: the sentence shown is ours.
 *
 * USAGE: node signing-key.cjs, with ANDROID_KEYSTORE and ANDROID_KEYSTORE_PASS
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');

/** The variable that holds the password, which no command line shows. */
const PASSWORD = 'ANDROID_KEYSTORE_PASS';

/** Runs keytool on a keystore, in English whatever the host speaks. */
function keytool(command, file, args = []) {
	const { error, status, stdout } = spawnSync(
		'keytool',
		[...['-J-Duser.language=en', command, '-keystore', file, '-storepass:env', PASSWORD], ...args],
		{ encoding: 'utf8', env: { ...process.env, LC_ALL: 'C' }, input: '' }
	);
	if (error) throw error;
	return { isDone: status === 0, said: stdout };
}

/** Why a keystore does not open. */
const whyClosed = (said) =>
	/password was incorrect/.test(said) ? `${PASSWORD} does not open it` : `no keystore in this file`;

/**
 * The name of the one key of a keystore, once it has signed something.
 * @param {string} file The keystore, whose password is in ANDROID_KEYSTORE_PASS.
 * @returns {string} The name to sign with.
 */
function aliasOf(file) {
	if (!fs.existsSync(file) || fs.statSync(file).size === 0)
		throw new Error('the Android signing key: there is no keystore, or an empty one');
	const list = keytool('-list', file, ['-rfc']);
	if (!list.isDone) throw new Error(`the Android signing key: ${whyClosed(list.said)}`);
	const names = [...list.said.matchAll(/^Alias name: (.+)$/gm)].map(([, name]) => name);
	const keys = [...list.said.matchAll(/^Entry type: PrivateKeyEntry$/gm)];
	if (names.length !== 1 || keys.length !== 1)
		throw new Error(
			`the Android signing key: the keystore must hold one key and nothing else, not ${names.length} entries with ${keys.length} keys`
		);
	const signed = keytool('-certreq', file, ['-alias', names[0], '-keypass:env', PASSWORD]);
	if (!signed.isDone)
		throw new Error(
			`the Android signing key: the key has another password than its keystore, ${PASSWORD}`
		);
	return names[0];
}

module.exports = Object.freeze({ aliasOf });

if (require.main === module) {
	const { releaseKey } = require('./build-apk.cjs');
	try {
		aliasOf(releaseKey());
		console.log('The Android signing key opens, is alone in its keystore, and signs.');
	} catch (error) {
		console.error(`::error title=Android signing key::${error.message}`);
		process.exitCode = 1;
	}
}
