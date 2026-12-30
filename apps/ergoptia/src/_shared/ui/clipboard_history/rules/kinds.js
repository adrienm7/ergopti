// _shared/ui/clipboard_history/rules/kinds.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Kinds And Parts
 * DESCRIPTION:
 * What a copy is, recognized by its form alone, and what a longer one holds and
 * is worth pasting alone: a link, an address, a code, a number, a date, an
 * amount. The patterns and their order are those of clipboard.json.
 * ==============================================================================
 */

/* global ClipboardPatterns */
// A classic script's top-level var is a global of the page.
var ClipboardKinds = {};
(function (rules) {
	'use strict';

	// The order the forms are tried in; a code before the parts of a longer text.
	var WHOLE = ['link', 'mail', 'color', 'code'];

	/** How many characters a text has, an emoji being one. */
	function lengthOf(text) {
		var count = 0;
		for (var index = 0; index < text.length; index += 1) {
			var unit = text.charCodeAt(index);
			if (unit < 0xdc00 || unit > 0xdfff) count += 1;
		}
		return count;
	}

	/**
	 * The recognition of one rules file.
	 * @param {object} data clipboard.json.
	 * @returns {{kindOf: function(string): string, partsOf: function(string): Array<{kind: string, text: string}>, link: object}}
	 */
	function open(data) {
		var kinds = WHOLE.map(function (kind) {
			return { kind: kind, pattern: ClipboardPatterns.compile(data.kinds[kind].pattern) };
		});
		var parts = data.parts.map(function (part) {
			return { kind: part.kind, pattern: ClipboardPatterns.compile(part.pattern) };
		});

		/** What a text is: « text » when it has no form of its own. */
		function kindOf(text) {
			if (lengthOf(text) > data.recognizedUpTo) return 'text';
			var trimmed = text.trim();
			var known = kinds.concat(parts).filter(function (one) {
				return one.pattern.whole(trimmed);
			})[0];
			return known ? known.kind : 'text';
		}

		/** Whether no part has this place yet, nor says the same. */
		function free(found, part) {
			return found.every(function (other) {
				return (part.from >= other.to || other.from >= part.to) && part.text !== other.text;
			});
		}

		/** The parts of a text, a code first as it is what one waits for, then in
		 * their order; none when the text is one itself. */
		function partsOf(text) {
			if (lengthOf(text) > data.partsUpTo) return [];
			var all = text.trim();
			var found = [];
			for (var index = 0; index < parts.length; index += 1) {
				var matches = parts[index].pattern.find(all);
				for (var at = 0; at < matches.length && found.length < data.partsMost; at += 1) {
					if (matches[at].text.length === all.length) return [];
					var part = Object.assign({ kind: parts[index].kind }, matches[at]);
					if (free(found, part)) found.push(part);
				}
			}
			return found
				.sort(function (a, b) {
					var first = a.kind === 'code';
					if (first === (b.kind === 'code')) return a.from - b.from;
					return first ? -1 : 1;
				})
				.map(function (part) {
					return { kind: part.kind, text: part.text };
				});
		}

		return {
			kindOf: kindOf,
			partsOf: partsOf,
			link: parts.filter(function (part) {
				return part.kind === 'link';
			})[0].pattern
		};
	}

	Object.assign(rules, { open: open, lengthOf: lengthOf });
})(ClipboardKinds);
