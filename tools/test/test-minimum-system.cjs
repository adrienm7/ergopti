// tools/test/test-minimum-system.cjs

/**
 * ==============================================================================
 * TEST: The Minimum System Each Release States
 * DESCRIPTION:
 * An installed version compares the minimum system a release states with the
 * running one before it offers or installs it. This check covers what the Lua
 * and AHK vector tests cannot: the page port, the line the publication writes,
 * the native declarations that repeat a floor, and the Sparkle feed, which must
 * keep an older release for the Macs the newest one no longer runs on.
 *
 * WHY THIS EXISTS:
 * Until 2026-12-22 no driver compared them: raising the macOS floor would have
 * offered, and installed, an app macOS 11 refuses to open.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const release = require('../build/release/release-minimum-system.cjs');
const { MINIMUM_MACOS } = require('../build/macos/release/homebrew-cask.cjs');

const read = (...parts) => readSpelled(path.join(...parts));
const vectors = JSON.parse(read(shared('updater/data/minimum_system_vectors.json')));
const { label, floors } = release.declaration();

// ================================
// ===== 1/ The Page Port =========
// ================================

const page = vm.createContext({});
vm.runInContext(read(shared('ui/minimum_system.js')), page);
const port = page.ReleaseMinimumSystem;
for (const { id, text, floors: expected } of vectors.parse)
	assert.deepEqual({ ...port.parse(text) }, expected, `parse vector ${id}`);
for (const { name, minimum, current, refused } of vectors.refuse) {
	const refusal = port.refusal(`${label} ${name} ${minimum}`, { name, version: current });
	assert.equal(refusal !== null, refused, `${name} ${current} against ${minimum}`);
}
assert.equal(port.refusal(`${label} macOS 12.3`, null), null, 'a host that seeds no system');

// ====================================
// ===== 2/ The Published Line ========
// ====================================

const declared = Object.fromEntries(floors.map(({ name, minimum }) => [name, minimum]));
assert.deepEqual({ ...port.parse(`## 1.3.0\n\n${release.line()}\n`) }, declared);
assert.throws(() => release.minimumOf('beos'), /declares no floor/);

// The names an installed version looks for, in each language it reads them in.
const luaPort = read(shared('updater/engine/minimum_system.lua'));
const ahkPort = read(repoPaths.abs('ergoptia.windows', 'updater/engine/minimum_system.ahk'));
const nameOf = (id) => floors.find((floor) => floor.id === id).name;
assert.ok(luaPort.includes(`M.LABEL = "${label}"`), 'the Lua port reads another label');
assert.ok(luaPort.includes(`M.MACOS = "${nameOf('macos')}"`));
assert.ok(luaPort.includes(`M.WEBKITGTK = "${nameOf('webkitgtk')}"`));
assert.ok(ahkPort.includes(`&gt;)${label}(`), 'the AHK port reads another label');
assert.ok(ahkPort.includes(`MINIMUM_SYSTEM_NAME := "${nameOf('webview2')}"`));
assert.ok(
	read(repoPaths.abs('ergoptia.windows', 'updater/engine/core.ahk')).includes(
		`,"body":"${label} ' . Floors`
	),
	'the AHK feed reader writes another label'
);

// =======================================
// ===== 3/ The Native Declarations ======
// =======================================

const [major] = release.minimumOf('macos').split('.');
const swiftPackage = read(repoPaths.abs('ergoptia.macos', 'launcher/Package.swift'));
assert.ok(swiftPackage.includes(`.macOS(.v${major})`), 'Package.swift declares another macOS');
const CASK_SYMBOLS = { 11: ':big_sur', 12: ':monterey', 13: ':ventura' };
assert.equal(MINIMUM_MACOS, CASK_SYMBOLS[major], 'the Homebrew cask declares another macOS');
assert.ok(
	read(repoPaths.abs('ergoptia.windows', 'core/ui/engine/webview/availability.ahk')).includes(
		`WEBVIEW_MIN_RUNTIME_VERSION := "${release.minimumOf('webview2')}"`
	),
	'the WebView2 refusal and the release line must name the same version'
);
const buildScript = read(repoPaths.abs('tools.build', 'macos/build_macos_app.sh'));
assert.match(buildScript, /<key>LSMinimumSystemVersion<\/key>\s*<string>\$MINIMUM_MACOS<\/string>/);
assert.ok(!/macosx\d/.test(buildScript), 'a compile target repeats the macOS floor');

// The release is public from its creation, before its full notes are written.
const publish = read(repoPaths.abs('github', 'actions/publish-release/action.yml'));
const creation = publish.slice(
	publish.indexOf('Create draft release, verify assets and publish'),
	publish.indexOf('Publish channel feed for Sparkle')
);
assert.ok(/minimum_system=\$\(node \S+\/release-minimum-system\.cjs line\)/.test(creation));
assert.ok(creation.includes(`flags=("--notes" "$minimum_system"`), 'created without the line');
const body = publish.slice(publish.indexOf('Write release body with platform sections'));
assert.match(body, /## Ergopti \$VERSION\n\n\s*\$minimum_system\n/, 'the full notes drop the line');

// ==================================
// ===== 4/ The Sparkle Feed ========
// ==================================

const item = (version, minimum) =>
	`    <item>\n      <title>${version}</title>\n` +
	(minimum
		? `      <sparkle:minimumSystemVersion>${minimum}</sparkle:minimumSystemVersion>\n`
		: '') +
	'    </item>\n';
const feed = (...items) => `<rss>\n  <channel>\n${items.join('')}  </channel>\n</rss>\n`;
const merge = release.mergeAppcast;

assert.equal(merge(feed(item('1.3.0', '11.0')), ''), feed(item('1.3.0', '11.0')), 'first feed');
assert.equal(
	merge(feed(item('1.3.1', '11.0')), feed(item('1.3.0', '11.0'))),
	feed(item('1.3.1', '11.0')),
	'the same minimum keeps one item'
);
assert.equal(
	merge(feed(item('1.3.0', '11.0')), feed(item('1.2.0'))),
	feed(item('1.3.0', '11.0')),
	'a feed that predates the field is replaced'
);
const raised = merge(feed(item('1.4.0', '12.3')), feed(item('1.3.1', '11.0')));
assert.equal(raised, feed(item('1.4.0', '12.3'), item('1.3.1', '11.0')), 'macOS 11 keeps 1.3.1');
assert.equal(
	merge(feed(item('1.4.1', '12.3')), raised),
	feed(item('1.4.1', '12.3'), item('1.3.1', '11.0')),
	'the next release replaces its own minimum only'
);
assert.equal(
	merge(feed(item('1.3.2', '11.0')), raised),
	feed(item('1.3.2', '11.0')),
	'a release every system runs is enough alone'
);
assert.equal(
	merge(feed(item('1.5.0', '13.0')), raised),
	feed(item('1.5.0', '13.0'), item('1.4.0', '12.3'), item('1.3.1', '11.0'))
);

console.log(
	`[OK] ${vectors.parse.length + vectors.refuse.length} vectors, the published line, its native declarations and the Sparkle feed agree.`
);
