// tools/build/site/gen-layouts-web-emulation-data.cjs

/**
 * ==============================================================================
 * MODULE: Layouts Web Emulation Data Generator
 * DESCRIPTION:
 * Writes the layouts module's _generated/web/emulation_data.js, the shared
 * tables the browser's keylayout emulation (the module's web adapter) needs,
 * as one ES module: the macOS keycode table, the fields of the physical-key
 * registry the row switches read, the [layout] defaults of the
 * features manifest and the registry's layout list.
 *
 * WHY THIS FILE HAS TO EXIST:
 * The drivers read these tables from _shared/layouts/data and the features
 * manifest (TOML), which a page cannot load. Copying them into the web
 * adapter would leave two hand-kept copies; generating them keeps one source,
 * and the generator drift gate (npm run gen:check) fails on a stale copy.
 *
 * USAGE:
 *     npm run gen (or run this file with node)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { parse: parseToml } = require('smol-toml');
const repoPaths = require('../../lib/repo-paths.cjs');
const { LEAF } = require('../../lib/_generated/config_keys.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SHARED = repoPaths.abs('ergoptia.shared');
const KEYCODES = path.join(SHARED, 'layouts', 'data', 'mac_keycodes.json');
const PHYSICAL = path.join(SHARED, 'layouts', 'data', 'keycodes', 'physical_keys.json');
const MANIFEST = path.join(SHARED, 'settings', 'data', 'features', 'manifest.toml');
const INDEX = path.join(repoPaths.abs('layouts.registry'), 'index.json');
const OUT = repoPaths.abs('layouts', '_generated', 'web', 'emulation_data.js');

// The [layout] switches the emulation decides with, by the setting name it takes.
const LAYOUT_SETTINGS = Object.freeze({
	base: LEAF.ERGOPTI_BASE,
	alt_gr: LEAF.ERGOPTI_ALT_GR,
	number_row: LEAF.DIRECT_ACCESS_DIGITS,
	edges: LEAF.NUMBER_ROW_REORDER_EDGES
});
const ROW_SWITCHES = Object.freeze([
	LEAF.EMULATE_NUMBER_ROW,
	LEAF.EMULATE_TOP_ROW,
	LEAF.EMULATE_HOME_ROW,
	LEAF.EMULATE_BOTTOM_ROW
]);
// The registry fields a page needs to list and load a layout.
const CATALOGUE_FIELDS = Object.freeze([
	'id',
	'name',
	'family',
	'version',
	'file',
	'keycode_convention',
	'geometry',
	'languages',
	'variants'
]);

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

/** The macOS keycode table, reduced to what the emulation reads. */
function keycodes() {
	const table = readJson(KEYCODES);
	if (!Array.isArray(table.conventions) || !Array.isArray(table.keys))
		throw new Error(`${KEYCODES}: no conventions or keys`);
	return {
		conventions: table.conventions,
		keys: table.keys.map((key) => ({ code: key.code, mac: key.mac }))
	};
}

/** The physical-key registry, reduced to the fields the row switches read. */
function physicalKeys() {
	const registry = readJson(PHYSICAL);
	const keys = {};
	for (const [code, key] of Object.entries(registry.keys)) {
		const iso = key.geometry && key.geometry.iso;
		keys[code] = {
			kind: key.kind,
			group: key.group,
			ahk_send: key.ahk_send === undefined ? null : key.ahk_send,
			geometry: { iso: iso ? { row: iso.row, col: iso.col } : null }
		};
	}
	return { keys };
}

/** The [layout] defaults of the features manifest. */
function layoutDefaults() {
	const manifest = parseToml(fs.readFileSync(MANIFEST, 'utf8'));
	const rows = (manifest.features && manifest.features.layout) || [];
	const byId = new Map(rows.map((row) => [row.id, row.default]));
	const read = (id) => {
		if (!byId.has(id)) throw new Error(`${MANIFEST}: no [[features.layout]] ${id}`);
		return byId.get(id);
	};
	const defaults = {};
	for (const [setting, id] of Object.entries(LAYOUT_SETTINGS)) defaults[setting] = read(id);
	defaults.layout = Object.fromEntries(ROW_SWITCHES.map((id) => [id, read(id)]));
	return defaults;
}

/**
 * The registry's layouts, with the fields a page needs. A layout the apps only
 * download is left out: the package this file ships in does not hold it.
 */
function catalogue() {
	const index = readJson(INDEX);
	const shipped = index.layouts.filter((entry) => entry.distribution === undefined);
	return shipped.map((entry) =>
		Object.fromEntries(CATALOGUE_FIELDS.filter((field) => field in entry).map((f) => [f, entry[f]]))
	);
}

/** The module text. */
function render() {
	const rel = (file) => path.relative(ROOT, file).split(path.sep).join('/');
	const constant = (name, value) =>
		`export const ${name} = Object.freeze(${JSON.stringify(value)});\n`;
	return (
		`// ${rel(OUT)}\n\n` +
		'// ==========================================\n' +
		'// AUTO-GENERATED — do not edit manually\n' +
		`// Sources: ${rel(KEYCODES)}, ${rel(PHYSICAL)},\n` +
		`//          ${rel(MANIFEST)}, ${rel(INDEX)}\n` +
		`// Run: node ${rel(__filename)}\n` +
		'// ==========================================\n\n' +
		'// The macOS key code of every physical key, per keycode convention.\n' +
		constant('MAC_KEYCODES', keycodes()) +
		'\n// The physical-key registry fields the four row switches read.\n' +
		constant('PHYSICAL_KEYS', physicalKeys()) +
		'\n// The [layout] defaults of the features manifest.\n' +
		constant('LAYOUT_DEFAULTS', layoutDefaults()) +
		'\n// The layouts of the registry, by catalogue order.\n' +
		constant('CATALOGUE', catalogue())
	);
}

module.exports = { OUT, render };

if (require.main === module) {
	fs.mkdirSync(path.dirname(OUT), { recursive: true });
	fs.writeFileSync(OUT, render(), 'utf8');
	console.log(`[gen] web emulation data → ${path.relative(ROOT, OUT)}`);
}
