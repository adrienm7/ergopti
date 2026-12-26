// tools/test/tools-codegen/h-l/generator-progress-lines.test.cjs

/**
 * ==============================================================================
 * MODULE: Generator Progress Lines
 * DESCRIPTION:
 * What a run prints is how `npm run gen` shows which generator is working and
 * that it finished.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const STARTS = {
	'layouts/codegen-key-legend-js.cjs': 'codegen:key-legend:js — wrapping the key legend formatter…',
	'layouts/codegen-layout-editor-klc-js.cjs':
		'codegen:layout-editor-klc:js — wrapping the KLC generator for the layout editor…',
	'layouts/codegen-layout-composer-data-js.cjs':
		'codegen:layout-composer-data:js — generating the layout composer data…',
	'layouts/codegen-layout-editor-tables-js.cjs':
		'codegen:layout-editor-tables:js — generating the layout editor key tables…'
};

for (const [script, start] of Object.entries(STARTS)) {
	test(`${script} announces itself, then the file it wrote`, () => {
		const run = load(script, { main: true });
		const [output] = [...run.writes.keys()];
		assert.equal(run.logs.length, 2);
		assert.equal(run.logs[0], start);
		assert.ok(run.logs[1].endsWith(`wrote ${output}`), run.logs[1]);
	});
}

test('codegen-prompt-builder-ahk.cjs announces its start and its end', () => {
	const run = load('ai/codegen-prompt-builder-ahk.cjs', { main: true });
	assert.equal(run.logs.length, 3);
	assert.equal(run.logs[0], 'codegen:prompt-builder:ahk — generating PromptBuilder AHK adapter…');
	assert.equal(run.logs[2], 'codegen:prompt-builder:ahk — done.');
});
