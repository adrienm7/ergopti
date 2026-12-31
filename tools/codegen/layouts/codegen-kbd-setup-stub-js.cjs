// tools/codegen/layouts/codegen-kbd-setup-stub-js.cjs

/**
 * ==============================================================================
 * MODULE: Generic Windows Layout Installer Codegen
 * DESCRIPTION:
 * Builds the generic, unsigned Windows layout installer
 * ({generator}/src/windows/kbd-dll/installer.cjs emitStubNsis) with makensis and writes it
 * as its own binary file, at the common path the layout defaults name
 * (layouts/data/defaults.json studio.setup_stub_file), with
 * `@ergopti/editor _generated/layout_editor/kbd_setup_stub.js` beside it: a classic
 * script defining `LayoutKbdSetupStub` ({file, path, sha256, size}), so the
 * layout editor fetches the installer (the site) or asks its host for it (the
 * app windows) when it builds a Windows package, and checks it before use.
 *
 * FEATURES & RATIONALE:
 * 1. No executable in text: the installer once traveled as base64 inside the
 *    JavaScript, the dropper shape antivirus heuristics flag (a user's scanner
 *    quarantined the extracted bundle as GT:JS.ScareCrow). The script carries
 *    the name, path, size and SHA-256 only; {tools.ci}/
 *    shipped-av-surface.cjs refuses an encoded executable in any
 *    tracked text file.
 * 2. One owner: the stub is only ever built here; the page never edits it.
 * 3. Deterministic: makensis gives the same bytes for the same script and
 *    release, with no timestamp; the release is pinned
 *    (installer.cjs STUB_MAKENSIS_VERSION, the one CI installs through
 *    {tools.ci}/runner/ubuntu_apt.py), and any other one is refused.
 * 4. Fail fast: no makensis, a script it refuses, or a defaults path whose
 *    file name is not the one makensis writes stops the generation.
 * ==============================================================================
 */

'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { shared } = require('../../lib/paths.cjs');
const { windowsBuild } = require('../../lib/layouts/generator.cjs');
const Installer = windowsBuild('installer.cjs');

const META_PATH = repoPaths.abs('editor', '_generated', 'layout_editor', 'kbd_setup_stub.js');

/**
 * The installer's path under common, from the layout defaults.
 * @returns {string} Forward-slash path relative to common.
 * @throws {Error} When the defaults name another file than makensis writes.
 */
function stubRelativePath() {
	const defaults = JSON.parse(fs.readFileSync(shared('layouts', 'data', 'defaults.json'), 'utf8'));
	const rel = defaults.studio && defaults.studio.setup_stub_file;
	if (typeof rel !== 'string' || path.posix.basename(rel) !== Installer.STUB_FILE)
		throw new Error(
			`layouts/data/defaults.json studio.setup_stub_file must end with ${Installer.STUB_FILE}`
		);
	return rel;
}

/**
 * Absolute path of the installer file in the editor package: the app reads it
 * at stubRelativePath(), the mount of the package's _generated folder.
 */
function stubPath() {
	return path.join(path.dirname(META_PATH), path.posix.basename(stubRelativePath()));
}

/**
 * The metadata script of an installer's bytes.
 * @param {Buffer} bytes The installer makensis built.
 * @returns {string} JS source with LF line ends and a final newline.
 */
function metadataSource(bytes) {
	return [
		`// ${repoPaths.rel('editor', '_generated', 'layout_editor', 'kbd_setup_stub.js')}`,
		'',
		'// ==========================================',
		'// AUTO-GENERATED — do not edit manually',
		`// Source: ${repoPaths.expand('{generator}')}/src/windows/kbd-dll/installer.cjs (emitStubNsis), built by makensis ${Installer.STUB_MAKENSIS_VERSION}`,
		'// Run: npm run codegen:kbd-setup-stub:js',
		'// ==========================================',
		'',
		'// The generic Windows layout installer the layout editor puts in the Windows',
		'// package: its own file (path, under common), checked against size and sha256.',
		'var LayoutKbdSetupStub = {',
		`\tfile: '${Installer.STUB_FILE}',`,
		`\tpath: '${stubRelativePath()}',`,
		`\tsha256: '${crypto.createHash('sha256').update(bytes).digest('hex')}',`,
		`\tsize: ${bytes.length}`,
		'};',
		''
	].join('\n');
}

/**
 * Builds the installer and its metadata script.
 * @returns {{bytes: Buffer, metadata: string}}
 * @throws {Error} When makensis is missing or refuses the script.
 */
function buildFiles() {
	if (!Installer.makensisAvailable())
		throw new Error(
			repoPaths.expand('makensis is required ({tools.ci}/runner/ubuntu_apt.py nsis)')
		);
	const stub = Installer.buildStub();
	return { bytes: stub.bytes, metadata: metadataSource(stub.bytes) };
}

/** Writes the installer and its metadata script. */
function main() {
	console.log('codegen:kbd-setup-stub:js — building the generic Windows layout installer…');
	const { bytes, metadata } = buildFiles();
	const target = stubPath();
	fs.mkdirSync(path.dirname(target), { recursive: true });
	fs.writeFileSync(target, bytes);
	fs.writeFileSync(META_PATH, metadata);
	console.log(`codegen:kbd-setup-stub:js — wrote ${target} and ${META_PATH}`);
}

if (require.main === module) main();

module.exports = { buildFiles, metadataSource, stubPath, stubRelativePath, META_PATH };
