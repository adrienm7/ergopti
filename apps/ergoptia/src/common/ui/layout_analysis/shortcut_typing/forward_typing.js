// packages/analysis/analyzer/src/common/shortcut_typing/forward_typing.js

/**
 * ==============================================================================
 * MODULE: Typing Forward, As A Driver Does
 * DESCRIPTION:
 * What the shared engine (hotstrings/engine/matcher) writes for the characters
 * typed: the match, the cascade, and the longer hotstring that takes a shorter
 * one's text back. shortcut_typing.js compiles the hotstrings it reads and plans
 * with it; a page loads this script first.
 *
 * FEATURES & RATIONALE:
 * 1. A hotstring fires as soon as it completes. While a longer one that covers it
 *    can still be typed, the letters are kept as typed beside the text, and that
 *    one is matched on them (matcher/init.lua press_on_raw, matcher/longer_match.lua).
 * 2. The case and word rules, and the length of the buffer, come with the registry
 *    (`registry.rules`): shortcut_typing.js holds their one definition here.
 * ==============================================================================
 */

// eslint-disable-next-line no-unused-vars
var LAYOUT_FORWARD_TYPING = (function () {
	'use strict';

	// The no-break spaces French typography puts before « : » and « ; ».
	const NO_BREAK_SPACES = '\u00a0\u202f';
	// Between two triggers of the searched text; no trigger holds it.
	// Stryker disable next-line StringLiteral: a match across two triggers never agrees with the letters typed, so it only costs a comparison.
	const SEPARATOR = '\u0000';

	// ====================================
	// ====================================
	// ======= 1/ Match and cascade =======
	// ====================================
	// ====================================

	/** Whether a variant's trigger ends the buffer at `end`, its boundary kept. */
	function tailMatches({ rules }, v, text, end) {
		const n = v.tcps.length;
		const from = end - n;
		if (from < 0) return false;
		for (let k = 0; k < n; k++) {
			const b = text[from + k];
			if (v.mode === 'fold' ? rules.lowerChar(b) !== v.tfold[k] : b !== v.tcps[k]) return false;
		}
		// The start of the buffer is a word boundary (a text start, or a reset): no
		// character is there.
		return !(v.word && rules.isWordChar(text[from - 1]));
	}

	/** Whether the typed trigger already is the variant's output (it changes nothing). */
	function typedIs(v, text, end) {
		const from = end - v.tcps.length;
		for (let k = 0; k < v.ocps.length; k++) if (text[from + k] !== v.ocps[k]) return false;
		return true;
	}

	/**
	 * The first variant of a path ending the buffer at `end`, in the matcher's
	 * order (longest, then priority). A variant whose output is the text it
	 * would replace is a mask: it wins with no edit and nothing below it fires
	 * (best_match_at).
	 * @returns {{v: object, noop: boolean}|null}
	 */
	function matchAt(registry, text, end, auto) {
		if (end <= 0) return null;
		const bucket = registry.byTail.get(registry.rules.lowerChar(text[end - 1]));
		if (!bucket) return null;
		for (const v of bucket) {
			if (v.auto !== auto || !tailMatches(registry, v, text, end)) continue;
			return { v, noop: v.ocps.length === v.tcps.length && typedIs(v, text, end) };
		}
		return null;
	}

	/**
	 * Whether a final end-character entry holds an immediate candidate back: the
	 * auto entry would fire on the last letter, before the end character that a
	 * final entry of strictly higher priority, not shorter, is waiting for
	 * (matcher/init.lua final_end_outranks).
	 */
	function finalEndOutranks(registry, text, end, autoV) {
		const bucket = registry.byTailFinal.get(registry.rules.lowerChar(text[end - 1]));
		if (!bucket) return false;
		for (const v of bucket)
			if (
				v.priority > autoV.priority &&
				v.tcps.length >= autoV.tcps.length &&
				tailMatches(registry, v, text, end)
			)
				return true;
		return false;
	}

	/**
	 * What the matcher fires after the last character of the buffer
	 * (matcher/init.lua select_match): the immediate path, or an end character's
	 * path, the strictly longer trigger then the higher priority winning
	 * (matcher/init.lua end_beats_auto).
	 * @param {object} registry - From compile.
	 * @param {string[]} text - The buffer, its last element the character just typed.
	 * @param {boolean} isTerminator - Whether that character is an end character.
	 * @param {boolean} claimed - Whether a final entry that changed nothing claims
	 *   the text, so no end-character path may fire.
	 * @returns {{v: object, viaEnd: boolean, erase: number, noop: boolean}|null}
	 *   `noop` for a mask: it wins, and changes nothing.
	 */
	function select(registry, text, isTerminator, claimed) {
		const len = text.length;
		let auto = matchAt(registry, text, len, true);
		if (auto && finalEndOutranks(registry, text, len, auto.v)) auto = null;
		let end = null;
		let stripped = 0;
		if (isTerminator && !claimed) {
			const c = text[len - 1];
			let body = len - 1;
			// The French « : » and « ; » come after a no-break space that is not
			// part of the trigger.
			if ((c === ':' || c === ';') && NO_BREAK_SPACES.includes(text[body - 1])) {
				body -= 1;
				stripped = 1;
			}
			end = matchAt(registry, text, body, false);
		}
		if (end && (!auto || endBeatsAuto(end.v, auto.v)))
			return { v: end.v, viaEnd: true, erase: end.v.tcps.length + stripped + 1, noop: end.noop };
		return auto && { v: auto.v, viaEnd: false, erase: auto.v.tcps.length, noop: auto.noop };
	}

	/**
	 * Whether an end-character winner beats the immediate one: a strictly longer
	 * trigger, or an equal length and a strictly higher priority
	 * (matcher/init.lua end_beats_auto).
	 */
	function endBeatsAuto(endV, autoV) {
		const longer = endV.tcps.length - autoV.tcps.length;
		return longer > 0 || (longer === 0 && endV.priority > autoV.priority);
	}

	/**
	 * The cascade after a first step already applied to `window` (the buffer
	 * from its start, the carried end character last): the text an expansion
	 * produced may complete one more hotstring, until the chain holds the
	 * registry's bound, a final step ends it, nothing matches, a rule would fire
	 * a second time, or an immediate rule would swallow the carried end
	 * character (matcher/init.lua cascade and matcher/cascade.lua).
	 * @param {object} registry - From compile.
	 * @param {string[]} window - Edited in place.
	 * @param {string|null} terminator - The end character the chain carries.
	 * @param {object} first - The first step's variant.
	 * @param {number} stable - How many leading characters the first step left.
	 * @returns {{stable: number, last: object, steps: number}}
	 */
	function runChain(registry, window, terminator, first, stable) {
		// A rule may fire once per chain (matcher/init.lua spec_key): its lower
		// trigger and the path it took identify it.
		const seen = new Map();
		const claim = (v) => {
			const key = registry.rules.trigLower(v.trigger);
			const modes = seen.get(key) || new Set();
			if (modes.has(v.auto)) return false;
			modes.add(v.auto);
			seen.set(key, modes);
			return true;
		};
		claim(first);
		let last = first;
		let steps = 1;
		let untouched = stable;
		while (steps < registry.maxArrows && !last.final) {
			const next = select(registry, window, terminator !== null, false);
			if (!next || next.noop) break;
			if (terminator !== null && !next.viaEnd) break;
			if (!claim(next.v)) break;
			window.splice(Math.max(0, window.length - next.erase));
			untouched = Math.min(untouched, window.length);
			for (const o of next.v.ocps) window.push(o);
			if (terminator !== null) window.push(terminator);
			last = next.v;
			steps += 1;
		}
		return { stable: untouched, last, steps };
	}

	// ====================================
	// ====================================
	// ======= 2/ A longer hotstring ======
	// ====================================
	// ====================================

	/** The longer variants whose trigger contains this one's, and the characters before it. */
	function containing(registry, v) {
		const { lowerChar } = registry.rules;
		// Stryker disable next-line ConditionalExpression: building the index again gives the same one.
		if (!registry.longer) {
			let at = 0;
			const starts = [];
			const triggers = registry.variants.map((other) => {
				const trigger = other.tcps.map(lowerChar).join('');
				starts.push(at);
				at += trigger.length + SEPARATOR.length;
				return trigger;
			});
			registry.longer = { text: triggers.join(SEPARATOR), starts, found: new Map() };
		}
		const { text, starts, found } = registry.longer;
		const trigger = v.tcps.map(lowerChar).join('');
		let list = found.get(trigger);
		// Stryker disable next-line ConditionalExpression: searching again gives the same list.
		if (list) return list;
		list = [];
		let owner = 0;
		for (let at = text.indexOf(trigger); at !== -1; at = text.indexOf(trigger, at + 1)) {
			while (starts[owner + 1] <= at) owner += 1;
			const other = registry.variants[owner];
			if (other.tcps.length > v.tcps.length)
				list.push({ v: other, before: Array.from(text.slice(starts[owner], at)).length });
		}
		found.set(trigger, list);
		return list;
	}

	/**
	 * Keeps the letters under a hotstring's text while a longer one that covers it
	 * can still complete on them (matcher/longer_match.lua expected).
	 * @param {object} registry - From compile.
	 * @param {{v: object, cps: string[], from: number}} over - The hotstring, the
	 *   letters as typed, and where its trigger starts in them.
	 * @returns {object|null} The same record, or null.
	 */
	function whilePossible(registry, over) {
		const { lowerChar, isWordChar } = registry.rules;
		const possible = containing(registry, over.v).some(({ v, before }) => {
			const from = over.from - before;
			if (from < 0) return false;
			// A letter past the trigger compares with nothing: they differ.
			for (let k = 0; from + k < over.cps.length; k++) {
				const c = over.cps[from + k];
				if (v.mode === 'fold' ? lowerChar(c) !== v.tfold[k] : c !== v.tcps[k]) return false;
			}
			return !(v.word && isWordChar(over.cps[from - 1]));
		});
		return possible ? over : null;
	}

	// ====================================
	// ====================================
	// ======= 3/ The expander's state ====
	// ====================================
	// ====================================

	/**
	 * A new expander's state: the text so far and where its buffer starts. The
	 * `finalNoop` flag is set only when a final entry claims the text, so its
	 * absence is what « nothing claimed it » means. `over` holds the letters a
	 * longer hotstring can still complete: {v, cps, from, base, stable, origin},
	 * `base` being where they start in the text and `stable` how many of them it
	 * still shows.
	 */
	function newState() {
		return { text: [], start: 0, last: null, over: null };
	}

	/** What a trial may change of a state, to put it back (restore). */
	function snapshot(state) {
		const from = state.over ? state.over.base : state.start;
		const { start, finalNoop, over } = state;
		return { from, tail: state.text.slice(from), start, finalNoop, over };
	}

	/** Puts a state back as snapshot read it. */
	function restore(state, saved) {
		state.text.length = saved.from;
		for (const c of saved.tail) state.text.push(c);
		state.start = saved.start;
		state.finalNoop = saved.finalNoop;
		state.over = saved.over;
		state.last = null;
	}

	/**
	 * The net edit of an expansion on the letters it was matched on, its cascade
	 * included.
	 * @param {object} registry - From compile.
	 * @param {string[]} cps - The letters, the character just typed included.
	 * @param {object} sel - From select.
	 * @returns {{window: string[], stable: number, final: boolean, steps: number}}
	 */
	function edit(registry, cps, sel) {
		const c = cps[cps.length - 1];
		const terminator = sel.viaEnd ? c : null;
		const window = cps.slice(0, cps.length - sel.erase);
		const stable = window.length;
		for (const o of sel.v.ocps) window.push(o);
		if (terminator !== null) window.push(terminator);
		const run = runChain(registry, window, terminator, sel.v, stable);
		// A swallowed end character is carried through the chain, dropped once.
		if (terminator !== null && registry.consumed.has(c)) window.pop();
		return { window, stable: run.stable, final: run.last.final, steps: run.steps };
	}

	/**
	 * Matches a character against the letters under a shorter hotstring's text.
	 * @returns {object|null} What a longer one that covers it does to them, else null.
	 */
	function pressOver(registry, over, c, isEnd) {
		const cps = over.cps.concat(c);
		if (cps.length > registry.rules.bufferMaxChars) return null;
		const sel = select(registry, cps, isEnd, false);
		if (!sel || cps.length - sel.erase > over.from) return null;
		return { cps, sel, base: over.base, kept: over.stable };
	}

	/**
	 * Matches a character against the text itself.
	 * @returns {object|null} What it completes, or null.
	 */
	function pressText(registry, state, isEnd) {
		const claimed = state.finalNoop === true;
		state.finalNoop = false;
		const cps = state.text.slice(state.start);
		const sel = select(registry, cps, isEnd, claimed);
		if (!sel) return null;
		if (sel.noop) {
			state.finalNoop = !sel.viaEnd && sel.v.final;
			return null;
		}
		return { cps, sel, base: state.start, kept: Infinity };
	}

	/**
	 * Types one character, as the engine's on_char then apply_expansion do: the
	 * expansion and the cascade it starts are one net edit.
	 * @returns {object|null} The fire ({at, erased, variant, steps}), or null.
	 */
	function typeChar(registry, state, c) {
		const { text, over } = state;
		text.push(c);
		state.last = null;
		state.start = Math.max(state.start, text.length - registry.rules.bufferMaxChars);
		const isEnd = registry.endChars.has(c) || registry.consumed.has(c);
		const taken = over && pressOver(registry, over, c, isEnd);
		// While it is still possible, the letters go on under the shorter one's text.
		const held =
			over && !taken ? whilePossible(registry, { ...over, cps: over.cps.concat(c) }) : null;
		const found = taken || pressText(registry, state, isEnd);
		if (taken) state.finalNoop = false;
		state.over = held;
		if (!found) return null;

		const { cps, sel, base, kept } = found;
		const done = edit(registry, cps, sel);
		const stable = Math.min(done.stable, kept);
		const at = base + stable;
		text.splice(at);
		for (const o of done.window.slice(stable)) text.push(o);
		const { v } = sel;
		const erased = cps.slice(stable);
		state.last = { at, erased, previousStart: state.start, variant: v, steps: done.steps };
		// Something that fires on the shorter one's text only changes what is shown.
		state.over = held
			? { ...held, stable: Math.min(held.stable, at - held.base) }
			: whilePossible(registry, { v, cps, from: cps.length - sel.erase, base, stable, origin: {} });
		// A final_result expansion resets the buffer at a word boundary.
		if (done.final) state.start = text.length;
		return state.last;
	}

	/**
	 * Undoes the last fire by one Backspace: the typed text comes back.
	 * @returns {boolean} False when there was none.
	 */
	function undo(state) {
		const last = state.last;
		if (!last) return false;
		state.text.splice(last.at);
		for (const c of last.erased) state.text.push(c);
		state.start = last.previousStart;
		state.last = null;
		state.over = null;
		return true;
	}

	return Object.freeze({ runChain, newState, snapshot, restore, typeChar, undo });
})();

// Node (tests) reads the module through a vm context or require(). A page
// evaluates it as a classic script, where `module` does not exist.
if (typeof module === 'object' && module.exports) module.exports = LAYOUT_FORWARD_TYPING;
