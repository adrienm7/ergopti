// tools/test/tools-codegen/helpers/touch-boards.cjs

/**
 * ==============================================================================
 * MODULE: Boards Of The Phone Keyboards
 * DESCRIPTION:
 * The committed boards, and the generator with its two searches answered from
 * them: the searches take a minute, all the rest is worked out again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');

const TOOLS = repoPaths.abs('tools.codegen', 'touch-keyboard');
const CATALOG = repoPaths.abs('packages', 'features/touch-keyboard/catalog/common');

const tool = (name) => require(path.join(TOOLS, name));
const committed = (...parts) => JSON.parse(fs.readFileSync(path.join(CATALOG, ...parts), 'utf8'));
const board = (id) => committed('boards', `${id}.json`);

/**
 * build-boards.cjs with its two searches answered by the caller, and what is written too when it
 * likes. It takes them when it loads, so forwarders stand there for that moment.
 * @returns {object} Its exports, and `answers`: `arrange(problem)` and `alphabetical(count, languages)`,
 *   and `trigrams(languages, known)`, the real counts at first.
 */
function generator() {
	const search = tool('arrange.cjs');
	const { arrange } = search;
	const language = tool('language-counts.cjs');
	const { trigrams } = language;
	const answers = { trigrams };
	language.trigrams = (...asked) => answers.trigrams(...asked);
	const { execFile } = childProcess;
	search.arrange = (problem) => answers.arrange(problem);
	// A generator that took itself for the command would start itself again, without end.
	childProcess.execFile = () => assert.fail('a test starts no search');
	const loaded = tool('build-boards.cjs');
	search.arrange = arrange;
	language.trigrams = trigrams;
	childProcess.execFile = execFile;
	tool('nine-keys.cjs').alphabetical = (...asked) => answers.alphabetical(...asked);
	return { ...loaded, answers };
}

/** The places of a committed board's letters among the slots the generator found. */
function placesIn(id, slots) {
	const { DIRECTIONS } = tool('thumb-model.cjs');
	const written = board(id).keys.flatMap(({ does, tap, slides }, key) =>
		does
			? []
			: [[key, null, tap], ...Object.entries(slides).map(([side, text]) => [key, side, text])]
	);
	return new Map(
		written.map(([index, side, text]) => [
			text,
			slots.find(
				({ key, direction }) => key === index && direction === (side && DIRECTIONS.indexOf(side))
			)
		])
	);
}

module.exports = { CATALOG, TOOLS, board, committed, generator, placesIn, tool };
