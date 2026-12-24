// tools/test/test-editor-mutation-editormodel-differences.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Model Difference Tests
 * DESCRIPTION:
 * Edits small documents through the package's own editor_model.js and checks
 * the differences between two versions and the edit history.
 *
 * FEATURES & RATIONALE:
 * 1. Whole documents are compared: a leftover empty table or a lost neighbour
 *    is a wrong result, not only a wrong cell.
 * 2. Every edit goes through `edit`, which also proves that the document given
 *    and the caller's own arrays are left as they were (undo keeps them).
 * 3. The package source, not a mount: {tools.test}/lib/layout-editor-package.cjs
 *    says why a mutation run needs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	M,
	clone,
	letter,
	layer,
	source,
	layerless,
	TYPED
} = require('./lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor model difference tests');

// ==============================
// ==============================
// ======= 1/ Differences =======
// ==============================
// ==============================

test('two versions differ by layer, scope and key', () => {
	const before = source({
		layers: [
			layer(
				'base',
				[],
				{ KeyC: letter('c'), KeyB: letter('b'), KeyA: letter('a') },
				{
					platform_keys: { linux: { KeyA: letter('l') }, macos: { KeyA: letter('m') } }
				}
			),
			layer('gone', ['alt'], { KeyG: letter('g') })
		]
	});
	const after = source({
		layers: [
			layer('new', ['shift'], { KeyN: letter('n') }),
			layer(
				'base',
				[],
				{ KeyD: letter('d'), KeyC: letter('C'), KeyB: letter('b') },
				{
					platform_keys: { linux: { KeyA: letter('L') }, windows: { KeyA: letter('w') } }
				}
			)
		]
	});
	const found = M.differences(before, after);
	const row = (id, scope, code, was, is) => ({
		layer: id,
		code,
		scope,
		before: was && letter(was),
		after: is && letter(is)
	});
	const shared = found.filter((entry) => entry.scope === 'all');
	assert.deepEqual(shared, [
		row('base', 'all', 'KeyA', 'a', null),
		row('base', 'all', 'KeyC', 'c', 'C'),
		row('base', 'all', 'KeyD', null, 'd'),
		row('gone', 'all', 'KeyG', 'g', null),
		row('new', 'all', 'KeyN', null, 'n')
	]);
	const overrides = new Map(
		found.filter((entry) => entry.scope !== 'all').map((entry) => [entry.scope, entry])
	);
	assert.deepEqual(
		overrides,
		new Map([
			['linux', row('base', 'linux', 'KeyA', 'l', 'L')],
			['macos', row('base', 'macos', 'KeyA', 'm', null)],
			['windows', row('base', 'windows', 'KeyA', null, 'w')]
		])
	);
	assert.equal(found.length, 8);
});

test('the same version has no difference, and a document without layers none of its own', () => {
	assert.deepEqual(M.differences(TYPED, clone(TYPED)), []);
	assert.deepEqual(M.differences(layerless(), layerless()), []);
	const one = source({ layers: [layer('base', [], { KeyA: letter('a') })] });
	const row = { layer: 'base', code: 'KeyA', scope: 'all' };
	assert.deepEqual(M.differences(layerless(), one), [{ ...row, before: null, after: letter('a') }]);
	assert.deepEqual(M.differences(one, layerless()), [{ ...row, before: letter('a'), after: null }]);
	const keyless = { layers: [{ id: 'base' }] };
	assert.deepEqual(M.differences(keyless, one), [{ ...row, before: null, after: letter('a') }]);
});

test('the history starts on the document and takes a named edit back', () => {
	const doc = source();
	const history = M.createHistory(doc);
	assert.equal(history.current(), doc);
	const next = M.setRemap(doc, 'Home', 'End');
	history.push(next, { key: 'edit_history.remap' });
	assert.equal(history.current(), next);
	assert.equal(history.undo(), doc);
});

run();
