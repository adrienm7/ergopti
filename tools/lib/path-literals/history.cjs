// tools/lib/path-literals/history.cjs

/**
 * ==============================================================================
 * MODULE: Paths Kept As Written
 * DESCRIPTION:
 * The one way a text says that a path is a fact and not a reference: a move
 * must never rewrite it, and the path rule never counts it. A source marks its
 * line, or a block, with `move-folder: history`. A data file has no comments,
 * so it is declared below, by field wherever its other fields are references.
 *
 * FEATURES & RATIONALE:
 * 1. Every declaration says why. One that hides no path any more fails the
 *    codemod's test, so the list cannot outlive its files.
 * 2. Evidence is never edited: its bytes, or the hash beside the path, are
 *    what it proves.
 * ==============================================================================
 */

'use strict';

const { expand } = require('../repo-paths.cjs');
const { globToRegExp } = require('../quality/literal-ratchet.cjs');

const CAPTURED = 'captured from the sources of that day, whose hashes stand beside the paths';
const RECEIPT = 'the command a session ran, at the commit it names';
const FROZEN = 'a byte-exact copy, checked by its hash';
const COMPILED =
	'the origin of a source compiled into the program, whose bytes and size are pinned';
const BUILT = 'the source the committed program was built from, checked by its hash';

/**
 * A data file whose paths are facts.
 * @typedef {object} Declaration
 * @property {string} files Path template, a glob.
 * @property {string} [field] The JSON key that holds the fact; the whole file without it.
 * @property {string} why What makes it a fact.
 */

/** @type {readonly Declaration[]} */
const DECLARED = Object.freeze([
	{
		files: '{analyzer}/catalog/common/layout_library.json',
		field: 'source_path',
		why: 'a path in the commit or the repository the layout was imported from'
	},
	{
		files: '{analyzer}/catalog/common/layout_credits.json',
		field: 'evidence',
		why: 'a path at the commit the sentence names'
	},
	{
		files: '{packages}/services/ai/catalog/common/local_servers.json',
		field: '_source',
		why: "a path of the server's own repository"
	},
	{
		files: '{packages}/features/hotstrings/tests/common/unit/common_autocorrection_entries.json',
		field: 'captured_from',
		why: 'the catalogue of the day the entries were captured'
	},
	{
		files: '{packages}/features/hotstrings/tests/common/unit/distance_reduction_entries.json',
		field: 'reference_path',
		why: 'the catalogue of the commit the reference names'
	},
	{ files: '{ergoptia.shared}/tests/corpus/menus/macos_native_root_order.json', why: CAPTURED },
	{
		files: '{ergoptia.shared}/tests/corpus/menus/shortcut_presentation_frames.json',
		why: CAPTURED
	},
	{ files: '{ergoptia.shared}/tests/corpus/menus/startup_bootstrap_captions.json', why: CAPTURED },
	{
		files: '{ergoptia.shared}/tests/corpus/menus/windows_agent_fixed_captions_original.json',
		why: CAPTURED
	},
	{
		files: '{ergoptia.shared}/tests/corpus/native_presentations/original_captions.json',
		why: CAPTURED
	},
	{
		files: '{ergoptia.macos}/tests/fixtures/hf_window_title_original_presentation.json',
		why: CAPTURED
	},
	{
		files:
			'{ergoptia.macos}/tests/fixtures/layouts/keyboard_slot_selection_original_presentation.json',
		why: CAPTURED
	},
	{ files: '{ergoptia.linux}/tests/hardware/desktop/receipts/*.txt', why: RECEIPT },
	{ files: '{ergoptia.windows}/platform/script_native/ergopti_lua_export.c', why: BUILT },
	{ files: '{tools.build}/core_sdk/inputs/*.source.hpp', why: COMPILED },
	{ files: '{tools.build}/core_sdk/source/src/share/*.hpp', why: COMPILED },
	{ files: '{tools}/diagnostics/fixtures/number-row-*/*.raw', why: FROZEN },
	{ files: '{tools.test}/fixtures/linux-pre-move-ownership/*/*.frozen', why: FROZEN }
]);

const RULES = DECLARED.map(({ files, field }) => ({
	files: globToRegExp(expand(files)),
	line: field ? new RegExp(`^\\s*"${field}"\\s*:`) : null
}));

const MARK = /(?:#|\/\/|--|;)\s*move-folder: history(-begin|-end)?\s*$/;

/** The same line, emptied by spaces, so every offset stays. */
const blank = (line) => ' '.repeat(line.length);

/**
 * Empties the lines whose paths are facts, by mark and by declaration.
 * @param {string} rel Repository-relative path of the file.
 * @param {string} text File text.
 * @returns {string} A text of the same length.
 */
function withoutHistory(rel, text) {
	const rules = RULES.filter(({ files }) => files.test(rel));
	if (rules.some(({ line }) => !line)) return text.replace(/[^\n]+/g, blank);
	if (!rules.length && !text.includes('move-folder: history')) return text;
	let open = false;
	return text
		.split('\n')
		.map((line) => {
			const mark = MARK.exec(line);
			const fact = open || mark || rules.some((rule) => rule.line.test(line));
			if (mark?.[1]) open = mark[1] === '-begin';
			return fact ? blank(line) : line;
		})
		.join('\n');
}

module.exports = { DECLARED, withoutHistory };
