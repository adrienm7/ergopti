// tools/test/lib/quiet-grep-pipes.cjs

/**
 * ==============================================================================
 * MODULE: Commands Piped Into A Quiet grep Under pipefail
 * DESCRIPTION:
 * Finds `command | grep -q word` in a bash source that sets pipefail. grep -q
 * leaves at the first match; a command with more to write then dies of SIGPIPE,
 * and pipefail turns « found » into « not found », now and then.
 *
 * A text that printf or echo writes is accepted, through tr too: bash writes a
 * short text in one piece, before grep can leave.
 * ==============================================================================
 */

'use strict';

const PIPEFAIL = /^[ \t]*set [^\n#]*\bpipefail\b/m;
const QUIET_GREP = /\|[ \t\n]*(?:LC_ALL=\w+ )?[ef]?grep(?=(?: -[\w-]+)*? (?:-[a-zA-Z]*q|--quiet))/g;
const TEXT_WRITER = /(?:^|[\s;({!])(?:printf|echo)\s[^|]*(?:\|\s*tr\s[^|]*)*$/;
// A shell started for one command has its own options, so no pipefail.
const OTHER_SHELL = /\b(?:ba)?sh -c (?:"[^"]*|'[^']*)$/;
// What a command can start after, on the line that holds the pipe.
const COMMAND_START = /(?:^|&&|\|\||[;({]|\b(?:if|then|do|else|elif|while|until)\b)/g;

/**
 * Blanks the comments and joins the continued lines, keeping every offset.
 * @param {string} source A shell source.
 * @returns {string} The same length of text.
 */
function readable(source) {
	return source
		.replace(/^[ \t]*#.*$/gm, (comment) => ' '.repeat(comment.length))
		.replace(/\\\n/g, '  ')
		.replace(/\|\n/g, '| ');
}

/**
 * The lines of a source where a quiet grep can hide what a command wrote.
 * @param {string} source A shell source, or a workflow that holds some.
 * @returns {number[]} Their line numbers.
 */
function quietGrepPipes(source) {
	if (!PIPEFAIL.test(source)) return [];
	const text = readable(source);
	const found = [];
	for (const pipe of text.matchAll(QUIET_GREP)) {
		if (text[pipe.index - 1] === '|') continue;
		const before = text.slice(text.lastIndexOf('\n', pipe.index) + 1, pipe.index);
		const starts = [...before.matchAll(COMMAND_START)];
		const writer = before.slice(starts.at(-1)?.index ?? 0);
		if (TEXT_WRITER.test(writer) || OTHER_SHELL.test(before)) continue;
		found.push(source.slice(0, pipe.index).split('\n').length);
	}
	return found;
}

module.exports = { quietGrepPipes };
