// _shared/ui/hotstring_import/core/translate.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Placeholder Translation
 * DESCRIPTION:
 * Translates the placeholders of a snippet body, and gives the readers
 * everything they may call.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * Translates a snippet body: the text between matches is literal, each
	 * match goes to the handler, which appends to the builder and returns true,
	 * or returns the skip code of what the app cannot reproduce (the first one
	 * found skips the snippet, with that placeholder as the detail).
	 * @param {string} text - The body.
	 * @param {RegExp} pattern - A global pattern of the source's placeholders.
	 * @param {function(RegExpMatchArray, Object): (true|string)} handler - Translates one.
	 * @returns {{builder: Object, skip: ?{code: string, detail: string}}} The output.
	 */
	function translate(text, pattern, handler) {
		if (!pattern.global) throw new Error('hotstring import: translate() needs a global pattern');
		const builder = parts.output();
		let last = 0;
		let skip = null;
		for (const match of String(text).matchAll(pattern)) {
			builder.text(text.slice(last, match.index));
			const handled = handler(match, builder);
			if (handled !== true && !skip)
				skip = { code: handled || parts.SKIP.UNSUPPORTED_VARIABLE, detail: match[0] };
			last = match.index + match[0].length;
		}
		builder.text(text.slice(last));
		return { builder, skip };
	}

	/**
	 * Splits a placeholder's arguments at each separator no backslash precedes.
	 * No lookbehind says it: macOS 11's WebKit refuses the whole file for one.
	 * @param {string} text - The arguments, still escaped.
	 * @param {string} separator - One character.
	 * @returns {string[]}
	 */
	function splitArguments(text, separator) {
		return text.split(separator).reduce((pieces, piece) => {
			const last = pieces.length - 1;
			if (last >= 0 && pieces[last].endsWith('\\')) pieces[last] += separator + piece;
			else pieces.push(piece);
			return pieces;
		}, []);
	}

	/** What a reader may call, the same for every reader. */
	function context() {
		const { SKIP, WARN, LOOKALIKE, output, translateDate, parseDelimited, guessDelimiter } = parts;
		const { stripStrayApostrophe, parsePlist, htmlToText, rtfToText, escapeArgument } = parts;
		return {
			SKIP,
			WARN,
			LOOKALIKE,
			output,
			written: parts.written,
			translateDate,
			parseDelimited,
			guessDelimiter,
			stripStrayApostrophe,
			parsePlist,
			htmlToText,
			rtfToText,
			yaml: parts.deps.yaml,
			escapeArgument,
			translate,
			splitArguments,
			readTable: parts.readTable,
			syntax(id, body) {
				const translator = parts.syntaxes.get(id);
				if (!translator) throw new Error(`hotstring import: unknown syntax ${id}`);
				return translator(body, context());
			}
		};
	}

	Object.assign(parts, { context });
})(HOTSTRING_IMPORT_PARTS);
