// tools/lib/layouts/analysis/corpus-tree-pack.cjs

/**
 * ==============================================================================
 * MODULE: Corpus Tree Packing
 * DESCRIPTION:
 * Writes the characters, pairs and triples of a built-in corpus as one JS
 * expression, and holds the reader that expression calls in the page. The other
 * tables of a corpus keep corpus-table-pack.cjs.
 *
 * FEATURES & RATIONALE:
 * 1. These tables are the largest data of every package, and most of it was
 *    their order: the largest count first, ties in the order of the tokens. The
 *    counts give that order back, so the n-grams are written in the order of the
 *    tokens, each as the one character it adds to its prefix.
 * 2. A count of a character or a pair is written less those of the longer
 *    n-grams it starts, which leaves nothing for most of them.
 * 3. A triple's count is its rank among the distinct counts, so the reader chains
 *    the triples of a rank in one pass: comparing fifty thousand of them made an
 *    earlier table in the order of the tokens slow to open.
 * 4. Lossless or refused: tables in another order, or with a fraction, throw.
 * ==============================================================================
 */

'use strict';

const { literalText } = require('./corpus-table-pack.cjs');

/** Between two groups of the tree: the tables of n-grams with a line break are apart. */
const GROUP_END = '\n';
/** The count of a prefix that is no token: pruned, while a longer n-gram stayed. */
const NO_TOKEN = 'x';
/** The digits of a rank; the reader below writes the three numbers itself. */
const RANK_BASE = 90;
/** The code of the digit zero: printable ASCII, past « # », which would spell colors to the linter. */
const RANK_LOW = 0x24;
/** The code of the first high digit, a letter past ASCII. */
const RANK_HIGH = 0xc0;

const READER_COMMENT = [
	'/**',
	' * The characters, pairs and triples of a text: token → count, the largest count',
	' * first, then in the order of the tokens.',
	' * @param {string} first - Every first character, in the order of the tokens.',
	' * @param {string} second - What follows each of them, a line for each.',
	' * @param {string} third - What follows each pair, a line for each.',
	' * @param {string} charsLeft - Each character count less those of its pairs, empty',
	' *   for none left, x for a character that is only the start of a pair.',
	' * @param {string} pairsLeft - The same of each pair and its triples.',
	' * @param {string} values - The distinct counts of the triples, as steps.',
	' * @param {string} ranks - The rank of each triple’s count among them, or its high digit.',
	' * @param {string} lows - The low digits, in order.',
	' * @returns {{chars: object, bigrams: object, trigrams: object}}',
	' */'
].join('\n');

/* The page's own code, in ES5 with Array.from: the site serves it as it is. */
function layoutAnalysisCorpusTree(first, second, third, charsLeft, pairsLeft, values, ranks, lows) {
	function table(tokens, counts, left) {
		var made = {};
		var order = [];
		for (var i = 0; i < tokens.length; i++) if (left[i] !== 'x') order.push(i);
		order.sort(function (a, b) {
			return counts[b] - counts[a] || a - b;
		});
		for (var j = 0; j < order.length; j++) made[tokens[order[j]]] = counts[order[j]];
		return made;
	}
	function numbers(left) {
		return left.map(function (count) {
			return count === 'x' ? 0 : Number(count);
		});
	}
	// Adds the count of each triple to its pair's.
	function triples(pairs, counts) {
		var distinct = values.split(',').map(Number);
		var size = ranks.length;
		// The first triple of each rank, and the one after each triple in its rank.
		var heads = new Int32Array(distinct.length).fill(-1);
		var next = new Int32Array(size);
		var parents = new Int32Array(size);
		var units = new Int32Array(size);
		var parent = pairs.length - 1;
		var low = lows.length;
		var at = size;
		var rank;
		for (rank = 1; rank < distinct.length; rank++) distinct[rank] += distinct[rank - 1];
		// From the last one, so that each chain runs in the order of the tokens.
		for (var i = third.length - 1; i >= 0; i--) {
			var unit = third.charCodeAt(i);
			if (unit === 10) {
				parent--;
				continue;
			}
			// The second half of a character of two units.
			if (unit >= 0xdc00 && unit < 0xe000) i--;
			rank = ranks.charCodeAt(--at) - 36;
			if (rank >= 90) rank = (rank - 155) * 90 + lows.charCodeAt(--low) - 36;
			units[at] = i;
			parents[at] = parent;
			next[at] = heads[rank];
			heads[rank] = at;
		}
		var made = {};
		for (rank = distinct.length - 1; rank >= 0; rank--) {
			var count = distinct[rank];
			for (at = heads[rank]; at >= 0; at = next[at]) {
				parent = parents[at];
				var added = third[units[at]];
				if (added >= '\ud800' && added < '\udc00') added += third[units[at] + 1];
				made[pairs[parent] + added] = count;
				counts[parent] += count;
			}
		}
		return made;
	}
	var chars = Array.from(first);
	var pairs = [];
	var owners = [];
	second.split('\n').forEach(function (line, owner) {
		Array.from(line).forEach(function (added) {
			pairs.push(chars[owner] + added);
			owners.push(owner);
		});
	});
	charsLeft = charsLeft.split(',');
	pairsLeft = pairsLeft.split(',');
	var charCounts = numbers(charsLeft);
	var pairCounts = numbers(pairsLeft);
	var trigrams = triples(pairs, pairCounts);
	for (var i = 0; i < pairs.length; i++) charCounts[owners[i]] += pairCounts[i];
	return {
		chars: table(chars, charCounts, charsLeft),
		bigrams: table(pairs, pairCounts, pairsLeft),
		trigrams: trigrams
	};
}

