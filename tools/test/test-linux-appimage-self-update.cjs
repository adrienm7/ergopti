// tools/test/test-linux-appimage-self-update.cjs

/**
 * ==============================================================================
 * MODULE: Linux AppImage Self-Update Contract
 * DESCRIPTION:
 * An AppImage replaces its own file from the release's AppImage asset
 * (maintainer decision of 2026-11-26). The Lua suites replay the updater; this
 * gate pins what only the repository's files can show: the asset name has one
 * source, release CI publishes the checksum and the detached signature the
 * updater verifies, the checksum record the Lua parser accepts is exactly the
 * one `sha256sum` writes, the refusal wording exists in every locale and the
 * installation origin no longer refuses an AppImage for being an AppImage.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { escapeRegExp } = require('../lib/text/text-escape.cjs');
const { app } = require('../lib/product/identifiers.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', '_shared');
const LINUX = path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux');
const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8');

const failures = [];
function check(name, fn) {
	try {
		fn();
	} catch (error) {
		failures.push(`${name}: ${error.message}`);
	}
}

const defaults = JSON.parse(read(SHARED, 'updater', 'data', 'defaults.json'));
const NAME = defaults.release_assets.linux_appimage;

check('the AppImage asset name is declared once, in the shared updater defaults', () => {
	assert.equal(NAME, 'Ergoptia-x86_64.AppImage');
	const manager = read(LINUX, 'updater', 'engine', 'manager.lua');
	assert.match(
		manager,
		/defs\.release_assets[\s\S]{0,80}assets\.linux_appimage/,
		'the manager reads the declaration'
	);
	assert.ok(!manager.includes(`"${NAME}"`), 'the manager does not spell the name');
});

// The Linux build and the release publication run in shared actions
// (c05264e217): the Linux lane calls build-linux, the release publish-release.
const action = (name) => read(ROOT, '.github', 'actions', name, 'action.yml');

check('the AppImage packager produces exactly the declared name', () => {
	const ci = action('build-linux');
	assert.ok(
		ci.includes(`build/linux/${NAME}`),
		'the Linux build action builds the declared AppImage'
	);
});

check('the Linux build checksums and signs the AppImage on a release run, and uploads both', () => {
	const ci = action('build-linux');
	const start = ci.indexOf('Checksum and sign the AppImage');
	assert.ok(start > 0, 'the checksum and signing step exists');
	const step = ci.slice(start, ci.indexOf('\n    - name:', start + 1));
	assert.match(step, /if: inputs\.release == 'true'/);
	assert.ok(
		step.includes(`sha256sum -- ${NAME} > ${NAME}.sha256`),
		'the checksum is written beside the asset'
	);
	assert.ok(
		step.includes(`update-asset-signature.cjs release-sign build/linux/${NAME}`),
		'the signature goes through the one signing owner'
	);
	assert.ok(step.includes('UPDATE_SIGNING_KEY: ${{ inputs.update_signing_key }}'));
	for (const file of [`${NAME}.sha256`, `${NAME}.sig`]) {
		assert.match(
			ci,
			new RegExp(`\\n\\s+build/linux/${escapeRegExp(file)}\\n`),
			`${file} is uploaded in assets-linux`
		);
	}
});

check(
	'the release preflight requires the checksum, and the signature once signing is expected',
	() => {
		const release = action('publish-release');
		const required = release.slice(release.indexOf('if has linux; then\n            required+=('));
		assert.ok(
			required.slice(0, required.indexOf('\n        fi')).includes(` ${NAME}.sha256 `),
			'the checksum is a required asset'
		);
		assert.match(
			release,
			new RegExp(
				`if has linux; then signed\\+=\\("\\$LINUX_BUNDLE_ASSET\\.sig" ${escapeRegExp(NAME)}\\.sig[^;\\n]*\\); fi`
			),
			'the signature is required whenever the signing policy expects signatures'
		);
		assert.match(
			release,
			new RegExp(`if has windows; then signed\\+=\\(${escapeRegExp(app.exe)}\\.sig[^;\\n]*\\); fi`),
			'the Windows executable signature stays required beside it'
		);
	}
);

check('the checksum record the updater parses is the one sha256sum writes', () => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'appimage-record-'));
	try {
		fs.writeFileSync(path.join(dir, NAME), 'not a real AppImage');
		const record = execFileSync('sha256sum', ['--', NAME], { cwd: dir, encoding: 'utf8' });
		// The pattern of manager.lua's parse_appimage_checksum, with `%s` and `%x` spelled for JavaScript.
		const match = /^([0-9a-fA-F]+)\s+([*]?)([^\s]+)\s*$/.exec(record);
		assert.ok(match, `sha256sum wrote ${JSON.stringify(record)}`);
		assert.equal(match[1].length, 64);
		assert.equal(match[3], NAME, 'the record binds the asset name');
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
});

check('the installation origin refuses an AppImage only for a reason of the moment', () => {
	const origin = read(LINUX, 'updater', 'engine', 'install_origin.lua');
	const table = /local UPDATE_BLOCKED_KEYS = \{([\s\S]*?)\n\}/.exec(origin);
	assert.ok(table, 'the blocked-key table exists');
	assert.ok(!/appimage\s*=/.test(table[1]), 'an AppImage is not refused for its origin');
	assert.match(origin, /REFUSAL_KEYS\[refusal\]/, 'its refusals name their own key');
});

check('every refusal key of the AppImage updater resolves in every locale', () => {
	const updater = read(LINUX, 'updater', 'engine', 'appimage_update.lua');
	const keys = [
		...updater.matchAll(/=\s*"(changelog_window\.install_blocked_appimage[a-z_]*)"/g)
	].map((m) => m[1]);
	assert.ok(keys.length >= 2, 'the refusal table names its locale keys');
	const dir = path.join(SHARED, 'core', 'i18n', 'data', 'locales');
	const locales = fs.readdirSync(dir).filter((file) => file.endsWith('.json'));
	assert.equal(locales.length, 21);
	for (const file of locales) {
		const catalogue = JSON.parse(read(dir, file));
		for (const key of new Set(keys)) {
			assert.equal(typeof catalogue[key], 'string', `${file} lacks ${key}`);
			assert.ok(catalogue[key].length > 20, `${file} ${key} is blank`);
		}
	}
});

check('the unit manifest runs the AppImage suites', () => {
	const manifest = read(LINUX, 'tests', 'test_manifest.lua');
	for (const suite of ['install.test_appimage_update', 'check.test_manager_appimage']) {
		assert.ok(manifest.includes(`tests.unit.updater.engine.${suite}`), `${suite} is registered`);
	}
});

if (failures.length > 0) {
	console.error(`[FAIL] AppImage self-update contract:\n  - ${failures.join('\n  - ')}`);
	process.exit(1);
}
console.log(
	'[OK] AppImage self-update contract: name, CI checksum and signature, record format, refusal wording, suites.'
);
