// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-view.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor View Answers
 * DESCRIPTION:
 * What the editor keeps over its redraws and reads of a document
 * (layout_editor/editor_view.js), asked directly.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { test } = require('node:test');
const { withMutant } = require('../support/mutant-sandbox.cjs');
const { shared } = require('../../lib/paths.cjs');

const FILE = shared('ui', 'layout_editor', 'editor_view.js');
const context = vm.createContext(withMutant({}));
vm.runInContext(fs.readFileSync(FILE, 'utf8'), context, { filename: FILE });
const view = vm.runInContext('LayoutEditorView', context);

test('the level of a layer is the one whose layer it is, none for another', () => {
	const levels = ['bare', 'base', 'shift'];
	const layerOf = (level) => (level === 'bare' ? null : { id: `layer-${level}` });
	assert.equal(view.levelOf('layer-shift', levels, layerOf), 'shift');
	assert.equal(view.levelOf('layer-base', levels, layerOf), 'base');
	assert.equal(view.levelOf('layer-bare', levels, layerOf), undefined);
});

test('a row of one OS types the mapping every OS shares, a row of all only its own', () => {
	const shared = { text: 'a' };
	const doc = { layers: [{ id: 'base', keys: { KeyQ: shared } }] };
	const row = { layer: 'base', code: 'KeyQ' };
	const own = { text: 'b' };
	assert.equal(view.typedMapping(doc, { ...row, scope: 'all' }, null), null);
	assert.equal(view.typedMapping(doc, { ...row, scope: 'macos' }, null), shared);
	assert.equal(view.typedMapping(doc, { ...row, scope: 'macos' }, own), own);
	assert.equal(view.typedMapping(doc, { ...row, code: 'KeyW', scope: 'macos' }, null), null);
	assert.equal(view.typedMapping({}, { ...row, scope: 'macos' }, null), null);
});

test('the source and the level of « Fill » are each kept for the next drawing', () => {
	const editor = view.create();
	const drawn = [];
	const select = (options, value, pick, attributes) => {
		drawn.push({ options, value, pick, id: attributes.id });
		return attributes.id;
	};
	const sources = [['s', 'Source']];
	const levels = [['l', 'Level']];
	assert.deepEqual(Array.from(editor.fillSelects(select, sources, levels)), [
		'le-fill-source',
		'le-fill-level'
	]);
	assert.deepEqual(
		drawn.map(({ options, value, id }) => [id, options, value]),
		[
			['le-fill-source', sources, null],
			['le-fill-level', levels, null]
		]
	);
	drawn[0].pick('s');
	editor.fillSelects(select, sources, levels);
	assert.deepEqual([drawn[2].value, drawn[3].value], ['s', null]);
	drawn[3].pick('l');
	editor.fillSelects(select, sources, levels);
	assert.deepEqual([drawn[4].value, drawn[5].value], ['s', 'l']);
});

test('a change of width is told once, a change of height or of a fraction never', () => {
	const element = {};
	let watched = null;
	let resize = null;
	let told = 0;
	context.ResizeObserver = class {
		constructor(callback) {
			resize = (width) => callback([{ contentRect: { width } }]);
		}
		observe(target) {
			watched = target;
		}
	};
	view.onWidthChange(element, () => void told++);
	assert.equal(watched, element);
	const counts = [800.2, 799.8, 640, 640, 800].map((width) => {
		resize(width);
		return told;
	});
	assert.deepEqual(counts, [1, 1, 2, 2, 3]);
	delete context.ResizeObserver;
	view.onWidthChange(element, () => assert.fail('nothing watches the width'));
});
