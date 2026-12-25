// packages/analysis/analyzer/tests/common/unit/keyboards/board_rows.test.cjs

/**
 * ==============================================================================
 * MODULE: Rows Of The Boards
 * DESCRIPTION:
 * A key's row is its rank in its column, the home row being 3. On every board
 * the ten keys of a row of letters, and those of the numbers above them, are
 * therefore on one row, wherever a contoured or staggered column puts them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: board_rows');
const { engine, data } = loadAnalysis();

const codes = (letters) => Array.from(letters, (letter) => `Key${letter}`);
const ROWS = [
	Array.from('1234567890', (digit) => `Digit${digit}`),
	codes('QWERTYUIOP'),
	[...codes('ASDFGHJKL'), 'Semicolon'],
	[...codes('ZXCVBNM'), 'Comma', 'Period', 'Slash']
];

for (const id of Object.keys(data.model.keyboards))
	check(`${id}: each row of keys is one row, the numbers first`, () => {
		const board = engine.keyboard(id);
		ROWS.forEach((row, i) => {
			const present = row.filter((code) => board.index.has(code));
			// A 36-key board has no number row.
			if (i > 0) assert.equal(present.length, row.length);
			for (const code of present) {
				const k = board.index.get(code);
				assert.equal(board.row[k], i + 1, code);
				// Above the home row is negative, whatever the key's finger rests on.
				assert.equal(board.relRow[k], i - 2, code);
			}
		});
	});
