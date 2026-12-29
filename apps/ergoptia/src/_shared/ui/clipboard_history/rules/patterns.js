// _shared/ui/clipboard_history/rules/patterns.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Patterns
 * DESCRIPTION:
 * Runs the patterns of clipboard.json, written for Java, in the page. The oldest
 * WebKit the application supports cannot parse a look-behind, so the two forms
 * the rules use are written another way: at the start of a pattern, a group that
 * takes the character before; after a lazy run, the same run whose last
 * character is checked. Any other look-behind is refused, never dropped.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
var ClipboardPatterns = {};
(function (rules) {
	'use strict';

	// What Java's \s takes; JavaScript's has the no-break spaces too.
	var SPACES = ' \\t\\n\\x0B\\f\\r';
	var LEAD = /^\(\?<!(\[(?:\\.|[^\]\\])+\])\)/;
	var AFTER_RUN = /(\[(?:\\.|[^\]\\])+\])\{0,(\d+)\}\?\(\?<!(\[(?:\\.|[^\]\\])+\])\)/g;

	/** The class of what is not in a class. */
	function outside(list) {
		return '[^' + list.slice(1);
	}

	/** Gives \s its Java meaning, in a class or alone. */
	function javaSpaces(source) {
		var inClass = false;
		return source.replace(/\\.|\[|\]/g, function (token) {
			if (token === '[') inClass = true;
			else if (token === ']') inClass = false;
			else if (token === '\\s') return inClass ? SPACES : '[' + SPACES + ']';
			return token;
		});
	}

	/**
	 * Compiles one pattern.
	 * @param {string} pattern A pattern of clipboard.json.
	 * @returns {{whole: function(string): boolean, find: function(string): Array<{text: string, from: number, to: number}>}}
	 */
	function compile(pattern) {
		var flags = '';
		var source = pattern;
		if (source.indexOf('(?i)') === 0) {
			flags = 'i';
			source = source.slice(4);
		}
		source = javaSpaces(source).replace(AFTER_RUN, function (_, run, most, refused) {
			return '(?:|' + run + '{0,' + (Number(most) - 1) + '}?(?!' + refused + ')' + run + ')';
		});
		var lead = LEAD.exec(source);
		if (lead) source = source.slice(lead[0].length);
		if (source.indexOf('(?<!') >= 0 || source.indexOf('(?<=') >= 0)
			throw new Error('A look-behind the page cannot run: ' + pattern);
		var whole = new RegExp('^(?:' + source + ')$', flags);
		// The group before the part shifts the number of every other one.
		var within = lead
			? '(^|' +
				outside(lead[1]) +
				')(?:' +
				source.replace(/\\([1-9])/g, function (_, at) {
					return '\\' + (Number(at) + 1);
				}) +
				')'
			: source;
		return {
			whole: function (text) {
				return whole.test(text);
			},
			find: function (text) {
				var search = new RegExp(within, 'g' + flags);
				var found = [];
				var match;
				while ((match = search.exec(text))) {
					var before = lead ? match[1].length : 0;
					var part = match[0].slice(before);
					var from = match.index + before;
					var to = from + part.length;
					// The words around a part tell it, but are not the part: they hold no digit.
					var it = match.groups && match.groups.it;
					if (it !== undefined) {
						from += part.indexOf(it);
						part = it;
					}
					found.push({ text: part, from: from, to: from + part.length });
					// The character before the next part may be the last of this one.
					search.lastIndex = Math.max(lead ? to - 1 : to, match.index + 1);
				}
				return found;
			}
		};
	}

	rules.compile = compile;
})(ClipboardPatterns);
