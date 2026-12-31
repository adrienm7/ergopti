// tools/test/lib/ci-yaml-lines.cjs

/**
 * ==============================================================================
 * MODULE: CI Workflow Lines
 * DESCRIPTION:
 * What the CI pipeline loader and its helpers share to read a workflow by its
 * columns: the depth of a line, its comments, and the one way they refuse.
 * ==============================================================================
 */

'use strict';

/** Throws a loader error that names the pipeline. */
function fail(message) {
	throw new Error(`[ci-pipeline] ${message}`);
}

/** Returns the column of the first non-space character, or -1 for a blank line. */
function indentOf(line) {
	if (line.trim() === '') return -1;
	return line.length - line.trimStart().length;
}

/** True for a full-line YAML comment. */
function isComment(line) {
	return line.trimStart().startsWith('#');
}

/**
 * Drops trailing blank lines, and trailing comments indented at most `maxIndent`,
 * which belong to whatever follows.
 * @param {string[]} lines
 * @param {number} maxIndent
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
