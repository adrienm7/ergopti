// tools/lib/layouts/analysis/corpus-table-pack.cjs

/**
 * ==============================================================================
 * MODULE: Corpus Table Packing
 * DESCRIPTION:
 * Writes one n-gram table of a built-in corpus as a short JS expression, and
 * holds the reader that expression calls in the page. Used by the layout
 * analysis codegen for every _generated/corpus_<id>.js.
 *
 * FEATURES & RATIONALE:
 * 1. Lossless, order included: the order of the tokens decides ties.
 * 2. No scanned word appears in the text: see literalText().
 * ==============================================================================
 */

'use strict';

/**
 * A text as a JSON string literal no text scanner reads a forbidden word in
 * (the trigram "uac" matches /\bUAC\b/, "hs." the purity scan, the Rust word
 * "completepowershell" the bundle's powershell ceiling, and two neighboring
 * n-grams may spell one together): the character where each match starts is
 * written as a \u escape, the same string to JavaScript, no longer the word.
 * @param {string} text - The text.
 * @param {RegExp[]} patterns - The text scanners the shipped JS must not trip.
 * @returns {string} The JSON string text.
 * @throws {Error} When escaping cannot hide a match.
 */
function literalText(text, patterns) {
	// The closing quote is a piece of its own, so a match never starts past the last unit.
	const pieces = text.split('').map((unit) => JSON.stringify(unit).slice(1, -1));
	const global = patterns.map((pattern) => new RegExp(pattern.source, `${pattern.flags}g`));
	const escaped = new Set();
	for (;;) {
		const starts = [];
		let length = 1;
		for (const piece of pieces) {
			starts.push(length);
			length += piece.length;
		}
		const literal = `"${pieces.join('')}"`;
		const matches = global.flatMap((pattern) => [...literal.matchAll(pattern)]);
		if (matches.length === 0) return literal;
		for (const match of matches) {
			// The code unit whose rendering holds the start of the match (a match
			// starting on the opening quote starts at the first code unit).
			let low = 0;
			let high = starts.length - 1;
			while (low < high) {
				const middle = Math.ceil((low + high) / 2);
				if (starts[middle] <= match.index) low = middle;
				else high = middle - 1;
			}
			if (escaped.has(low)) throw new Error(`no escaping hides ${match[0]} from the scanners`);
			escaped.add(low);
			pieces[low] = `\\u${text.charCodeAt(low).toString(16).padStart(4, '0')}`;
		}
	}
}

/**
 * The reader of packed tables, written at the head of each corpus file, which so
 * stays one classic script that defines plain token → count objects. The tables
 * of the characters, pairs and triples, the largest ones, have their own reader
 * (corpus-tree-pack.cjs). Here the tokens come sorted by count, so
 * the steps between the counts are short; and the first characters of the n-grams
 * apart from the second and third ones compress better than whole n-grams do.
 * ES5 with Array.from: the site serves this file as it is.
 */
const TABLE_READER = [
	'/**',
	' * One table: token → count, in the order of the tokens.',
	' * @param {string[]} columns - The first character of every token, then the',
	' *   second of every token, and so on; one text of words when they differ in length.',
	' * @param {string} counts - What to subtract from the count before to get each',
	' *   count, empty for none; after a leading =, the counts themselves.',
	' * @returns {object}',
	' */',
	'function layoutAnalysisCorpusTable(columns, counts) {',
	'\tvar table = {};',
	'\tvar plain = counts.charAt(0) === "=";',
	'\tvar steps = (plain ? counts.slice(1) : counts).split(",");',
	'\tvar rows = steps.length;',
	'\tvar words = typeof columns === "string" ? columns.split(" ") : null;',
	'\t// A column of one code unit per character is read in place.',
	'\tvar parts = words ? [words] : columns.map(function (column) {',
	'\t\treturn column.length === rows ? column : Array.from(column);',
	'\t});',
	'\tvar first = parts[0], second = parts[1], third = parts[2];',
	'\tvar count = 0;',
	'\tfor (var i = 0; i < rows; i++) {',
	'\t\tcount = plain ? Number(steps[i]) : steps[i] === "" ? count : count - Number(steps[i]);',
	'\t\ttable[third ? first[i] + second[i] + third[i] : second ? first[i] + second[i] : first[i]] = count;',
	'\t}',
	'\treturn table;',
	'}'
].join('\n');

/**
 * One table as a call of the reader above.
 * @param {object} table - token → count.
 * @param {RegExp[]} patterns - The text scanners the shipped JS must not trip.
 * @returns {string} The JS expression.
 * @throws {Error} When the tokens cannot be told apart again.
 */
function tableText(table, patterns) {
	const entries = Object.entries(table);
	if (entries.length === 0) return '{}';
	const sizes = new Set(entries.map(([token]) => Array.from(token).length));
	// The reader joins three columns at most; anything else is a list of words.
	const size = sizes.size === 1 && [1, 2, 3].includes([...sizes][0]) ? [...sizes][0] : 0;
	if (size === 0 && entries.some(([token]) => token === '' || token.includes(' ')))
		throw new Error('a table of mixed token lengths holds an empty token or a space');
	const counts = entries.map(([, count]) => count);
	// Fractions would lose their last bits in a subtraction.
	const packed = counts.every(Number.isSafeInteger)
		? counts.map((count, i) => (i === 0 ? -count : counts[i - 1] - count) || '').join(',')
		: `=${counts.join(',')}`;
	const tokens = entries.map(([token]) => token);
	const columns = size
		? Array.from({ length: size }, (_, at) =>
				literalText(tokens.map((token) => Array.from(token)[at]).join(''), patterns)
			)
		: [literalText(tokens.join(' '), patterns)];
	return `layoutAnalysisCorpusTable(${size ? `[${columns.join(',')}]` : columns[0]},${JSON.stringify(packed)})`;
}

module.exports = { TABLE_READER, literalText, tableText };
