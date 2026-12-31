// tools/build/macos/release/macos-update-identity.cjs

/**
 * ==============================================================================
 * MODULE: macOS Update Identity
 * DESCRIPTION:
 * Refuses a macOS release whose update key or signing certificate differs from
 * the ones the published applications carry (macos-update-identity.json).
 *
 * FEATURES & RATIONALE:
 * 1. An installed copy accepts an update only when its own SUPublicEDKey
 *    verifies the archive. A release built with another key installs well by
 *    hand and then cuts every installed copy off, which no launch test shows.
 * 2. The certificate decides whether macOS carries the user's permissions over
 *    to the new build: another one, or none, costs every user each grant.
 * 3. The signatures are verified with the published public key itself, not with
 *    the private key that made them: a private key that does not belong to the
 *    published public key signs and self-verifies without a complaint.
 * 4. Sparkle compares CFBundleVersion, never the version users read. It is the
 *    run number of ci.yml, which GitHub starts again at 1 for a workflow under
 *    another file name: no installed copy would then see any later release.
 *
 * Usage:
 *   node macos-update-identity.cjs app <application>
 *   node macos-update-identity.cjs release <application>
 *   node macos-update-identity.cjs archives <directory>...
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const PINNED = require('./macos-update-identity.json');

const SIGNATURE_FILE = /^_(.+)\.sig$/;
const SIGNATURE = /sparkle:edSignature="([A-Za-z0-9+/]{86}==)" length="([1-9][0-9]*)"/;

/** Runs one macOS tool and returns its standard output. */
function run(executable, args) {
	const result = spawnSync(executable, args, { encoding: 'utf8' });
	if (result.error) throw result.error;
	if (result.status !== 0)
		throw new Error(`${executable} failed: ${result.status}\n${result.stderr}`);
	return result.stdout;
}

/**
 * Reads what an application would be checked against after its installation.
 * @param {string} application The signed .app.
 * @return {{sparkle_public_key: string|undefined, signing_certificate_sha1: string|undefined, build: string|undefined}}
 */
function readApplication(application) {
	const info = JSON.parse(
		run('/usr/bin/plutil', [
			'-convert',
			'json',
			'-o',
			'-',
			path.join(application, 'Contents', 'Info.plist')
		])
	);
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'macos-update-identity-'));
	try {
		const prefix = path.join(scratch, 'certificate');
		run('/usr/bin/codesign', ['-d', `--extract-certificates=${prefix}`, application]);
		// codesign writes the leaf as <prefix>0, and nothing for an ad hoc signature.
		const leaf = `${prefix}0`;
		return {
			sparkle_public_key: info.SUPublicEDKey,
			build: info.CFBundleVersion,
			signing_certificate_sha1: fs.existsSync(leaf)
				? crypto.createHash('sha1').update(fs.readFileSync(leaf)).digest('hex').toUpperCase()
				: undefined
		};
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

/**
 * Says how an application's identity differs from the published one.
 * @param {{sparkle_public_key?: string, signing_certificate_sha1?: string}} actual The identity read.
 * @param {typeof PINNED} [pinned] The published identity.
 * @return {string[]} One line per difference, empty when they agree.
 */
function differences(actual, pinned = PINNED) {
	const lines = [];
	if (actual.sparkle_public_key !== pinned.sparkle_public_key)
		lines.push(
			`the update key is ${actual.sparkle_public_key ?? 'absent'}, the published applications carry ` +
				`${pinned.sparkle_public_key}: every installed copy would refuse this release and every later one.`
		);
	if (actual.signing_certificate_sha1 !== pinned.signing_certificate_sha1)
		lines.push(
			`the signing certificate is ${actual.signing_certificate_sha1 ?? 'absent (ad hoc signature)'}, the ` +
				`published applications carry ${pinned.signing_certificate_sha1}: macOS would ask every user for each permission again.`
		);
	return lines;
}

/**
 * Says why the installed copies would not see a build as an update.
 * @param {string|undefined} build The release's CFBundleVersion.
 * @param {string} [published] The highest build number published when this was written.
 * @return {string[]} One line, or none when the build is higher.
 */
function staleBuild(build, published = PINNED.published_build) {
	const numbers = (text) => (/^\d+(\.\d+)*$/.test(text ?? '') ? text.split('.').map(Number) : null);
	const [mine, theirs] = [numbers(build), numbers(published)];
	const at = mine?.findIndex((number, index) => number !== (theirs[index] ?? 0));
	// Equal or unreadable numbers have no first difference, so nothing compares above.
	if (mine?.[at] > (theirs[at] ?? 0)) return [];
	return [
		`the build number is ${build ?? 'absent'}, not above the published ${published}: no installed copy would ` +
			'see this release. It is the run number of ci.yml, which starts again when that file is renamed.'
	];
}

/**
 * Verifies every Sparkle signature of a directory with the published public key.
 * @param {string} directory Holds each archive beside its _<archive>.sig.
 * @param {string} [publicKey] The Sparkle public key, in base64.
 * @return {string[]} The archives verified.
 */
function verifyArchives(directory, publicKey = PINNED.sparkle_public_key) {
	const key = crypto.createPublicKey({
		key: {
			kty: 'OKP',
			crv: 'Ed25519',
			x: Buffer.from(publicKey, 'base64').toString('base64url')
		},
		format: 'jwk'
	});
	const verified = [];
	for (const file of fs.readdirSync(directory).sort()) {
		const archive = SIGNATURE_FILE.exec(file)?.[1];
		if (archive === undefined || !fs.existsSync(path.join(directory, archive))) continue;
		const signature = SIGNATURE.exec(fs.readFileSync(path.join(directory, file), 'utf8'));
		const payload = fs.readFileSync(path.join(directory, archive));
		if (
			!signature ||
			Number(signature[2]) !== payload.length ||
			!crypto.verify(null, payload, key, Buffer.from(signature[1], 'base64'))
		)
			throw new Error(
				`${archive} is not signed with the private key of the published update key: every installed copy would refuse it.`
			);
		verified.push(archive);
	}
	if (verified.length === 0) throw new Error(`${directory} holds no signed archive.`);
	return verified;
}

function main(argv) {
	const [operation, ...targets] = argv;
	if (['app', 'release'].includes(operation) && targets.length === 1) {
		const application = readApplication(targets[0]);
		const found = differences(application);
		if (operation === 'release') found.push(...staleBuild(application.build));
		if (found.length > 0) throw new Error(`${targets[0]}: ${found.join('\n')}`);
		console.log(`${targets[0]} carries the published update key and signing certificate.`);
	} else if (operation === 'archives' && targets.length > 0) {
		for (const directory of targets)
			console.log(
				`${directory}: ${verifyArchives(directory).join(', ')} verify with the published update key.`
			);
	} else
		throw new Error(
			'Usage: macos-update-identity.cjs app|release <application> | archives <directory>...'
		);
}

if (require.main === module) {
	try {
		main(process.argv.slice(2));
	} catch (error) {
		console.error(`::error title=macOS update identity::${error.message.replaceAll('\n', '%0A')}`);
		process.exitCode = 1;
	}
}

module.exports = { PINNED, differences, staleBuild, verifyArchives };
