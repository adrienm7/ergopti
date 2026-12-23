// packages/features/hotstrings-web/src/web/matcher.ts

/**
 * The hotstring matcher: given the text before the caret and the key just
 * typed, it says which hotstring fires and the edit that applies it.
 *
 * It follows Ergopti's shared matcher (apps/ergoptia/src/_shared/hotstrings/
 * engine/matcher/init.lua and core/text/engine/utils_core.lua):
 * 1. Two paths. An `immediate` trigger fires on its own last character; any
 *    other waits for its key, and the body it matches excludes that key. When
 *    both fire, the end-key trigger wins on a higher `priority`, or at equal
 *    priority only when it is strictly longer (matcher.end_beats_auto).
 * 2. The higher `priority` first, then the longest trigger, then the first
 *    listed (maintainer decision 2026-12-04, the shared vectors.json).
 * 3. Case: strict compares exactly; the default conforms the output to a lower,
 *    Title or UPPER typed trigger and fires nothing on another casing; the
 *    literal mode (`conformCase: false`) folds and keeps the output verbatim.
 * 4. Word start: the character before the trigger must not be a word character
 *    (ASCII letter, digit, `_`, `@`, or any non-ASCII character, the magic key
 *    included); the start of `before` is a word start.
 * 5. An output equal to what was typed wins its place and changes nothing: it
 *    masks every lower rule (`iraqi` over `qi`), as in the three drivers.
 * 6. French typography: a no-break or narrow no-break space between a trigger
 *    and a typed `:` or `;` is tolerated and replaced with the trigger.
 * Each keystroke walks a trie of reversed, case-folded triggers from the
 * caret backwards, so its cost is bounded by the longest trigger, not by the
 * number of hotstrings.
 */

import type { Expansion, Hotstring } from './types.js';

/** The terminators Ergopti enables out of the box (Terminators.spec.js). */
export const DEFAULT_TERMINATORS = ' \t\n\r★,;.!?:';

/** Ergopti's magic key, the one terminator it consumes out of the box. */
export const DEFAULT_MAGIC_KEY = '★';

const NBSP = ' ';
const NNBSP = ' ';

/** Matcher settings. */
export interface MatcherOptions {
	/** Characters that end a `terminator` trigger. */
	terminators?: string;
	/** Terminators always consumed, whatever the hotstring says (default: the magic key). */
	consumed?: string;
	/** The magic key, dropped from the end of a trigger an undo gives back. */
	magicKey?: string;
}

type CaseMode = 'exact' | 'fold' | 'conform';

interface Entry {
	hotstring: Hotstring;
	seq: number;
	mode: CaseMode;
	/** The trigger compared in `mode`: as written, folded, or lower-cased. */
	compared: string;
	priority: number;
}

interface TrieNode {
	children: Map<string, TrieNode>;
	immediate: Entry[];
	ending: Entry[];
}

interface Candidate {
	entry: Entry;
	output: string;
	typed: string;
	depth: number;
}

/**
 * Says whether the end-key candidate beats the immediate one when both fire:
 * the higher priority, then the strictly longer trigger; a full tie keeps the
 * immediate one (matcher.end_beats_auto).
 */
function endBeatsImmediate(ending: Candidate, immediate: Candidate): boolean {
	const byPriority = ending.entry.priority - immediate.entry.priority;
	return byPriority > 0 || (byPriority === 0 && ending.depth > immediate.depth);
}

function newNode(): TrieNode {
	// Stryker disable next-line ArrayDeclaration: a non-entry placed in these lists fails every mode of `decide` and yields null, so its content is unobservable.
	return { children: new Map(), immediate: [], ending: [] };
}

/** Splits a string into code points. */
function codePoints(text: string): string[] {
	return Array.from(text);
}

