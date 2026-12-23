// packages/layout/keyviz/tests/common/unit/drawing.test.js

/**
 * The drawing entry: it draws as the whole package does, and loads none of the
 * parts a page that only shows a board never uses.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import * as whole from '../../../src/web/index.js';
import * as drawing from '../../../src/common/drawing.js';

const ENTRY = new URL('../../../src/common/drawing.js', import.meta.url);
const HEAVY = /geometries\/|keylayout\.js|panels\.js|action_legend\.js|\/web\//;

/** Every module an entry loads, itself included. */
function loaded(entry, seen = new Set()) {
	if (seen.has(entry.href)) return seen;
	seen.add(entry.href);
	for (const [, path] of fs.readFileSync(entry, 'utf8').matchAll(/\bfrom '(\.[^']+)'/g))
		loaded(new URL(path, entry), seen);
	return seen;
}

test('the drawing entry loads no geometry, no layout reader and no mounted board', () => {
	const files = [...loaded(ENTRY)];
	assert.ok(files.length > 5, 'the imports are followed');
	assert.deepEqual(
		files.filter((file) => HEAVY.test(file)),
		[]
	);
	assert.ok(
		[...loaded(new URL('../../../src/web/index.js', import.meta.url))].some((f) => HEAVY.test(f))
	);
});

test('the drawing entry is part of the whole package, and draws the same', () => {
	for (const name of Object.keys(drawing)) assert.equal(drawing[name], whole[name], name);
	const model = { name: 'x', keys: {}, deadKeys: {}, combinations: {} };
	const geometry = JSON.parse(JSON.stringify(whole.getGeometry('iso')));
	const options = { keys: { KeyQ: { caption: 'Q' } }, single: 'base' };
	const draw = (api) => api.renderSvg(api.buildViewModel(model, geometry, options), { id: 'b' });
	assert.equal(draw(drawing), draw(whole));
	assert.match(draw(drawing), /data-key-id="KeyQ"/);
});
