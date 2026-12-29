// packages/features/hotstrings/web/src/web/matcher.ts

/**
 * The hotstring matcher: given the text before the caret and the key just
 * typed, it says which hotstring fires and the edit that applies it.
 *
 * It follows Ergopti's shared matcher (apps/ergoptia/src/_shared/hotstrings/
 * engine/matcher/init.lua and core/text/engine/utils_core.lua):
 * 1. Two paths. An `immediate` trigger fires on its own last character; any
 *    other waits for its key, and the body it matches excludes that key. When
 *    both fire, the end-key trigger wins when it is strictly longer, or at equal
 *    length on a higher `priority` (matcher.end_beats_auto).
 * 2. The longest trigger first, then the higher `priority`, then the first
 *    listed. A trigger fires at once even while a longer one that covers it can
 *    still be typed; that one is matched on the letters as typed, kept while
 *    `before` reads what the last answer left, and takes the shorter one's text back
 *    (maintainer decision 2026-12-24, collision_priority_vectors.json).
 * 3. Case: strict compares exactly; the default conforms the output to a lower,
 *    Title or UPPER typed trigger and fires nothing on another casing; the
 *    literal mode (`conformCase: false`) folds and keeps the output verbatim.
 *    A sign of a Title or UPPER trigger is accepted as it is and as the French
 *    Shift level types it, a no-break space and another sign (SHIFTED_SIGNS).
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
	/** The output to conform in `mode`, already conformed for a shifted form. */
	output: string;
	seq: number;
	mode: CaseMode;
	/** The trigger compared in `mode`: as written, folded, or lower-cased. */
	compared: string;
	folded: string;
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

/** What a key fires in a text. */
interface Fired {
	entry: Entry;
	/** Where its trigger starts. */
	start: number;
	/** The edit, or null for an output equal to what was typed. */
	edit: Expansion | null;
}

/** The letters a hotstring replaced, while a longer one that covers them is possible. */
interface Covered {
	entry: Entry;
	/** The text as typed, and where the hotstring's trigger starts in it. */
	raw: string;
	start: number;
	/** The text shown, and how much of its beginning is also that of `raw`. */
	shown: string;
	stable: number;
}

/** Whether the end-key candidate wins; a full tie keeps the immediate one. */
function endBeatsImmediate(ending: Candidate, immediate: Candidate): boolean {
	const longer = ending.depth - immediate.depth;
	return longer > 0 || (longer === 0 && ending.entry.priority > immediate.entry.priority);
}

