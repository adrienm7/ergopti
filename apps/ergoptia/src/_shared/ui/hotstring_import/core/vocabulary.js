// _shared/ui/hotstring_import/core/vocabulary.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Closed Vocabularies
 * DESCRIPTION:
 * The codes the import library, its page and the command line share: why a
 * snippet is not imported, what could not be read, which translation needs a
 * check, what the advice says, and the states and resolutions of a planned
 * row. It declares the object the modules of the library register on; core.js
 * publishes what the page and the command line call.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var HOTSTRING_IMPORT_PARTS = (function () {
	'use strict';

	// Why an item is not imported. The page and the command line name each
	// code through the import.skip.* locale keys.
	const SKIP = Object.freeze({
		SCRIPT: 'script',
		FORM: 'form',
		IMAGE: 'image',
		REGEX: 'regex',
		NESTED_SNIPPET: 'nested_snippet',
		NO_TRIGGER: 'no_trigger',
		EMPTY_OUTPUT: 'empty_output',
		TEMPLATE_REFUSED: 'template_refused',
		UNSUPPORTED_VARIABLE: 'unsupported_variable',
		UNSUPPORTED_KIND: 'unsupported_kind',
		ACTION: 'action'
	});

	// What a reader could not read, while the rest of the file imports.
	const WARN = Object.freeze({
		UNREADABLE_LINE: 'unreadable_line',
		UNREADABLE_ENTRY: 'unreadable_entry',
		STRAY_APOSTROPHE: 'stray_apostrophe',
		RICH_TEXT_FLATTENED: 'rich_text_flattened',
		ENCODING_REPLACED: 'encoding_replaced'
	});

	// A source token translated to an in-app one that does not behave exactly
	// the same: the preview flags it so the user checks it.
	const LOOKALIKE = Object.freeze({
		DATE_TOKEN_APPROXIMATED: 'date_token_approximated',
		DATE_TOKEN_DROPPED: 'date_token_dropped',
		CLIPBOARD_HISTORY: 'clipboard_history',
		CASE_PROPAGATION: 'case_propagation',
		KEY_APPROXIMATED: 'key_approximated',
		OPTION_IGNORED: 'option_ignored'
	});

	// What the advice says (advice.js); each has an import.advice.* locale key.
	const ADVICE = Object.freeze({
		SAME_TEXT: 'same_text',
		NEAR_DUPLICATE: 'near_duplicate',
		COMMON_WORD: 'common_word',
		PREFIX_OF_WORD: 'prefix_of_word',
		SHORT_INSTANT: 'short_instant',
		SAME_TRIGGER: 'same_trigger'
	});

	const STATUS = Object.freeze({ NEW: 'new', DUPLICATE: 'duplicate', CONFLICT: 'conflict' });

	// A new row is imported on, imported turned off (`enabled = false`, kept in
	// the file and never fired) or left out; a taken trigger keeps the user's,
	// takes its place or comes under another trigger.
	const RESOLUTION = Object.freeze({
		ADD: 'add',
		OFF: 'off',
		LEAVE: 'leave',
		KEEP: 'keep',
		REPLACE: 'replace',
		RENAME: 'rename'
	});

	const DEFAULT_RESOLUTION = Object.freeze({
		[STATUS.NEW]: RESOLUTION.ADD,
		[STATUS.DUPLICATE]: RESOLUTION.KEEP,
		[STATUS.CONFLICT]: RESOLUTION.KEEP
	});

	const FLAGS = ['is_word', 'auto_expand', 'is_case_sensitive', 'final_result'];

	return { SKIP, WARN, LOOKALIKE, ADVICE, STATUS, RESOLUTION, DEFAULT_RESOLUTION, FLAGS };
})();
