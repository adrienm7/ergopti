// tools/test/editor-package/editormodel-transfer-platform.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Per-OS Transfer Tests
 * DESCRIPTION:
 * Checks the swap and the copy of two keys under one OS: they act on what each
 * key does there, its override or the shared mapping, and leave the others alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { M, letter, layer, source, edit } = require('../lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor per-OS transfer tests');

const SHARED = { KeyA: letter('a'), KeyB: letter('b') };
const linux = (overrides) =>
	source({
		layers: [layer('base', [], SHARED, overrides ? { platform_keys: { linux: overrides } } : {})]
	});
const transfer = (doc, from, to, keep) =>
	edit('transferMapping', doc, 'base', from, to, 'linux', keep);

test('a shared mapping moves or copies as an override (transfer-platform-shared)', () => {
	assert.deepEqual(
		transfer(linux(null), 'KeyA', 'KeyB', false),
		linux({ KeyA: letter('b'), KeyB: letter('a') })
	);
	assert.deepEqual(transfer(linux(null), 'KeyA', 'KeyB', true), linux({ KeyB: letter('a') }));
	assert.deepEqual(transfer(linux(null), 'KeyA', 'KeyC', true), linux({ KeyC: letter('a') }));
});

test('a shared source replaces the override of the target, never removes it', () => {
	const doc = linux({ KeyC: letter('c') });
	assert.deepEqual(transfer(doc, 'KeyA', 'KeyC', true), linux({ KeyC: letter('a') }));
	assert.deepEqual(
		transfer(doc, 'KeyA', 'KeyC', false),
		linux({ KeyA: letter('c'), KeyC: letter('a') })
	);
	assert.deepEqual(
		transfer(doc, 'KeyC', 'KeyA', false),
		linux({ KeyA: letter('c'), KeyC: letter('a') })
	);
});

test('a key moved onto an empty one types nothing more on that OS', () => {
	const moved = transfer(linux(null), 'KeyA', 'KeyC', false);
	assert.deepEqual(moved, linux({ KeyA: { disabled: true }, KeyC: letter('a') }));
	const type = (platform) =>
		['KeyA', 'KeyB', 'KeyC'].map((code) => M.simulate(moved, [{ code, held: [] }], platform).text);
	assert.deepEqual(type('linux'), ['', 'b', 'a']);
	assert.deepEqual(type('macos'), ['a', 'b', ''], 'the other OSes keep their keys');
	// Without a shared mapping under it, an empty key needs no override.
	assert.deepEqual(
		transfer(linux({ KeyC: letter('c') }), 'KeyC', 'KeyD', false),
		linux({ KeyD: letter('c') })
	);
	assert.deepEqual(transfer(linux({ KeyC: letter('c') }), 'KeyD', 'KeyC', true), linux(null));
});

run();
