// tools/test/mutation/tools/build/features-manifest-build.test.js

/**
 * ==============================================================================
 * MODULE: Features Manifest Build Mutation Suite
 * DESCRIPTION:
 * Runs build-features-manifest.js on a small manifest and pins every
 * file it writes, character by character, with their order, the console lines
 * and the refusal of a shared template that loses something.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import products from '../../../../lib/product/products.cjs';
import { DIRECT_RUN, loadBuilder } from './lib/features-manifest.js';
import { FAKE_BUILD } from './lib/load-script.js';

const TOML = `
[manifest]
version = 7
[scopes.all]
keep = true
[sections]
order = ["alpha", "beta"]
[sections.alpha]
description_key = "s.alpha"
platforms = ["ahk", "hs"]
subsections = ["sub"]
[sections.beta]
description_key = "s.beta"

[[features.alpha]]
id = "toggle"
type = "boolean"
family = "feature"
default = false
recommended = true
description_key = "f.toggle"
superseded_reason_key = "r.super"

[[features.beta]]
id = "level"
type = "number"
family = "setting"
default_per_platform = { ahk = 1, hs = 2, linux = 3 }
recommended_per_platform = { ahk = 1, hs = 2, linux = 3 }
preset_values = [1, 2, 3]

[[features.beta]]
id = "steps"
type = "number"
family = "setting"
default = 1
recommended = 1
choice_values = [0, 1]
cleared = false
platforms = ["linux", "ahk"]
reason_key = "r.steps"

[[features.beta]]
id = "mode"
family = "feature"
type = "enum"
enum_values = ["none", "x"]
default = "none"
recommended = "x"
platforms = ["ahk"]
`;

const AHK = `; _generated/features_manifest.ahk
; AUTO-GENERATED from _shared/settings/data/features/manifest.toml.
; DO NOT EDIT BY HAND — run \`npm run build:manifest\` to refresh.

global FEATURES_MANIFEST := Map(
    "version", 7,
    "section_order", ["alpha", "beta"],
    "scopes", Map("normalized", Map("all", Map("keep", true))),
    "sections", Map(
        "alpha", Map("description_key", "s.alpha", "platforms", ["ahk", "hs"], "subsections", ["sub"]),
        "beta", Map("description_key", "s.beta", "platforms", ["ahk", "hs", "linux"], "subsections", [])
    ),
    "features", [
        Map("path", "alpha.toggle", "id", "toggle", "section", "alpha", "default", false, "type", "boolean", "description_key", "f.toggle", "platforms", ["ahk", "hs"], "recommended", true, "family", "feature", "superseded_reason_key", "r.super"),
        Map("path", "beta.level", "id", "level", "section", "beta", "default", 1, "type", "number", "description_key", "", "platforms", ["ahk", "hs", "linux"], "recommended", 1, "family", "setting", "preset_values", [1, 2, 3]),
        Map("path", "beta.steps", "id", "steps", "section", "beta", "default", 1, "type", "number", "description_key", "", "platforms", ["linux", "ahk"], "recommended", 1, "family", "setting", "choice_values", [0, 1], "cleared", false),
        Map("path", "beta.mode", "id", "mode", "section", "beta", "default", "none", "type", "enum", "description_key", "", "platforms", ["ahk"], "recommended", "x", "family", "feature", "enum_values", ["none", "x"])
    ],
    "unavailable", [

    ]
)
`;

const LUA_DATA = `--- _shared/settings/engine/features/manifest_data.lua
--- AUTO-GENERATED from _shared/settings/data/features/manifest.toml.
--- DO NOT EDIT BY HAND — run \`npm run build:manifest\` to refresh.
---
--- The features manifest both Lua drivers load, written once. A driver does
--- not read this table: its _generated/features_manifest.lua asks
--- features.manifest for the projection that names it. The two drivers
--- shared two thirds of their former copies line for line, so only what
--- differs (a feature one driver lacks, a default or recommendation that
--- differs) is marked per driver, in \`default_by\` and \`recommended_by\`.
---
--- \`features\` lists every manifest feature in manifest order: the full row for
--- one a Lua driver has, the short row (no \`id\`) for one only Windows has.
--- \`reason_key\` is the reason a driver without the feature gives.

local M = {}

M.version = 7

M.section_order = { "alpha", "beta" }
M.scopes = { normalized = { all = { keep = true } } }

M.sections = {
	["alpha"] = { description_key = "s.alpha", platforms = { "ahk", "hs" }, subsections = { "sub" } },
	["beta"] = { description_key = "s.beta", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
}

M.features = {
	{
		path = "alpha.toggle", id = "toggle", section = "alpha", default = false, type = "boolean", description_key = "f.toggle", platforms = { "ahk", "hs" }, recommended = true, family = "feature",
	},
	{
		path = "beta.level", id = "level", section = "beta", default_by = { hs = 2, linux = 3 }, type = "number", description_key = "", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = 2, linux = 3 }, family = "setting", preset_values = { 1, 2, 3 },
	},
	{
		path = "beta.steps", id = "steps", section = "beta", default = 1, type = "number", description_key = "", platforms = { "linux", "ahk" }, recommended = 1, family = "setting", choice_values = { 0, 1 }, cleared = false, reason_key = "r.steps",
	},
	{
		path = "beta.mode", section = "beta", platforms = { "ahk" },
	},
}

return M
`;

/** The whole table one Lua driver loads, as the text the parity tests read. */
const MAC_VIEW = `--- _generated/features_manifest.lua
--- AUTO-GENERATED from _shared/settings/data/features/manifest.toml.
--- DO NOT EDIT BY HAND — run \`npm run build:manifest\` to refresh.
---
--- NOTE (F-LOW-15): description_key is emitted here for structural
--- parity with the AHK twin (features_manifest.ahk) and because
--- test-manifest-parity.cjs cross-checks it between the two generated
--- files — but no Lua module on macOS reads entry.description_key today
--- (confirmed via a repo-wide grep; infra/manifest_reader.lua's own
--- docstring documents it as exposing only what macOS modules actually
--- consume). The AHK driver genuinely resolves every description_key via
--- its menu builder. Removing the field from this side alone would break
--- the shared parity-test regex parsers, which require it to even match a
--- section/feature block — left as-is rather than touching that shared path.

local M = {}

M.version = 7

M.section_order = { "alpha", "beta" }
M.scopes = { normalized = { all = { keep = true } } }

M.sections = {
	["alpha"] = { description_key = "s.alpha", platforms = { "ahk", "hs" }, subsections = { "sub" } },
	["beta"] = { description_key = "s.beta", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
}

M.features = {
	{
		path = "alpha.toggle", id = "toggle", section = "alpha", default = false, type = "boolean", description_key = "f.toggle", platforms = { "ahk", "hs" }, recommended = true, family = "feature",
	},
	{
		path = "beta.level", id = "level", section = "beta", default = 2, type = "number", description_key = "", platforms = { "ahk", "hs", "linux" }, recommended = 2, family = "setting", preset_values = { 1, 2, 3 },
	},
}

M.unavailable = {
	{
		path = "beta.steps", section = "beta", reason_key = "r.steps", platforms = { "linux", "ahk" },
	},
	{
		path = "beta.mode", section = "beta", reason_key = "", platforms = { "ahk" },
	},
}

return M
`;

