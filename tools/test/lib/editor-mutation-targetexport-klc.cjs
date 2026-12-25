// tools/test/lib/editor-mutation-targetexport-klc.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source KLC Export Test Fixtures
 * DESCRIPTION:
 * The key tables, the canonical forms and the stand-in KLC generator, which
 * records what it is given and answers what each check needs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { E, klcDocument } = require('./editor-mutation-targetexport.cjs');

const TABLES = {
	keycodes: {
		keys: [
			{ code: 'KeyA', mac: 0 },
			{ code: 'Backquote', mac: { iso: 10, ansi: 50 } }
		],
		extra_keys: [{ code: 'IntlYen', mac: 93 }]
	},
	physicalKeys: { keys: {} }
};

/** A canonical form of keyMaps given as arrays of keys, one per map set. */
const canonical = (keys, more = {}) => ({
	key_map_sets: [{ id: 's', key_maps: [{ index: 0, keys }] }],
	...more
});

/**
 * A generator that records its input and returns the given model. `cells` maps
 * "modifiers|mac" or "mapIndex|mac" answers of resolveCell.
 */
function fakeGenerator(model = {}, options = {}) {
	const calls = { generate: [], caps: [] };
	return {
		calls,
		generate(layout, context) {
			calls.generate.push({ layout, context });
			if (options.error) throw new Error(options.error);
			return {
				klc: options.klc ?? 'KBD\tx\n',
				model: {
					keys: [
						{ code: 'KeyA', scanCode: 30, vk: 'A', cells: { base: { action: 'used' } } },
						{ code: 'Backquote', scanCode: 41, vk: 'OEM_7', cells: {} },
						{ code: 'IntlYen', scanCode: 125, vk: 'OEM_8', cells: {} }
					],
					omitted: [],
					deadKeys: [{ state: 'dead' }],
					columns: [
						{ klc: 0, mac: [] },
						{ klc: 1, mac: ['shift'] }
					],
					ligatures: [1, 2],
					shortcutKeys: { carried: [], refused: [], displaced: [] },
					...model
				}
			};
		},
		indexLayout: (layout) => ({ indexed: layout }),
		keyMapIndex: (layout, pressed) => ({ layout, pressed: pressed.join('+') }),
		resolveCell(layout, index, mac) {
			assert.deepEqual(index.layout, layout);
			calls.caps.push(`${index.pressed}|${mac}`);
			const answer = (options.cells || {})[`${index.pressed}|${mac}`];
			return answer ?? { kind: 'none' };
		}
	};
}
const TARGET = { convention: 'iso', omitted: [] };
const run = (
	form,
	Windows = fakeGenerator(),
	target = TARGET,
	doc = klcDocument(),
	tables = TABLES
) => E.klcExport(doc, target, form, tables, Windows);

module.exports = { TABLES, canonical, fakeGenerator, TARGET, run };
