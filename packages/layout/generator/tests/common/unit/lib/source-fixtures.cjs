// packages/layout/generator/tests/common/unit/lib/source-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Conversion Fixtures
 * DESCRIPTION:
 * The inputs the source.cjs tests share: a small physical-key registry written
 * by hand, a minimal kbd tables model, a minimal layout source, and the check
 * of a refusal's stable code and path.
 *
 * FEATURES & RATIONALE:
 * 1. Every builder returns a new object, so no test sees another one's edits.
 * 2. The registry also holds entries the converter must ignore. They repeat the
 *    scan code of KeyA and come after it, so reading one renames KeyA.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { fromSource, toSource } = require('../../../../src/common/kbd-dll/source.cjs');

// [physical key, `ahk` scan code], in the row order fromSource must keep.
const SCAN_CODES = [
	['Tab', 'SC00F'],
	['KeyQ', 'SC010'],
	['Enter', 'SC01C'],
	['KeyA', 'SC01E'],
	['KeyS', 'SC01F'],
	['KeyD', 'SC020'],
	['KeyZ', 'SC02C'],
	['Space', 'SC039'],
	['CapsLock', 'SC03A'],
	['Numpad7', 'SC047'],
	['Numpad8', 'SC048'],
	['Numpad9', 'SC049'],
	['Numpad4', 'SC04B'],
	['Numpad5', 'SC04C'],
	['Numpad6', 'SC04D'],
	['NumpadAdd', 'SC04E'],
	['Numpad1', 'SC04F'],
	['Numpad2', 'SC050'],
	['Numpad3', 'SC051'],
	['Numpad0', 'SC052'],
	['NumpadDecimal', 'SC053'],
	// The type-4 table gives 0x55 no virtual key, and 0x7C a second VK_TAB.
	['NoVirtualKey', 'SC055'],
	['SecondTab', 'SC07C'],
	['IntlRo', 'SC073'],
	['KanaMode', 'SC070'],
	['Convert', 'SC079'],
	['NonConvert', 'SC07B'],
	['IntlYen', 'SC07D'],
	['NumpadEnter', 'SC11C'],
	['NumpadDivide', 'SC135'],
	['AltRight', 'SC138'],
	// E0 codes the standard E0 table has no row for.
	['UnknownE0', 'SC101'],
	['LowestE0', 'SC100']
];

// Entries that name no Windows scan code of a key.
const IGNORED_KEYS = {
	NumpadEqual: { kind: 'key' },
	MouseLeft: { kind: 'button', ahk: 'SC01E' },
	LowerCaseCode: { kind: 'key', ahk: 'SC01e' },
	PrefixedCode: { kind: 'key', ahk: 'xSC01E' },
	SuffixedCode: { kind: 'key', ahk: 'SC01E0' },
	ListedCode: { kind: 'key', ahk: ['SC01E'] }
};

/** The registry, without the keys named in `except`. */
function physicalKeys(except = []) {
	const placed = SCAN_CODES.filter(([code]) => !except.includes(code));
	return {
		keys: {
			...Object.fromEntries(placed.map(([code, ahk]) => [code, { kind: 'key', ahk }])),
			...structuredClone(IGNORED_KEYS)
		}
	};
}

/** A valid model with a base and a Shift column and no key. */
function model(overrides = {}) {
	return {
		format: 'ergopti-kbd-tables',
		version: 1,
		dll_name: 'kbdtest',
		layout_text: 'Test layout',
		locale_name: 'fr-FR',
		lcid: '040c',
		version_string: '1.0',
		copyright: '',
		company: '',
		flags: [],
		columns: [0, 1],
		scancodes: [],
		keys: [],
		dead_keys: [],
		key_names: [],
		key_names_ext: [],
		descriptions: [],
		language_names: [],
		...overrides
	};
}

/** A layer; `required` lists its modifiers, `keys` maps a physical key to its mapping. */
function layer(id, required, keys = {}, extra = {}) {
	return { id, required, optional: [], keys, ...extra };
}

/** The text mapping of each physical key: texts({ KeyA: 'a' }). */
function texts(entries) {
	return Object.fromEntries(Object.entries(entries).map(([code, text]) => [code, { text }]));
}

/** A valid source with an empty base layer. */
function source(overrides = {}) {
	return {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'test', name: 'Test layout' },
		physical: { base: 'iso' },
		layers: [layer('base', [])],
		exports: { windows: { locale: 'fr-FR', layout_id: '0000040c', dll_name: 'kbdtest' } },
		...overrides
	};
}

const convert = (overrides, registry = physicalKeys()) =>
	fromSource(source(overrides), { physicalKeys: registry });
const describe = (overrides, options = {}) =>
	toSource(model(overrides), { id: 'test', physicalKeys: physicalKeys(), ...options });

/** Asserts the conversion refuses with this code and path; `name` tells a table's case apart. */
function assertRefused(run, code, path, name) {
	const refusal = { name: 'SourceMappingError', code, path, message: `${code}: ${path}` };
	assert.throws(run, refusal, name);
}

module.exports = {
	IGNORED_KEYS,
	physicalKeys,
	model,
	layer,
	texts,
	source,
	convert,
	describe,
	assertRefused
};
