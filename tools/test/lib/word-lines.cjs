// tools/test/lib/word-lines.cjs

/**
 * ==============================================================================
 * MODULE: Lines Of The Word Replay
 * DESCRIPTION:
 * Gives every line the word engines answer alike (the recorded cases, the drawn
 * questions, the regressions), whole or in parts that run side by side.
 *
 * FEATURES & RATIONALE:
 * 1. One list for the check of the answers (test-word-context.cjs) and for the
 *    coverage of the phones: what counts as run is what
 *    is compared.
 * 2. A part keeps every line that changes the engine and one question in so many,
 *    so its answers are those of the whole.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { replayLines } = require('./word-cases.cjs');
const { drawnLines } = require('./word-questions.cjs');
const { regressionLines } = require('./word-replay-lua.cjs');

const PACKAGE = repoPaths.abs('dictionary.package');
const CATALOG = path.join(PACKAGE, 'catalog');
const CASES = path.join(PACKAGE, 'tests', 'android', 'unit', 'context.cases.json');
const SOURCES = path.join(CATALOG, 'languages', 'context_sources.json');
/** The operations of ReplayContextCases that change what the next answers rest on. */
const CHANGES = new Set([
	'keyboard',
	'forget-all',
	'coarse',
	'grammar',
	'learn',
	'keep',
	'forget',
	'min-times',
	'reload',
	'rules',
	'vocabulary'
]);

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

/** The languages, as ReplayContextCases takes them. */
function languageNames(sources = readJson(SOURCES).languages) {
	return sources.map(
		({ language, context }) => `${language}=${path.basename(path.dirname(context.path))}`
	);
}

/** @returns {{line: string, where: string, expected?: string}[]} Every line, the recorded ones first. */
function wordLines() {
	const cases = readJson(CASES);
	const readAt = (template) =>
		fs.readFileSync(path.join(repoPaths.REPO_ROOT, repoPaths.expand(template)), 'utf8');
	return [
		...replayLines(cases),
		...drawnLines({
			sources: readJson(SOURCES).languages,
			keyboards: cases.keyboards,
			readHeld: (held) => readAt(held.path),
			readCoarse: (source) => readAt(source.never_suggested)
		}),
		...regressionLines()
	];
}

/**
 * Parts the lines for several programs.
 * @param {{line: string}[]} lines wordLines().
 * @param {number} parts How many.
 * @returns {string[]} The input of each.
 */
function inParts(lines, parts) {
	return Array.from({ length: parts }, (_, part) => {
		let questions = 0;
		const kept = lines.filter(
			({ line }) => CHANGES.has(line.split('\t')[0]) || questions++ % parts === part
		);
		return `${kept.map(({ line }) => line).join('\n')}\n`;
	});
}

module.exports = { CATALOG, inParts, languageNames, wordLines };
