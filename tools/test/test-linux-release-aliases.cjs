// tools/test/test-linux-release-aliases.cjs

/**
 * ==============================================================================
 * MODULE: Linux Release Alias Tests
 * DESCRIPTION:
 * Replays how an installed 1.1.x Linux build finds, authenticates and installs
 * its update against the aliases a 1.2.0 release publishes under the Ergopti+
 * names, and checks the release lanes publish every alias.
 *
 * FEATURES & RATIONALE:
 * 1. Tarball and AppImage: the 1.1.x manager (v1.1.5 manager.lua
 *    parse_checksum and parse_appimage_checksum) accepts a checksum record only
 *    when it names its own asset, and its signature gate verifies a record
 *    binding that name. Both are replayed here on the alias files.
 * 2. AppImageUpdate: AppImages up to 1.1.x embed the former glob; the alias
 *    .zsync must match it and describe the alias file.
 * 3. deb, rpm and Flatpak: no 1.1.x updater downloads them, but old links do;
 *    each alias is the same bytes under the former name.
 * 4. Lanes: a missing step (no alias made, not signed, not uploaded, not
 *    required by the publication preflight) fails here before a release.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '..', '..');
const Aliases = require('../build/linux/linux-release-aliases.cjs');
const AppImage = require('../build/linux/appimage/check-appimage-update.cjs');
const Signature = require('../build/release/update-asset-signature.cjs');
const defaults = require('../../apps/ergoptia/src/_shared/updater/data/defaults.json');

const FORMER_BUNDLE = 'ergopti-plus-linux.tar.gz';
const FORMER_APPIMAGE = 'ErgoptiPlus-x86_64.AppImage';

/**
 * The 1.1.x checksum parser, verbatim in effect: Lua
 * "^([0-9a-fA-F]+)%s+([*]?)([^%s]+)%s*$", 64 hex digits, exact name.
 */
function legacyParseChecksum(body, assetName) {
	const match = /^([0-9a-fA-F]+)\s+(\*?)(\S+)\s*$/.exec(body);
	if (!match || match[1].length !== 64 || match[3] !== assetName) return null;
	return match[1].toLowerCase();
}

