// _shared/ui/hotstring_import/readers/plist_scanner.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Property List Scanner
 * DESCRIPTION:
 * Walks the tags and the texts of an XML property list, past its declarations
 * and comments.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * Opens a property list.
	 * @param {string} text - The XML.
	 * @returns {{fail: function(string), tag: function(): Object, textUntil: function(string): string}}
	 *   Reads the next tag, or the text up to a closing tag, and fails with the position.
	 */
	function plistScanner(text) {
		let index = 0;
		const fail = (why) => {
			throw new Error(`plist: ${why} at character ${index}`);
		};
		const skip = () => {
			for (;;) {
				const rest = text.slice(index);
				const space = /^\s+/.exec(rest);
				if (space) {
					index += space[0].length;
					continue;
				}
				if (rest.startsWith('<?') || rest.startsWith('<!')) {
					const end = rest.startsWith('<!--')
						? text.indexOf('-->', index) + 3
						: text.indexOf('>', index) + 1;
					if (end <= index) fail('unterminated declaration');
					index = end;
					continue;
				}
				return;
			}
		};
		const tag = () => {
			skip();
			const match = /^<(\/?)([A-Za-z]+)[^>]*?(\/?)>/.exec(text.slice(index));
			if (!match) fail('tag expected');
			index += match[0].length;
			return { name: match[2], closing: match[1] === '/', empty: match[3] === '/' };
		};
		const textUntil = (name) => {
			const end = text.indexOf(`</${name}>`, index);
			if (end < 0) fail(`</${name}> expected`);
			const raw = text.slice(index, end);
			index = end + name.length + 3;
			// The split keeps each CDATA body at an odd index: it is literal text.
			return raw
				.split(/<!\[CDATA\[([\s\S]*?)\]\]>/)
				.map((piece, at) => (at % 2 ? piece : parts.decodeEntities(piece)))
				.join('');
		};
		return { fail, tag, textUntil };
	}

	Object.assign(parts, { plistScanner });
})(HOTSTRING_IMPORT_PARTS);
