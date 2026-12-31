// tools/test/mutation/tools/lib/structure-pins.cjs

/**
 * ==============================================================================
 * MODULE: Planted Sources Of The Derived Pins
 * DESCRIPTION:
 * The files whose pin is computed from several others, each small enough to
 * compute the expected value by hand: the menu producer, the proxy relay, the
 * navigation owner, the Lua host and the builder of the remap runtime.
 * ==============================================================================
 */

'use strict';

const { sha256 } = require('./structure-tree.cjs');
const { MANIFEST_REL, currentPath, manifest, rel } = require('../../../../lib/repo-paths.cjs');
const { DERIVED_PINS } = require('../../../../audit/structure/edits.cjs');

// The places the entries give, in the order of the table.
const [MENU, RELAY, OWNER, LUA_HOST, REMAP, PROBES] = DERIVED_PINS.map(({ file, source }) => ({
	holder: currentPath(file),
	source: currentPath(source)
}));
const RELAY_FOLDER = RELAY.source.slice(0, -'/go.mod'.length);
const OWNER_FOLDER = 'native/owner';

const ROW = '\n\t\t\t\tlocal row = 1';
const PRODUCER =
	'head KEY\n\t\t\t\tlocal ready = group_enabled(x)\n\t\t\t\tbody' +
	'\n\t\t\t\ttarget[#target + 1] = row\ntail\n';
const MENU_PIN = sha256(`head key${ROW}\ntail\n`);

const GO = {
	'go.mod': 'module m\n',
	'proxyrelay/b.go': 'package b\n',
	'proxyrelay/a.go': 'package a\n',
	'cmd/ergopti-proxy-relay/main.go': 'package main\n'
};
/** The relay identity of some sources, listed in the order the builder sorts them. */
const relayPin = (sources) =>
	sha256(
		`go1.2\n${Object.keys(sources)
			.sort()
			.map((file) => `${file}\n${sha256(sources[file])}\n`)
			.join('')}`
	);

const BUILDER = `# build\n$sourceDir = Join-Path $repoRoot "${OWNER_FOLDER.replace('/', '\\')}"\n`;
const RECIPE = { executable: 'cl.exe', arguments: ['/O2', '/Brepro'] };
const OWNER_FILES = {
	[`${OWNER_FOLDER}/CMakeLists.txt`]: 'project(x)\n',
	[`${OWNER_FOLDER}/a.c`]: '\uFEFFint a;\r\nint b;\rint c;\n',
	[`${OWNER_FOLDER}/tray/b.h`]: 'int b;\n',
	[`${OWNER_FOLDER}/tray/c.def`]: 'EXPORTS\n',
	[OWNER.source]: BUILDER
};
const CANONICAL = { [`${OWNER_FOLDER}/a.c`]: 'int a;\nint b;\nint c;\n' };
const OWNER_PIN = sha256(
	[
		'ergopti-nav-owner-source-recipe-v1',
		...Object.keys(OWNER_FILES)
			.sort()
			.flatMap((file, i) => [
				`input[${i}].path=${file}`,
				`input[${i}].sha256=${sha256(CANONICAL[file] || OWNER_FILES[file]).toUpperCase()}`
			]),
		'recipe.executable=cl.exe',
		'recipe.argument[0]=/O2',
		'recipe.argument[1]=/Brepro',
		''
	].join('\n')
).toUpperCase();

/** The manifest of the navigation owner for a list of files and a pin. */
const ownerManifest = (files, pin) =>
	JSON.stringify({ fingerprint_files: files, build_recipe: RECIPE, pin });

const LUA_ARCHIVE = sha256('archive');
const LUA_SOURCE = 'int lua;\n';
const LUA_PIN = sha256(`${LUA_ARCHIVE}\n${sha256(LUA_SOURCE)}\n`);

// The builder without the line of its queue, and with the digest it had then.
const [REMAP_NOW, REMAP_THEN] = ['now', 'then'].map(sha256);
const REMAP_BUILDER = `SOURCES = {\n    "queue.h": 1,\n    "a.c": "${REMAP_NOW}",\n}\n`;
const REMAP_PIN = sha256(`SOURCES = {\n    "a.c": "${REMAP_THEN}",\n}\n`);
const REMAP_TEST = `PREVIOUS_BUILD_SHA = "${REMAP_PIN}"
    def previous_protected_builder(self):
        lines = (b'"queue.h":',)
        return source.replace(b"${REMAP_NOW}", b"${REMAP_THEN}")

    def next_test(self):
`;

// One function among others, without the blank lines that part it from the next.
const PROBES_RECIPE = 'def _build_appleevent_pair(root):\n    # both\n\n    return [root / "a.m"]';
const PROBES_PIN = sha256(PROBES_RECIPE);

const FILES = {
	// What marks the root of a checkout.
	[MANIFEST_REL]: JSON.stringify(manifest),
	[MENU.source]: PRODUCER,
	[MENU.holder]: `const ORIGINAL_SECTION_ROW = \`${ROW}\`;\nconst PIN = '${MENU_PIN}';\n`,
	[rel('tools.lib', 'drivers', 'config-key-tokens.cjs')]:
		"exports.expandConfigKeys = (text) => text.replace('KEY', 'key');\n",
	...Object.fromEntries(Object.entries(GO).map(([k, v]) => [`${RELAY_FOLDER}/${k}`, v])),
	// Neither a test nor another file of the folders is a source.
	[`${RELAY_FOLDER}/proxyrelay/a_test.go`]: 'package a\n',
	[`${RELAY_FOLDER}/proxyrelay/README.md`]: 'read\n',
	[RELAY.holder]: JSON.stringify({ go_version: 'go1.2', pin: relayPin(GO) }),
	[LUA_HOST.source]: LUA_SOURCE,
	[LUA_HOST.source.replace(/\.c$/, '.pin.json')]: JSON.stringify({ sha256: LUA_ARCHIVE }),
	[LUA_HOST.holder]: JSON.stringify({ source_fingerprint: LUA_PIN }),
	[REMAP.source]: REMAP_BUILDER,
	[REMAP.holder]: REMAP_TEST,
	[PROBES.source]: `import os\n\n\n${PROBES_RECIPE}\n\n\ndef _build_other():\n    pass\n`,
	[PROBES.holder]: `const RECIPE = '${PROBES_PIN}';\n`,
	...OWNER_FILES,
	[`${OWNER_FOLDER}/notes.md`]: 'read\n',
	[OWNER.holder]: ownerManifest(Object.keys(OWNER_FILES).sort(), OWNER_PIN)
};
const PINS = {
	[MENU.holder]: MENU_PIN,
	[RELAY.holder]: relayPin(GO),
	[OWNER.holder]: OWNER_PIN,
	[LUA_HOST.holder]: LUA_PIN,
	[REMAP.holder]: REMAP_PIN,
	[PROBES.holder]: PROBES_PIN
};

module.exports = {
	MENU,
	RELAY,
	OWNER,
	REMAP,
	PROBES,
	RELAY_FOLDER,
	OWNER_FOLDER,
	GO,
	FILES,
	PINS,
	relayPin,
	ownerManifest
};
