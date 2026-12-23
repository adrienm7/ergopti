// _shared/ui/hotstring_import/readers/entities.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Character References
 * DESCRIPTION:
 * The character references of XML and HTML text, shared by the property lists
 * and the rich snippets.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const NAMED = { lt: '<', gt: '>', amp: '&', quot: '"', apos: "'" };

	/**
	 * Replaces the character references of a text (&amp;lt;, &amp;#233;, &amp;#xe9;).
	 * @param {string} value - The text.
	 * @param {Object} [more] - Names to know beside the five of XML.
	 * @returns {string} The text; an unknown name stays as it is.
	 */
	function decodeEntities(value, more) {
		const named = Object.assign({}, NAMED, more);
		return value.replace(/&(#x[0-9a-f]+|#[0-9]+|[a-z]+);/gi, (whole, entity) => {
			const lower = entity.toLowerCase();
			if (lower[0] === '#')
				return String.fromCodePoint(
					lower[1] === 'x' ? parseInt(lower.slice(2), 16) : parseInt(lower.slice(1), 10)
				);
			return named[lower] === undefined ? whole : named[lower];
		});
	}

	Object.assign(parts, { decodeEntities });
})(HOTSTRING_IMPORT_PARTS);
