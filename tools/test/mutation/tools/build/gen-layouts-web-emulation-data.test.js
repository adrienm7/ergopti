// tools/test/mutation/tools/build/gen-layouts-web-emulation-data.test.js

/**
 * ==============================================================================
 * MODULE: Layouts Web Emulation Data Tests
 * DESCRIPTION:
 * The module the generator writes, whole, from small tables of the test's own:
 * the fields it keeps, the defaults it reads by feature id, the layouts it
 * leaves out and the tables it refuses.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { loadBuildTool, tableFs } from './lib/load-build-tool.cjs';

const TOOL = 'site/gen-layouts-web-emulation-data.cjs';
const shared = (...segments) => repoPaths.abs('ergoptia.shared', ...segments);
const KEYCODES = shared('layouts', 'data', 'mac_keycodes.json');
const PHYSICAL = shared('layouts', 'data', 'keycodes', 'physical_keys.json');
const MANIFEST = repoPaths.abs('ergoptia.catalog', 'settings/manifest.toml');
const INDEX = path.join(repoPaths.abs('layouts.registry'), 'index.json');
const OUT = repoPaths.abs('layouts', '_generated', 'web', 'emulation_data.js');
const rel = (file) => path.relative(repoPaths.REPO_ROOT, file).split(path.sep).join('/');

// Each feature and its default, all different so that none is read for another.
const DEFAULTS = {
	ergopti_base: 'base',
	ergopti_alt_gr: 'alt_gr',
	direct_access_digits: false,
	number_row_reorder_edges: 'edges',
	emulate_number_row: 1,
	emulate_top_row: 2,
	emulate_home_row: 3,
	emulate_bottom_row: 4
};
const feature = (id, value) =>
	`[[features.layout]]\nid = "${id}"\ndefault = ${JSON.stringify(value)}\n`;
const KEYS = { conventions: ['iso', 'ansi'], keys: [{ code: 'KeyA', mac: { iso: 0 }, note: 'x' }] };

/** The tool on tables of the test's own, some replaced. */
function setup(changes = {}) {
	const table = tableFs({
		[KEYCODES]: JSON.stringify(KEYS),
		[PHYSICAL]: JSON.stringify({
			keys: {
				KeyA: {
					kind: 'letter',
					group: 'home',
					ahk_send: 'SC01E',
					geometry: { iso: { row: 2, col: 1, width: 3 }, ansi: { row: 9, col: 9 } },
					label: 'x'
				},
				Null: { kind: 'other', group: 'none', ahk_send: '', geometry: { ansi: {} } },
				Bare: { kind: 'bare', group: 'none' }
			}
		}),
		[MANIFEST]: Object.entries(DEFAULTS)
			.map(([id, value]) => feature(id, value))
			.join(''),
		[INDEX]: JSON.stringify({
			layouts: [
				{
					variants: ['b'],
					languages: ['fr'],
					geometry: 'iso',
					keycode_convention: 'iso',
					file: 'a/a.keylayout',
					version: '1.0.0',
					family: 'f',
					name: 'A',
					id: 'a',
					sha256: 'x'
				},
				{ id: 'c', name: 'C', distribution: 'download' },
				{ id: 'b', name: 'B' }
			]
		}),
		...changes
	});
	return { table, load: (argv) => loadBuildTool(TOOL, { fs: table, argv }) };
}

const EXPECTED = `// ${rel(OUT)}

// ==========================================
// AUTO-GENERATED — do not edit manually
// Sources: ${rel(KEYCODES)}, ${rel(PHYSICAL)},
//          ${rel(MANIFEST)}, ${rel(INDEX)}
// Run: node ${repoPaths.rel('tools.build', TOOL)}
// ==========================================

// The macOS key code of every physical key, per keycode convention.
export const MAC_KEYCODES = Object.freeze({"conventions":["iso","ansi"],"keys":[{"code":"KeyA","mac":{"iso":0}}]});

// The physical-key registry fields the four row switches read.
export const PHYSICAL_KEYS = Object.freeze({"keys":{"KeyA":{"kind":"letter","group":"home","ahk_send":"SC01E","geometry":{"iso":{"row":2,"col":1}}},"Null":{"kind":"other","group":"none","ahk_send":"","geometry":{"iso":null}},"Bare":{"kind":"bare","group":"none","ahk_send":null,"geometry":{"iso":null}}}});

// The [layout] defaults of the features manifest.
export const LAYOUT_DEFAULTS = Object.freeze({"base":"base","alt_gr":"alt_gr","number_row":false,"edges":"edges","layout":{"emulate_number_row":1,"emulate_top_row":2,"emulate_home_row":3,"emulate_bottom_row":4}});

// The layouts of the registry, by catalogue order.
export const CATALOGUE = Object.freeze([{"id":"a","name":"A","family":"f","version":"1.0.0","file":"a/a.keylayout","keycode_convention":"iso","geometry":"iso","languages":["fr"],"variants":["b"]},{"id":"b","name":"B"}]);
`;

test('the module holds the fields a page reads, and nothing is written on load', () => {
	const { table, load } = setup();
	const { exports, logs } = load();
	assert.equal(exports.OUT, OUT);
	assert.equal(exports.render(), EXPECTED);
	assert.deepEqual([logs, table.writes, table.made], [[], [], []]);
});

test('the command writes the module, its folder made first', () => {
	const { table, load } = setup();
	const { failure, logs } = load([]);
	assert.equal(failure, null);
	assert.deepEqual(table.made, [[path.dirname(OUT), { recursive: true }]]);
	assert.deepEqual(table.writes, [OUT]);
	assert.equal(table.files.get(OUT), EXPECTED);
	assert.deepEqual(logs, [`[gen] web emulation data → ${path.relative(repoPaths.REPO_ROOT, OUT)}`]);
});

test('a keycode table without its lists is refused', () => {
	for (const content of [{ ...KEYS, conventions: 'iso' }, { ...KEYS, keys: {} }, {}])
		assert.throws(
			() =>
				setup({ [KEYCODES]: JSON.stringify(content) })
					.load()
					.exports.render(),
			{
				message: `${KEYCODES}: no conventions or keys`
			}
		);
});

test('a feature the manifest does not state is refused', () => {
	const refuses = (manifest, id) =>
		assert.throws(
			() =>
				setup({ [MANIFEST]: manifest })
					.load()
					.exports.render(),
			{
				message: `${MANIFEST}: no [[features.layout]] ${id}`
			}
		);
	for (const missing of Object.keys(DEFAULTS))
		refuses(
			Object.entries(DEFAULTS)
				.filter(([id]) => id !== missing)
				.map(([id, value]) => feature(id, value))
				.join(''),
			missing
		);
	for (const manifest of ['', 'features = {}', '[[features.other]]\nid = "ergopti_base"'])
		refuses(manifest, 'ergopti_base');
});