let passed = 0;
function check(name, body) {
	body();
	passed += 1;
	console.log(`  ok ${name}`);
}

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'linux-aliases-'));
try {
	check('the 1.2.0 assets keep the names the aliases map', () => {
		assert.equal(Aliases.formerName(defaults.release_assets.linux_bundle), FORMER_BUNDLE);
		assert.equal(Aliases.formerName(defaults.release_assets.linux_appimage), FORMER_APPIMAGE);
		assert.equal(AppImage.APPIMAGE_ASSET, defaults.release_assets.linux_appimage);
	});

	const assets = Object.keys(Aliases.ALIASES);
	for (const asset of assets) fs.writeFileSync(path.join(scratch, asset), `bytes of ${asset}\n`);
	const zsync = Buffer.concat([
		Buffer.from(
			`zsync: 0.6.2\nFilename: ${AppImage.APPIMAGE_ASSET}\nMTime: x\nBlocksize: 2048\n` +
				`Length: 1\nHash-Lengths: 2,2,5\nURL: ${AppImage.APPIMAGE_ASSET}\nSHA-1: 00\n\n`,
			'latin1'
		),
		Buffer.from([1, 2, 3, 4, 5, 6, 7])
	]);
	fs.writeFileSync(path.join(scratch, `${AppImage.APPIMAGE_ASSET}.zsync`), zsync);
	const written = Aliases.makeAliases(scratch, assets).map((file) => path.basename(file));

	check('every alias the release lists is written', () => {
		assert.deepEqual(written.sort(), Aliases.aliasFiles(assets).sort());
		for (const asset of assets)
			assert.ok(
				fs
					.readFileSync(path.join(scratch, asset))
					.equals(fs.readFileSync(path.join(scratch, Aliases.formerName(asset)))),
				`${Aliases.formerName(asset)} carries the bytes of ${asset}`
			);
	});

	check('a 1.1.x tarball and AppImage updater accept the alias checksum', () => {
		for (const former of [FORMER_BUNDLE, FORMER_APPIMAGE]) {
			const body = fs.readFileSync(path.join(scratch, `${former}.sha256`), 'utf8');
			const digest = crypto
				.createHash('sha256')
				.update(fs.readFileSync(path.join(scratch, former)))
				.digest('hex');
			assert.equal(legacyParseChecksum(body, former), digest, `${former}.sha256`);
		}
	});

	check('an alias signature binds the former name, as the 1.1.x gate verifies it', () => {
		const pair = Signature.generateKeyPair();
		const policy = Signature.loadPolicy();
		for (const former of [FORMER_BUNDLE, FORMER_APPIMAGE]) {
			const file = path.join(scratch, former);
			const signature = Signature.signRecord(
				pair.privateKeyPem,
				Signature.recordOfFile(policy, file)
			);
			const bytes = fs.readFileSync(file);
			const record = Signature.canonicalRecord(
				policy.record_header,
				former,
				bytes.length,
				crypto.createHash('sha256').update(bytes).digest('hex')
			);
			assert.ok(Signature.verifyRecord(pair.publicKeySpkiBase64, record, signature));
		}
	});

	check('AppImages up to 1.1.x find the alias .zsync, which describes the alias', () => {
		const header = AppImage.parseZsyncHeader(
			fs.readFileSync(path.join(scratch, `${FORMER_APPIMAGE}.zsync`))
		);
		assert.equal(header.get('Filename'), FORMER_APPIMAGE);
		assert.equal(header.get('URL'), FORMER_APPIMAGE);
		assert.equal(header.get('Blocksize'), '2048');
		const pattern = AppImage.parseUpdateInformation(AppImage.FORMER_UPDATE_INFORMATION).pattern;
		assert.ok(AppImage.globMatches(pattern, `${FORMER_APPIMAGE}.zsync`));
		assert.ok(
			fs
				.readFileSync(path.join(scratch, `${FORMER_APPIMAGE}.zsync`))
				.subarray(-7)
				.equals(Buffer.from([1, 2, 3, 4, 5, 6, 7])),
			'the block checksums are kept'
		);
	});

	check('an existing alias is never overwritten', () => {
		assert.throws(() => Aliases.makeAliases(scratch, [assets[0]]), /already exists/);
	});

	// The Linux lane and the release publish through shared actions (c05264e217).
	const ciLinux = fs.readFileSync(
		path.join(ROOT, '.github/actions/build-linux/action.yml'),
		'utf8'
	);
	const ciRelease = fs.readFileSync(
		path.join(ROOT, '.github/actions/publish-release/action.yml'),
		'utf8'
	);
	check('the Linux lane makes, signs and uploads every alias', () => {
		assert.match(ciLinux, /linux-release-aliases\.cjs make build\/linux /);
		assert.match(ciLinux, /release-sign build\/linux\/ergopti-plus-linux\.tar\.gz$/m);
		assert.match(
			ciLinux,
			/release-sign build\/linux\/Ergoptia-x86_64\.AppImage build\/linux\/ErgoptiPlus-x86_64\.AppImage/
		);
		for (const file of Aliases.aliasFiles(assets))
			assert.ok(ciLinux.includes(`build/linux/${file}\n`), `ci-linux.yml uploads ${file}`);
		for (const file of [`${FORMER_BUNDLE}.sig`, `${FORMER_APPIMAGE}.sig`])
			assert.ok(ciLinux.includes(`build/linux/${file}\n`), `ci-linux.yml uploads ${file}`);
	});
	check('the publication preflight requires every alias and its signature', () => {
		const preflight = ciRelease.slice(
			ciRelease.indexOf('required=('),
			ciRelease.indexOf('if [ "$missing" -gt 0 ]')
		);
		for (const file of Aliases.aliasFiles(assets))
			assert.ok(preflight.includes(file), `ci-release.yml requires ${file}`);
		for (const file of [`${FORMER_BUNDLE}.sig`, `${FORMER_APPIMAGE}.sig`])
			assert.ok(preflight.includes(file), `ci-release.yml requires ${file} once signing is on`);
	});
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}
console.log(`[OK] linux release aliases: ${passed} checks`);
