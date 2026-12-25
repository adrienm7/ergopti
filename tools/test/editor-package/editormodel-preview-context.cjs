// tools/test/editor-package/editormodel-preview-context.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Preview Context Key Tests
 * DESCRIPTION:
 * Types the repeat and magic keys of a layout through the preview typist, which
 * hands the web emulation the text typed before the press.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { M, letter, layer, source, magicTable } = require('../lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor preview context key tests');

const DOC = source({
	magic: [magicTable('star', [{ after: 'a', types: 'u' }], 'x')],
	layers: [
		layer('base', [], {
			KeyA: letter('a'),
			KeyB: letter('b'),
			KeyR: { repeat: 1 },
			KeyS: { repeat: 2 },
			KeyM: { magic: 'star' }
		})
	]
});

/** Types keys as the preview does: each press is given the text shown before it. */
function typed(...codes) {
	const typist = M.previewTypist(DOC, 'linux');
	const presses = [];
	const text = () => M.simulate(DOC, presses, 'linux').text;
	codes.forEach((code, index) => {
		presses.push(...typist.down(code, [], 2 * index, text()));
		presses.push(...typist.up(code, 2 * index + 1));
	});
	return text();
}

test('a repeat key and a magic key read the text typed before them (preview-context-keys)', () => {
	assert.equal(typed('KeyA', 'KeyB', 'KeyR'), 'abb');
	assert.equal(typed('KeyA', 'KeyB', 'KeyS'), 'aba', 'the character before the last one');
	assert.equal(typed('KeyA', 'KeyM'), 'au', 'the rule after « a »');
	assert.equal(typed('KeyB', 'KeyM'), 'bx', 'the fallback of the table');
	assert.equal(typed('KeyM', 'KeyR', 'KeyR'), 'xxx', 'what a context key typed is read too');
});

test('a repeat key with nothing typed before it types nothing', () => {
	assert.equal(typed('KeyR', 'KeyS', 'KeyA'), 'a');
});

run();
