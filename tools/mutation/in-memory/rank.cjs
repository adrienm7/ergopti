// tools/mutation/in-memory/rank.cjs

/**
 * ==============================================================================
 * MODULE: Likeliest Tests First
 * DESCRIPTION:
 * Orders the test cases that execute a mutant's place by what they cost and how
 * likely they look to kill it.
 *
 * FEATURES & RATIONALE:
 * 1. Every page test executes the whole start of the page, so hundreds reach a
 *    line of it. Those that killed a mutant a few lines away, then those whose
 *    text shares rare words with the code around it, are worth trying first.
 * 2. The order changes the time of a run, never a verdict: a survivor of the
 *    first cases is judged by all of them afterwards (judge.cjs).
 * ==============================================================================
 */

'use strict';

const NEAR_LINES = 60;
const AROUND_LINES = 12;
/** A case costs at least the start of a page. */
const MIN_MS = 400;
/** Slow cases are put back, less than in proportion: one may be the only killer. */
const TIME_POWER = 0.6;

/** The words of a text, a camel-case name cut into its own. */
const wordsOf = (text) =>
	new Set(
		text
			.replace(/([a-z])([A-Z])/g, '$1 $2')
			.toLowerCase()
			.match(/[a-z]{3,}/g) || []
	);

/** The part of a test file that holds one case, the whole file when none is found. */
function bodyOf(text, name) {
	const bare = (part) => part.replace(/\\'/g, "'");
	return text.split(/^test\(/m).find((part) => bare(part.split('\n', 3).join(' ')).includes(name));
}

class Ranking {
	/**
	 * @param {string} source The text mutated.
	 * @param {Map<string, {name: string, text: string, ms: number}>} cases By id: name, text of its file, time.
	 */
	constructor(source, cases) {
		this.lines = source.split('\n');
		this.cases = cases;
		this.kills = [];
		this.words = new Map();
		const seen = new Map();
		for (const [id, { name, text }] of cases) {
			const words = wordsOf(bodyOf(text, name) || text);
			this.words.set(id, words);
			for (const word of words) seen.set(word, (seen.get(word) || 0) + 1);
		}
		/** A word most cases hold says nothing. */
		this.rarity = (word) => Math.log(cases.size / seen.get(word));
	}

	/** Notes the case that killed a mutant of a line. */
	record(line, id) {
		this.kills.push({ line, id });
	}

	/** How much of a text's rare words a case holds. */
	likeness(around, id) {
		const mine = this.words.get(id);
		// 0 / 0 is no number, and one in a comparison loses the whole order.
		if (mine.size === 0) return 0;
		let score = 0;
		for (const word of around) if (mine.has(word)) score += this.rarity(word);
		return score / Math.sqrt(mine.size);
	}

	/** Case ids, the likeliest per second first. */
	order(line, ids) {
		const near = new Map();
		for (const kill of this.kills) {
			const away = Math.abs(kill.line - line);
			if (away < NEAR_LINES) near.set(kill.id, (near.get(kill.id) || 0) + 1 / (1 + away));
		}
		const from = Math.max(0, line - 1 - AROUND_LINES);
		const around = wordsOf(this.lines.slice(from, line + AROUND_LINES).join(' '));
		const cost = (id) =>
			Math.max(MIN_MS, this.cases.get(id).ms) ** TIME_POWER /
			(0.02 + (near.get(id) || 0) + 0.05 * this.likeness(around, id));
		return ids
			.map((id) => ({ id, cost: cost(id) }))
			.sort((left, right) => left.cost - right.cost)
			.map(({ id }) => id);
	}
}

module.exports = { Ranking };
