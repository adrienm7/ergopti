// tools/test/web-layout-editor-mutation/test-mutation-layout-board-drawn.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Drawn Source Tests
 * DESCRIPTION:
 * The source the preview types is the one the board draws: where every system is
 * edited, the shared mapping of a key, else this computer's own, never another
 * system's; where one is chosen, the source edited itself.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

const context = vm.createContext({});
for (const [file, name] of [
	['editor_model.js', 'LayoutEditorModel'],
	['board_keys.js', 'LayoutEditorBoardKeys']
]) {
	const filename = shared('ui', 'layout_editor', file);
	vm.runInContext(`${fs.readFileSync(filename, 'utf8')}\nthis.${name} = ${name};`, context, {
		filename
	});
}
const { typedSources } = context.LayoutEditorBoardKeys;
const plain = (value) => JSON.parse(JSON.stringify(value));

const document_ = () => ({
	layers: [
		{
			id: 'base',
			keys: { KeyA: { text: 'shared' }, KeyB: { text: 'both' } },
			platform_keys: {
				windows: { KeyB: { text: 'win' }, KeyW: { text: 'own' } },
				linux: { KeyL: { text: 'lin' } }
			}
		},
		{ id: 'shift', keys: { KeyA: { text: 'S' } } }
	]
});

test('for every system, a key types the shared mapping, else this computer’s own', () => {
	const doc = document_();
	assert.deepEqual(plain(typedSources('windows')(doc, '')), {
		layers: [
			{
				id: 'base',
				keys: { KeyA: { text: 'shared' }, KeyB: { text: 'both' }, KeyW: { text: 'own' } }
			},
			{ id: 'shift', keys: { KeyA: { text: 'S' } } }
		]
	});
	assert.deepEqual(doc, document_(), 'the source edited is left as it was');
});

test('a system without a key of its own, or unknown, types the shared keys alone', () => {
	for (const own of ['macos', undefined]) {
		const [base] = plain(typedSources(own)(document_(), null)).layers;
		assert.deepEqual(base, { id: 'base', keys: document_().layers[0].keys });
	}
});

test('a system chosen types the source edited itself', () => {
	const doc = document_();
	assert.equal(typedSources('windows')(doc, 'linux'), doc);
});

test('the drawn source stays the same object until the source changes', () => {
	const typed = typedSources('windows');
	const doc = document_();
	const first = typed(doc, null);
	typed(doc, 'windows');
	assert.equal(typed(doc, null), first);
	assert.deepEqual(plain(typed({ layers: [] }, null)), { layers: [] });
});

test('a kept import without a layer types nothing and is no error', () => {
	assert.deepEqual(plain(typedSources('windows')({ id: 'kept' }, null)), { id: 'kept' });
});
