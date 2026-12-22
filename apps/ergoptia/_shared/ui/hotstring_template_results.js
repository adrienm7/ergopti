// _shared/ui/hotstring_template_results.js

/**
 * ==============================================================================
 * MODULE: Hotstring Entries With Several Results (JavaScript port)
 * DESCRIPTION:
 * The JavaScript twin of _shared/hotstrings/engine/template/results.lua: admits an
 * entry whose `alternatives` hold more outputs, draws one of them, and writes the
 * one-line preview of an operation list. The editor validates and previews with
 * it; the shared corpus template_results_vectors.json holds the three engines equal.
 *
 * FEATURES & RATIONALE:
 * 1. Same closed refusals as the Lua module, whose header explains the rules.
 * 2. No DOM and no chance: the random source is passed in.
 * ==============================================================================
 */

'use strict';

// A classic script's top-level var is a global of the page (and of a vm context);
// the block keeps the rest of the file out of it.
// eslint-disable-next-line no-unused-vars
var HOTSTRING_TEMPLATE_RESULTS;
{
	const PREVIEW_MARKS = { enter: '↵', tab: '⇥' };

	/** The results of an entry as texts, or null when the list is malformed. */
	function textsOf(entry, limits) {
		const list = entry.alternatives;
		if (!Array.isArray(list) || list.length === 0 || list.length + 1 > limits.results_max)
			return null;
		const texts = [entry.output, ...list];
		const usable = texts.every((text) => typeof text === 'string' && text !== '');
		return usable && new Set(texts).size === texts.length ? texts : null;
	}

	/**
	 * Admits a `template = true` entry with `alternatives` or `pick`.
	 * @param {object} engine A template engine (HOTSTRING_TEMPLATE.create).
	 * @param {object} entry { output, template, alternatives, pick }
	 * @param {object} [options] { os }
	 * @returns {object} { ok: true, results, pick, secret } or
	 *   { ok: false, reason, pos, name, result } with the 1-based result it is in.
	 */
	function compile(engine, entry, options) {
		const refuse = (reason, more) => ({ ok: false, reason, ...more });
		if (entry.template !== true) return refuse('alternatives_without_template');
		const texts = textsOf(entry, engine.limits);
		if (!texts) return refuse('bad_alternatives');
		const pick = entry.pick === undefined ? 'choose' : entry.pick;
		if (!engine.registry.pick_modes.includes(pick)) return refuse('bad_pick');
		const results = [];
		for (const [index, text] of texts.entries()) {
			const compiled = engine.compile(text, options);
			const result = index + 1;
			if (!compiled.ok) return { ...compiled, result };
			if (compiled.draw)
				return refuse('not_whole_output', { pos: 1, name: compiled.draw.from, result });
			results.push(compiled);
		}
		return { ok: true, results, pick, secret: results.some((compiled) => compiled.secret) };
	}

	/**
	 * Draws an index, never the last one when there is another.
	 * @param {number} count How many results there are.
	 * @param {number|undefined} last The 1-based index drawn before.
	 * @param {(low: number, high: number) => number} random Inclusive bounds.
	 * @returns {number} A 1-based index.
	 */
	function draw(count, last, random) {
		if (count === 1 || !last || last > count) return random(1, count);
		const index = random(1, count - 1);
		return index >= last ? index + 1 : index;
	}

	/**
	 * One line for an operation list: its text, Enter and Tab as signs, any other
	 * key or effect in brackets.
	 * @param {object[]} ops
	 * @returns {string}
	 */
	function describe(ops) {
		return ops
			.map((op) => {
				if (op.key !== undefined) return PREVIEW_MARKS[op.key] || `[${op.key}]`;
				if (op.open !== undefined || op.workflow !== undefined)
					return `[${op.open === undefined ? op.workflow : op.open}]`;
				return op.text === undefined ? op.paste || '' : op.text;
			})
			.join('')
			.replace(/\r?\n/g, PREVIEW_MARKS.enter)
			.replace(/\t/g, PREVIEW_MARKS.tab);
	}

	HOTSTRING_TEMPLATE_RESULTS = Object.freeze({ compile, draw, describe });
}

// Node (tests) reads the module through a vm context or require().
if (typeof module !== 'undefined' && module.exports) module.exports = HOTSTRING_TEMPLATE_RESULTS;