/** The reader as a corpus file carries it. */
const TREE_READER = `${READER_COMMENT}\n${layoutAnalysisCorpusTree}`;

/** The order of two texts by their code units, which is that of the counted tables. */
const byToken = (a, b) => (a < b ? -1 : 1);

/**
 * Refuses a table the reader would give back otherwise.
 * @param {string} name - The table, for the error.
 * @param {object} table - token → count.
 * @param {number} length - How many characters each token has.
 * @returns {void}
 * @throws {Error} On another token, another count or another order.
 */
function admit(name, table, length) {
	const entries = Object.entries(table);
	for (const [token, count] of entries) {
		if (Array.from(token).length !== length || token.includes(GROUP_END))
			throw new Error(`${name}: ${JSON.stringify(token)} is no n-gram of ${length}`);
		if (!Number.isSafeInteger(count))
			throw new Error(`${name}: ${JSON.stringify(token)} is counted ${count} times`);
	}
	const ordered = Object.fromEntries(
		entries.slice().sort((a, b) => b[1] - a[1] || byToken(a[0], b[0]))
	);
	if (JSON.stringify(ordered) !== JSON.stringify(table))
		throw new Error(`${name}: not the largest count first, then the order of the tokens`);
}

/**
 * The longer n-grams of each prefix, in the order of the tokens.
 * @param {string[]} prefixes - Every prefix, in order.
 * @param {string[]} tokens - The n-grams one character longer, in order.
 * @returns {string[][]} The tokens of each prefix.
 */
function grouped(prefixes, tokens) {
	const groups = new Map(prefixes.map((prefix) => [prefix, []]));
	for (const token of tokens) groups.get(prefixOf(token)).push(token);
	return [...groups.values()];
}

/** An n-gram without its last character. */
const prefixOf = (token) => Array.from(token).slice(0, -1).join('');
/** Its last character. */
const lastOf = (token) => Array.from(token).at(-1);

/** A table's tokens with the prefixes only the longer ones have, in order. */
const withPrefixes = (table, longer) =>
	[...new Set([...Object.keys(table), ...longer.map(prefixOf)])].sort(byToken);

/**
 * What the longer n-grams leave of each count, as the reader adds it back.
 * @param {string[]} tokens - The n-grams, in order.
 * @param {object} table - Their counts, without those that are only prefixes.
 * @param {number[][]} longer - The counts of the longer n-grams of each.
 * @returns {{text: string, counts: number[]}} The text, and the counts the reader holds.
 */
function leftOver(tokens, table, longer) {
	const sums = longer.map((counts) => counts.reduce((sum, count) => sum + count, 0));
	const listed = tokens.map((token) => Object.hasOwn(table, token));
	return {
		text: tokens
			.map((token, at) => (listed[at] ? table[token] - sums[at] || '' : NO_TOKEN))
			.join(','),
		counts: tokens.map((token, at) => (listed[at] ? table[token] : sums[at]))
	};
}

/**
 * The counts of the triples as ranks among their distinct values.
 * @param {number[]} counts - In the order of the tokens.
 * @returns {{values: string, ranks: string, lows: string}}
 */
function ranked(counts) {
	const distinct = [...new Set(counts)].sort((a, b) => a - b);
	const places = new Map(distinct.map((count, rank) => [count, rank]));
	const all = counts.map((count) => places.get(count));
	const digit = (zero, value) => String.fromCharCode(zero + value);
	return {
		values: distinct.map((count, at) => (at === 0 ? count : count - distinct[at - 1])).join(','),
		ranks: all
			.map((rank) =>
				rank < RANK_BASE
					? digit(RANK_LOW, rank)
					: digit(RANK_HIGH, Math.floor(rank / RANK_BASE) - 1)
			)
			.join(''),
		lows: all
			.filter((rank) => rank >= RANK_BASE)
			.map((rank) => digit(RANK_LOW, rank % RANK_BASE))
			.join('')
	};
}

/**
 * The three tables of a text as a call of the reader above.
 * @param {{chars: object, bigrams: object, trigrams: object}} tables - token → count.
 * @param {RegExp[]} patterns - The text scanners the shipped JS must not trip.
 * @returns {string} The JS expression.
 * @throws {Error} On a table the reader would give back otherwise.
 */
function treeText({ chars, bigrams, trigrams }, patterns) {
	admit('chars', chars, 1);
	admit('bigrams', bigrams, 2);
	admit('trigrams', trigrams, 3);
	const triples = Object.keys(trigrams).sort(byToken);
	const pairs = withPrefixes(bigrams, triples);
	const firsts = withPrefixes(chars, pairs);
	const ofPairs = grouped(pairs, triples);
	const ofFirsts = grouped(firsts, pairs);
	const pairsLeft = leftOver(
		pairs,
		bigrams,
		ofPairs.map((group) => group.map((token) => trigrams[token]))
	);
	const countOf = new Map(pairs.map((token, at) => [token, pairsLeft.counts[at]]));
	const charsLeft = leftOver(
		firsts,
		chars,
		ofFirsts.map((group) => group.map((token) => countOf.get(token)))
	);
	const added = (groups) => groups.map((group) => group.map(lastOf).join('')).join(GROUP_END);
	const { values, ranks, lows } = ranked(triples.map((token) => trigrams[token]));
	const texts = [firsts.join(''), added(ofFirsts), added(ofPairs)];
	const numbers = [charsLeft.text, pairsLeft.text, values];
	const literals = [...texts, ...numbers, ranks, lows].map((text) => literalText(text, patterns));
	return `layoutAnalysisCorpusTree(${literals.join(',')})`;
}

module.exports = { TREE_READER, treeText };