/** The start index of the code point that ends at `end`. */
function previousStart(text: string, end: number): number {
	const low = text.charCodeAt(end - 1);
	if (low >= 0xdc00 && low <= 0xdfff) {
		const high = text.charCodeAt(end - 2);
		if (high >= 0xd800 && high <= 0xdbff) return end - 2;
	}
	return end - 1;
}

/** Lower-cases one code point, keeping it when lower-casing changes its length. */
function lowerPoint(cp: string): string {
	const lower = cp.toLowerCase();
	return lower.length === cp.length ? lower : cp;
}

/** Lower-cases a string code point by code point (Ergopti's trig_lower). */
export function lowerCase(text: string): string {
	return codePoints(text).map(lowerPoint).join('');
}

/** Folds one code point: lower case, final sigma read as sigma (trig_fold). */
function foldPoint(cp: string): string {
	const lower = lowerPoint(cp);
	return lower === 'ς' ? 'σ' : lower;
}

/** Folds a string for case-insensitive comparison. */
export function foldCase(text: string): string {
	return codePoints(text).map(foldPoint).join('');
}

/**
 * The non-ASCII characters that open a word: the curly quotes and the typographic
 * apostrophe, the French opening guillemet, the two no-break spaces and the other
 * languages' opening quotes, as the desktop engines
 * (HOTSTRING_QUOTE_WORD_BOUNDARIES in utils_core.lua).
 */
const QUOTE_WORD_BOUNDARIES =
	'\u201C\u201D\u00AB\u00A0\u202F\u2018\u2019\u201A\u201E\u2039\u300C\u300E\u00BB\u203A';

/** Whether a code point continues a word for the word-start rule. */
export function isWordChar(cp: string): boolean {
	if (QUOTE_WORD_BOUNDARIES.includes(cp)) return false;
	if (cp.charCodeAt(0) > 127) return true;
	// Stryker disable next-line Regex: this receives one code point, and both unanchored variants accept exactly the same single characters; a lone surrogate already returned above.
	return cp === '@' || /^[A-Za-z0-9_]$/.test(cp);
}

const PLACEHOLDER = /\{\{|\}\}|\{[^{}]*\}/g;

/**
 * Upper-cases one code point, keeping it when upper-casing changes its length:
 * ß stays ß, as in the desktop engines, never SS.
 */
function upperPoint(cp: string): string {
	const upper = cp.toUpperCase();
	return upper.length === cp.length ? upper : cp;
}

/** Upper-cases a string code point by code point. */
function upperCase(text: string): string {
	return codePoints(text).map(upperPoint).join('');
}

/** Upper-cases an output outside its placeholders (repl_upper). */
function upperOutput(output: string): string {
	let result = '';
	let last = 0;
	for (const match of output.matchAll(PLACEHOLDER)) {
		result += upperCase(output.slice(last, match.index)) + match[0];
		last = match.index + match[0].length;
	}
	return result + upperCase(output.slice(last));
}

/** Upper-cases an output's first code point (repl_title). */
function titleOutput(output: string): string {
	const first = codePoints(output)[0] ?? '';
	return upperPoint(first) + output.slice(first.length);
}

/**
 * The output for a typed casing of a lower-cased trigger (conform_replacement).
 * @returns The conformed output, or null when the casing is neither lower, Title nor UPPER.
 */
function conform(output: string, typed: string, lower: string): string | null {
	if (typed === lower) return output;
	const points = codePoints(lower);
	const title = upperPoint(points[0]!) + points.slice(1).join('');
	if (typed === title) return titleOutput(output);
	if (typed === upperCase(lower)) return upperOutput(output);
	return null;
}

/** Validates one hotstring; throws on a shape the matcher cannot run. */
function validate(hotstring: Hotstring, index: number): void {
	if (typeof hotstring.trigger !== 'string' || hotstring.trigger === '') {
		throw new TypeError(`hotstring ${index}: the trigger must be a non-empty string`);
	}
	if (typeof hotstring.output !== 'string') {
		throw new TypeError(`hotstring ${index}: the output must be a string`);
	}
	if (hotstring.expand === 'key' && !hotstring.key) {
		throw new TypeError(`hotstring ${index}: expand 'key' needs a key`);
	}
}

