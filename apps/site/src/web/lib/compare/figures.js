// apps/site/src/web/lib/compare/figures.js

/**
 * ==============================================================================
 * MODULE: Comparison Figures
 * DESCRIPTION:
 * The pure part of the pages that compare two layouts: what a figure named in
 * their words is worth, and whether what they claim still holds. Without the
 * site's import aliases, so that Node tests run it on the generated data.
 *
 * FEATURES & RATIONALE:
 * 1. The words hold no number: a figure is a slot such as `{fr.sfb.optimot}`,
 *    filled at build from the measures, from the layouts' files or from a
 *    figure quoted with its source.
 * 2. What the words say of the measures (« fewer », « level ») is declared
 *    beside them; a claim the data no longer backs stops the build.
 * ==============================================================================
 */

const SLOT = /\{([a-z]\w*(?:\.[\w-]+)+)\}/g;
/** The overall score, which the dataset keeps apart from the measures. */
const MARK = { id: 'mark', better: 'higher', digits: 1, unit: null };
/** The text each language is measured on when the words name no other. */
export const MAIN_TEXTS = Object.freeze({ fr: 'fr_wikipedia_1m', en: 'en_wikipedia_1m' });
/** The verdict on two layouts whose values are the same, or nearly. */
export const LEVEL = 'level';
/**
 * Under this share of the smaller value, a gap is a near tie: no layout is called
 * better for it, in a table or in a sentence. A score is an index where QWERTY
 * reads 100, so its share is taken of that 100.
 */
export const NEAR_TIE = 0.02;
const MARK_BASE = 100;

/** An entry of a list, by its id. */
function entry(list, id, kind) {
	const found = list.find((candidate) => candidate.id === id);
	if (!found) throw new Error(`layout comparison: no ${kind} ${id}`);
	return found;
}

/**
 * One measure of one layout on one text.
 * @param {object} data The generated measures (layout_metrics.json).
 * @param {string} text A corpus, or a language for its main text.
 * @param {string} measure A measure's id, or `mark` for the score.
 * @param {string} layout The layout's id in the measures.
 * @returns {{value: number, digits: number, unit: string|null, better: string}} The value and how to print it.
 * @throws {Error} When the data lacks one of the three.
 */
export function measured(data, text, measure, layout) {
	const corpus = entry(data.corpora, MAIN_TEXTS[text] ?? text, 'text');
	const result = corpus.results.find((candidate) => candidate.layout === layout);
	if (!result) throw new Error(`layout comparison: ${layout} is not measured on ${corpus.id}`);
	const { better, digits, unit } =
		measure === MARK.id ? MARK : entry(data.metrics, measure, 'measure');
	return {
		value: measure === MARK.id ? result.mark : result.metrics[measure],
		better,
		digits,
		unit
	};
}

/**
 * Which of two layouts has the better value of a measure.
 * @param {object} data The generated measures.
 * @param {string} text A corpus or a language.
 * @param {string} measure A measure's id, or `mark`.
 * @param {{slug: string, metrics: string}[]} pair The two layouts.
 * @returns {string} The slug of one of them, or LEVEL on a near tie.
 */
export function aheadOn(data, text, measure, pair) {
	const [first, second] = pair.map(({ metrics }) => measured(data, text, measure, metrics));
	if (first.better === 'none')
		throw new Error(`layout comparison: ${measure} has no better direction`);
	const base = measure === MARK.id ? MARK_BASE : Math.min(first.value, second.value);
	if (Math.abs(first.value - second.value) <= base * NEAR_TIE) return LEVEL;
	const firstWins = first.value > second.value === (first.better === 'higher');
	return pair[firstWins ? 0 : 1].slug;
}

/**
 * On how many texts of a language a layout has the better score.
 * @param {object} data The generated measures.
 * @param {string} language The language of the texts.
 * @param {{slug: string, metrics: string}[]} pair The two layouts.
 * @returns {Record<string, number>} The count by slug, LEVEL included, and `texts` for all of them.
 */
export function winsIn(data, language, pair) {
	const texts = data.corpora.filter((corpus) => corpus.language === language);
	const wins = { texts: texts.length, [LEVEL]: 0, [pair[0].slug]: 0, [pair[1].slug]: 0 };
	for (const { id } of texts) wins[aheadOn(data, id, MARK.id, pair)] += 1;
	return wins;
}

/**
 * The mean score of a layout over the texts of a language.
 * @param {object} data The generated measures.
 * @param {string} language The language of the texts.
 * @param {string} layout The layout's id in the measures.
 * @returns {{value: number, digits: number, unit: null}} The value and how to print it.
 */
