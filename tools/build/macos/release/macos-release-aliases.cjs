// tools/build/macos/release/macos-release-aliases.cjs

/**
 * ==============================================================================
 * MODULE: macOS Release Asset Aliases
 * DESCRIPTION:
 * Publishes the signed application a second time under the asset and bundle
 * names of the builds before the Ergoptia rename (ErgoptiPlus.app.zip,
 * ErgoptiPlus.app.tar.xz and their Sparkle signatures), and writes the Sparkle
 * feed from them, so an installed 1.1.x updates to the renamed build.
 *
 * FEATURES & RATIONALE:
 * 1. Sparkle (2.9.5 SUInstaller) looks inside the downloaded archive for a
 *    bundle with the host's file name or display name, or else with the host's
 *    bundle identifier. A 1.1.x host is ErgoptiPlus.app, com.ergoptiplus.app,
 *    so the renamed build must sit in the archive under the former bundle name.
 *    SUUpdateValidator then accepts the new bundle identifier because the
 *    archive passes the same EdDSA key. The renamed host finds the same bundle
 *    by its own identifier, so one feed serves both until the aliases retire.
 * 2. Same signed bytes: the bundle folder name is not sealed by the code
 *    signature, so the alias archives hold the exact signed application,
 *    archived, restored and checked by the producer of the primary archives.
 * 3. Names from one place: the former bundle name is identifiers.json
 *    macos_former.bundle, the formats are the declared macOS archives.
 *
 * Usage:
 *   node tools/build/macos/release/macos-release-aliases.cjs archive <signed-app> <alias-dir>
 *   node tools/build/macos/release/macos-release-aliases.cjs sign <alias-dir> <sign_update> <key-file>
 *   node tools/build/macos/release/macos-release-aliases.cjs appcast   (generate_appcast.sh environment, ARCHIVE_DIR=<alias-dir>)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { shared } = require('../../../lib/paths.cjs');
const identifiers = require('../../../lib/product/identifiers.cjs');
const { createArchives, resolveArchives } = require('./macos-release-archives.cjs');
const { signArchives, generateAppcast } = require('./macos-release-publication.cjs');

const EXTENSIONS = new Map([
	['zip', '.zip'],
	['tar.xz', '.tar.xz']
]);

/**
 * The updater defaults with each declared macOS archive renamed to the former bundle name.
 * @param {object} [defaults] The shared updater defaults (read from disk by default).
 * @return {object} A copy whose macOS archive names are the aliases.
 */
function aliasDefaults(defaults) {
	const source =
		defaults ?? JSON.parse(fs.readFileSync(shared('updater/data/defaults.json'), 'utf8'));
	const former = identifiers.macos_former?.bundle;
	if (typeof former !== 'string' || !former.endsWith('.app') || former === identifiers.app.bundle)
		throw new Error('The former macOS bundle name is not declared apart from the current one.');
	const copy = JSON.parse(JSON.stringify(source));
	for (const binding of copy.release_install.macos_archives) {
		const extension = EXTENSIONS.get(binding.format);
		if (!extension) throw new Error('A declared macOS archive format has no alias.');
		copy.release_assets[binding.asset_key] = former + extension;
	}
	resolveArchives(copy);
	return copy;
}

/**
 * The alias asset names, in the declared archive order.
 * @param {object} [defaults] The shared updater defaults.
 * @return {string[]}
 */
function aliasNames(defaults) {
	return resolveArchives(aliasDefaults(defaults)).map((archive) => archive.name);
}

/**
 * Archives the signed application under the former bundle name.
 * @param {string} application The signed Ergoptia.app.
 * @param {string} output The empty alias directory.
 * @return {Array<{name: string, format: string, path: string}>}
 */
function archiveAliases(application, output) {
	const app = path.resolve(application);
	if (path.basename(app) !== identifiers.app.bundle)
		throw new Error('The alias source must be the current application bundle.');
	// The archive producer admits only an absolute output directory.
	const destination = path.resolve(output);
	fs.mkdirSync(destination, { recursive: true });
	const stage = fs.mkdtempSync(path.join(destination, '.alias-bundle-'));
	try {
		const copy = path.join(stage, identifiers.macos_former.bundle);
		// ditto keeps the signature, extended attributes and modes of every file.
		const copied = spawnSync('/usr/bin/ditto', [app, copy], { encoding: 'utf8' });
		if (copied.error) throw copied.error;
		if (copied.status !== 0) throw new Error(`ditto failed: ${copied.status}\n${copied.stderr}`);
		return createArchives(copy, destination, { defaults: aliasDefaults() });
	} finally {
		fs.rmSync(stage, { recursive: true, force: true });
	}
}

if (require.main === module) {
	const [operation, ...args] = process.argv.slice(2);
	let result;
	if (operation === 'archive' && args.length === 2) result = archiveAliases(args[0], args[1]);
	else if (operation === 'sign' && args.length === 3)
		result = signArchives(args[0], args[1], args[2], { defaults: aliasDefaults() });
	else if (operation === 'appcast' && args.length === 0)
		result = generateAppcast(process.env, { defaults: aliasDefaults() });
	else if (operation === 'names' && args.length === 0) result = aliasNames();
	else throw new Error('Expected archive, sign, appcast or names.');
	process.stdout.write(JSON.stringify(result) + '\n');
}

module.exports = { aliasDefaults, aliasNames, archiveAliases };
