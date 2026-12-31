// tools/test/test-menu-capability-gating.cjs

/**
 * ==============================================================================
 * MODULE: Every Feature on the Remap Engine Declares It
 * DESCRIPTION:
 * The maintainer's rule of 2026-12-20: every feature that needs an engine the
 * OS can lack is greyed while it is missing, with nobody listing its rows by
 * hand. A feature declares the capability once, on its enable row
 * (`requires`), and both renderers grey its submenu from that declaration.
 *
 * WHAT THIS HOLDS:
 *   1. Every menu-side call site that drives the remap engine sits in a module
 *      that builds only menus requiring `remap_runtime`, or in a listed module
 *      with the reason it needs no gate. A new call site in a menu that does not
 *      declare the capability fails here, as do a stale exemption and a module
 *      that drives the engine without building a menu.
 *   2. Each capability is probed by exactly the drivers its `platforms` name:
 *      one registration in a module the driver's boot requires, and none
 *      elsewhere (Windows has no remap engine that can be missing).
 *   3. The generator refuses a declaration the renderers cannot honour.
 *   4. The reason opens with a short head in every locale.
 *   5. Both renderers apply the rule, and the old hand-written macOS greying is
 *      gone.
 * The rows themselves are held by each driver's suite (the shared Lua contract
 * replayed on macOS and Linux, test_capability_gate.ahk on Windows).
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/product/products.cjs');

const fs = require('fs');
const path = require('path');
const assert = require('node:assert/strict');
const { shared, SHARED_DIR, appPath } = require('../lib/paths.cjs');
const availability = require('../lib/menu/menu-row-availability.cjs');

const repoPaths = require('../lib/repo-paths.cjs');

// The drivers' tree, whose root holds common; every path below is relative to it.
const DRIVERS = path.dirname(SHARED_DIR);
const manifest = JSON.parse(fs.readFileSync(shared('menu/_generated/menu_manifest.json'), 'utf8'));
const CAPABILITY = 'remap_runtime';
const REASON_HEAD_MAX = 32;

// The menu-side calls that change what the remap engine runs, per driver. A
// read (a getter, a status) is not a drive: only these can leave the user
// believing a setting took effect.
const DRIVES = {
	hs: [
		/\b(?:karabiner|remap)\.(?:regenerate|set_[a-z_]+|copy_[a-z_]+|reset_[a-z_]+|apply_[a-z_]+|install_owned_runtime|repair_owned_runtime|update_virtual_hid_driver)\b/g
	],
	linux: [
		// The module itself, however it is reached (a require, a dependency port).
		/"(?:tap_hold\.engine\.(?:writer|scope)|keyboard\.engine\.keys\.combinations_scope)"/g,
		/\b(?:th|tap_holds)\.set_[a-z_]+\(/g
	]
};
const DRIVER_ROOTS = { hs: 'macos', linux: 'linux', ahk: 'windows' };

// Modules that drive the engine from the menu without being a feature that
// needs it, each with why: a gate there would block the way out or a write the
// engine reads at its next start.
const EXEMPT = {
	'macos/keyboard/ui/virtual_hid_update.lua':
		'the driver update is a fix of the missing runtime (tap_hold_vhid_update fixes it)',
	'macos/layouts/ui/menu/keyboard_layout.lua':
		'the layout is an input source; its regeneration only renames the deployed keys, and a missing runtime picks the new names up when it starts',
	'macos/menu/ui/transactions/global_actions_transaction.lua':
		"Configuration's global restore writes every category's files; a missing runtime reads them when it starts",
	'macos/menu/ui/transactions/global_scope.lua':
		"Configuration's global restore and clear compose each category's scope owner, which writes files only",
	'linux/tap_hold/ui/home_row.lua':
		'its window opens from the gated Tap-Holds menu alone, and it writes a file the engine reads',
	'linux/tap_hold/ui/keyboards_editor.lua':
		'its window opens from the gated Tap-Holds menu alone, and it writes a file the engine reads',
	'linux/onboarding/ui/bridge.lua':
		'the setup wizard writes the tap-hold file; the engine reads it when the capture starts'
};

// Menus a gated menu opens from its own rows: a missing capability greys
// those rows with nothing to open (both renderers drop the submenu), so these
// are reached only through their gated parent, built by the same module.
const NESTED = { key_combination_pair_menu: 'key_combinations_group' };

// The boot files of each driver: the Lua files at the root of its tree (its
// entry point). A probe module none of them requires is never registered.
const BOOT = Object.fromEntries(
	['hs', 'linux'].map((platform) => [
		platform,
		fs
			.readdirSync(appPath(DRIVER_ROOTS[platform]))
			.filter((name) => name.endsWith('.lua'))
			.map((name) => `${DRIVER_ROOTS[platform]}/${name}`)
	])
);

/**
 * Lists the tracked source files under a directory, tests excluded.
 * @param {string} dir Absolute directory.
 * @param {string} ext File extension.
 * @returns {string[]} Paths relative to the drivers' tree.
 */