export function averageMark(data, language, layout) {
	const texts = data.corpora.filter((corpus) => corpus.language === language);
	const sum = texts.reduce((total, { id }) => total + measured(data, id, MARK.id, layout).value, 0);
	return { value: sum / texts.length, digits: MARK.digits, unit: MARK.unit };
}

/**
 * Which of two layouts has the better mean score in a language.
 * @param {object} data The generated measures.
 * @param {string} language The language of the texts.
 * @param {{slug: string, metrics: string}[]} pair The two layouts.
 * @returns {string} The slug of one of them, or LEVEL on a near tie.
 */
export function aheadOnAverage(data, language, pair) {
	const [first, second] = pair.map(({ metrics }) => averageMark(data, language, metrics).value);
	if (Math.abs(first - second) <= MARK_BASE * NEAR_TIE) return LEVEL;
	return pair[first > second ? 0 : 1].slug;
}

/**
 * Check which layouts the words call better on the mean score of a language.
 * @param {object} data The generated measures.
 * @param {Record<string, string[]>} claims A language to layouts of the measures, best first.
 * @throws {Error} When one does not beat the next by more than a near tie.
 */
export function checkAverages(data, claims) {
	for (const [language, order] of Object.entries(claims))
		for (const [i, worse] of order.slice(1).entries()) {
			const gap =
				averageMark(data, language, order[i]).value - averageMark(data, language, worse).value;
			if (gap <= MARK_BASE * NEAR_TIE)
				throw new Error(`layout comparison: in ${language}, ${order[i]} does not beat ${worse}`);
		}
}

/**
 * Check the mean scores the words call level.
 * @param {object} data The generated measures.
 * @param {string[]} languages The languages of the texts.
 * @param {{slug: string, metrics: string}[]} pair The two layouts.
 * @throws {Error} When one of the two is ahead.
 */
export function checkLevelAverages(data, languages, pair) {
	for (const language of languages) {
		const ahead = aheadOnAverage(data, language, pair);
		if (ahead !== LEVEL) throw new Error(`layout comparison: in ${language}, ${ahead} is ahead`);
	}
}

/**
 * By how much of the other's value a layout is lower, in percent.
 * @param {object} data The generated measures.
 * @param {string} text A corpus or a language.
 * @param {string} measure A measure's id.
 * @param {string} low The layout said to be lower.
 * @param {string} high The other one.
 * @returns {number} A whole number of percent.
 * @throws {Error} When it is not lower.
 */
export function percentFewer(data, text, measure, low, high) {
	const [small, large] = [low, high].map((id) => measured(data, text, measure, id).value);
	if (small >= large) throw new Error(`layout comparison: ${low} is not lower on ${measure}`);
	return Math.round((1 - small / large) * 100);
}

/**
 * Check what the words claim about the measures.
 * @param {object} data The generated measures.
 * @param {Record<string, string>} claims « text.measure » to the slug ahead, or LEVEL.
 * @param {{slug: string, metrics: string}[]} pair The two layouts.
 * @throws {Error} On the first claim the data contradicts: the words must change.
 */
export function checkClaims(data, claims, pair) {
	for (const [claim, expected] of Object.entries(claims)) {
		const [text, measure] = claim.split('.');
		const ahead = aheadOn(data, text, measure, pair);
		if (ahead !== expected)
			throw new Error(
				`layout comparison: on ${claim} the words say ${expected}, the data ${ahead}`
			);
	}
}

/**
 * Check where the words say that one layout has at most half of the other's value.
 * @param {object} data The generated measures.
 * @param {Record<string, string>} claims « text.measure » to the slug with the small value.
 * @param {{slug: string, metrics: string}[]} pair The two layouts.
 * @throws {Error} On a claim the data contradicts.
 */
export function checkHalves(data, claims, pair) {
	for (const [claim, slug] of Object.entries(claims)) {
		const [text, measure] = claim.split('.');
		const small = pair.find((layout) => layout.slug === slug);
		const large = pair.find((layout) => layout.slug !== slug);
		const value = ({ metrics }) => measured(data, text, measure, metrics).value;
		if (value(small) * 2 > value(large))
			throw new Error(`layout comparison: on ${claim}, ${slug} has more than half`);
	}
}

/**
 * Fill the figures of every text of a comparison.
 * @template T
 * @param {T} words A text, a list or an object of texts.
 * @param {(path: string[], slot: string) => string} figure What a slot is worth, as printed.
 * @returns {T} The same shape.
 */
export function withFigures(words, figure) {
	if (typeof words === 'string')
		return words.replace(SLOT, (slot, path) => figure(path.split('.'), slot));
	if (Array.isArray(words)) return words.map((word) => withFigures(word, figure));
	return Object.fromEntries(
		Object.entries(words).map(([key, value]) => [key, withFigures(value, figure)])
	);
}