/** The file through which a Lua driver asks for its projection. */
const luaDriver = (platform) => `--- _generated/features_manifest.lua
--- AUTO-GENERATED from _shared/settings/data/features/manifest.toml.
--- DO NOT EDIT BY HAND — run \`npm run build:manifest\` to refresh.
---
--- This driver's features manifest: the table the macOS and Linux drivers share
--- (_shared/settings/engine/features/manifest_data.lua), projected for this driver when it
--- loads. Nothing else is declared here.

return require("settings.engine.features.manifest").for_platform("${platform}")
`;

/** Each driver's template without its banner. */
const TEMPLATES = {
	ahk: '\n[alpha]\ntoggle = false\n\n\n\n\n\n[beta]\nlevel = 1\nsteps = 1\nmode = "none"\n',
	hs: '\n[alpha]\ntoggle = false\n\n\n\n\n\n[beta]\nlevel = 2\n',
	linux: '\n[beta]\nlevel = 3\nsteps = 1\n'
};

/** A template without its comment lines. */
const tables = (text) => text.replace(/^#.*\n/gm, '');

/** A file of the fake repository, below one of the application's trees. */
const tree = (id, file) =>
	`/repo/${repoPaths.rel(`${products.name('app', 'slug')}.${id}`)}/${file}`;

test('a direct run writes the eight files in order, each folder made first', () => {
	const { events, lines } = loadBuilder({ manifest: TOML, argv: DIRECT_RUN });
	const files = [
		'/shared/_generated/config_template.toml',
		tree('windows', '_generated/features_manifest.ahk'),
		tree('windows', '_generated/config_template.toml'),
		tree('shared', 'settings/engine/features/manifest_data.lua'),
		tree('macos', '_generated/features_manifest.lua'),
		tree('macos', '_generated/config_template.toml'),
		tree('linux', '_generated/features_manifest.lua'),
		tree('linux', '_generated/config_template.toml')
	];
	const contents = events.filter(([kind]) => kind === 'write').map((event) => event[2]);
	assert.deepEqual(
		events,
		files.flatMap((file, index) => [
			['mkdir', file.slice(0, file.lastIndexOf('/')), { recursive: true }],
			['write', file, contents[index], 'utf8']
		])
	);
	const [shared, ahk, ahkTemplate, data, hs, hsTemplate, linux, linuxTemplate] = contents;
	assert.equal(ahk, `\uFEFF${AHK}`);
	assert.equal(data, LUA_DATA);
	assert.equal(hs, luaDriver('hs'));
	assert.equal(linux, luaDriver('linux'));
	assert.equal(tables(ahkTemplate), TEMPLATES.ahk);
	assert.equal(tables(hsTemplate), TEMPLATES.hs);
	assert.equal(tables(linuxTemplate), TEMPLATES.linux);
	assert.match(shared, /^platform\.linux\.level = 3$/m);
	// The count printed leaves the byte order mark out.
	const sizes = contents.map((content) => content.replace('\uFEFF', '').length);
	assert.deepEqual(lines, [
		'log: Loading manifest…',
		'log: Parsed 2 section(s), 4 feature(s).',
		...files.map((file, index) => `log: Wrote ${file} (${sizes[index]} chars)`),
		'log: Done.'
	]);
});

test('importing the builder writes and prints nothing', () => {
	for (const argv of [['node'], ['node', `${FAKE_BUILD}/other.js`]]) {
		const { events, lines } = loadBuilder({ manifest: TOML, argv });
		assert.deepEqual(events, []);
		assert.deepEqual(lines, []);
	}
});

test('only AutoHotkey files gain a byte order mark and LF line ends', () => {
	const { writeOutput, events } = loadBuilder();
	writeOutput('/out/a.ahk', 'a\r\nb\rc\n\r\n');
	writeOutput('/out/b.lua', 'a\r\nb\rc');
	writeOutput('/out/ahk.toml', 'a');
	assert.deepEqual(
		events.filter(([kind]) => kind === 'write'),
		[
			['write', '/out/a.ahk', '\uFEFFa\nb\nc\n\n', 'utf8'],
			['write', '/out/b.lua', 'a\r\nb\rc', 'utf8'],
			['write', '/out/ahk.toml', 'a', 'utf8']
		]
	);
});

test('the manifest one Lua driver loads, as data and as text', () => {
	const { luaDriverManifest } = loadBuilder({ manifest: TOML });
	const { model, source } = luaDriverManifest('hs');
	assert.equal(source, MAC_VIEW);
	const sections = [
		{ path: 'alpha', description_key: 's.alpha', platforms: ['ahk', 'hs'], subsections: ['sub'] },
		{
			path: 'beta',
			description_key: 's.beta',
			platforms: ['ahk', 'hs', 'linux'],
			subsections: []
		}
	];
	assert.deepEqual(structuredClone(model), {
		version: 7,
		section_order: ['alpha', 'beta'],
		scopes: { normalized: { all: { keep: true } } },
		sections,
		features: [
			{
				path: 'alpha.toggle',
				id: 'toggle',
				section: 'alpha',
				default: false,
				type: 'boolean',
				description_key: 'f.toggle',
				platforms: ['ahk', 'hs'],
				recommended: true,
				family: 'feature'
			},
			{
				path: 'beta.level',
				id: 'level',
				section: 'beta',
				default: 2,
				type: 'number',
				description_key: '',
				platforms: ['ahk', 'hs', 'linux'],
				recommended: 2,
				family: 'setting',
				preset_values: [1, 2, 3]
			}
		],
		unavailable: [
			{
				path: 'beta.steps',
				section: 'beta',
				reason_key: 'r.steps',
				platforms: ['linux', 'ahk']
			},
			{ path: 'beta.mode', section: 'beta', reason_key: '', platforms: ['ahk'] }
		]
	});
	assert.deepEqual(
		luaDriverManifest('linux').model.features.map(({ path }) => path),
		['beta.level', 'beta.steps']
	);
});

test('a manifest without a section order, and a row without type, have empty ones', () => {
	const builder = loadBuilder();
	const feature = {
		path: 'a.b',
		id: 'b',
		section: 'a',
		family: 'feature',
		default: false,
		recommended: true,
		platforms: ['ahk']
	};
	for (const sections of [undefined, {}]) {
		const manifest = { manifest: { version: 1 }, scopes: {}, sections };
		assert.match(builder.renderAhkManifest(manifest, [], [feature]), /"section_order", \[\],/);
		assert.match(
			builder.renderAhkManifest(manifest, [], [feature]),
			/"type", "", "description_key", "",/
		);
		assert.match(builder.renderSharedLuaData(manifest, [], []), /^M\.section_order = \{ {2}\}$/m);
		assert.deepEqual(builder.luaManifestModel(manifest, [], [], 'hs').section_order, []);
	}
});

test('a feature Windows lacks is listed as unavailable there', () => {
	const builder = loadBuilder();
	const lacking = (id) => ({ path: `a.${id}`, section: 'a', platforms: ['hs'], reason_key: 'r' });
	const text = builder.renderAhkManifest(
		{ manifest: { version: 1 }, scopes: {}, sections: {} },
		[],
		[lacking('b'), lacking('c')]
	);
	assert.ok(
		text.endsWith(
			`    "unavailable", [
        Map("path", "a.b", "section", "a", "reason_key", "r", "platforms", ["hs"]),
        Map("path", "a.c", "section", "a", "reason_key", "r", "platforms", ["hs"])
    ]
)
`
		)
	);
});

test('the direct templates equal the projections, driver by driver', () => {
	const builder = loadBuilder({ manifest: TOML });
	const direct = builder.directDriverConfigTemplates();
	assert.deepEqual(Object.keys(direct), ['ahk', 'hs', 'linux']);
	for (const [platform, text] of Object.entries(direct)) {
		assert.equal(tables(text), TEMPLATES[platform]);
		assert.ok(
			text.includes(`config/${products.manifest.products.app.former[0].folder}/${platform}/`)
		);
	}
	const { shared, drivers } = builder.configTemplates(builder.loadFeatureModel().features);
	assert.deepEqual(drivers, direct);
	assert.match(shared, /^\[platform\.ahk\]$/m);
});

test('a projection that loses something stops the build before any write', () => {
	for (const lossy of ['ahk', 'hs', 'linux']) {
		const template = {
			renderDriverTemplate: (platform) => `whole ${platform}`,
			projectDriverTemplate: (_shared, platform) =>
				platform === lossy ? 'partial' : `whole ${platform}`
		};
		const builder = loadBuilder({ manifest: TOML, template });
		assert.throws(() => builder.configTemplates(builder.loadFeatureModel().features), {
			message: `the shared config template does not project to the ${lossy} template`
		});
	}
});

test('the model of an invalid manifest is refused', () => {
	const manifest = TOML.replace('recommended = true', '');
	assert.throws(
		() => loadBuilder({ manifest, violations: () => [] }).loadFeatureModel(),
		/^Error: feature alpha\.toggle needs one recommended source$/
	);
});
