// packages/services/metrics/src/web/page_text.js

/**
 * ==============================================================================
 * MODULE: Web Recorder Page Text
 * DESCRIPTION:
 * The text a visitor typed in the browser emulation, corrections and
 * expansions applied, and its character, bigram and trigram tables for the
 * layout analyser.
 *
 * FEATURES & RATIONALE:
 * 1. Segments: the text is cut where a pause broke the n-gram chain, as the
 *    shared walker.lua does, so no n-gram spans the pause while the text itself
 *    stays whole.
 * 2. No second counter: each segment is counted by the analyser's own
 *    ngramsFromText, handed in by the caller.
 * 3. Code points, not UTF-16 units: an astral character counts once.
 * ==============================================================================
 */

// ============================
// ======= 1/ Tables ==========
// ============================

const FIELDS = Object.freeze(['chars', 'bigrams', 'trigrams']);

const emptyTables = () => Object.fromEntries(FIELDS.map((field) => [field, {}]));

/**
 * Adds one n-gram table into another, key by key.
 * @param {object} into - The running table.
 * @param {object} table - The table added.
 */
function addTable(into, table) {
	for (const [gram, n] of Object.entries(table)) into[gram] = (into[gram] || 0) + n;
}

// ============================
// ======= 2/ Page Text =======
// ============================

/**
 * An empty page.
 * @param {function(string): object} ngramsFromText - The analyser's counter.
 * @returns {{append: function(string): number, erase: function(number): number,
 *   cut: function(): void, text: function(): string, ngrams: function(): object}} The page.
 */
export function createPageText(ngramsFromText) {
	// Each segment is a list of code points; an erase may reach an earlier one.
	const segments = [[]];
	return {
		/** Types at the end. @param {string} text @returns {number} The characters added. */
		append(text) {
			const points = Array.from(text);
			segments[segments.length - 1].push(...points);
			return points.length;
		},
		/** Erases up to `count` characters from the end. @param {number} count @returns {number} The characters erased. */
		erase(count) {
			let left = count;
			for (let s = segments.length - 1; left > 0 && s >= 0; s--) {
				const taken = Math.min(left, segments[s].length);
				segments[s].length -= taken;
				left -= taken;
			}
			return count - left;
		},
		/** Breaks the n-gram chain here. */
		cut() {
			if (segments[segments.length - 1].length > 0) segments.push([]);
		},
		/** Every segment, joined. @returns {string} */
		text: () => segments.map((segment) => segment.join('')).join(''),
		/**
		 * The n-gram tables in the analyser's shape (ngramsFromText), no n-gram
		 * spanning a cut.
		 * @returns {{chars: object, bigrams: object, trigrams: object, breaks: object}} Counts.
		 */
		ngrams() {
			const out = { ...emptyTables(), breaks: emptyTables() };
			for (const segment of segments) {
				if (segment.length === 0) continue;
				const table = ngramsFromText(segment.join(''));
				for (const field of FIELDS) {
					addTable(out[field], table[field]);
					addTable(out.breaks[field], table.breaks[field]);
				}
			}
			return out;
		}
	};
}
