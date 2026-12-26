// tools/build/linux/linux-release-aliases.cjs

/**
 * ==============================================================================
 * MODULE: Linux Release Asset Aliases
 * DESCRIPTION:
 * Publishes every Linux asset of a release a second time under the name it had
 * up to 1.1.x (Ergopti+), so the installed 1.1.x updaters, AppImageUpdate and
 * every old download link keep finding it after the rename to Ergoptia.
 *
 * FEATURES & RATIONALE:
 * 1. The 1.1.x Linux updater looks its asset up by exact name
 *    (release_assets.linux_bundle and linux_appimage of ITS defaults), accepts
 *    a checksum record only when it names that asset, and verifies a detached
 *    signature whose record binds the asset name. An alias is therefore the
 *    same bytes under the former name, with its own checksum record and, signed
 *    by the release lane (update-asset-signature.cjs release-sign), its own
 *    signature: a copy of the new .sha256 or .sig would be refused.
 * 2. AppImages up to 1.1.x embed the glob ErgoptiPlus-*x86_64.AppImage.zsync,
 *    and a .zsync names the file it describes in its Filename and URL headers:
 *    the alias .zsync is the new one with those two headers set to the former
 *    name (the block checksums depend only on the bytes).
 * 3. The aliases are published until two stable releases after 1.2.0 have
 *    shipped and 2027-02-12 has passed (maintainer decision of 2026-12-14);
 *    then this file, its call sites and its test are removed.
 *
 * Usage:
 *   node tools/build/linux/linux-release-aliases.cjs make <build dir> <new asset>...
 *   node tools/build/linux/linux-release-aliases.cjs names <new asset>...
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

/** Each Linux asset's 1.2.0 name and the name it had up to 1.1.x. */
const ALIASES = Object.freeze({
	'ergoptia-linux.tar.gz': 'ergopti-plus-linux.tar.gz',
	'Ergoptia-x86_64.AppImage': 'ErgoptiPlus-x86_64.AppImage',
	'Ergoptia-linux-amd64.deb': 'ErgoptiPlus-linux-amd64.deb',
	'Ergoptia-linux-x86_64.rpm': 'ErgoptiPlus-linux-x86_64.rpm',
	'Ergoptia-linux-x86_64.flatpak': 'ErgoptiPlus-linux-x86_64.flatpak'
});

/** The assets whose updater reads a checksum record beside them. */
const CHECKSUMMED = new Set(['ergoptia-linux.tar.gz', 'Ergoptia-x86_64.AppImage']);
/** The asset AppImageUpdate reaches through a .zsync. */
const ZSYNCED = new Set(['Ergoptia-x86_64.AppImage']);

/**
 * The former name of a release asset.
 * @param {string} asset A 1.2.0 asset name.
 * @returns {string}
 * @throws {Error} When the asset has no alias.
 */
function formerName(asset) {
	const former = ALIASES[asset];
	if (former === undefined) throw new Error(`no former name is known for ${asset}`);
	return former;
}

/**
 * Every file the release must publish for the aliases of these assets.
 * @param {string[]} assets 1.2.0 asset names.
 * @returns {string[]} Former names, each followed by its checksum and .zsync.
 */
function aliasFiles(assets) {
	return assets.flatMap((asset) => {
		const former = formerName(asset);
		return [
			former,
			...(CHECKSUMMED.has(asset) ? [`${former}.sha256`] : []),
			...(ZSYNCED.has(asset) ? [`${former}.zsync`] : [])
		];
	});
}

/**
 * A .zsync whose Filename and URL headers name another file.
 * @param {Buffer} zsync The .zsync made for the new name.
 * @param {string} name The name the copy describes.
 * @returns {Buffer}
 * @throws {Error} When the header lacks either field or has no end.
 */
function renameZsync(zsync, name) {
	if (!/^[A-Za-z0-9._+-]+$/.test(name)) throw new Error(`not a plain asset name: ${name}`);
	const end = zsync.indexOf('\n\n');
	if (end < 0) throw new Error('the .zsync header has no terminating blank line');
	const seen = new Set();
	const header = zsync
		.toString('latin1', 0, end)
		.split('\n')
		.map((line) => {
			const colon = line.indexOf(': ');
			const field = line.slice(0, colon);
			// A line without « : » is no field: slicing at -1 would read « URLx » as URL.
			if (colon < 0 || (field !== 'Filename' && field !== 'URL')) return line;
			seen.add(field);
			return `${field}: ${name}`;
		})
		.join('\n');
	for (const field of ['Filename', 'URL'])
		if (!seen.has(field)) throw new Error(`the .zsync header has no ${field} field`);
	return Buffer.concat([Buffer.from(header, 'latin1'), zsync.subarray(end)]);
}

/**
 * Writes the alias files of each asset found in a build directory.
 * @param {string} directory The directory holding the new assets.
 * @param {string[]} assets 1.2.0 asset names.
 * @returns {string[]} The written files' paths.
 * @throws {Error} When an asset or its .zsync is missing, or an alias exists.
 */
function makeAliases(directory, assets) {
	const written = [];
	for (const asset of assets) {
		const former = formerName(asset);
		const source = path.join(directory, asset);
		const target = path.join(directory, former);
		const info = fs.lstatSync(source);
		if (!info.isFile() || info.size === 0) throw new Error(`${source} is not a nonempty file`);
		for (const output of aliasFiles([asset]))
			if (fs.existsSync(path.join(directory, output)))
				throw new Error(`the alias ${output} already exists`);
		fs.copyFileSync(source, target, fs.constants.COPYFILE_EXCL);
		written.push(target);
		if (CHECKSUMMED.has(asset)) {
			const digest = crypto.createHash('sha256').update(fs.readFileSync(target)).digest('hex');
			// The exact sha256sum line the 1.1.x parsers accept: digest, two
			// spaces, the asset name they look for.
			fs.writeFileSync(`${target}.sha256`, `${digest}  ${former}\n`, { flag: 'wx' });
			written.push(`${target}.sha256`);
		}
		if (ZSYNCED.has(asset)) {
			const zsync = fs.readFileSync(`${source}.zsync`);
			fs.writeFileSync(`${target}.zsync`, renameZsync(zsync, former), { flag: 'wx' });
			written.push(`${target}.zsync`);
		}
	}
	return written;
}

/** Command line entry. */
function main(argv) {
	const [command, ...rest] = argv;
	if (command === 'names' && rest.length > 0) {
		process.stdout.write(aliasFiles(rest).join('\n') + '\n');
		return 0;
	}
	if (command === 'make' && rest.length > 1) {
		for (const file of makeAliases(rest[0], rest.slice(1)))
			console.log(`[linux-aliases] ${path.basename(file)}`);
		return 0;
	}
	console.error('usage: linux-release-aliases.cjs make <build dir> <asset>... | names <asset>...');
	return 2;
}

if (require.main === module) {
	try {
		process.exitCode = main(process.argv.slice(2));
	} catch (error) {
		console.error(`[linux-aliases] ERROR: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { ALIASES, aliasFiles, formerName, makeAliases, renameZsync };
