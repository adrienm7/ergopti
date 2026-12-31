// tools/test/editor-package/emulation-vectors.cjs

/**
 * ==============================================================================
 * MODULE: Layout Emulation Shared Vector Tests
 * DESCRIPTION:
 * Replays the shared typing vectors, which the Lua and AutoHotkey engines also
 * replay, on the package's emulation engine and its compiled corpus table.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');
const { shared } = require('../../lib/paths.cjs');

loadEditorPackage();
const Emulation = vm.runInThisContext('LayoutSourceEmulation');
const corpus = (name) =>
	JSON.parse(fs.readFileSync(shared('tests', 'corpus', 'layouts', 'source', name), 'utf8'));
const tables = corpus('_generated/emulation.json');
const { cases, platforms } = corpus('emulation_vectors.json');
assert.ok(cases.length > 0 && platforms.length > 0, 'the vectors are present');

/** One recorded step on a session: what it consumed and did. */
function replay(session, step) {
	if ('reset' in step) return { actions: Emulation.reset(session) };
	if ('tick' in step) return { actions: Emulation.tick(session, step.tick) };
	if ('release' in step) return Emulation.release(session, step.release, step.at);
	return Emulation.press(session, step.press, step.held, step.at, step.before);
}

for (const platform of platforms)
	for (const vector of cases) {
		const session = Emulation.newSession(Emulation.compile(tables[platform]));
		vector.steps.forEach((step, index) => {
			const result = JSON.parse(JSON.stringify(replay(session, step)));
			const label = `${platform}: ${vector.name}, step ${index + 1}`;
			assert.deepEqual(result.actions, step.actions || [], label);
			if ('consumed' in step) assert.equal(result.consumed, step.consumed, label);
		});
	}

console.log('editor-package emulation-vectors: OK');