/** The text an edit or a plain key leaves, and how much of its beginning it did not touch. */
function shownBy(before: string, edit: Expansion | null, text: string) {
	const stable = before.length - (edit?.deleteCount ?? 0);
	return { shown: before.slice(0, stable) + (edit?.insert ?? text), stable };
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

/**
 * What the French Shift level types for a sign, either no-break space accepted
 * (UPPER_TRIGGERS in utils_core.lua).
 */
const SHIFTED_SIGNS = new Map([
	["'", [`${NNBSP}?`, `${NBSP}?`]],
	[',', [`${NNBSP}:`, `${NNBSP};`, `${NBSP}:`, `${NBSP};`]],
	['.', [`${NNBSP}:`, `${NBSP}:`]]
]);

/**
 * The Title and UPPER forms of a lower-cased trigger with its signs shifted, each
 * with its output. `conform` answers for the signs typed as they are.
 */
function shiftedForms(output: string, lower: string): Map<string, string> {
	const forms = new Map<string, string>();
	const points = codePoints(lower);
	const rest = points.slice(1).join('');
	for (const sign of SHIFTED_SIGNS.get(points[0]!) ?? [])
		forms.set(sign + rest, titleOutput(output));
	if (!points.some((point) => SHIFTED_SIGNS.has(point))) return forms;
	let uppers = [''];
	for (const point of points) {
		const typed = SHIFTED_SIGNS.get(point) ?? [upperPoint(point)];
		uppers = uppers.flatMap((beginning) => typed.map((end) => beginning + end));
	}
	const upper = upperOutput(output);
	for (const form of uppers) if (!forms.has(form)) forms.set(form, upper);
	return forms;
}

/** Throws on a shape the matcher cannot run. */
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

/** The character of the key names Enter and Tab. */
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
	private readonly entries: Entry[] = [];
	/** The longer triggers that contain a folded one, searched the first time it fires. */
	private readonly longer = new Map<string, Entry[]>();
	private covered: Covered | null = null;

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
		const folded = foldCase(hotstring.trigger);
		const priority = hotstring.priority ?? 0;
		const { output } = hotstring;
		this.place({ hotstring, output, seq, mode, compared, folded, priority });
		if (mode !== 'conform') return;
		for (const [form, conformed] of shiftedForms(output, compared))
			this.place({
				hotstring,
				output: conformed,
				seq,
				mode: 'exact',
				compared: form,
				folded: foldCase(form),
				priority
			});
	}

	private place(entry: Entry): void {
		this.entries.push(entry);
		let node = this.root;
		const points = codePoints(entry.folded);
		for (let i = points.length - 1; i >= 0; i -= 1) {
			const point = points[i]!;
			let child = node.children.get(point);
			if (!child) {
				child = newNode();
				node.children.set(point, child);
			}
			node = child;
		}
		(entry.hotstring.expand === 'immediate' ? node.immediate : node.ending).push(entry);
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
		// The deepest node holds the longest triggers, and each node's entries are
		// sorted by priority: the first one that fires is the best.
		for (let depth = levels.length; depth > 0; depth -= 1) {
			const level = levels[depth - 1]!;
			const typed = text.slice(level.start);
			// At position 0 the slice is '', which falls through to null; `isWordChar` reads both as a word boundary.
			const prev = text.slice(previousStart(text, level.start), level.start) || null;
			for (const entry of pick(level.node)) {
				const output = this.decide(entry, typed, prev);
				if (output !== null) return { entry, output, typed, depth };
			}
		}
		return null;
	}

	/** The output an entry gives for a typed tail, or null when it does not fire (decide). */
	private decide(entry: Entry, typed: string, prev: string | null): string | null {
		let output: string | null = null;
		const { hotstring } = entry;
		if (entry.mode === 'exact') {
			if (typed === entry.compared) output = entry.output;
		} else if (entry.mode === 'fold') {
			// The trie walk compared the folded trigger already.
			output = entry.output;
		} else {
			output = conform(entry.output, typed, entry.compared);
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

	/** Finds what a key, its text or its name, fires in the text before the caret. */
	private fire(before: string, key: string, isChar: boolean): Fired | null {
		const immediate = isChar ? this.best(before + key, (node) => node.immediate) : null;

		const isTerminator = isChar && this.terminators.has(key);
		const fires = (entry: Entry): boolean => {
			const { expand } = entry.hotstring;
			if (expand === 'terminator') return isTerminator;
			if (expand === 'enter') return key === '\n';
			if (expand === 'tab') return key === '\t';
			return keyText(entry.hotstring.key as string) === key;
		};
		let body = before;
		let spacing = '';
		if ((key === ':' || key === ';') && (before.endsWith(NBSP) || before.endsWith(NNBSP))) {
			body = before.slice(0, -1);
			spacing = before.slice(-1);
		}
		const ending = this.best(body, (node) => node.ending.filter(fires));

		if (ending && (!immediate || endBeatsImmediate(ending, immediate))) {
			const edit =
				ending.output === ending.typed ? null : this.endEdit(ending, key, isChar, spacing);
			return { entry: ending.entry, start: body.length - ending.typed.length, edit };
		}
		if (!immediate) return null;
		const { entry, typed, output } = immediate;
		const deleteCount = typed.length - key.length;
		const edit = {
			hotstring: entry.hotstring,
			deleteCount,
			insert: output,
			consumedKey: true,
			restore: this.withoutMagic(typed)
		};
		return { entry, start: before.length - deleteCount, edit: output === typed ? null : edit };
	}

	/** Keeps the letters if a longer hotstring that covers the fired one can still be typed on them. */
	private keep(covered: Covered): void {
		const { raw, start } = covered;
		const { folded } = covered.entry;
		let longer = this.longer.get(folded);
		// Stryker disable next-line ConditionalExpression: searching again gives the same list.
		if (!longer) {
			longer = this.entries.filter((other) => other.folded.length > folded.length);
			// Stryker disable next-line all: the loop below looks for the shorter trigger anyway, so this only spares it.
			longer = longer.filter((other) => other.folded.includes(folded));
			// Stryker disable next-line all: a list that is not kept is searched again.
			this.longer.set(folded, longer);
		}
		const possible = longer.some((other) => {
			const wanted = other.mode === 'exact' ? other.compared : other.folded;
			let at = other.folded.indexOf(folded);
			for (; at !== -1; at = other.folded.indexOf(folded, at + 1)) {
				const from = start - at;
				if (from < 0) return false;
				const typed = other.mode === 'exact' ? raw.slice(from) : foldCase(raw.slice(from));
				// One typed whole still waits for its key.
				const whole = typed.length === wanted.length && other.hotstring.expand === 'immediate';
				if (whole || !wanted.startsWith(typed)) continue;
				const prev = raw.slice(previousStart(raw, from), from);
				if (!other.hotstring.wordStart || !isWordChar(prev)) return true;
			}
			return false;
		});
		this.covered = possible ? covered : null;
	}

	/** The edit of a longer hotstring over the text a shorter one shows; `key` is '' without a character. */
	private takeBack(covered: Covered, { entry, start, edit }: Fired, key: string): Expansion {
		const { raw, shown, stable } = covered;
		const keep = Math.min(start, stable);
		const before = raw.slice(keep, start);
		return {
			hotstring: entry.hotstring,
			deleteCount: shown.length - keep,
			// A word to protect gets its letters back; its undo is a plain Backspace.
			insert: edit ? before + edit.insert : raw.slice(keep) + key,
			consumedKey: edit ? edit.consumedKey : key !== '',
			restore: edit ? before + edit.restore : raw.slice(keep)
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
		const text = isChar ? key : '';
		const covered = this.covered?.shown === before ? this.covered : null;
		this.covered = null;
		const over = covered && this.fire(covered.raw, key, isChar);
		if (covered && over && over.start <= covered.start) {
			const edit = this.takeBack(covered, over, text);
			this.keep({ ...over, raw: covered.raw + text, ...shownBy(before, edit, text) });
			return edit;
		}
		const fired = this.fire(before, key, isChar);
		const edit = fired?.edit ?? null;
		const { shown, stable } = shownBy(before, edit, text);
		// Something that fires on the shorter one's text only changes what is shown.
		if (covered) {
			const raw = covered.raw + text;
			this.keep({ ...covered, raw, shown, stable: Math.min(stable, covered.stable) });
		}
		if (!this.covered && fired && edit) this.keep({ ...fired, raw: before + text, shown, stable });
		return edit;
	}

	/** Tells the text before the caret when the caller wrote another one than `insert`. */
	applied(before: string): void {
		if (this.covered) this.covered = { ...this.covered, shown: before };
	}
}
