// tools/test/lib/editor-mutation-editormodel.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Model Test Harness
 * DESCRIPTION:
 * The package globals of the editor model tests, the documents they edit and the
 * checks every edit goes through.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('./layout-editor-package.cjs');

const { IO, M } = loadEditorPackage();

const clone = (value) => JSON.parse(JSON.stringify(value));
const letter = (value) => ({ text: value });

const layer = (id, required, keys = {}, more = {}) => ({
	id,
	required,
	optional: [],
	keys,
	...more
});

/** A source document with these records; its layers are the base one unless given. */
const source = (records = {}) => ({
	format: 'ergopti-layout',
	version: 1,
	layout: { id: 'mine', name: 'Mine' },
	physical: { base: 'iso' },
	layers: [layer('base', [])],
	...records
});

/** A document no layer was declared in yet. */
function layerless() {
	const doc = source();
	delete doc.layers;
	return doc;
}

/** Performs one edit and proves that neither the document nor an argument moved. */
function edit(name, doc, ...given) {
	const args = structuredClone(given);
	const before = structuredClone([doc, args]);
	const next = M[name](doc, ...args);
	assert.deepEqual([doc, args], before, `${name} changed what it was given`);
	assert.notEqual(next, doc, `${name} returns a new document`);
	const result = clone(next);
	// The caller changing its own arrays later must not reach into the document.
	for (const arg of args) scribble(arg);
	assert.deepEqual(next, result, `${name} kept a reference to what it was given`);
	return next;
}

/** Changes every array and object inside a value. */
function scribble(value) {
	if (value === null || typeof value !== 'object') return;
	for (const inner of Object.values(value)) scribble(inner);
	if (Array.isArray(value)) value.push('scribbled');
	else value.scribbled = true;
}

/** The edit is refused with this stable code and path. */
function refused(run, code, path) {
	assert.throws(run, (error) => {
		assert.ok(error instanceof M.EditError, `${error.name}: ${error.message}`);
		assert.deepEqual(
			{ name: error.name, code: error.code, path: error.path, message: error.message },
			{ name: 'EditError', code, path, message: `${code}: ${path}` }
		);
		return true;
	});
}

const magicTable = (id, rules = [], fallback = '') => ({ id, fallback, rules });

const TYPED = source({
	dead_keys: [
		{
			id: 'circ',
			terminator: '^',
			rules: [
				{ input: 'a', text: 'â' },
				{ input: 't', next: 'tilde' },
				{ input: 'u', text: '1', next: 'tilde' }
			]
		},
		{ id: 'tilde', terminator: '~', rules: [{ input: 'a', text: 'ã' }] }
	],
	layers: [
		layer(
			'base',
			[],
			{
				KeyA: letter('a'),
				KeyT: letter('t'),
				KeyU: letter('u'),
				KeyX: letter('x'),
				KeyD: { dead_key: 'circ' },
				KeyG: { dead_key: 'tilde' },
				KeyZ: { disabled: true }
			},
			{ platform_keys: { linux: { KeyX: letter('ks') } } }
		),
		layer('up', ['shift'], { KeyA: letter('A') })
	]
});

module.exports = {
	IO,
	M,
	clone,
	letter,
	layer,
	source,
	layerless,
	edit,
	refused,
	magicTable,
	TYPED
};
