// tools/test/lib/editor-mutation-compiler.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Test Harness
 * DESCRIPTION:
 * Loads the compiler from its package and holds the small sources and readers
 * that the compiler behaviour tests share.
 *
 * FEATURES & RATIONALE:
 * 1. Package sources in this realm (lib/layout-editor-package.cjs), so a
 *    mutation run on the compiler reaches these assertions.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { runScript, scriptPath } = require('./layout-editor-package.cjs');

// ==========================
// ======= 1/ Package =======
// ==========================

for (const entry of [
	['_generated', 'layout_composer', 'composer_data.js'],
	['src', 'common', 'layout_composer', 'composer_model.js'],
	['src', 'common', 'layout_composer', 'source_model.js'],
	['src', 'common', 'layout_composer', 'source_compiler.js'],
	['_generated', 'layout_editor', 'key_tables.js']
])
	runScript(scriptPath(entry));
const { Compiler, Composer, TABLES } = vm.runInThisContext(
	'({ Compiler: LayoutSourceCompiler, Composer: LayoutComposer, TABLES: LAYOUT_SOURCE_TABLES })'
);

// ======================================
// ======= 2/ Sources and readers =======
// ======================================

const UNUSED = '\u0010';
// What macOS itself types on the keys that type no character, by key code.
const SYSTEM = {
	36: '\r',
	48: '\t',
	51: '\b',
	52: '\u0003',
	53: '\u001b',
	64: UNUSED,
	66: '\u001d',
	70: '\u001c',
	71: '\u001b',
	72: '\u001f',
	76: '\u0003',
	77: '\u001e',
	79: UNUSED,
	80: UNUSED,
	114: '\u0005',
	115: '\u0001',
	116: '\u000b',
	117: '\u007f',
	118: UNUSED,
	119: '\u0004',
	120: UNUSED,
	121: '\f',
	122: UNUSED,
	123: '\u001c',
	124: '\u001d',
	125: '\u001f',
	126: '\u001e'
};
for (let code = 96; code <= 113; code++) SYSTEM[code] = UNUSED;

const layer = (id, required, keys = {}, extra = {}) => ({
	id,
	required,
	optional: [],
	keys,
	...extra
});
const document = (layers, extra = {}) => ({
	format: 'ergopti-layout',
	version: 1,
	layout: { id: 'demo', name: 'Demo' },
	physical: { base: 'iso' },
	layers,
	...extra
});
const compile = (source, options) => Compiler.compileKeylayout(source, TABLES, options);

/** Asserts one refusal by its stable code and source path. */
function refuses(run, code, path) {
	assert.throws(run, { name: 'SourceError', code, path, message: `${code}: ${path}` });
}

/** The rows of every compiled keyMap that differ from the system keys: code -> value. */
function rows(text) {
	const maps = Composer.parseModel(text).keyMapSets.get('layout');
	return [...maps.values()].map((map) => {
		const own = {};
		for (const [code, { kind, value }] of map)
			if (SYSTEM[code] !== value) own[code] = kind === 'action' ? { action: value } : value;
		return own;
	});
}

/** The `keys` attribute of every modifier selector, by keyMapSelect. */
const selectors = (text) => Composer.parseModel(text).selects.map((select) => select.keys);

const DEAD_KEYS = [
	{
		id: 'circ',
		terminator: '^',
		rules: [
			{ input: 'e', text: 'ê' },
			{ input: 'a', text: 'z!', next: 'grave' },
			{ input_dead_key: 'circ', text: '^^🦆' },
			{ input_dead_key: 'grave', next: 'grave' }
		]
	},
	{
		id: 'grave',
		state: 'State 2',
		action_id: 'g"',
		terminator: '',
		rules: [{ input: 'o', text: '' }]
	}
];

const LETTERS = { KeyX: { text: 'x' }, KeyC: { text: 'c' }, KeyV: { text: 'v' } };
const shortcutSource = (layers, keys, extra) => document(layers, { keys, ...extra });

const base = layer('base', [], LETTERS);
const X_AS_C = { KeyX: { shortcut_key: 'KeyC' } };

module.exports = {
	Compiler,
	Composer,
	TABLES,
	UNUSED,
	SYSTEM,
	DEAD_KEYS,
	LETTERS,
	X_AS_C,
	base,
	layer,
	document,
	shortcutSource,
	compile,
	refuses,
	rows,
	selectors
};
