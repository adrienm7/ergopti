// packages/services/search/src/common/engine/search.js

/**
 * ==============================================================================
 * MODULE: Search Engine — Search
 * DESCRIPTION:
 * Ranks the entries for what was typed. An entry is worth what its words
 * together answer of the query, and what its best single text answers of it: a
 * short text said whole counts more than a word lost in a long help.
 *
 * FEATURES & RATIONALE:
 * 1. A word nothing answers lowers the value instead of emptying the list. An
 *    answer worth too little, or that leaves too many words aside, is marked as
 *    a « maybe » (`sure` is false).
 * 2. Slips are looked for only when nothing answers the word as it is typed.
 * 3. Two words typed for one (« presse papier ») and one typed for two answer
 *    each other.
 * ==============================================================================
 */

/* global SEARCH_ENGINE_PARTS */
var SEARCH_ENGINE = (function (parts) {
	'use strict';

	/** Scores are compared and given with this many steps, so the ports agree. */
	var STEPS = 10000;

	/** The words of a query for one language. */
	function asked(query, group) {
		var tokens = parts.split(query);
		return tokens.map(function (token, at) {
			return {
				text: token.text,
				stem: parts.stem(token.text, group.language),
				sound: parts.sound(token.text, group.language),
				isLast: at === tokens.length - 1 && token.end === query.length,
				empty: group.empty[token.text] === true,
				weight: 0,
				answers: null
			};
		});
	}

	/** Keeps the better of two answers for one written word. */
	function keep(answers, word, found) {
		var known = answers[word.at];
		if (!known || found.value > known.value) answers[word.at] = found;
	}

	/** Two written words typed as one: each answers it. */
	function cut(typed, group, answers, tuning) {
		for (var at = tuning.partFrom; at <= typed.text.length - tuning.partFrom; at += 1) {
			var left = group.byText[typed.text.slice(0, at)];
			var right = group.byText[typed.text.slice(at)];
			if (!left || !right) continue;
			keep(answers, left, { value: tuning.joined, kind: 'word' });
			keep(answers, right, { value: tuning.joined, kind: 'word' });
		}
	}

	/** What the vocabulary answers to one typed word, by the place of each written word. */
	function answersOf(typed, group, data) {
		var answers = {};
		var whole = false;
		group.words.forEach(function (word) {
			var found = parts.match(typed, word, data.tuning);
			if (!found) return;
			keep(answers, word, found);
			if (found.kind !== 'slip') whole = true;
		});
		if (whole) return answers;
		group.words.forEach(function (word) {
			var found = parts.matchSlip(typed, word, data.near, data.tuning);
			if (found) keep(answers, word, found);
		});
		cut(typed, group, answers, data.tuning);
		return answers;
	}

	/** Two typed words that are one written word answer it together. */
	function join(typed, group, data) {
		for (var at = 0; at + 1 < typed.length; at += 1) {
			var word = group.byText[typed[at].text + typed[at + 1].text];
			if (!word) continue;
			var found = { value: data.tuning.joined, kind: 'word' };
			keep(typed[at].answers, word, found);
			keep(typed[at + 1].answers, word, found);
		}
	}

	/** The weight of a typed word: that of the rarest written word it is, or of an unknown word. */
	function weightOf(typed, group, data) {
		if (typed.empty) return data.tuning.emptyWeight;
		var known = group.byText[typed.text];
		if (known) return known.weight;
		var best = null;
		Object.keys(typed.answers).forEach(function (at) {
			var found = typed.answers[at];
			if (!best || found.value > best.value)
				best = { value: found.value, weight: group.words[at].weight };
		});
		return best ? best.weight : data.tuning.unknownWeight;
	}

	/** Reads a query for one language: its words, their answers and their weights. */
	function prepare(query, group, data) {
		var typed = asked(query, group);
		typed.forEach(function (one) {
			one.answers = answersOf(one, group, data);
		});
		join(typed, group, data);
		typed.forEach(function (one) {
			one.weight = weightOf(one, group, data);
		});
		return typed;
	}

	/** What one text of an entry answers: its part of the query, and the part of the text that is asked. */
	function scorePhrase(phrase, typed, whole, best, tuning) {
		var field = tuning.fields[phrase.field];
		var answered = 0;
		var said = phrase.tokens.map(function () {
			return 0;
		});
		typed.forEach(function (one, place) {
			var top = 0;
			phrase.tokens.forEach(function (token, at) {
				var found = one.answers[token.word.at];
				if (!found) return;
				said[at] = Math.max(said[at], found.value);
				if (found.value > top) top = found.value;
				var known = best[place];
				var value = found.value * field;
				if (!known || value > known.value)
					best[place] = { value: value, kind: found.kind, field: phrase.field };
			});
			answered += top * one.weight;
		});
		var covered = phrase.tokens.reduce(function (sum, token, at) {
			return sum + said[at] * token.word.weight;
		}, 0);
		var share = tuning.coverLeast + (1 - tuning.coverLeast) * (covered / phrase.weight);
		return field * (answered / whole) * share;
	}

	/** The value of an entry, from 0 to 1, and what answered each typed word. */
	function scoreEntry(entry, typed, whole, tuning) {
		var best = [];
		var phrase = 0;
		entry.phrases.forEach(function (one) {
			phrase = Math.max(phrase, scorePhrase(one, typed, whole, best, tuning));
		});
		var together = typed.reduce(function (sum, one, place) {
			return sum + (best[place] ? best[place].value * one.weight : 0);
		}, 0);
		return {
			value: tuning.phraseShare * phrase + (1 - tuning.phraseShare) * (together / whole),
			best: best
		};
	}

	/** Why an entry answers: each typed word that counts, with what answered it. */
	function reasonsOf(typed, best) {
		var reasons = [];
		typed.forEach(function (one, place) {
			var found = best[place];
			if (!found || one.empty) return;
			var kind = found.field === 'synonyms' ? 'synonym' : found.kind;
			reasons.push({ word: one.text, kind: kind, field: found.field });
		});
		return reasons;
	}

	/** The places to highlight in the title and the description, in the order of the text. */
	function highlightsOf(entry, typed) {
		var places = { title: [], description: [] };
		entry.phrases.forEach(function (phrase) {
			if (!places[phrase.field]) return;
			phrase.tokens.forEach(function (token) {
				var asks = typed.some(function (one) {
					return !one.empty && one.answers[token.word.at] !== undefined;
				});
				if (asks) places[phrase.field].push([token.start, token.end]);
			});
		});
		return places;
	}

	/** The entries of one language that answer. */
	function searchGroup(query, group, data) {
		var tuning = data.tuning;
		var typed = prepare(query, group, data);
		var whole = typed.reduce(function (sum, one) {
			return sum + one.weight;
		}, 0);
		var hits = [];
		if (typed.length === 0) return hits;
		group.entries.forEach(function (entry) {
			var found = scoreEntry(entry, typed, whole, tuning);
			var score = Math.floor(found.value * STEPS + 0.5) / STEPS;
			if (score < tuning.shownFrom) return;
			hits.push({
				entry: entry,
				score: score,
				typed: typed,
				best: found.best,
				language: group.code
			});
		});
		return hits;
	}

	/** Whether an answer is worth enough, and answers most of the words that say something. */
	function isSure(hit, reasons, tuning) {
		var asks = hit.typed.filter(function (one) {
			return !one.empty;
		}).length;
		return hit.score >= tuning.sureFrom && reasons.length >= tuning.sureShare * asks;
	}

	/** What the caller gets of an answer. */
	function shown(hit, tuning) {
		var reasons = reasonsOf(hit.typed, hit.best);
		return {
			id: hit.entry.id,
			language: hit.language,
			score: hit.score,
			sure: isSure(hit, reasons, tuning),
			reasons: reasons,
			highlights: highlightsOf(hit.entry, hit.typed)
		};
	}

	/** One answer for each id, the best first; the order of the entries settles a tie. */
	function ranked(hits, limit) {
		var seen = Object.create(null);
		return hits
			.sort(function (a, b) {
				return b.score - a.score || a.entry.order - b.entry.order;
			})
			.filter(function (hit) {
				if (seen[hit.entry.id]) return false;
				seen[hit.entry.id] = true;
				return true;
			})
			.slice(0, limit);
	}

	/**
	 * Reads the entries once, for the searches to come.
	 * @param {object[]} entries { id, title, description?, synonyms?, keywords?, section?, language }
	 * @param {{languages: object, tuning: object, near?: object}} data
	 * @returns {{search: function(string, {limit?: number}=): object[]}}
	 */
	function create(entries, data) {
		var groups = parts.read(entries, data);
		return Object.freeze({
			search: function (query, options) {
				var limit = (options && options.limit) || data.tuning.limit;
				var hits = groups.reduce(function (all, group) {
					return all.concat(searchGroup(query, group, data));
				}, []);
				return ranked(hits, limit).map(function (hit) {
					return shown(hit, data.tuning);
				});
			}
		});
	}

	return Object.freeze({ create: create, fold: parts.fold, split: parts.split });
})(SEARCH_ENGINE_PARTS);
