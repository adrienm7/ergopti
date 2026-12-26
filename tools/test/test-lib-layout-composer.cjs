// tools/test/test-lib-layout-composer.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Loader Test
 * DESCRIPTION:
 * Loads the composer as a page does and compares its sources with the registry: one
 * per layout and one per reference, each read from its own file.
 *
 * ROOT CAUSE ENCODED:
 * The corpus and its gate load the model here together, so a source read from
 * another layout's file agreed with itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { loadComposer, REGISTRY_DIR } = require('../lib/layouts/layout-composer.cjs');

const loaded = loadComposer();
const { Composer, REFERENCE, TABLE, SOURCES, INDEX, registryText } = loaded;
const same = (a, b, what) => assert.equal(JSON.stringify(a), JSON.stringify(b), what);
const references = Object.keys(REFERENCE);
const layouts = INDEX.layouts.map(({ id }) => id);
assert.ok(layouts.length > 1 && references.length > 1);
same(INDEX, JSON.parse(fs.readFileSync(path.join(REGISTRY_DIR, 'index.json'), 'utf8')));
assert.deepEqual(Object.keys(SOURCES).sort(), [...new Set([...layouts, ...references])].sort());
for (const { id, file, keycode_convention: convention } of [
	INDEX.layouts[0],
	INDEX.layouts.at(-1)
]) {
	const text = fs.readFileSync(path.join(REGISTRY_DIR, file), 'utf8');
	assert.equal(registryText(id), text);
	if (!references.includes(id))
		same(SOURCES[id], Composer.parseSource(id, text, convention, TABLE), id);
}
for (const id of references) same(SOURCES[id], Composer.referenceSource(id, REFERENCE[id]), id);
const conventions = new Set(INDEX.layouts.map((layout) => layout.keycode_convention));
assert.ok(conventions.size > 0 && !conventions.has(undefined));
console.log('[OK] layout composer: every layout and reference is a source of its own.');