function sources(dir, ext) {
	const found = [];
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			if (['tests', 'vendor', 'node_modules', '_generated'].includes(entry.name)) continue;
			found.push(...sources(full, ext));
		} else if (entry.name.endsWith(ext)) {
			found.push(path.relative(DRIVERS, full).split(path.sep).join('/'));
		}
	}
	return found;
}

/**
 * The manifest menus a module builds through the shared renderer.
 * @param {string} text Module source.
 * @returns {string[]} Menu keys.
 */
function builtMenus(text) {
	return [...text.matchAll(/(?:ManifestMenu|renderer)\.build\(\s*"([a-z0-9_]+)"/g)].map(
		(m) => m[1]
	);
}

/**
 * Whether a manifest menu requires a capability on its enable row.
 * @param {string} key Menu key.
 * @param {string} name Capability.
 * @returns {boolean}
 */
function requires(key, name) {
	return (manifest[key] || []).some(
		(row) => row?.type === 'toggle' && (row.requires || []).includes(name)
	);
}

// 1. Every drive in a menu module is gated, or exempted with its reason.
const seenExempt = new Set();
let gatedSites = 0;
for (const [platform, patterns] of Object.entries(DRIVES)) {
	for (const file of sources(appPath(DRIVER_ROOTS[platform]), '.lua')) {
		if (!/\/ui\//.test(file)) continue;
		const text = fs.readFileSync(appPath(file), 'utf8');
		const sites = patterns.flatMap((pattern) => [...text.matchAll(pattern)].map((m) => m[0]));
		if (sites.length === 0) continue;
		if (Object.hasOwn(EXEMPT, file)) {
			seenExempt.add(file);
			continue;
		}
		const menus = builtMenus(text);
		assert.ok(
			menus.length > 0,
			`${file} drives the remap engine (${sites[0]}) but builds no manifest menu: gate its rows by ` +
				`building them from a menu that requires "${CAPABILITY}", or list it in EXEMPT with why`
		);
		for (const key of menus) {
			if (Object.hasOwn(NESTED, key)) {
				assert.ok(
					menus.includes(NESTED[key]),
					`${file} builds ${key} under its gated ${NESTED[key]}`
				);
				continue;
			}
			assert.ok(
				requires(key, CAPABILITY),
				`${file} drives the remap engine (${sites[0]}) from menu "${key}", whose enable row does not ` +
					`declare requires = ["${CAPABILITY}"]`
			);
		}
		gatedSites += sites.length;
	}
}
for (const file of Object.keys(EXEMPT))
	assert.ok(seenExempt.has(file), `EXEMPT lists ${file}, which no longer drives the remap engine`);
assert.ok(gatedSites > 10, `the gated call sites are found (${gatedSites})`);
for (const parent of Object.values(NESTED))
	assert.ok(
		requires(parent, CAPABILITY),
		`${parent}, which opens a nested menu, requires the remap runtime`
	);
for (const key of ['tap_holds_menu', 'key_combinations_group'])
	assert.ok(requires(key, CAPABILITY), `${key} requires the remap runtime`);

// 2. Each capability is probed exactly where it is declared.
const capabilities = manifest.capabilities;
assert.equal(typeof capabilities, 'object', 'the manifest projects [menu.capabilities]');
const luaSources = {
	hs: sources(repoPaths.abs('ergoptia.macos'), '.lua'),
	linux: sources(repoPaths.abs('ergoptia.linux'), '.lua')
};
const sharedLua = sources(repoPaths.abs('ergoptia.shared'), '.lua');
// The Lua probe owners name a capability through the table that
// codegen-menu-capabilities.cjs generates from menu.toml, not as a literal.
const CAPABILITY_NAMES = new Map(
	[
		...fs
			.readFileSync(shared('menu', 'engine', '_generated', 'capability_names.lua'), 'utf8')
			.matchAll(/^\t([A-Z][A-Z0-9_]*) = "([a-z][a-z0-9_]*)",$/gm)
	].map(([, constant, name]) => [name, constant])
);
assert.deepEqual(
	[...CAPABILITY_NAMES.keys()].sort(),
	Object.keys(capabilities).sort(),
	'the generated capability names are the declared capabilities'
);
/**
 * True when Lua source names the capability, as a literal or through its
 * generated constant.
 * @param {string} text Lua source.
 * @param {string} name Capability name.
 * @returns {boolean}
 */
function namesCapability(text, name) {
	const constant = CAPABILITY_NAMES.get(name);
	return (
		new RegExp(`"${name}"`).test(text) ||
		new RegExp(
			`require\\("menu\\.engine\\._generated\\.capability_names"\\)\\.${constant}\\b`
		).test(text)
	);
}
assert.ok(
	namesCapability(
		`require("menu.engine._generated.capability_names").${CAPABILITY_NAMES.get(CAPABILITY)}`,
		CAPABILITY
	) && !namesCapability('require("menu.engine._generated.capability_names").OTHER', CAPABILITY),
	'a probe is credited only for the generated constant of its own capability'
);
for (const [name, declaration] of Object.entries(capabilities)) {
	for (const platform of ['hs', 'linux']) {
		const registering = luaSources[platform].filter((file) => {
			const text = fs.readFileSync(appPath(file), 'utf8');
			return (
				/require\("menu\.engine\.capabilities"\)\.register\(/.test(text) &&
				namesCapability(text, name)
			);
		});
		if (!declaration.platforms.includes(platform)) {
			assert.deepEqual(registering, [], `${platform} does not probe ${name}`);
			continue;
		}
		assert.equal(registering.length, 1, `${platform} registers one ${name} probe: ${registering}`);
		const moduleName = registering[0]
			.split('/')
			.slice(1)
			.join('.')
			.replace(/\.lua$/, '');
		assert.ok(BOOT[platform].length > 0, `${platform} has a boot entry`);
		const booted = BOOT[platform].some((boot) =>
			fs.readFileSync(appPath(boot), 'utf8').includes(`require("${moduleName}")`)
		);
		assert.ok(booted, `${platform}: the boot requires ${moduleName}, the ${name} probe`);
	}
	const ahk = sources(repoPaths.abs('ergoptia.windows'), '.ahk').filter((file) =>
		new RegExp(`MenuCapability_Register\\(\\s*"${name}"`).test(
			fs.readFileSync(appPath(file), 'utf8')
		)
	);
	assert.equal(
		ahk.length,
		declaration.platforms.includes('ahk') ? 1 : 0,
		`Windows probes of ${name}: ${ahk}`
	);
}
for (const file of sharedLua) {
	if (file === 'common/menu/engine/capabilities.lua') continue;
	assert.doesNotMatch(
		fs.readFileSync(appPath(file), 'utf8'),
		/require\("menu\.engine\.capabilities"\)\.register\(/,
		`${file}: a probe belongs to the driver that owns the engine`
	);
}

// 3. The generator refuses what the renderers cannot honour.
const toggle = { type: 'toggle', id: 't', i18n: 'x', checked_when: ['t'], requires: ['engine'] };
const fix = { type: 'command', id: 'f', i18n: 'y', platforms: ['hs'], fixes: ['engine'] };
const table = (rows, platforms = ['hs']) => ({
	capabilities: { engine: { reason_key: 'r', platforms } },
	probe_menu: rows
});
const validating = (menu) => () => availability.validateMenuAvailability(menu);
validating(table([toggle, fix]))();
assert.throws(validating(table([{ ...toggle, type: 'command' }])), /toggle row/);
assert.throws(validating(table([{ ...toggle, requires: ['other'] }])), /does not declare/);
assert.throws(validating(table([{ ...toggle, requires: [] }])), /nonempty list/);
assert.throws(validating(table([toggle, { ...toggle, id: 'u' }])), /once/);
assert.throws(validating(table([toggle, { ...fix, type: 'check' }])), /command row/);
assert.throws(
	validating(table([toggle, { ...fix, platforms: undefined }])),
	/only where it is probed/
);
assert.throws(validating(table([fix])), /no feature requires it/);
assert.throws(
	validating({ capabilities: { engine: { reason_key: 'r', platforms: ['mac'] } }, m: [toggle] }),
	/platforms/
);
assert.throws(
	validating({
		capabilities: { engine: { reason_key: 'r', platforms: ['hs'], extra: 1 } },
		m: [toggle]
	}),
	/exactly reason_key and platforms/
);

// 4. A short head in every locale.
const localesDir = shared('core/i18n/data/locales');
for (const declaration of Object.values(capabilities)) {
	for (const file of fs.readdirSync(localesDir).filter((name) => name.endsWith('.json'))) {
		const text = fillCatalogue(JSON.parse(fs.readFileSync(path.join(localesDir, file), 'utf8')))[
			declaration.reason_key
		];
		assert.equal(typeof text, 'string', `${file} names ${declaration.reason_key}`);
		const head = text.split(/[:：]/)[0].trim();
		assert.ok(head !== text && head.length <= REASON_HEAD_MAX, `${file}: short head "${head}"`);
	}
}

// 5. Both renderers apply the rule; the hand-written macOS greying is gone.
const lua = fs.readFileSync(shared('menu/engine/renderer.lua'), 'utf8');
assert.match(
	lua,
	/apply_capability_gate\(finished, roles, capability\.reason_key, capability_fix_refs\(missing\)\)/
);
const ahkRenderer = fs.readFileSync(
	repoPaths.abs('ergoptia.windows', 'menu', 'engine', 'manifest_menu.ahk'),
	'utf8'
);
assert.match(ahkRenderer, /_MR_ApplyCapabilityGate\(Result, OffRule, Missing\)/);
const tapHolds = fs.readFileSync(
	repoPaths.abs('ergoptia.macos', 'tap_hold', 'ui', 'menu_tap_holds.lua'),
	'utf8'
);
assert.doesNotMatch(
	tapHolds,
	/grey_all_but_runtime_fix|blocked_on_fix/,
	'no driver lists the gated rows'
);

console.log(`test-menu-capability-gating: passed (${gatedSites} gated call sites).`);
