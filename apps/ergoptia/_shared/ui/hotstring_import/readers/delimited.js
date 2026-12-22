// _shared/ui/hotstring_import/readers/delimited.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Delimited Text
 * DESCRIPTION:
 * Parses delimited text (RFC 4180 quoting, any line ending) one character at a
 * time, so a quoted line break stays in its cell.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/** The state of a parse: the rows read, the open row and its open cell. */
	function openTable() {
		return { rows: [], cells: [], cell: '', quoted: false, started: false, line: 1, rowLine: 1 };
	}

	/** Closes the open row, unless it is an empty line. */
	function endRow(state) {
		if (!state.started && state.cell === '') return;
		state.cells.push(state.cell);
		state.rows.push({ cells: state.cells, line: state.rowLine });
	}

	/** Reads one character inside quotes; returns how many characters it took. */
	function readQuoted(state, character, next) {
		if (character === '"' && next === '"') {
			state.cell += '"';
			return 2;
		}
		if (character === '"') state.quoted = false;
		else {
			if (character === '\n') state.line++;
			state.cell += character;
		}
		return 1;
	}

	/** Closes the row at a line break; returns how many characters it took. */
	function readLineBreak(state, character, next) {
		endRow(state);
		Object.assign(state, { cells: [], cell: '', started: false, line: state.line + 1 });
		state.rowLine = state.line;
		return character === '\r' && next === '\n' ? 2 : 1;
	}

	/**
	 * Parses delimited text (RFC 4180 quoting, any line ending).
	 * @param {string} text - The text.
	 * @param {string} delimiter - One character.
	 * @returns {Array<{cells: string[], line: number}>} The rows and their first lines.
	 */
	function parseDelimited(text, delimiter) {
		const state = openTable();
		for (let index = 0; index < text.length; ) {
			const character = text[index];
			const next = text[index + 1];
			if (state.quoted) {
				index += readQuoted(state, character, next);
				continue;
			}
			if (character === '\n' || character === '\r') {
				index += readLineBreak(state, character, next);
				continue;
			}
			state.started = true;
			if (character === '"' && state.cell === '') state.quoted = true;
			else if (character === delimiter) {
				state.cells.push(state.cell);
				state.cell = '';
			} else state.cell += character;
			index++;
		}
		endRow(state);
		return state.rows;
	}

	Object.assign(parts, { parseDelimited });
})(HOTSTRING_IMPORT_PARTS);