/** Maps the key names Enter and Tab to their characters. */
function keyText(key: string): string {
	if (key === 'Enter') return '\n';
	if (key === 'Tab') return '\t';
	return key;
}

/** Matches typed text against a list of hotstrings. */
export class HotstringMatcher {
	private readonly root = newNode();
	private readonly terminators: Set<string>;
	private readonly consumed: Set<string>;
	private readonly magicKey: string;

	/**
	 * @param list The hotstrings; their order breaks the last ties.
	 * @param options Terminators, always-consumed terminators and magic key.
	 */
	constructor(list: Hotstring[], options: MatcherOptions = {}) {
		this.magicKey = options.magicKey ?? DEFAULT_MAGIC_KEY;
		this.terminators = new Set(codePoints(options.terminators ?? DEFAULT_TERMINATORS));
		this.consumed = new Set(codePoints(options.consumed ?? this.magicKey));
		list.forEach((hotstring, seq) => {
			validate(hotstring, seq);
			this.add(hotstring, seq);
		});
		this.sortNode(this.root);
	}

	private add(hotstring: Hotstring, seq: number): void {
		// Stryker disable next-line StringLiteral: any mode other than 'exact' and 'fold' takes the conform branch, so the initial text is unobservable.
		let mode: CaseMode = 'conform';
		if (hotstring.caseSensitive) mode = 'exact';
		else if (hotstring.conformCase === false) mode = 'fold';
		// A fold entry never reads its compared text: `decide` compares the folded trigger during the walk.
		const compared = mode === 'exact' ? hotstring.trigger : lowerCase(hotstring.trigger);
		const entry: Entry = { hotstring, seq, mode, compared, priority: hotstring.priority ?? 0 };
		let node = this.root;
		const points = codePoints(foldCase(hotstring.trigger));
		for (let i = points.length - 1; i >= 0; i -= 1) {
			const point = points[i]!;
			let child = node.children.get(point);
			if (!child) {
				child = newNode();
				node.children.set(point, child);
			}
			node = child;
		}
		(hotstring.expand === 'immediate' ? node.immediate : node.ending).push(entry);
	}

	private sortNode(node: TrieNode): void {
		const order = (a: Entry, b: Entry) => {
			const byPriority = b.priority - a.priority;
			// Stryker disable next-line ArithmeticOperator: `a.seq + b.seq` is symmetric, so the comparator ties in both directions and the stable sort keeps the insertion order, which is the seq order.
			return byPriority || a.seq - b.seq;
		};
		node.immediate.sort(order);
		node.ending.sort(order);
		node.children.forEach((child) => this.sortNode(child));
	}

	/**
	 * Finds the best entry ending at the end of `text`.
	 * @param text The text whose tail is matched.
	 * @param pick Chooses the entries of a node that may fire.
	 */
	private best(text: string, pick: (node: TrieNode) => Entry[]): Candidate | null {
		const levels: { node: TrieNode; start: number }[] = [];
		let node: TrieNode | undefined = this.root;
		let start = text.length;
		// Stryker disable next-line EqualityOperator: at position 0 the walk reads an empty code point, finds no child, and stops, so `>=` adds one no-op step.
		while (start > 0) {
			const from = previousStart(text, start);
			node = node.children.get(foldPoint(text.slice(from, start)));
			if (!node) break;
			start = from;
			levels.push({ node, start });
		}
		// Each node's entries are sorted by priority, so its first one that fires is
		// its best; a shorter trigger replaces a longer one only with a strictly
		// higher priority, so equal priorities keep the longest.
		let best: Candidate | null = null;
		for (let depth = levels.length; depth > 0; depth -= 1) {
			const level = levels[depth - 1]!;
			const typed = text.slice(level.start);
			// At position 0 the slice is '', which falls through to null; `isWordChar` reads both as a word boundary.
			const prev = text.slice(previousStart(text, level.start), level.start) || null;
			for (const entry of pick(level.node)) {
				const output = this.decide(entry, typed, prev);
				if (output === null) continue;
				if (!best || entry.priority > best.entry.priority) best = { entry, output, typed, depth };
				break;
			}
		}
		return best;
	}

