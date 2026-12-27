// tools/test/lib/mutation-kbd-source-support.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source <-> kbd Model Test Support
 * DESCRIPTION:
 * Builders shared by the test-mutation-kbd-source-*.cjs checks: small layout
 * source documents and kbd tables models, the converter bound to the
 * repository's physical-key registry, and a runner that names each check.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { kbdDll, physicalKeys } = require('../../lib/layouts/generator.cjs');

const Source = kbdDll('source.cjs');
const Model = kbdDll('model.cjs');
const C = kbdDll('constants.cjs');
const REGISTRY = physicalKeys();

/** A registry holding only the given code -> scan-code name pairs. */
function registry(entries) {
	const keys = {};
	for (const [code, ahk] of Object.entries(entries)) keys[code] = { kind: 'key', ahk };
	return { keys };
}

const fromSource = (doc, keys = REGISTRY) => Source.fromSource(doc, { physicalKeys: keys });
const toSource = (model, options = {}, keys = REGISTRY) =>
	Source.toSource(model, { id: 'sample', physicalKeys: keys, ...options });

/** A layer selecting `required`; a string mapping is a text mapping. */
function layer(id, required, keys = {}, extra = {}) {
	const mapped = {};
	for (const [code, value] of Object.entries(keys))
		mapped[code] = typeof value === 'string' ? { text: value } : value;
	return { id, required, optional: [], keys: mapped, ...extra };
}

/** A source document over its layers; `extra` replaces or adds top-level fields. */
function doc(layers, extra = {}) {
	return {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'sample', name: 'Sample' },
		physical: { base: 'iso' },
		layers,
		exports: { windows: { locale: 'fr-FR', layout_id: '0000040C', dll_name: 'kbdsmpl' } },
		...extra
	};
}

/** The usual two columns, base and Shift. */
const pair = (base = {}, shift = {}) => [layer('base', [], base), layer('shift', ['shift'], shift)];

/** A checked-shape kbd model; `extra` replaces or adds fields. */
function model(extra = {}) {
	return {
		format: Model.FORMAT,
		version: Model.VERSION,
		dll_name: 'kbdsmpl',
		layout_text: 'Sample',
		locale_name: 'fr-FR',
		lcid: '040c',
		version_string: '1.0',
		copyright: '',
		company: '',
		flags: [],
		columns: [0],
		scancodes: [],
		keys: [],
		dead_keys: [],
		key_names: [],
		key_names_ext: [],
		descriptions: [],
		language_names: [],
		...extra
	};
}

const units = (text) => text.charCodeAt(0);
const char = (text) => ({ char: units(text) });

/** Asserts a conversion refusal with its exact code and path. */
function refused(fn, code, path) {
	assert.throws(fn, (error) => {
		assert.equal(error.name, 'SourceMappingError');
		assert.equal(error.code, code);
		assert.equal(error.path, path);
		assert.equal(error.message, `${code}: ${path}`);
		assert(error instanceof Source.SourceMappingError);
		return true;
	});
}

/** A named check counter; `done` prints the summary. */
function suite(title) {
	let count = 0;
	return {
		check(name, fn) {
			try {
				fn();
			} catch (error) {
				error.message = `${name}: ${error.message}`;
				throw error;
			}
			count++;
		},
		done: () => console.log(`[OK] ${title}: ${count} checks`)
	};
}

module.exports = {
	Source,
	Model,
	C,
	REGISTRY,
	registry,
	fromSource,
	toSource,
	layer,
	doc,
	pair,
	model,
	units,
	char,
	refused,
	suite
};
