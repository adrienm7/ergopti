// _shared/ui/remap_import/core/sexp.js

/**
 * ==============================================================================
 * MODULE: Remap Import — Lisp-like Sources
 * DESCRIPTION:
 * Splits a Kanata or KMonad configuration into nested lists.
 * ==============================================================================
 */

/* global REMAP_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * Splits a Lisp-like source (Kanata, KMonad) into nested lists; comments
	 * (;; and #| |#) are dropped and strings kept whole.
	 * @param {string} text - The source.
	 * @returns {Array} The top-level forms.
	 */
	function parseSexp(text) {
		const tokens = [];
		const pattern = /#\|[\s\S]*?\|#|;;[^\n]*|"(?:\\.|[^"\\])*"|[()]|[^\s()]+/g;
		for (const match of text.matchAll(pattern)) {
			if (match[0].startsWith('#|') || match[0].startsWith(';;')) continue;
			tokens.push(match[0]);
		}
		let index = 0;
		const read = () => {
			const token = tokens[index++];
			if (token === '(') {
				const list = [];
				while (index < tokens.length && tokens[index] !== ')') list.push(read());
				index++;
				return list;
			}
			return token;
		};
		const forms = [];
		while (index < tokens.length) forms.push(read());
		return forms;
	}

	Object.assign(parts, { parseSexp });
})(REMAP_IMPORT_PARTS);
