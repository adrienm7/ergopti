// tools/maintainer/underscores/underscore-checks.cjs

/**
 * ==============================================================================
 * MODULE: Underscores In The Check Ids
 * DESCRIPTION:
 * Plans the step that gives the id of every check of the JS suite an underscore for
 * each hyphen: its suite.json and what names it. It writes nothing.
 *
 * FEATURES & RATIONALE:
 * 1. A numbered id (`js-0412`) is nothing else, so it is renamed everywhere.
 * 2. Another id is often a word, a file or a script as well (`word-context`): it is
 *    renamed as a whole string of the files the rules list, and told elsewhere.
 * ==============================================================================
 */

'use strict';

const { underscored } = require('./hyphen-rules.cjs');

const NUMBERED = /(?<![\w-])js-(?=\d{4}(?![\w-]))/g;
const STRING = /(["'`])([a-z][a-z0-9-]*)\1/g;
const suiteIds = (text) => JSON.parse(text).checks.map(({ id }) => id);

/** An id that says it is one, in any text. */
const PREFIXED = /(?<![\w-])js-[a-z][a-z0-9]*(?:-[a-z0-9]+)*(?![\w-])/g;

/** An id at the start of the message a test expects: `/ahk-suite FAILED/`. */
const ASSERTED = /(?<=\/)[a-z][a-z0-9]*(?:-[a-z0-9]+)+(?= )/g;

/** A gate where verify-change gives its command, or where it is chosen. */
const GATE = /^\t'([a-z][a-z0-9-]*)': \{|\bgate: '([a-z][a-z0-9-]*)'/gm;

/**
 * The ids that hold a hyphen.
 * @param {Map<string, string>} suites Each suite.json and its text.
 * @param {string} [gates] The source that lists the gates of verify-change.
 * @returns {Set<string>}
 * @throws {Error} When two ids would be the same.
 */
function hyphenIds(suites, gates = '') {
	const named = [...gates.matchAll(GATE)].map(([, key, gate]) => key ?? gate);
	const ids = [...suites.values()].flatMap(suiteIds).concat(named);
	const taken = new Set(ids);
	const found = ids.filter((id) => id.includes('-'));
	for (const id of found)
		if (taken.has(underscored(id)))
			throw new Error(`Both ${id} and ${underscored(id)} are checks.`);
	return new Set(found);
}

/** A suite.json with the new ids: only the `id` of a check, whatever else has the same word. */
function renameSuite(text, ids) {
	return text.replace(/("id": ")([^"]+)(")/g, (match, open, id, close) =>
		ids.has(id) ? open + underscored(id) + close : match
	);
}

/**
 * A text with the new ids.
 * @param {string} text
 * @param {Set<string>} ids What hyphenIds() answers.
 * @param {boolean} isHolder Whether a string of this file that spells an id is one.
 * @param {(kind: string, name: string, offset: number) => void} [tell] Told the others.
 * @returns {string}
 */
function renameIds(text, ids, isHolder, tell = () => {}) {
	return text
		.replace(STRING, (match, quote, id, offset) => {
			if (!ids.has(id) || id.startsWith('js-')) return match;
			if (isHolder) return quote + underscored(id) + quote;
			tell('check', id, offset);
			return match;
		})
		.replace(ASSERTED, (id) => (isHolder && ids.has(id) ? underscored(id) : id))
		.replace(NUMBERED, 'js_')
		.replace(PREFIXED, (id) => (ids.has(id) ? underscored(id) : id));
}

module.exports = { hyphenIds, renameIds, renameSuite };
