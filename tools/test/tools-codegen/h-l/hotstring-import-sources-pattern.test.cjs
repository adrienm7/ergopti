// tools/test/tools-codegen/h-l/hotstring-import-sources-pattern.test.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Location Patterns
 * DESCRIPTION:
 * A location may hold one * pattern. Two equal ones look like the last segment
 * twice over, and are refused all the same.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { abs } = require('#paths');

const SOURCE = abs('hotstrings.catalog', 'common', 'import_sources.json');

test('the same pattern twice in one location is refused', () => {
	const source = {
		version: 1,
		sources: [
			{
				id: 'other',
				name: 'Other',
				kind: 'hotstrings',
				extensions: ['.json'],
				locations: { linux: [{ base: 'home', segments: ['conf*', 'conf*'] }] }
			}
		]
	};
	assert.throws(
		() =>
			load('hotstrings/codegen-hotstring-import-sources.cjs', {
				files: { [SOURCE]: JSON.stringify(source) }
			}),
		{ message: 'import sources: other has a * outside the end of a last segment' }
	);
});
