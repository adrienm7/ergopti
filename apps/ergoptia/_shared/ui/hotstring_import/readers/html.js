// _shared/ui/hotstring_import/readers/html.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — HTML to Text
 * DESCRIPTION:
 * Flattens the rich text of a snippet to the plain text a hotstring can type.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * Flattens rich text (HTML) to the plain text a hotstring can type: block
	 * ends become line breaks and a link keeps its address beside its words.
	 * @param {string} html - The HTML.
	 * @returns {string} The text.
	 */
	function htmlToText(html) {
		return parts
			.decodeEntities(
				html
					.replace(/<(script|style|head)[\s\S]*?<\/\1>/gi, '')
					.replace(
						/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi,
						(_, href, words) => {
							const label = words.replace(/<[^>]+>/g, '').trim();
							return label && label !== href ? `${label} (${href})` : href;
						}
					)
					.replace(/<br\s*\/?>/gi, '\n')
					.replace(/<\/(p|div|li|h[1-6]|tr)>/gi, '\n')
					.replace(/<li\b[^>]*>/gi, '• ')
					.replace(/<[^>]+>/g, ''),
				{ nbsp: '\u00a0' }
			)
			.replace(/\n{3,}/g, '\n\n')
			.replace(/^\n+|\n+$/g, '');
	}

	Object.assign(parts, { htmlToText });
})(HOTSTRING_IMPORT_PARTS);
