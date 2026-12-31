// tools/test/lib/workflow_lines.cjs

/**
 * ==============================================================================
 * MODULE: Lines Of A Workflow
 * DESCRIPTION:
 * What ci-pipeline.cjs asks of one line of YAML: its column, whether it is a comment, and
 * where a block really ends. A layout it cannot read is refused in the pipeline's name.
 * ==============================================================================
 */

'use strict';

/** Returns the column of the first non-space character, or -1 for a blank line. */
function indentOf(line) {
	if (line.trim() === '') return -1;
	return line.length - line.trimStart().length;
}

/** True for a full-line YAML comment. */
function isComment(line) {
	return line.trimStart().startsWith('#');
}

/** Throws a loader error that names the pipeline. */
function fail(message) {
	throw new Error(`[ci-pipeline] ${message}`);
}

/**
 * Drops trailing blank lines, and trailing comments indented at most `maxIndent`,
 * which belong to whatever follows.
 * @param {string[]} lines
 * @param {number} [maxIndent] No comment is dropped without it.
 * @returns {string[]}
 */
function trimTrailing(lines, maxIndent) {
	let end = lines.length;
	while (end > 0) {
		const line = lines[end - 1];
		const ind = indentOf(line);
		if (ind === -1 || (isComment(line) && ind <= maxIndent)) {
			end--;
			continue;
		}
		break;
	}
	return lines.slice(0, end);
}

module.exports = { fail, indentOf, isComment, trimTrailing };
