// packages/analysis/analyzer/src/common/shortcut_typing/shortcut_typing.js

/**
 * ==============================================================================
 * MODULE: Typing With The Ergopti+ Shortcuts
 * DESCRIPTION:
 * Turns a clean text into the keystroke stream an Ergopti+ user types for it:
 * each part of the text that one of the user's hotstrings produces is replaced
 * by that hotstring's trigger (« c’est » by « c★ »), everything else is kept
 * as written. The one definition the Studio pages (the Comparer's « Typed with
 * the Ergopti+ shortcuts » corpus option) and the Node tests share; the
 * codegen reads its flag bits to write the catalogue it reads. No DOM, no fetch.
 * packages/analysis/analyzer/docs/layout-analysis.md, « Typed with the Ergopti+ shortcuts ».
 *
 * FEATURES & RATIONALE:
 * 1. The drivers' rules: the shared Lua engine's (hotstrings/engine/matcher)
 *    registration shapes (cased family, literal, strict), word boundary,
 *    auto and end-character paths, longest trigger first, the consumed magic
 *    key and the reset after a final_result expansion, so the forward
 *    expander here (expand) gives what a driver types back.
 * 2. Fewest keystrokes, deterministically: a dynamic programme over the text
 *    picks the replacements that save the most keystrokes, never overlapping,
 *    a strictly saving one only, the longest output first on a tie.
 * 3. Proven, not assumed: the chosen stream is replayed through expand as it
 *    is built. A replacement that would not give the text back is typed as
 *    written instead; a hotstring that fires on text typed as written (« ya »
 *    in Spanish) is undone by one Backspace, as the drivers allow, and counted
 *    (`undos`), so expand(stream, undos) always gives the text back.
 * 4. Only the user's hotstrings: the sections they enabled and their personal
 *    hotstrings, never the whole catalogue by default.
 * 5. The engine's cascade and collision priority: an expansion's text may
 *    complete further hotstrings (up to cascade_max_arrows, one net edit),
 *    triggers are arbitrated by priority (individual > section > file >
 *    source tier), then by length, and an entry that changes nothing (a mask)
 *    blocks the ones below it, as matcher/init.lua does.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var LAYOUT_SHORTCUT_TYPING = (function () {
	'use strict';

	// ====================================
	// ====================================
	// ======= 1/ Constants ===============
	// ====================================
	// ====================================

	// The magic key as hotstring data writes it (_shared/hotstrings/data/magic_key.json).
	const MARKER = '★';
	// One bit per flag of a catalogue entry, the codegen's compact form.
	const FLAGS = Object.freeze({ word: 1, auto: 2, caseSensitive: 4, strict: 8, final: 16 });
	// The engine's rolling buffer (matcher/init.lua BUFFER_MAX_CHARS).
	const BUFFER_MAX_CHARS = 256;
	const NBSP = ' ';
	const NNBSP = ' ';
	// The Ergopti Shift level of these signs is a no-break space and a sign
	// (core/text/engine/utils_core.lua UPPER_TRIGGERS): a trigger's capital form.
	const UPPER_TRIGGER_SIGNS = Object.freeze({
		"'": [NNBSP + '?', NBSP + '?'],
		',': [NNBSP + ':', NNBSP + ';', NBSP + ':', NBSP + ';'],
		'.': [NNBSP + ':', NBSP + ':']
	});
	// What an output may not hold to be text a typist sees (a key token, a line
	// or a tab press a key): such a hotstring is left out, and counted.
	const KEY_TOKEN = /[{}\n\t\r]/;
	// Where a personal hotstring comes from in the report.
	const PERSONAL_SOURCE = 'personal';
	// The bounds of hotstrings.cascade_max_arrows (matcher/init.lua
	// CASCADE_MIN_ARROWS and CASCADE_MAX_ARROWS): the expansions a chain may hold.
	const CASCADE_MIN_ARROWS = 1;
	const CASCADE_MAX_ARROWS = 10;

	/** A refusal with a stable code a page can word. */
	class ShortcutTypingError extends Error {
		constructor(code, message) {
			super(`shortcut_typing: ${code}: ${message}`);
			this.code = code;
		}
	}

	// ====================================
	// ====================================
	// ======= 2/ Case and word rules =====
	// ====================================
	// ====================================

	/** One code point's capital, kept when it has none of one code point. */
	function upperChar(c) {
		const u = c.toUpperCase();
		return Array.from(u).length === 1 ? u : c;
	}

	// The matcher folds every typed character: the few distinct ones are kept.
	const LOWER_CACHE = new Map();

	/**
	 * One code point's small letter, kept when it has none of one code point.
	 * @param {string} c - One code point.
	 * @returns {string} Its fold: itself where the fold is several code points.
	 */
	function lowerChar(c) {
		// A fold is one code point, so a cached one is never falsey.
		return LOWER_CACHE.get(c) || foldLower(c);
	}

	/** Folds one code point and keeps the fold for the next match. */
	function foldLower(c) {
		const l = c.toLowerCase();
		const folded = Array.from(l).length === 1 ? l : c;
		LOWER_CACHE.set(c, folded);
		return folded;
	}

	/** utils_core.lua trig_lower: each code point to its small letter. */
	function trigLower(s) {
		return Array.from(s, lowerChar).join('');
	}

	/** utils_core.lua trig_upper: every capital form of a trigger. */
	function trigUpper(s) {
		let results = [''];
		for (const c of s) {
			const forms = UPPER_TRIGGER_SIGNS[c] || [upperChar(c)];
			const next = [];
			for (const r of results) for (const f of forms) next.push(r + f);
			results = next;
		}
		return results;
	}

	/**
	 * utils_core.lua trig_title: the first code point's capitals, the rest small.
	 * `s` is the lower form of a non-empty trigger, so it always has a first code
	 * point.
	 */
	function trigTitle(s) {
		const cps = Array.from(s);
		const rest = trigLower(cps.slice(1).join(''));
		return trigUpper(cps[0]).map((first) => first + rest);
	}

	/** utils_core.lua repl_upper. */
	function replUpper(s) {
		return Array.from(s, upperChar).join('');
	}

	/** utils_core.lua repl_title: the first code point's capital (outputs are non-empty). */
	function replTitle(s) {
		const cps = Array.from(s);
		return upperChar(cps[0]) + cps.slice(1).join('');
	}

	/**
	 * utils_core.lua HOTSTRING_QUOTE_WORD_BOUNDARIES: the curly quotes and the
	 * typographic apostrophe, the French opening guillemet, the two no-break spaces
	 * and the other languages' opening quotes open a word.
	 */
	const QUOTE_WORD_BOUNDARIES = new Set(
		'\u201C\u201D\u00AB\u00A0\u202F\u2018\u2019\u201A\u201E\u2039\u300C\u300E\u00BB\u203A'
	);

	/**
	 * utils_core.lua is_hotstring_word_char: an is_word trigger fires only
	 * after a character that is not one of these. Every other non-ASCII code point
	 * counts, the apostrophe ’ and the magic key included, as on macOS and Linux.
	 */
	function isWordChar(c) {
		if (!c || QUOTE_WORD_BOUNDARIES.has(c)) return false;
		if (c.codePointAt(0) > 127) return true;
		return c === '@' || /^[A-Za-z0-9_]$/.test(c);
	}

	// ====================================
	// ====================================
	// ======= 3/ Hotstrings ==============
	// ====================================
	// ====================================

	/**
	 * Checks one hotstring and gives it the engine's field names.
	 * @param {object} raw - {trigger, output, is_word?, auto_expand?,
	 *   is_case_sensitive?, is_case_sensitive_strict?, final_result?}.
	 * @param {string} source - Its section id, or « personal ».
	 * @param {number} priority - Its resolved collision priority.
	 * @returns {object} The mapping.
	 * @throws {ShortcutTypingError} On a trigger or output that is not a non-empty string,
	 *   or a priority that is not a number.
	 */
	function mapping(raw, source, priority) {
		if (!raw || typeof raw.trigger !== 'string' || raw.trigger === '')
			throw new ShortcutTypingError('trigger_invalid', `${source} has a hotstring without trigger`);
		if (typeof raw.output !== 'string' || raw.output === '')
			throw new ShortcutTypingError('output_invalid', `${source} ${raw.trigger} has no output`);
		if (!Number.isFinite(priority))
			throw new ShortcutTypingError('priority_invalid', `${source} ${raw.trigger} has no priority`);
		return {
			trigger: raw.trigger,
			output: raw.output,
			priority,
			is_word: raw.is_word === true,
			auto_expand: raw.auto_expand === true,
			is_case_sensitive: raw.is_case_sensitive === true,
			is_case_sensitive_strict: raw.is_case_sensitive_strict === true,
			final_result: raw.final_result === true,
			source
		};
	}

	/**
	 * The hotstrings of the enabled catalogue sections, in catalogue order.
	 * @param {object} catalogue - LAYOUT_HOTSTRING_CATALOGUE.
	 * @param {string[]} enabled - Section ids (« group.section ») the user enabled.
	 * @returns {object[]} Mappings.
	 * @throws {ShortcutTypingError} On a section the catalogue does not have.
	 */
	function catalogueMappings(catalogue, enabled) {
		const wanted = new Set(enabled);
		const known = new Set(catalogue.sections.map((s) => s.id));
		for (const id of wanted)
			if (!known.has(id)) throw new ShortcutTypingError('section_unknown', `no section ${id}`);
		const out = [];
		for (const section of catalogue.sections) {
			if (!wanted.has(section.id)) continue;
			for (const [trigger, output, bits, own] of section.entries)
				out.push(
					mapping(
						{
							trigger,
							output,
							is_word: (bits & FLAGS.word) !== 0,
							auto_expand: (bits & FLAGS.auto) !== 0,
							is_case_sensitive: (bits & FLAGS.caseSensitive) !== 0,
							is_case_sensitive_strict: (bits & FLAGS.strict) !== 0,
							final_result: (bits & FLAGS.final) !== 0
						},
						section.id,
						// individual > section (file, source tier) as the codegen resolved them
						typeof own === 'number' ? own : section.priority
					)
				);
		}
		return out;
	}

	/**
	 * The user's personal hotstrings, as their host sends them.
	 * @param {object[]} list - Raw mappings, each with an optional own `priority`.
	 * @param {{personal: number}} tiers - The source tiers (catalogue.priority_tiers):
	 *   a personal hotstring without its own priority takes the personal tier.
	 * @returns {object[]} Mappings.
	 */
	function personalMappings(list, tiers) {
		if (!Array.isArray(list))
			throw new ShortcutTypingError('personal_invalid', 'personal hotstrings must be a list');
		if (!tiers || typeof tiers.personal !== 'number')
			throw new ShortcutTypingError('tiers_missing', 'personalMappings needs the priority tiers');
		return list.map((raw) =>
			mapping(
				raw,
				PERSONAL_SOURCE,
				typeof raw.priority === 'number' ? raw.priority : tiers.personal
			)
		);
	}

	/** One registered variant, as the matcher compares it. */
	function variant(m, trigger, output, mode, seq, composed) {
		const tcps = Array.from(trigger);
		return {
			trigger,
			tcps,
			tfold: mode === 'fold' ? tcps.map(lowerChar) : null,
			output,
			ocps: Array.from(output),
			mode,
			word: m.is_word,
			auto: m.auto_expand,
			final: m.final_result,
			priority: m.priority,
			source: m.source,
			base: m.trigger,
			seq,
			composed
		};
	}

	/**
	 * Registers the hotstrings as the shared engine does (load_mappings): strict
	 * compares exactly, is_case_sensitive folds the case and types the output
	 * as written, any other gives its small, Title and capital forms with the
	 * output conformed; a trigger with an inner space also with each no-break
	 * space. A hotstring that presses a key is left out (`skipped`).
	 * @param {object[]} mappings - catalogueMappings and personalMappings, in order.
	 * @param {{terminators: Array<{chars: string[], consume: boolean}>,
	 *   cascadeMaxArrows: number}} options - The enabled end characters, each
	 *   slot swallowing its character or keeping it (the catalogue's defaults,
	 *   or the user's own), and hotstrings.cascade_max_arrows (1 = no cascade).
	 * @returns {object} The registry expand and toTyped read.
	 * @throws {ShortcutTypingError} On missing end characters or a cascade bound
	 *   that is not a whole number from 1 to 10.
	 */
	function compile(mappings, options) {
		if (!options || !Array.isArray(options.terminators))
			throw new ShortcutTypingError('terminators_missing', 'compile needs the end characters');
		const maxArrows = options.cascadeMaxArrows;
		if (
			!Number.isInteger(maxArrows) ||
			maxArrows < CASCADE_MIN_ARROWS ||
			maxArrows > CASCADE_MAX_ARROWS
		)
			throw new ShortcutTypingError(
				'cascade_invalid',
				`cascadeMaxArrows must be a whole number from ${CASCADE_MIN_ARROWS} to ${CASCADE_MAX_ARROWS}`
			);
		const endChars = new Set();
		const consumed = new Set();
		for (const slot of options.terminators)
			for (const c of slot.chars) (slot.consume ? consumed : endChars).add(c);
		const variants = [];
		const skipped = [];
		// A variant's sequence is its place in the registry, composed variants
		// included: the sorts fall back on it, so the first mapping written wins a
		// tie even against a chain added later.
		const add = (m, trigger, output, mode) => {
			variants.push(variant(m, trigger, output, mode, variants.length, false));
			if (trigger.charAt(0) !== ' ' && trigger.charAt(0) !== NBSP && trigger.charAt(0) !== NNBSP)
				if (trigger.includes(' ')) {
					variants.push(
						variant(m, trigger.split(' ').join(NBSP), output, mode, variants.length, false)
					);
					variants.push(
						variant(m, trigger.split(' ').join(NNBSP), output, mode, variants.length, false)
					);
				}
		};
		for (const m of mappings) {
			if (KEY_TOKEN.test(m.output)) {
				skipped.push(m);
				continue;
			}
			if (m.is_case_sensitive_strict) add(m, m.trigger, m.output, 'exact');
			else if (m.is_case_sensitive) add(m, m.trigger, m.output, 'fold');
			else {
				const lower = trigLower(m.trigger);
				add(m, lower, m.output, 'exact');
				const titles = trigTitle(lower);
				for (const t of titles) if (t !== lower) add(m, t, replTitle(m.output), 'exact');
				// The lower form is always one of the Title forms, so an upper form that
				// is already there is the lower one.
				for (const u of trigUpper(lower))
					if (!titles.includes(u)) add(m, u, replUpper(m.output), 'exact');
			}
		}
		// The matcher's buckets: by the trigger's last code point (folded),
		// higher collision priority first, then longest, then registration order
		// (matcher/init.lua: priority is primary, length arbitrates a tie).
		const byTail = new Map();
		// The final end-character entries alone: the only ones that can hold an
		// immediate entry back (matcher/init.lua final_end_outranks), so that scan
		// never walks a bucket nor examines an entry that cannot wait for a
		// character.
		const byTailFinal = new Map();
		// The inverse's: by the output's first two code points (one for a
		// one-character output), longest output first, then priority, then
		// registration order.
		const byOutput = new Map();
		const push = (map, key, v) => {
			if (!map.has(key)) map.set(key, []);
			map.get(key).push(v);
		};
		const outputKey = (v) => v.ocps.slice(0, 2).join('');
		for (const v of variants) {
			const tail = lowerChar(v.tcps[v.tcps.length - 1]);
			push(byTail, tail, v);
			if (v.final && !v.auto) push(byTailFinal, tail, v);
			push(byOutput, outputKey(v), v);
		}
		// These buckets are filled in sequence order, and the sort is stable: a tie
		// keeps the mapping written first.
		for (const list of byTail.values())
			list.sort((a, b) => b.priority - a.priority || b.tcps.length - a.tcps.length);
		// The character that completes a trigger without staying in the text: the
		// magic key when it is one, else the first the user's slots swallow.
		const consumeChar = consumed.has(MARKER) ? MARKER : (consumed.values().next().value ?? null);
		const registry = {
			variants,
			byTail,
			byTailFinal,
			byOutput,
			endChars,
			consumed,
			consumeChar,
			skipped,
			maxArrows
		};
		addCascaded(registry, push, outputKey);
		for (const list of byOutput.values())
			list.sort(
				(a, b) => b.ocps.length - a.ocps.length || b.priority - a.priority || a.seq - b.seq
			);
		return registry;
	}

	/**
	 * Registers, beside each hotstring, what its expansion becomes once the
	 * cascade has run on it alone (« a » giving « b », « b » giving « c »: the
	 * trigger of « a » types « c »), so the planner can find a trigger whose net
	 * output is the wanted text. The chain is tried on the output by itself, and
	 * the real stream proves it again where it is used (toTyped), so a chain that
	 * reaches into the text before it is simply typed as written.
	 */
	function addCascaded(registry, push, outputKey) {
		// An end-character step carries a character that completes it: which one is
		// irrelevant, the next step strips it before matching.
		const endChar = registry.endChars.values().next().value;
		const composed = [];
		for (const v of registry.variants) {
			// A final entry never starts a chain (runChain stops on it), and an
			// end-character entry has no step to try without an end character: it
			// would leave one in the window that no match can read.
			if (!v.auto && endChar === undefined) continue;
			const terminator = v.auto ? null : endChar;
			const window = v.ocps.slice();
			if (terminator !== null) window.push(terminator);
			runChain(registry, window, terminator, v, window.length);
			if (terminator !== null) window.pop();
			// A chain that stopped after its first step, or that gives the output
			// back unchanged, has no net output to advertise.
			if (window.join('') === v.output) continue;
			const origin = {
				is_word: v.word,
				auto_expand: v.auto,
				final_result: v.final,
				priority: v.priority,
				source: v.source,
				trigger: v.base
			};
			composed.push(variant(origin, v.trigger, window.join(''), v.mode, v.seq, true));
		}
		for (const v of composed) {
			registry.variants.push(v);
			push(registry.byOutput, outputKey(v), v);
		}
	}

	// ====================================
	// ====================================
	// ======= 4/ Forward expansion =======
	// ====================================
	// ====================================

	/** Whether a variant's trigger ends the buffer at `end`, its boundary kept. */
	function tailMatches(v, text, start, end) {
		const n = v.tcps.length;
		const from = end - n;
		if (from < start) return false;
		for (let k = 0; k < n; k++) {
			const b = text[from + k];
			if (v.mode === 'fold' ? lowerChar(b) !== v.tfold[k] : b !== v.tcps[k]) return false;
		}
		// The start of the buffer is a word boundary (a text start, or a reset).
		return !(v.word && from > start && isWordChar(text[from - 1]));
	}

	/** Whether the typed trigger already is the variant's output (it changes nothing). */
	function typedIs(v, text, end) {
		const from = end - v.tcps.length;
		for (let k = 0; k < v.ocps.length; k++) if (text[from + k] !== v.ocps[k]) return false;
		return true;
	}

	/**
	 * The first variant of a path ending the buffer at `end`, in the matcher's
	 * order (priority, then longest). A variant whose output is the text it
	 * would replace is a mask: it wins with no edit and nothing below it fires
	 * (best_match_at).
	 * @returns {{v: object, noop: boolean}|null}
	 */
	function matchAt(registry, text, start, end, auto) {
		if (end <= start) return null;
		const bucket = registry.byTail.get(lowerChar(text[end - 1]));
		if (!bucket) return null;
		for (const v of bucket) {
			if (v.auto !== auto || !tailMatches(v, text, start, end)) continue;
			return { v, noop: v.ocps.length === v.tcps.length && typedIs(v, text, end) };
		}
		return null;
	}

	/**
	 * Whether a final end-character entry holds an immediate candidate back: the
	 * auto entry would fire on the last letter, before the end character that
	 * the final entry of strictly higher priority, of any length, is waiting for
	 * (matcher/init.lua final_end_outranks).
	 */
	function finalEndOutranks(registry, text, start, end, autoV) {
		const bucket = registry.byTailFinal.get(lowerChar(text[end - 1]));
		if (!bucket) return false;
		for (const v of bucket)
			if (v.priority > autoV.priority && tailMatches(v, text, start, end)) return true;
		return false;
	}

	/**
	 * What the matcher fires after the last character of the buffer
	 * (matcher/init.lua select_match): the immediate path, or an end character's
	 * path, the higher priority then the strictly longer trigger winning
	 * (matcher/init.lua end_beats_auto).
	 * @param {object} registry - From compile.
	 * @param {string[]} text - The buffer, its last element the character just typed.
	 * @param {number} start - Where the buffer starts.
	 * @param {boolean} isTerminator - Whether that character is an end character.
	 * @param {boolean} claimed - Whether a final entry that changed nothing claims
	 *   the text, so no end-character path may fire.
	 * @returns {{v: object, viaEnd: boolean, erase: number}|{noop: true}|null}
	 */
	function select(registry, text, start, isTerminator, claimed) {
		const len = text.length;
		let auto = matchAt(registry, text, start, len, true);
		if (auto && finalEndOutranks(registry, text, start, len, auto.v)) auto = null;
		let end = null;
		let stripped = 0;
		if (isTerminator && !claimed) {
			const c = text[len - 1];
			let body = len - 1;
			// The French « : » and « ; » come after a no-break space that is not
			// part of the trigger.
			if ((c === ':' || c === ';') && (text[body - 1] === NBSP || text[body - 1] === NNBSP)) {
				body -= 1;
				stripped = 1;
			}
			end = matchAt(registry, text, start, body, false);
		}
		// A mask (an entry that changes nothing) wins with no edit; only an
		// immediate final one claims its text against the next end character.
		if (end && (!auto || endBeatsAuto(end.v, auto.v))) {
			if (end.noop) return null;
			return { v: end.v, viaEnd: true, erase: end.v.tcps.length + stripped + 1 };
		}
		if (auto) {
			if (auto.noop) return auto.v.final ? { noop: true } : null;
			return { v: auto.v, viaEnd: false, erase: auto.v.tcps.length };
		}
		return null;
	}

	/**
	 * Whether an end-character winner beats the immediate one: a strictly higher
	 * priority, or an equal one and a strictly longer trigger (matcher/init.lua
	 * end_beats_auto).
	 */
	function endBeatsAuto(endV, autoV) {
		// One expression, so no branch re-tests an inequality its guard implies.
		return (
			endV.priority > autoV.priority ||
			(endV.priority === autoV.priority && endV.tcps.length > autoV.tcps.length)
		);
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
			const key = trigLower(v.trigger);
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
			const next = select(registry, window, 0, terminator !== null, false);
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

	/**
	 * A new expander's state: the text so far and where its buffer starts. The
	 * `finalNoop` flag is set only when a final entry claims the text, so its
	 * absence is what « nothing claimed it » means.
	 */
	function newState() {
		return { text: [], start: 0, last: null };
	}

	/**
	 * Types one character, as the engine's on_char then apply_expansion do: the
	 * expansion and the cascade it starts are one net edit.
	 * @returns {object|null} The fire ({at, erased, variant, steps}), or null.
	 */
	function typeChar(registry, state, c) {
		const text = state.text;
		text.push(c);
		state.last = null;
		state.start = Math.max(state.start, text.length - BUFFER_MAX_CHARS);
		const claimed = state.finalNoop === true;
		state.finalNoop = false;
		const isEnd = registry.endChars.has(c) || registry.consumed.has(c);
		const sel = select(registry, text, state.start, isEnd, claimed);
		if (sel && sel.noop) state.finalNoop = true;
		if (!sel || sel.noop) return null;
		// The chain runs on a copy of the buffer: one net edit reaches the text.
		const window = text.slice(state.start);
		const original = window.slice();
		const terminator = sel.viaEnd ? c : null;
		window.splice(window.length - sel.erase);
		const stable = window.length;
		for (const o of sel.v.ocps) window.push(o);
		if (terminator !== null) window.push(terminator);
		const run = runChain(registry, window, terminator, sel.v, stable);
		// A swallowed end character is carried through the chain, dropped once.
		if (terminator !== null && registry.consumed.has(c)) window.pop();
		const at = state.start + run.stable;
		const erased = original.slice(run.stable);
		text.splice(at);
		for (const o of window.slice(run.stable)) text.push(o);
		state.last = { at, erased, previousStart: state.start, variant: sel.v, steps: run.steps };
		// A final_result expansion resets the buffer at a word boundary.
		if (run.last.final) state.start = text.length;
		return state.last;
	}

	/** Undoes the last fire by one Backspace: the typed text comes back. */
	function undo(state) {
		const last = state.last;
		if (!last) throw new ShortcutTypingError('undo_without_fire', 'nothing to undo');
		state.text.splice(last.at);
		for (const c of last.erased) state.text.push(c);
		state.start = last.previousStart;
		state.last = null;
	}

	/**
	 * Types a stream through the hotstrings, as a driver does.
	 * @param {string} stream - The characters typed.
	 * @param {object} registry - From compile.
	 * @param {number[]} [undos] - Indexes of the stream's characters after
	 *   which one Backspace undoes the expansion that character fired.
	 * @returns {string} The text the application receives.
	 * @throws {ShortcutTypingError} On an undo after a character that fired nothing.
	 */
	function expand(stream, registry, undos) {
		const after = new Set(undos);
		const state = newState();
		Array.from(stream).forEach((c, i) => {
			typeChar(registry, state, c);
			if (after.has(i)) undo(state);
		});
		return state.text.join('');
	}

	// ====================================
	// ====================================
	// ======= 5/ Clean text to keys ======
	// ====================================
	// ====================================

	/**
	 * Every replacement that may start at `i`: its variant, the keys typed and
	 * how far into the text it reaches (an end character it is typed with
	 * included).
	 */
	function* candidatesAt(registry, clean, i) {
		const list = registry.byOutput.get(clean[i] + clean[i + 1]);
		if (!list) return;
		for (const v of list) {
			const n = v.ocps.length;
			let same = true;
			for (let k = 0; k < n && same; k++) same = clean[i + k] === v.ocps[k];
			if (!same) continue;
			// The variant the engine fires, and the keys the typist presses to get
			// there: the trigger, then the character that ends it or the one a slot
			// swallows.
			let typed;
			let reach = i + n;
			if (v.auto) typed = v.tcps;
			else if (registry.endChars.has(clean[i + n])) {
				typed = v.tcps.concat([clean[i + n]]);
				reach += 1;
			} else if (registry.consumeChar !== null) typed = v.tcps.concat([registry.consumeChar]);
			else continue;
			// The keys pressed against the characters they stand for: a swallowed
			// end character is a key the text does not have, so it costs one.
			yield { variant: v, typed, reach, saving: reach - i - typed.length };
		}
	}

	/** The replacements that save the most keystrokes in all (backward DP). */
	function plan(registry, clean) {
		const n = clean.length;
		const best = new Float64Array(n + 1);
		const choice = [];
		for (let i = n - 1; i >= 0; i--) {
			best[i] = best[i + 1];
			for (const c of candidatesAt(registry, clean, i)) {
				const total = c.saving + best[c.reach];
				if (total > best[i]) {
					best[i] = total;
					choice[i] = c;
				}
			}
		}
		return choice;
	}

	/** Whether the state's text is the clean text up to `upto`, from `from` on. */
	function agrees(state, clean, from, upto) {
		const text = state.text;
		if (text.length !== upto) return false;
		for (let k = from; k < upto; k++) if (text[k] !== clean[k]) return false;
		return true;
	}

	/**
	 * The triggers a text or a word list used, ranked: those saving the most
	 * keystrokes first, then those used the most, ties in the trigger's own order
	 * (code units, so the list a page shows does not depend on its locale).
	 * @param {Map<string, object>} uses - The entries, by source, trigger and output.
	 * @returns {object[]} The same entries, ranked.
	 */
	function rankTriggers(uses) {
		const entries = Array.from(uses.values());
		const ranked = new Map(
			Array.from(new Set(entries.map((use) => use.trigger)))
				.sort()
				.map((trigger, index) => [trigger, index])
		);
		return entries.sort(
			(a, b) =>
				b.saved - a.saved || b.count - a.count || ranked.get(a.trigger) - ranked.get(b.trigger)
		);
	}

	/**
	 * Types a candidate's keys on the live state: every key before the last has to
	 * fire nothing, and the last one has to fire and give the text back.
	 * @param {object} registry - From compile.
	 * @param {object} state - The expander's state, edited in place.
	 * @param {string[]} clean - The clean text, by code point.
	 * @param {{typed: string[], reach: number}} candidate - From candidatesAt.
	 * @returns {boolean} Whether typing those keys gives the text back.
	 */
	function proves(registry, state, clean, candidate) {
		const keys = candidate.typed;
		for (const key of keys.slice(0, -1)) if (typeChar(registry, state, key) !== null) return false;
		const fire = typeChar(registry, state, keys[keys.length - 1]);
		return fire !== null && agrees(state, clean, fire.at, candidate.reach);
	}

	/**
	 * The keys an Ergopti+ user types for a clean text with these hotstrings.
	 * @param {string} text - The clean text.
	 * @param {object} registry - From compile.
	 * @returns {{typed: string, undos: number[], report: object}} The stream,
	 *   the characters after which one Backspace undoes an unwanted expansion,
	 *   and what changed: {characters, keystrokes, saved, undos, replaced,
	 *   triggers: [{trigger, output, source, count, saved}] most used first,
	 *   skipped}.
	 */
	function toTyped(text, registry) {
		if (typeof text !== 'string')
			throw new ShortcutTypingError('text_invalid', 'text must be a string');
		const clean = Array.from(text);
		const choice = plan(registry, clean);
		const state = newState();
		const typed = [];
		const undos = [];
		const uses = new Map();

		// One character typed as written; an expansion it fires that changes the
		// text is undone at once.
		const verbatim = (p) => {
			typed.push(clean[p]);
			const fire = typeChar(registry, state, clean[p]);
			if (fire && !agrees(state, clean, fire.at, p + 1)) {
				undo(state);
				undos.push(typed.length - 1);
			}
		};

		let i = 0;
		while (i < clean.length) {
			const c = choice[i];
			if (!c) {
				verbatim(i);
				i += 1;
				continue;
			}
			// Tried on a copy of the buffer's window: a replacement that does not
			// give the text back is typed as written instead.
			const savedLength = state.text.length;
			const savedStart = state.start;
			const savedNoop = state.finalNoop;
			const ok = proves(registry, state, clean, c);
			if (ok) {
				for (const key of c.typed) typed.push(key);
				const v = c.variant;
				const id = `${v.source}\u0000${v.trigger}\u0000${v.output}`;
				const use = uses.get(id) || {
					trigger: v.trigger,
					output: v.output,
					source: v.source,
					count: 0,
					saved: 0
				};
				use.count += 1;
				use.saved += c.saving;
				uses.set(id, use);
				i = c.reach;
				continue;
			}
			// The trial may have fired and erased characters the stream had already
			// typed: put them back as a driver undoes it (one Backspace for the whole
			// expansion), then drop the keys typed after that fire.
			if (state.last) undo(state);
			state.text.length = savedLength;
			state.start = savedStart;
			state.finalNoop = savedNoop;
			state.last = null;
			verbatim(i);
			i += 1;
		}
		const triggers = rankTriggers(uses);
		const replaced = triggers.reduce((sum, t) => sum + t.count, 0);
		return {
			typed: typed.join(''),
			undos,
			report: {
				characters: clean.length,
				keystrokes: typed.length + undos.length,
				saved: clean.length - typed.length - undos.length,
				undos: undos.length,
				replaced,
				triggers,
				skipped: registry.skipped.length
			}
		};
	}

	// ====================================
	// ====================================
	// ======= 5b/ Word lists =============
	// ====================================
	// ====================================

	// A line of a word-frequency list: « word count » (the codegen counts the
	// tables with this very rule).
	const WORD_LINE = /^(\S+) ([1-9][0-9]*)$/;

	/**
	 * The entries of a word-frequency list.
	 * @param {string} text - The list (sourceText's), one « word count » per line.
	 * @returns {Array<{word: string, count: number, line: number}>} Its words,
	 *   in order; blank lines are skipped.
	 * @throws {ShortcutTypingError} word_list_line on a line that is not « word count ».
	 */
	function parseWordList(text) {
		const entries = [];
		text.split('\n').forEach((line, index) => {
			if (line.trim() === '') return;
			const match = WORD_LINE.exec(line);
			if (!match) throw new ShortcutTypingError('word_list_line', `line ${index + 1}`);
			entries.push({ word: match[1], count: Number(match[2]), line: index + 1 });
		});
		return entries;
	}

	/**
	 * A word list typed with the shortcuts: each word is typed alone, followed
	 * by the space that ends it in running text (a trigger that waits for an
	 * end character gets it), as often as the list says. Its n-grams stay
	 * inside the word, as the list's own tables do (the space at its ends is
	 * the neighbour's), and the report is the sum of every word's, weighted.
	 * @param {Array<{word: string, count: number}>} entries - parseWordList's.
	 * @param {object} registry - From compile.
	 * @returns {{ngrams: {chars: object, bigrams: object, trigrams: object},
	 *   report: object}} The counts of the keys typed (the stream writing the
	 *   magic key ★) and the report, as toTyped's. A word whose expansion
	 *   carries the space itself (« où » typed « ,x ») types none after it.
	 */
	function toTypedWords(entries, registry) {
		const chars = {};
		const bigrams = {};
		const trigrams = {};
		const add = (table, key, n) => {
			table[key] = (table[key] || 0) + n;
		};
		const total = { characters: 0, keystrokes: 0, saved: 0, undos: 0, replaced: 0 };
		const uses = new Map();
		for (const { word, count } of entries) {
			const out = toTyped(word + ' ', registry);
			const cells = Array.from(' ' + out.typed);
			for (let i = 1; i < cells.length; i++) add(chars, cells[i], count);
			for (let i = 0; i + 1 < cells.length; i++) add(bigrams, cells[i] + cells[i + 1], count);
			for (let i = 0; i + 2 < cells.length; i++)
				add(trigrams, cells[i] + cells[i + 1] + cells[i + 2], count);
			const r = out.report;
			for (const key of Object.keys(total)) total[key] += r[key] * count;
			for (const t of r.triggers) {
				const id = `${t.source}\u0000${t.trigger}\u0000${t.output}`;
				const use = uses.get(id) || Object.assign({}, t, { count: 0, saved: 0 });
				use.count += t.count * count;
				use.saved += t.saved * count;
				uses.set(id, use);
			}
		}
		const triggers = rankTriggers(uses);
		return {
			ngrams: { chars, bigrams, trigrams },
			report: Object.assign(total, { triggers, skipped: registry.skipped.length })
		};
	}

	/**
	 * One transform job, the unit the Studio runs off the page's thread
	 * (shortcut_typing_worker.js) or on it where workers cannot start: a text
	 * or a word list typed with the given hotstrings.
	 * @param {{text: string, wordList: boolean, mappings: object[], options:
	 *   {terminators: object[], cascadeMaxArrows: number}}} job - What to type
	 *   and with which hotstrings (the mappings catalogueMappings and
	 *   personalMappings gave, structured-clone safe).
	 * @param {function(string): object} countNgrams - The engine's
	 *   ngramsFromText (the module has no engine of its own).
	 * @returns {{ngrams: object, plain: object, report: object}} As toTyped and
	 *   toTypedWords, with `plain`, the counts of the same text typed as written
	 *   by the same rule (a word list's words each followed by its space), which
	 *   a layout's presses saved are measured against.
	 */
	function run(job, countNgrams) {
		const registry = compile(job.mappings, job.options);
		if (job.wordList) {
			const entries = parseWordList(job.text);
			const out = toTypedWords(entries, registry);
			const plain = toTypedWords(entries, compile([], job.options)).ngrams;
			return { ngrams: out.ngrams, plain, report: out.report };
		}
		const out = toTyped(job.text, registry);
		return { ngrams: countNgrams(out.typed), plain: countNgrams(job.text), report: out.report };
	}

	// ====================================
	// ====================================
	// ======= 6/ Magic key per layout ====
	// ====================================
	// ====================================

	/**
	 * The magic key's character on a layout (magic_key.json): a family's
	 * default when every key it names types its character on the base level,
	 * else the fallback (the configured default, ★).
	 * @param {function(string): (string|null)} baseOf - KeyboardEvent.code → base character.
	 * @param {{families: object[], fallback: string}} magicKey - LAYOUT_HOTSTRING_CATALOGUE.magic_key.
	 * @returns {string} The character the layout types the magic key with.
	 */
	function layoutMagicChar(baseOf, magicKey) {
		for (const family of magicKey.families)
			if (Object.entries(family.base).every(([code, c]) => baseOf(code) === c))
				return family.default_char;
		return magicKey.fallback;
	}

	/**
	 * The tables with the magic key typed as `char` (the stream writes ★).
	 * @param {{chars: object, bigrams: object, trigrams: object}} tables - Counts.
	 * @param {string} char - layoutMagicChar's.
	 * @returns {object} The same tables when `char` is ★, else renamed copies.
	 */
	function withMagicChar(tables, char) {
		if (char === MARKER) return tables;
		const rename = (table) => {
			const out = {};
			for (const [key, n] of Object.entries(table || {})) {
				const k = key.split(MARKER).join(char);
				out[k] = (out[k] || 0) + n;
			}
			return out;
		};
		return Object.assign({}, tables, {
			chars: rename(tables.chars),
			bigrams: rename(tables.bigrams),
			trigrams: rename(tables.trigrams)
		});
	}

	// ====================================
	// ====================================
	// ======= 7/ Built-in corpus text ====
	// ====================================
	// ====================================

	// The two-character spellings the old KLA conversion wrote for an accented letter.
	const DEAD_KEY_PAIRS = Object.freeze({
		'^': { a: 'â', e: 'ê', i: 'î', o: 'ô', u: 'û', A: 'Â', E: 'Ê', I: 'Î', O: 'Ô', U: 'Û' },
		'¨': { a: 'ä', e: 'ë', i: 'ï', o: 'ö', u: 'ü', y: 'ÿ', A: 'Ä', E: 'Ë', I: 'Ï', O: 'Ö', U: 'Ü' }
	});

	/** Turns those spellings (^e, ¨i) back into the accented letter. */
	function restoreDeadKeyPairs(text) {
		return text.replace(
			/([\^¨])([A-Za-z])/g,
			(pair, mark, letter) => DEAD_KEY_PAIRS[mark][letter] || pair
		);
	}

	/**
	 * The text of a built-in corpus file as the engine counts it: without its
	 * byte order marks, its dead-key pairs restored, a Leipzig file's sentence
	 * numbers and a tab-separated file's other columns dropped. The codegen
	 * counts the tables from this very text (corpusText).
	 * @param {string} raw - The file.
	 * @param {{id: string, format?: string, restore_dead_key_pairs?: boolean,
	 *   strip_sentence_numbers?: boolean, tsv_text_column?: number}} spec - Its corpora.json entry.
	 * @returns {string} The text.
	 * @throws {ShortcutTypingError} On a tab-separated file without its column.
	 */
	function sourceText(raw, spec) {
		let text = raw.replace(/﻿/g, '');
		if (spec.restore_dead_key_pairs) text = restoreDeadKeyPairs(text);
		// A Leipzig sentence file numbers its lines: « 12<TAB>sentence ».
		if (spec.strip_sentence_numbers) text = text.replace(/^\d+\t/gm, '');
		if (spec.format === 'tsv') {
			if (!Number.isInteger(spec.tsv_text_column))
				throw new ShortcutTypingError('tsv_column', `${spec.id} needs tsv_text_column`);
			text = text
				.split('\n')
				.filter((line) => line !== '')
				.map((line) => {
					const cell = line.split('\t')[spec.tsv_text_column];
					if (cell === undefined)
						throw new ShortcutTypingError('tsv_line', `${spec.id} has a short line`);
					return cell;
				})
				.join('\n');
		}
		return text;
	}

	return Object.freeze({
		MARKER,
		FLAGS,
		CASCADE_MIN_ARROWS,
		CASCADE_MAX_ARROWS,
		PERSONAL_SOURCE,
		ShortcutTypingError,
		QUOTE_WORD_BOUNDARIES,
		isWordChar,
		catalogueMappings,
		personalMappings,
		compile,
		expand,
		toTyped,
		parseWordList,
		toTypedWords,
		run,
		layoutMagicChar,
		withMagicChar,
		restoreDeadKeyPairs,
		sourceText
	});
})();

// Node (tests, codegen) reads the module through a vm context or require(). A
// page evaluates it as a classic script, where `module` does not exist.
if (typeof module === 'object' && module.exports) module.exports = LAYOUT_SHORTCUT_TYPING;
