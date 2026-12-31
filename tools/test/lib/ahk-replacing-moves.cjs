// tools/test/lib/ahk-replacing-moves.cjs

/**
 * ==============================================================================
 * MODULE: AHK Replacing Moves
 * DESCRIPTION:
 * Finds the calls of FileMove that may replace a file. FileMove deletes the
 * destination, then moves: while another program holds that file open, both
 * contents can be lost, and the typing history once was. FSAtomicMoveReplace is
 * one native call that gives the new content or keeps the old one.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { mask } = require('./ahk-local-same-as-global.cjs');

const MOVE = /(?<![\w.])FileMove\(/gi;
const NEVER = /^(?:|0|false)$/i;

/**
 * Splits the arguments of the call that opens just before an offset.
 * @param {string} code Source with its comments and strings blanked.
 * @param {number} start Offset after the opening bracket.
 * @returns {string[]} The trimmed arguments.
 */
function argumentsAt(code, start) {
	const found = [''];
	let depth = 0;
	for (let i = start; i < code.length; i++) {
		const char = code[i];
		if (')]}'.includes(char) && depth-- === 0) break;
		if ('([{'.includes(char)) depth++;
		if (char === ',' && depth === 0) found.push('');
		else found[found.length - 1] += char;
	}
	return found.map((text) => text.trim());
}

/**
 * Reads every call of FileMove.
 * @param {string} source AutoHotkey v2 source.
 * @returns {{line: number, replaces: boolean}[]} Each call, in order.
 */
function fileMoves(source) {
	const code = mask(source);
	return [...code.matchAll(MOVE)].map((match) => ({
		line: code.slice(0, match.index).split('\n').length,
		replaces: !NEVER.test(argumentsAt(code, match.index + match[0].length)[2] ?? '')
	}));
}

/**
 * Lists the replacing moves of the driver; its tests may prepare files as they like.
 * @param {string} root Folder of the driver.
 * @param {string[]} files Its AutoHotkey files.
 * @returns {string[]} One message per fault.
 */
function replacingMoveErrors(root, files) {
	for (const [line, expected] of [
		['FileMove(A, B)', 'false'],
		['FileMove(F(A, 1), B, false)', 'false'],
		['FileMove(A, B, 0)', 'false'],
		['filemove(F(A), "x, y", 1)', 'true'],
		['FileMove(A,\n\tB, true)', 'true'],
		['FileMove(A, B, Overwrite)', 'true'],
		['FSMove(A, B, 1) ; FileMove(A, B, 1)', '']
	])
		if (
			fileMoves(line)
				.map((move) => move.replaces)
				.join() !== expected
		)
			throw new Error(`the replacing move rule misreads « ${line} »`);
	const moves = files
		.map((file) => ({ file, name: path.relative(root, file).split(path.sep).join('/') }))
		.filter(({ name }) => !name.startsWith('tests/'))
		.flatMap(({ file, name }) =>
			fileMoves(fs.readFileSync(file, 'utf8')).map((move) => ({ name, ...move }))
		);
	if (moves.length === 0) return ['the replacing move rule read no FileMove of the driver'];
	return moves
		.filter((move) => move.replaces)
		.map(
			({ name, line }) =>
				`${name}:${line}: FileMove deletes the file it replaces first, and a reader that holds it ` +
				'open then loses both contents. Use FSAtomicMoveReplace.'
		);
}

module.exports = { replacingMoveErrors };
