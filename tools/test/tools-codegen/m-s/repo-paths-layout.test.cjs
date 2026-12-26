// tools/test/tools-codegen/m-s/repo-paths-layout.test.cjs

/**
 * ==============================================================================
 * MODULE: Repository Paths Codegen, Layout of the Projections
 * DESCRIPTION:
 * The shell projection separates paths from product names by one blank line,
 * and each column of the documentation table is as wide as its longest cell.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const run = load('repository/codegen-repo-paths.cjs', {
	expose: ['renderShell', 'renderDocsTable']
}).internals;

test('one blank line separates the paths from the product names', () => {
	const out = run.renderShell({ app: 'app' }, { app_display: 'Name' });
	assert.match(out, /P_APP=.*\n\nPRODUCT_APP_DISPLAY=/);
});

test('each column of the table is padded to its own longest cell', () => {
	const long = 'much/longer/than/the/column/headings/and/the/definition';
	// One table where the identifier is the longest cell, one where the path is.
	for (const ids of [{ [long]: 'x' }, { 'short.id': long }]) {
		const rows = run
			.renderDocsTable(ids)
			.split('\n')
			.filter((line) => line.startsWith('|'))
			.map((line) => line.split('|').slice(1, -1));
		assert.equal(rows.length, 3);
		for (const column of [0, 1, 2]) {
			const longest = Math.max(rows[0][column].trim().length, rows[2][column].trim().length);
			for (const row of rows) assert.equal(row[column].length, longest + 2);
		}
	}
});
