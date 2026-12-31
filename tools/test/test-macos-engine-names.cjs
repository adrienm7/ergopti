// tools/test/test-macos-engine-names.cjs

/**
 * ==============================================================================
 * MODULE: macOS Embedded Engine Names Gate
 * DESCRIPTION:
 * Proves that the macOS build names the application, never Hammerspoon, in
 * the texts the embedded engine shows: the build's macos-engine-names.cjs
 * lists the right edits, and build_macos_app.sh's name_embedded_engine applies
 * them to Info.plist and every localized InfoPlist.strings while it assembles
 * the bundle, before it is signed. The shell function runs here against a
 * plutil stand-in that keeps each property list as JSON.
 *
 * WHY:
 * The maintainer asked that nothing the user sees say Hammerspoon
 * (2026-12-21). The build already renamed the engine's Info.plist names, but
 * a permission prompt's usage description or a localized InfoPlist.strings
 * could still name it, and the real bundle is only built on a Mac. The texts
 * that guide the user to a permission list must name the entry that list shows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const { engineNameEdits } = require('../build/macos/macos-engine-names.cjs');
const { bashPath, spawnBashScript } = require('../lib/host/git-bash.cjs');
const { app } = require('../lib/product/identifiers.cjs');
const { abs } = require('../lib/repo-paths.cjs');

const ROOT = path.resolve(__dirname, '../..');
const APP = app.display_name;
const SCRIPT = readSpelled(path.join(__dirname, '..', 'build', 'macos/build_macos_app.sh'));

// 0. The texts that send the user to a macOS permission list name the entry it shows, in every language.
const LOCALES = abs('i18n.package', 'locales');
for (const file of fs.readdirSync(LOCALES).filter((name) => name.endsWith('.json'))) {
	const texts = JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8'));
	for (const key of [
		'shortcuts.screen_recording_required',
		'shortcuts.screen_recording_reset',
		'permission_dialog.accessibility.step_toggle'
	]) {
		const shown = texts[key].replaceAll('{@app}', APP);
		assert.ok(
			shown.includes(app.engine_executable),
			`${file} ${key} names ${app.engine_executable}`
		);
		assert.ok(!shown.includes('Hammerspoon'), `${file} ${key} names the engine's former entry`);
	}
}

// 1. The edits: names and usage descriptions, never the licence notice.
assert.deepEqual(
	engineNameEdits(
		{
			CFBundleName: 'Hammerspoon',
			CFBundleDisplayName: APP,
			NSAppleEventsUsageDescription: 'Hammerspoon sends events to other apps.',
			NSCameraUsageDescription: 'Camera access.',
			NSHumanReadableCopyright: 'Includes Hammerspoon: © the Hammerspoon authors',
			CFBundleVersion: 'Hammerspoon',
			LSUIElement: true
		},
		APP
	),
	[
		['CFBundleName', APP],
		['NSAppleEventsUsageDescription', `${APP} sends events to other apps.`]
	]
);
assert.deepEqual(engineNameEdits({}, APP), []);
assert.throws(
	() => engineNameEdits({ NSXUsageDescription: 'Hammerspoon\tx' }, APP),
	/one plutil argument/
);
assert.throws(() => engineNameEdits([], APP), /not a dictionary/);
assert.throws(() => engineNameEdits({}, ''), /invalid application name/);

// 2. The build applies them while it assembles the bundle, before it signs it.
const start = SCRIPT.indexOf('name_embedded_engine() {');
assert.ok(start > 0, 'build_macos_app.sh defines name_embedded_engine');
const fn = SCRIPT.slice(start, SCRIPT.indexOf('\n}\n', start) + 3);
const assemble = SCRIPT.slice(SCRIPT.indexOf('assemble_app() {'));
const call = assemble.indexOf(
	'name_embedded_engine "$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE"'
);
assert.ok(call > 0, 'assemble_app names the embedded engine');
assert.ok(
	call > assemble.indexOf('plutil -replace CFBundleIdentifier'),
	'the engine is named once its plist is in the bundle'
);
const main = SCRIPT.slice(SCRIPT.lastIndexOf('\tassemble_app '));
assert.ok(main.indexOf('codesign_app') > 0, 'the bundle is signed after it is assembled');

// 3. The function itself, against a plutil that keeps JSON property lists.
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-engine-names-'));
try {
	const app = path.join(work, 'Hammerspoon.app');
	const resources = path.join(app, 'Contents', 'Resources');
	fs.mkdirSync(path.join(resources, 'en.lproj'), { recursive: true });
	fs.mkdirSync(path.join(resources, 'fr.lproj'), { recursive: true });
	const write = (file, value) => fs.writeFileSync(file, JSON.stringify(value));
	const infoPlist = path.join(app, 'Contents', 'Info.plist');
	write(infoPlist, {
		CFBundleName: 'Hammerspoon',
		NSAppleEventsUsageDescription: 'Hammerspoon needs AppleEvents.',
		NSHumanReadableCopyright: 'Includes Hammerspoon: ©'
	});
	write(path.join(resources, 'en.lproj', 'InfoPlist.strings'), {
		CFBundleDisplayName: 'Hammerspoon'
	});
	write(path.join(resources, 'fr.lproj', 'InfoPlist.strings'), { Other: 'Hammerspoon' });
	const fake = path.join(work, 'bin');
	fs.mkdirSync(fake);
	const plutilJs = path.join(work, 'plutil.cjs');
	fs.writeFileSync(
		plutilJs,
		`const fs = require('fs');
const a = process.argv.slice(2);
const file = a[a.length - 1];
const data = JSON.parse(fs.readFileSync(file, 'utf8'));
if (a[0] === '-convert' && a[1] === 'json') process.stdout.write(JSON.stringify(data));
else if (a[0] === '-convert' && a[1] === 'xml1') fs.appendFileSync(${JSON.stringify(path.join(work, 'converted'))}, file + '\\n');
else if (a[0] === '-replace' && a[2] === '-string') { data[a[1]] = a[3]; fs.writeFileSync(file, JSON.stringify(data)); }
else if (a[0] === '-extract' && a[2] === 'raw') process.stdout.write(String(data[a[1]]) + '\\n');
else { process.stderr.write('unexpected plutil ' + a.join(' ')); process.exit(9); }
`
	);
	fs.writeFileSync(
		path.join(fake, 'plutil'),
		`#!/usr/bin/env bash\nexec node ${JSON.stringify(bashPath(plutilJs))} "$@"\n`,
		{ mode: 0o755 }
	);
	const shell = [
		'set -euo pipefail',
		`PATH=${JSON.stringify(bashPath(fake))}:"$PATH"`,
		`REPO_ROOT=${JSON.stringify(bashPath(ROOT))}`,
		`ERGOPTI_APP_NAME=${APP}`,
		'fail() { echo "FAIL: $*" >&2; exit 1; }',
		'log() { :; }',
		fn,
		`name_embedded_engine ${JSON.stringify(bashPath(app))}`
	].join('\n');
	const run = spawnBashScript(shell, [], { encoding: 'utf8' });
	assert.equal(run.status, 0, `${run.stdout}${run.stderr}`);
	const read = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
	assert.deepEqual(read(infoPlist), {
		CFBundleName: APP,
		NSAppleEventsUsageDescription: `${APP} needs AppleEvents.`,
		NSHumanReadableCopyright: 'Includes Hammerspoon: ©'
	});
	assert.deepEqual(read(path.join(resources, 'en.lproj', 'InfoPlist.strings')), {
		CFBundleDisplayName: APP
	});
	assert.deepEqual(read(path.join(resources, 'fr.lproj', 'InfoPlist.strings')), {
		Other: 'Hammerspoon'
	});
	assert.deepEqual(
		fs.readFileSync(path.join(work, 'converted'), 'utf8').trim().split('\n'),
		[bashPath(path.join(resources, 'en.lproj', 'InfoPlist.strings'))],
		'only a strings file that changes is converted to XML'
	);

	// 4. Its console documentation leaves the bundle, its files stay loadable, and
	// a Hammerspoon that moves them stops the build instead of shipping them again.
	const emptyStart = SCRIPT.indexOf('empty_engine_api_documentation() {');
	const emptyFn = SCRIPT.slice(emptyStart, SCRIPT.indexOf('\n}\n', emptyStart) + 3);
	assert.ok(emptyStart > 0 && assemble.includes('empty_engine_api_documentation "$APP_PATH/'));
	const empty = () =>
		spawnBashScript(
			[
				'set -euo pipefail',
				'fail() { echo "FAIL: $*" >&2; exit 1; }',
				emptyFn,
				`empty_engine_api_documentation ${JSON.stringify(bashPath(app))}`
			].join('\n'),
			[],
			{ encoding: 'utf8' }
		);
	assert.match(empty().stderr, /FAIL: The embedded engine has no docs.json/);
	for (const file of ['docs.json', 'lua.json'])
		fs.writeFileSync(path.join(resources, file), '[{"name":"hs"}]');
	const emptied = empty();
	assert.equal(emptied.status, 0, emptied.stderr);
	for (const file of ['docs.json', 'lua.json'])
		assert.deepEqual(JSON.parse(fs.readFileSync(path.join(resources, file), 'utf8')), []);
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}

console.log('[OK] macOS embedded engine: its names and permission prompts name the application.');
