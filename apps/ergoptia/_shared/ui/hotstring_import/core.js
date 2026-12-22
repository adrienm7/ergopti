// _shared/ui/hotstring_import/core.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Core
 * DESCRIPTION:
 * The one parser library that moves snippets from another text expander into
 * Ergoptia's personal hotstrings. The personal hotstrings editor loads it on
 * Windows, macOS and Linux (the editor's save path then writes the file, the
 * same on the three drivers), and the `npm run migrate` command line requires
 * it under Node, so there is one copy of every reader, never one per driver.
 *
 * FEATURES & RATIONALE:
 * 1. Registry: each source format registers a reader (adapters/*.js) with a
 *    detector and a parser; the catalogue of the tools themselves (names,
 *    extensions, default export folders) is data in
 *    _shared/hotstrings/data/import_sources.json.
 * 2. One intermediate model: a reader turns each snippet into an item
 *    (trigger, output built with the output builder, flags, category path) or
 *    a skipped record with a closed reason code; a line it cannot read is a
 *    warning and the rest of the file still imports.
 * 3. Output builder: text, Ergoptia variables, keys and the cursor become a
 *    plain output when nothing needs the template language and a `template =
 *    true` output otherwise; every template is compiled with the shared
 *    template engine and refused with its reason when it does not parse.
 * 4. Plan: every item is compared with the user's current hotstrings and with
 *    the items before it: new, duplicate (same trigger and output) or
 *    conflict (same trigger, other output), with the resolutions keep,
 *    replace and rename; folders become categories and reuse an existing
 *    category of the same name.
 * 5. Apply and undo: apply() returns the new model and the exact snapshot to
 *    put back, so the whole import is one undo step.
 * 6. Diagnostics: an unknown file gets a report of its structure only (kind,
 *    key paths, element names, column counts), never one of its values.
 *
 * The library is one object in several classic scripts (core/, readers/, plan/),
 * each registering its functions on HOTSTRING_IMPORT_PARTS; this last one
 * publishes what the page, the readers and the command line call.
 *
 * No DOM, no fetch, no file system: the page and the command line hand the
 * bytes in. Contract: the design page hotstring-import.md.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var HOTSTRING_IMPORT = (function (parts) {
	'use strict';

	return Object.freeze({
		SKIP: parts.SKIP,
		WARN: parts.WARN,
		LOOKALIKE: parts.LOOKALIKE,
		STATUS: parts.STATUS,
		RESOLUTION: parts.RESOLUTION,
		registerFormat: parts.registerFormat,
		registerSyntax: parts.registerSyntax,
		registerAdvisor: parts.registerAdvisor,
		advise: parts.advise,
		ADVICE: parts.ADVICE,
		catalogueEntry: parts.catalogueEntry,
		decodeText: parts.decodeText,
		makeSource: parts.makeSource,
		parseDelimited: parts.parseDelimited,
		guessDelimiter: parts.guessDelimiter,
		stripStrayApostrophe: parts.stripStrayApostrophe,
		parsePlist: parts.parsePlist,
		htmlToText: parts.htmlToText,
		rtfToText: parts.rtfToText,
		translateDate: parts.translateDate,
		output: parts.output,
		detect: parts.detect,
		parse: parts.parse,
		diagnose: parts.diagnose,
		foldName: parts.foldName,
		plan: parts.plan,
		apply: parts.apply,
		revert: parts.revert,
		tomlEscape: parts.tomlEscape,
		renderEntry: parts.renderEntry,
		get formats() {
			return parts.formats.slice();
		}
	});
})(HOTSTRING_IMPORT_PARTS);
