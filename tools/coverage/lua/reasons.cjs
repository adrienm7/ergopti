// tools/coverage/lua/reasons.cjs

/**
 * ==============================================================================
 * MODULE: Reasons Of The Lines No Test Runs
 * DESCRIPTION:
 * Reads why a block of code is kept though no test runs it. A reason explains a
 * gap and never closes it: the lines stay counted as unrun.
 *
 * FEATURES & RATIONALE:
 * 1. A block is named by the text of its first unrun line, so an edit elsewhere in
 *    the file moves nothing here. It goes on over blank lines, comments and lines
 *    that only close a block, up to the first line a test does run.
 * 2. A reason whose line is gone, or now runs, is refused: the list says what is
 *    true today.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

const { CLOSES_ONLY } = require('./combine.cjs');
const { readByFile } = require('./file-names.cjs');

const REASONS = path.join(__dirname, 'reasons.json');
/**
 * `unreachable`: no input gets there today. `machine`: only the real system does.
 * `copied`: a test runs it from a copy of the file, or under another name, which the
 * hook cannot attribute.
 */
const KINDS = ['unreachable', 'machine', 'copied'];

/** The unrun lines of a file as blocks. @returns {number[][]} */
function blocksOf(found, text) {
	const lines = text.split('\n');
	const silent = (line) => {
		const code = (lines[line - 1] || '').trim();
		return code === '' || code.startsWith('--') || CLOSES_ONLY.test(code);
	};
	const blocks = [];
	// The file itself is the function of line 0; its own lines say as much.
	const unrun = [...found.unrunLines, ...found.unrunFunctions].filter((line) => line > 0);
	for (const line of [...new Set(unrun)].sort((a, b) => a - b)) {
		const last = blocks.at(-1);
		let next = last ? last.at(-1) + 1 : line;
		while (next < line && silent(next)) next += 1;
		if (last && next === line) last.push(line);
		else blocks.push([line]);
	}
	return blocks;
}

/**
 * Splits the unrun blocks by whether a reason names them.
 * @param {Record<string, object>} judged combine().
 * @param {Record<string, {source: string, kind: string, reason: string}[]>} reasons By file.
 * @param {(file: string) => string} read The text of a file.
 * @returns {{open: object[], explained: object[], stale: object[]}} The blocks without and with a
 *   reason, and the reasons that name no unrun block.
 */
function explain(judged, reasons, read) {
	const open = [];
	const explained = [];
	const stale = [];
	for (const file of new Set([...Object.keys(judged), ...Object.keys(reasons)])) {
		const left = [...(reasons[file] || [])];
		for (const { kind, source } of left)
			if (!KINDS.includes(kind)) throw new Error(`${file}: "${source}" has no known kind`);
		const found = judged[file];
		if (found && found.unrunLines.length + found.unrunFunctions.length > 0) {
			const text = read(file);
			const lines = text.split('\n');
			for (const block of blocksOf(found, text)) {
				const at = left.findIndex(({ source }) => source === lines[block[0] - 1].trim());
				if (at < 0) open.push({ file, block });
				else explained.push({ file, block, ...left.splice(at, 1)[0] });
			}
		}
		stale.push(...left.map((reason) => ({ file, ...reason })));
	}
	return { open, explained, stale };
}

/** The reasons kept in the repository, by file. */
function readReasons(file = REASONS) {
	return readByFile(file);
}

module.exports = { blocksOf, explain, readReasons };
