// tools/test/mutation/tools/build/site-registry-index.test.js

/**
 * ==============================================================================
 * MODULE: Published Registry Index Tests
 * DESCRIPTION:
 * The index of the layout registry as the site publishes it, with the text of
 * each layout, on a registry of the test's own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { loadBuildTool, tableFs } from './lib/load-build-tool.cjs';

const at = (file) => repoPaths.abs('layouts.registry', file);
const load = (table = {}) =>
	loadBuildTool('site/site-registry-index.cjs', { fs: tableFs(table) }).exports;

test('each layout gains the text of its file and keeps the rest', () => {
	const index = { version: 2, layouts: [{ id: 'a', file: 'a.keylayout', name: 'A' }] };
	const { source, text } = load({
		[at('index.json')]: JSON.stringify(index),
		[at('a.keylayout')]: '<keyboard/>'
	}).registryIndex();
	assert.equal(source, repoPaths.rel('layouts.registry', 'index.json'));
	assert.equal(
		text,
		`${JSON.stringify({ version: 2, layouts: [{ ...index.layouts[0], text: '<keyboard/>' }] })}\n`
	);
});

test('a registry without a layout is refused', () => {
	for (const index of [{}, { layouts: [] }, { layouts: 'ab' }])
		assert.throws(() => load().withTexts(index, String), {
			message: 'site-registry-index: the registry lists no layout'
		});
});
