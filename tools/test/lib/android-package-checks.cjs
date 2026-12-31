// tools/test/lib/android-package-checks.cjs

/**
 * ==============================================================================
 * MODULE: Android Package Checks
 * DESCRIPTION:
 * What test-android-app.cjs asks of the two tools that make the packages of a
 * release: the one that opens the signing key and the one that adds the files of
 * the languages to the complete app.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../../lib/repo-paths.cjs');

const TOOLS = repoPaths.abs('ergoptia.android', 'tools');

/** A stand-in of keytool: what a keystore answers to « -list », then whether its key signs. */
const KEYTOOL = `#!${process.execPath}
const { said = '', opens = true, signs = true } = JSON.parse(process.env.KEYSTORE_SAYS);
const isList = process.argv.includes('-list');
if (process.argv.includes(process.env.ANDROID_KEYSTORE_PASS)) throw new Error('the password is shown');
if (isList) console.log(said);
process.exitCode = (isList ? opens : signs) ? 0 : 1;
`;

/** A keystore that cannot sign alone is told in plain words, before anything is built. */
function checkSigningKey() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-android-key-'));
	try {
		const [file, empty] = ['held', 'empty'].map((name) => path.join(folder, name));
		fs.writeFileSync(file, 'a keystore');
		fs.writeFileSync(empty, '');
		fs.writeFileSync(path.join(folder, 'keytool'), KEYTOOL, { mode: 0o755 });
		const verdict = (says, key = file) => {
			const child = spawnSync(process.execPath, [path.join(TOOLS, 'signing-key.cjs')], {
				encoding: 'utf8',
				env: {
					...process.env,
					PATH: `${folder}${path.delimiter}${process.env.PATH}`,
					...{ ANDROID_KEYSTORE: key, ANDROID_KEYSTORE_PASS: 'secret' },
					KEYSTORE_SAYS: JSON.stringify(says)
				}
			});
			return { status: child.status, said: child.stderr.trim() };
		};
		const entry = (name, type = 'PrivateKeyEntry') => `Alias name: ${name}\nEntry type: ${type}\n`;
		assert.deepEqual(verdict({ said: entry('app') }), { status: 0, said: '' });
		for (const [says, why, key] of [
			[{ opens: false, said: 'keystore password was incorrect' }, /PASS does not open it$/],
			[{ opens: false, said: 'Invalid keystore format' }, /no keystore in this file$/],
			[{ said: entry('app') + entry('old') }, /must hold one key .* not 2 entries with 2 keys$/],
			[{ said: entry('app', 'trustedCertEntry') }, /not 1 entries with 0 keys$/],
			[{ said: '' }, /not 0 entries with 0 keys$/],
			[{ said: entry('app'), signs: false }, /the key has another password than its keystore/],
			[{ said: entry('app') }, /there is no keystore, or an empty one$/, empty],
			[{ said: entry('app') }, /there is no keystore, or an empty one$/, path.join(folder, 'gone')]
		]) {
			const { status, said } = verdict(says, key);
			assert.equal(status, 1, String(why));
			assert.match(said, /^::error title=Android signing key::/);
			assert.match(said, why);
		}
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

/** A complete app is the light one and its files, stored as they are: anything more, a model for one, stops the build. */
function checkPackedFiles() {
	const { checkPacked } = require(path.join(TOOLS, 'carried-files.cjs'));
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'packed-'));
	const place = 'assets/language-files/words.packed';
	const files = new Map([[place, Buffer.from('words')]]);
	const zip = (name, entries, how = '-0') => {
		const root = path.join(folder, `${name}-root`);
		for (const [entry, text] of Object.entries(entries)) {
			fs.mkdirSync(path.dirname(path.join(root, entry)), { recursive: true });
			fs.writeFileSync(path.join(root, entry), text);
		}
		const file = path.join(folder, `${name}.apk`);
		const { status } = spawnSync('zip', ['-q', '-r', '-D', how, file, '.'], { cwd: root });
		assert.equal(status, 0, 'zip');
		return file;
	};
	try {
		const light = zip('light', { 'classes.dex': 'code' });
		const packed = (name, more) =>
			checkPacked(light, zip(name, { 'classes.dex': 'code', ...more }), files);
		packed('right', { [place]: 'words' });
		const other = /is not the light one with the files it carries/;
		assert.throws(() => packed('none', {}), other);
		assert.throws(() => packed('model', { [place]: 'words', 'assets/model.gguf': 'x' }), other);
		const again = zip('again', { 'classes.dex': 'code', [place]: 'words'.repeat(99) }, '-9');
		const long = new Map([[place, Buffer.from('words'.repeat(99))]]);
		assert.throws(() => checkPacked(light, again, long), /^Error: packed again: .*words\.packed$/);
		assert.throws(() => packed('altered', { [place]: 'wordz' }), /words\.packed was altered/);
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
}

module.exports = { checkPackedFiles, checkSigningKey };