	/** The output an entry gives for a typed tail, or null when it does not fire (decide). */
	private decide(entry: Entry, typed: string, prev: string | null): string | null {
		let output: string | null = null;
		const { hotstring } = entry;
		if (entry.mode === 'exact') {
			if (typed === entry.compared) output = hotstring.output;
		} else if (entry.mode === 'fold') {
			// The trie walk compared the folded trigger already.
			output = hotstring.output;
		} else {
			output = conform(hotstring.output, typed, entry.compared);
		}
		if (hotstring.wordStart && prev !== null && isWordChar(prev)) return null;
		return output;
	}

	/** Drops a final magic key from a typed trigger (backspace_restore.restored_text). */
	private withoutMagic(typed: string): string {
		const magic = this.magicKey;
		return magic !== '' && typed.endsWith(magic) ? typed.slice(0, -magic.length) : typed;
	}

	/**
	 * The edit of an end-key trigger.
	 * @param end The winner.
	 * @param key The key that fires it.
	 * @param isChar Whether that key types a character.
	 * @param spacing The no-break space French typography put before the key.
	 */
	private endEdit(end: Candidate, key: string, isChar: boolean, spacing: string): Expansion {
		const { hotstring } = end.entry;
		const consume = hotstring.terminator === 'consume' || this.consumed.has(key);
		const restore = this.withoutMagic(end.typed);
		const deleteCount = end.typed.length + spacing.length;
		if (consume) {
			return { hotstring, deleteCount, insert: end.output, consumedKey: true, restore };
		}
		if (!isChar) {
			return { hotstring, deleteCount, insert: end.output, consumedKey: false, restore };
		}
		const echo = spacing + key;
		return {
			hotstring,
			deleteCount,
			insert: end.output + echo,
			consumedKey: true,
			restore: restore + echo
		};
	}

	/**
	 * Says which hotstring the key just typed fires.
	 * @param before The text before the caret on the line.
	 * @param typed The key just typed: one character, or a key name (Enter, Tab, ...).
	 * @returns The edit to make, or null when nothing fires.
	 */
	match(before: string, typed: string): Expansion | null {
		const key = keyText(typed);
		const isChar = codePoints(key).length === 1;
		const immediate = isChar ? this.best(before + key, (node) => node.immediate) : null;

		const isTerminator = isChar && this.terminators.has(key);
		const fires = (entry: Entry): boolean => {
			const { expand } = entry.hotstring;
			if (expand === 'terminator') return isTerminator;
			if (expand === 'enter') return key === '\n';
			if (expand === 'tab') return key === '\t';
			const own = entry.hotstring.key as string;
			return keyText(own) === key;
		};
		let body = before;
		let spacing = '';
		if ((key === ':' || key === ';') && (before.endsWith(NBSP) || before.endsWith(NNBSP))) {
			body = before.slice(0, -1);
			spacing = before.slice(-1);
		}
		const ending = this.best(body, (node) => node.ending.filter(fires));

		const end = ending && (!immediate || endBeatsImmediate(ending, immediate)) ? ending : null;
		const winner = end ?? immediate;
		if (!winner || winner.output === winner.typed) return null;
		if (end) return this.endEdit(end, key, isChar, spacing);
		return {
			hotstring: winner.entry.hotstring,
			deleteCount: winner.typed.length - key.length,
			insert: winner.output,
			consumedKey: true,
			restore: this.withoutMagic(winner.typed)
		};
	}
}
