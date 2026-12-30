// tools/test/mutation/tools/build/site-layout-library.test.js

/**
 * ==============================================================================
 * MODULE: Published Layout Library Tests
 * DESCRIPTION:
 * The two scripts the site's build splits the analysis data into, and the
 * typing pages it makes load the light one, on data of the test's own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import paths from '../../../../lib/paths.cjs';
import { loadBuildTool, tableFs } from './lib/load-build-tool.cjs';

const TOOL = 'site/site-layout-library.cjs';
const DATA = paths.shared('ui', 'layout_analysis', '_generated', 'analysis_data.js');
const FOLDER = 'ui/layout_analysis/_generated';
const WHOLE = {
	version: 3,
	layouts: [
		{ id: 'a', name: 'A', origin: 'registry', rows: { KeyQ: ['a'] } },
		{ id: 'b', name: 'B', origin: 'library', source: 'kla', rows: { KeyQ: ['b'] } },
		{ id: 'c', name: 'C', origin: 'reference', rows: {} },
		{ id: 'd', name: 'D', origin: 'library', rows: { KeyQ: ['d'] } }
	]
};
const TAG = '<script src="../layout_analysis/_generated/analysis_data.js"></script>';

/** The tool on a data script. */
const load = (script = `var LAYOUT_ANALYSIS_DATA = ${JSON.stringify(WHOLE)};`) =>
	loadBuildTool(TOOL, { fs: tableFs({ [DATA]: script }) }).exports;

test('the split names the library layouts and keeps the others whole', () => {
	const asked = [];
	const files = load().layoutLibrary((page) => {
		asked.push(page);
		return `<p>${page}</p>${TAG}<b>after</b>`;
	});
	const [a, b, c, d] = WHOLE.layouts;
	const named = {
		version: 3,
		layouts: [
			a,
			{ id: 'b', name: 'B', origin: 'library' },
			c,
			{ id: 'd', name: 'D', origin: 'library' }
		],
		layouts_script: '../layout_analysis/_generated/layout_library.js'
	};
	const light = '<script src="../layout_analysis/_generated/analysis_data_named.js"></script>';
	assert.deepEqual(asked, ['ergotype', 'layout_try']);
	assert.deepEqual(
		[...files],
		[
			[
				`${FOLDER}/analysis_data_named.js`,
				`var LAYOUT_ANALYSIS_DATA = ${JSON.stringify(named)};\n`
			],
			[`${FOLDER}/layout_library.js`, `LAYOUT_ANALYSIS_LIBRARY.fill(${JSON.stringify([b, d])});\n`],
			['ui/ergotype/index.html', `<p>ergotype</p>${light}<b>after</b>`],
			['ui/layout_try/index.html', `<p>layout_try</p>${light}<b>after</b>`]
		]
	);
});

test('the names other build steps read', () => {
	const { layoutLibrary, ...names } = load();
	assert.equal(typeof layoutLibrary, 'function');
	assert.deepEqual(names, {
		FOLDER,
		LAYOUTS: 'layout_library.js',
		NAMED: 'analysis_data_named.js',
		TYPING_PAGES: ['ergotype', 'layout_try']
	});
});

test('a page must load the data exactly once', () => {
	const { layoutLibrary } = load();
	const message = (page) => ({
		message: `site-layout-library: ${page} does not load analysis_data.js once`
	});
	assert.throws(() => layoutLibrary(() => ''), message('ergotype'));
	assert.throws(() => layoutLibrary(() => TAG + TAG), message('ergotype'));
	assert.throws(
		() => layoutLibrary((page) => (page === 'ergotype' ? TAG : 'analysis_data.js')),
		message('layout_try')
	);
});

test('an error of the data script names it', () => {
	const { layoutLibrary } = load('throw new Error(new Error().stack);');
	assert.throws(
		() => layoutLibrary(() => TAG),
		(error) => error.message.includes('at analysis_data.js:1')
	);
});
