// packages/features/hotstrings-web/src/web/typography.ts

/**
 * Typography while typing (docs/design/typography.md): the browser's port of
 * the shared rules (packages/features/hotstrings/src/common/typography.lua).
 *
 * Given the text before the caret and the character just typed, it answers
 * the edit that makes them typographic, or null. The caller passes the data
 * of packages/features/hotstrings/catalog/common/typography.json and applies
 * the edits like hotstring expansions, Backspace undo included.
 *
 * 1. A character outside the few the rules concern costs one lookup.
 * 2. A sign converted from a typed space stays provisional: the next
 *    character confirms it or gives the typed text back.
 * 3. `hold` keeps the text a buffer reset forgets while the caret stays where
 *    it is (a pause in typing), so a quote still finds its opening one.
 */

/** The spacing and quotes of one language. */
export interface TypographyProfile {
	quote_open: string;
	quote_close: string;
	quote_space: string;
	inner_open: string;
	inner_close: string;
	sign_spaces: Record<string, string>;
	leading_apostrophe: string;
}

/** The rule data, typography.json. */
export interface TypographyData {
	context_chars: number;
	letters: [number, number][];
	apostrophe: string;
	ellipsis: string;
	dash: string;
	no_break: string;
	signs: string;
	before_opening: string;
	before_closing: string;
	sentence_ends: string;
	before_spaced_sign: string;
	before_glued_sign: string;
	after_sign: Record<string, string>;
	languages: Record<string, TypographyProfile>;
	code: {
		word_chars: string;
		line_markers: string[];
		string_prefixes: string[];
		after_apostrophe: string;
		after_ellipsis: string;
		spread_openers: string;
		url_schemes: string[];
	};
}

/** What the user switched on (hotstrings.typography). */
export interface TypographySettings {
	language: string;
	apostrophe: boolean;
	quotes: boolean;
	spaces: boolean;
	ellipsis: boolean;
	dashes: boolean;
}

/** One edit at the caret. */
export interface TypographyEdit {
	/** The rule that answered. */
	kind: 'apostrophe' | 'quotes' | 'spaces' | 'ellipsis' | 'dashes' | 'restore';
	/** The text taken away, which ends with the character just typed. */
	erase: string;
	/** The text put in its place. */
	insert: string;
	/** False when Backspace must not undo it (a conversion taken back). */
	undoable: boolean;
}

/** A conversion the next character may still take back or complete. */
interface Provisional {
	kind: 'sign' | 'apostrophe' | 'leading' | 'ellipsis' | 'quote';
	/** What the screen holds since the conversion. */
	tail: string;
	/** What was typed for it. */
	original: string;
	/** The sign, or the character before the ellipsis. */
	detail: string;
}

const LINE_BREAKS = '\n\r';
/** The characters a rule can answer; any other is looked at only after a provisional conversion. */
const CONCERNED = new Set('\'" \u00a0\u202f?!:;»«.{}\n\r');
/** How much text before a restored place identifies it. */
const PLACE_CHARS = 32;

const isDigit = (char: string): boolean => char >= '0' && char <= '9' && char.length === 1;
const isIn = (set: string, char: string): boolean => char !== '' && set.includes(char);

/** The rules with their memory of the current text. */
export class TypographyEngine {
	private readonly data: TypographyData;
	private readonly settings: TypographySettings;
	private readonly profile: TypographyProfile;
	private held = '';
	private heldIsFresh = false;
	private provisional: Provisional | null = null;
	private last: { before: string; erase: string } | null = null;
	private kept: { before: string; erase: string } | null = null;
	private spacedQuote = false;
	private quoteOpen = false;
	private quoteOpenOnLine = false;
	private braces = 0;

	/**
	 * @param data The content of typography.json.
	 * @param settings The switches and the language, one of `data.languages`.
	 */
	constructor(data: TypographyData, settings: TypographySettings) {
		const profile = data.languages[settings.language];
		if (profile === undefined)
			throw new RangeError(`unknown typography language ${settings.language}`);
		this.data = data;
		this.settings = settings;
		this.profile = profile;
	}

	/** Forgets everything: the caret went elsewhere. */
	forget(): void {
		this.held = '';
		this.heldIsFresh = false;
		this.provisional = null;
		this.last = null;
		this.kept = null;
		this.spacedQuote = false;
		this.quoteOpen = false;
		this.quoteOpenOnLine = false;
		this.braces = 0;
	}

	/**
	 * Keeps the text a buffer reset is about to forget although the caret does not move.
	 * @param buffer The buffer before the reset.
	 */
	hold(buffer: string): void {
		this.held = (this.held + buffer).slice(-this.data.context_chars);
		this.heldIsFresh = true;
	}

	/**
	 * Records that Backspace just undid an edit: its place is left alone.
	 * @param erase The text given back, the edit's `erase`.
	 */
	undone(erase: string): void {
		if (this.last !== null && this.last.erase === erase) this.kept = this.last;
		this.last = null;
	}

	/**
	 * Answers one typed character.
	 * @param char What the key typed.
	 * @param before The buffer before it.
	 * @param startKnown Whether that buffer begins at a word start.
	 */
	typed(char: string, before: string, startKnown: boolean): TypographyEdit | null {
		if (before === '') {
			if (!this.heldIsFresh && this.held !== '') this.forget();
			this.heldIsFresh = false;
		}
		this.last = null;
		if (this.provisional === null && !CONCERNED.has(char)) return null;
		const text = startKnown ? this.held + before : before;
		const edit = this.settle(char, text) ?? this.convert(char, text, startKnown);
		if (edit === null) return null;
		const start = text.length + char.length - edit.erase.length;
		if (edit.undoable) {
			if (this.isKept(text + char, start)) {
				this.provisional = null;
				return null;
			}
			this.last = { before: text.slice(0, start).slice(-PLACE_CHARS), erase: edit.erase };
		}
		return edit;
	}

	/** Whether an edit from `start` would touch the place an undo restored. */
	private isKept(full: string, start: number): boolean {
		if (this.kept === null) return false;
		const { before, erase } = this.kept;
		const found = full.lastIndexOf(before + erase);
		return (
			// A shorter beginning is the whole text before the place.
			(before.length < PLACE_CHARS ? found === 0 : found >= 0) &&
			start < found + before.length + erase.length &&
			full.length > found + before.length
		);
	}

	/** Confirms, completes or takes back the provisional conversion. */
	private settle(char: string, text: string): TypographyEdit | null {
		const held = this.provisional;
		if (held === null) return null;
		this.provisional = null;
		if (!text.endsWith(held.tail)) return null;
		const code = this.data.code;
		const restore = (): TypographyEdit => ({
			kind: 'restore',
			erase: held.tail + char,
			insert: held.original + char,
			undoable: false
		});
		if (held.kind === 'leading') {
			const mark = isDigit(char)
				? this.data.apostrophe
				: this.isLetter(char)
					? this.profile.leading_apostrophe
					: '';
			if (mark === '') return null;
			return { kind: 'apostrophe', erase: held.tail + char, insert: mark + char, undoable: true };
		}
		if (held.kind === 'quote') return char === '"' ? restore() : null;
		if (held.kind === 'apostrophe') return isIn(code.after_apostrophe, char) ? restore() : null;
		if (held.kind === 'ellipsis') {
			const refuted =
				isIn(code.after_ellipsis, char) ||
				(isDigit(held.detail) && isDigit(char)) ||
				(isIn(code.spread_openers, held.detail) && this.isLetter(char));
			return refuted ? restore() : null;
		}
		if (char === ' ' || char === '\t' || isIn(LINE_BREAKS + this.data.no_break, char)) return null;
		if (!isIn(this.data.after_sign[held.detail] as string, char)) return restore();
		this.provisional = { ...held, tail: held.tail + char, original: held.original + char };
		return null;
	}

	/** The rule of the typed character. */
	private convert(char: string, text: string, startKnown: boolean): TypographyEdit | null {
		if (char === '{' || char === '}') {
			this.braces = this.openBraces(text + char);
			return null;
		}
		if (isIn(LINE_BREAKS, char)) {
			this.quoteOpenOnLine = false;
			return null;
		}
		const on = this.settings;
		let edit: TypographyEdit | null = null;
		if (char === "'") edit = on.apostrophe ? this.apostrophe(text, startKnown) : null;
		else if (char === '"') edit = on.quotes ? this.quote(text, startKnown) : null;
		else if (char === ' ') edit = this.space(text, startKnown);
		else if (isIn(this.data.no_break, char)) edit = this.afterQuote(text, char);
		else if (char === '.') edit = on.ellipsis ? this.dots(text) : null;
		else if (on.spaces && char === this.profile.quote_open && this.profile.quote_space !== '')
			edit = this.make('spaces', char, char + this.profile.quote_space);
		else if (on.spaces && char === this.profile.quote_close && this.profile.quote_space !== '')
			edit = this.beforeQuote(text, char);
		else if (on.spaces && isIn(this.data.signs, char)) edit = this.sign(text, char);
		if (edit === null) return null;
		if (this.isCode(text, startKnown)) {
			this.provisional = null;
			return null;
		}
		if (edit.kind === 'quotes') this.noteQuote(edit.insert);
		return edit;
	}

	private make(kind: TypographyEdit['kind'], erase: string, insert: string): TypographyEdit {
		return { kind, erase, insert, undoable: true };
	}

	private noteQuote(insert: string): void {
		const { quote_open, quote_close, quote_space } = this.profile;
		if (insert === quote_open + quote_space) this.quoteOpen = this.quoteOpenOnLine = true;
		else if (insert === quote_space + quote_close) this.quoteOpen = this.quoteOpenOnLine = false;
		else return;
		this.spacedQuote = false;
	}

	/** `'`: an apostrophe after a letter, provisional at a word start. */
	private apostrophe(text: string, startKnown: boolean): TypographyEdit | null {
		const prev = text.slice(-1);
		if (this.opensWord(prev, startKnown) || prev === '[') {
			this.provisional = { kind: 'leading', tail: "'", original: "'", detail: '' };
			return null;
		}
		if (!this.isLetter(prev)) return null;
		if (this.isStringPrefix(text) || this.isCodeWord(this.wordBefore(text))) return null;
		if (this.closesStraightQuote(text)) return null;
		this.provisional = {
			kind: 'apostrophe',
			tail: this.data.apostrophe,
			original: "'",
			detail: ''
		};
		return this.make('apostrophe', "'", this.data.apostrophe);
	}

	/** Whether the text ends with the prefix of a string literal (`f`, `rb`). */
	private isStringPrefix(text: string): boolean {
		const word = this.lettersBefore(text);
		const beforeWord = text.slice(0, text.length - word.length).slice(-1);
		return (
			this.data.code.string_prefixes.includes(word.toLowerCase()) &&
			beforeWord !== this.data.apostrophe
		);
	}

	/** Whether `'` at the end of `text` closes a `'…'` that was left straight. */
	private closesStraightQuote(text: string): boolean {
		let open = -1;
		for (let i = this.lineStart(text); i < text.length; i++) {
			if (text.charAt(i) !== "'") continue;
			const prev = i > 0 ? text.charAt(i - 1) : '';
			if (open >= 0) open = -1;
			else if (this.isLetter(prev)) open = this.isStringPrefix(text.slice(0, i)) ? i : -1;
			else if (!isDigit(prev)) open = i;
		}
		if (open < 0) return false;
		// « 'tain, j' »: one letter after a space is an elision, not the end of a quotation.
		return this.lettersBefore(text).length > 1 || text.slice(-2, -1) !== ' ';
	}

	/** `"`: opens or closes according to what precedes it. */
	private quote(text: string, startKnown: boolean): TypographyEdit | null {
		const { quote_open, quote_close, quote_space, inner_open, inner_close } = this.profile;
		const prev = text.slice(-1);
		const open = this.openQuotes(text);
		if (open.straightOnLine) return null;
		if (this.opensWord(prev, startKnown)) {
			if (prev === '(' && this.isNameEnd(text.slice(-2, -1))) return null;
			// « -m "message" »: the value of a command's option.
			if (prev === ' ' && /^-+[a-z]/i.test(this.wordBefore(text.slice(0, -1)))) return null;
			// The user puts spaces inside the quotes: this one closes. A quotation
			// opened in an earlier paragraph closes only where a sentence ends.
			const endsSentence = isIn(this.data.sentence_ends, text.slice(-2, -1));
			if (prev === ' ' && this.spacedQuote && (open.outerOnLine || (open.outer && endsSentence)))
				return this.make('quotes', ' "', quote_space + quote_close);
			if (open.outerOnLine && inner_open !== '')
				return open.inner > 0 ? null : this.make('quotes', '"', inner_open);
			const insert = quote_open + quote_space;
			this.provisional = { kind: 'quote', tail: insert, original: '"', detail: '' };
			return this.make('quotes', '"', insert);
		}
		if (!this.closesAfter(prev)) return null;
		if (inner_close !== '' && open.inner > 0) return this.make('quotes', '"', inner_close);
		return open.outer ? this.make('quotes', '"', quote_space + quote_close) : null;
	}

	/** Whether a quote right after `prev` closes; left alone there, it is an inch mark. */
	private closesAfter(prev: string): boolean {
		return this.isLetter(prev) || isDigit(prev) || isIn(this.data.before_closing, prev);
	}

	/**
	 * The quotes still open before the caret; `straight`: inside a `"…"` left
	 * straight, `straightOnLine`: the line holds one (an inch mark does not count).
	 */
	private openQuotes(text: string): {
		outer: boolean;
		outerOnLine: boolean;
		inner: number;
		straight: boolean;
		straightOnLine: boolean;
	} {
		const { quote_open, quote_close, inner_open, inner_close } = this.profile;
		// The opening quote may lie before what a long text still shows.
		let outer = this.isTruncated(text) && this.quoteOpen;
		let outerOnLine = outer && this.quoteOpenOnLine;
		let inner = 0;
		let straight = false;
		let straightOnLine = false;
		for (let i = 0; i < text.length; i++) {
			const char = text.charAt(i);
			if (isIn(LINE_BREAKS, char)) {
				outerOnLine = false;
				inner = 0;
				straight = false;
				straightOnLine = false;
			} else if (char === quote_open || char === quote_close) {
				outer = outerOnLine = char === quote_open;
			} else if (char === inner_open) inner++;
			else if (char === inner_close) inner = Math.max(0, inner - 1);
			else if (char === '"' && (straight || !this.closesAfter(text.slice(0, i).slice(-1)))) {
				straight = !straight;
				straightOnLine = true;
			}
		}
		return { outer, outerOnLine, inner, straight, straightOnLine };
	}

	/** A space: doubled after an opening quote, or what settles a glued sign or a dash. */
	private space(text: string, startKnown: boolean): TypographyEdit | null {
		const prev = text.slice(-1);
		if (prev === '-')
			return this.settings.dashes && this.isDash(text, startKnown)
				? this.make('dashes', '-- ', `${this.data.dash} `)
				: null;
		if (isIn(this.data.no_break, prev)) return this.afterQuote(text, ' ');
		if (!this.settings.spaces || !isIn(this.data.signs, prev)) return null;
		return this.gluedSign(text, prev);
	}

	/** A space of any kind after `«` and its own space: the user's habit, not doubled. */
	private afterQuote(text: string, typed: string): TypographyEdit | null {
		const { quote_open, quote_space } = this.profile;
		const prev = text.slice(-1);
		if (quote_space === '' || !(this.settings.spaces || this.settings.quotes)) return null;
		if (!isIn(this.data.no_break, prev) || text.slice(-2, -1) !== quote_open) return null;
		if (typed === ' ') this.spacedQuote = true;
		return this.make('spaces', prev + typed, prev);
	}

	/** `étape 1: `: the no-break space a glued sign still lacks once its space confirms it. */
	private gluedSign(text: string, sign: string): TypographyEdit | null {
		const space = this.profile.sign_spaces[sign] ?? '';
		if (space === '' || !this.takesGluedSign(text.slice(0, -1), sign)) return null;
		return this.make('spaces', `${sign} `, `${space}${sign} `);
	}

	/** Whether `sign` typed right after the text is punctuation of a prose word. */
	private takesGluedSign(text: string, sign: string): boolean {
		const prev = text.slice(-1);
		if (!this.isLetter(prev) && !isDigit(prev) && !isIn(this.data.before_glued_sign, prev))
			return false;
		const word = this.wordBefore(text);
		if (this.isCodeWord(word)) return false;
		if (sign !== ':') return true;
		// A drive letter, an emoji code or an address, a URL scheme.
		const isDrive = /^[a-z]$/i.test(word);
		return (
			!isDrive && !word.includes(':') && !this.data.code.url_schemes.includes(word.toLowerCase())
		);
	}

	/** A sign: the typed space before it becomes the no-break one, or it gets its own. */
	private sign(text: string, sign: string): TypographyEdit | null {
		const space = this.profile.sign_spaces[sign] ?? '';
		if (space === '') return null;
		if (text.endsWith(' ')) {
			const prev = text.slice(-2, -1);
			if (!this.isLetter(prev) && !isDigit(prev) && !isIn(this.data.before_spaced_sign, prev))
				return null;
			return this.provisionalSign(` ${sign}`, sign, space);
		}
		if (!this.takesGluedSign(text, sign)) return null;
		// « 12:30 »: a number takes its space only once a space follows the colon.
		if (sign === ':' && /^\d+$/.test(this.wordBefore(text))) return null;
		return this.provisionalSign(sign, sign, space);
	}

	private provisionalSign(typed: string, sign: string, space: string): TypographyEdit {
		this.provisional = { kind: 'sign', tail: space + sign, original: typed, detail: sign };
		return this.make('spaces', typed, space + sign);
	}

	/** `»`: the no-break space before it. */
	private beforeQuote(text: string, char: string): TypographyEdit | null {
		const prev = text.slice(-1);
		const insert = this.profile.quote_space + char;
		if (prev === ' ') return this.make('spaces', ` ${char}`, insert);
		if (prev === '' || isIn(this.data.no_break + LINE_BREAKS, prev)) return null;
		return this.make('spaces', char, insert);
	}

	/** The third dot of `...`. */
	private dots(text: string): TypographyEdit | null {
		if (!text.endsWith('..')) return null;
		const prev = text.slice(-3, -2);
		if (prev === '.' || this.isCodeWord(this.wordBefore(text.slice(0, -2)).replace(/^\[/, '')))
			return null;
		// « [...a, ...b] »: what a comma separates counts as following it.
		const isAfterComma = prev === ' ' && text.slice(-4, -3) === ',';
		this.provisional = {
			kind: 'ellipsis',
			tail: this.data.ellipsis,
			original: '...',
			detail: isAfterComma ? ',' : prev
		};
		return this.make('ellipsis', '...', this.data.ellipsis);
	}

	/** Whether the text ends with `--` standing between spaces or at a line start. */
	private isDash(text: string, startKnown: boolean): boolean {
		if (!text.endsWith('--')) return false;
		const prev = text.slice(-3, -2);
		return prev === '' ? startKnown : prev === ' ' || isIn(LINE_BREAKS, prev);
	}

	/** Whether a quotation or a leading apostrophe can start after `prev`. */
	private opensWord(prev: string, startKnown: boolean): boolean {
		if (prev === '') return startKnown;
		return (
			prev === ' ' ||
			prev === '\t' ||
			isIn(LINE_BREAKS + this.data.no_break + this.data.before_opening, prev)
		);
	}

	private isNameEnd(char: string): boolean {
		return this.isLetter(char) || isDigit(char) || char === '_';
	}

	private isLetter(char: string): boolean {
		if (char === '') return false;
		const code = char.charCodeAt(0);
		return this.data.letters.some(([low, high]) => code >= low && code <= high);
	}

	private lettersBefore(text: string): string {
		let start = text.length;
		while (start > 0 && this.isLetter(text.charAt(start - 1))) start--;
		return text.slice(start);
	}

	/** The characters since the last space, no-break ones included. */
	private wordBefore(text: string): string {
		let start = text.length;
		while (start > 0 && !isIn(` \t${LINE_BREAKS}${this.data.no_break}`, text.charAt(start - 1)))
			start--;
		return text.slice(start);
	}

	/** Whether a word is a path, an address, a file name or an identifier. */
	private isCodeWord(word: string): boolean {
		for (let i = 0; i < word.length; i++) {
			if (isIn(this.data.code.word_chars, word.charAt(i))) return true;
			const inside = i > 0 && i < word.length - 1;
			if (
				inside &&
				word.charAt(i) === '.' &&
				this.isNameEnd(word.charAt(i - 1)) &&
				this.isNameEnd(word.charAt(i + 1))
			)
				return true;
			if (i > 0 && word.charAt(i) === '(' && this.isNameEnd(word.charAt(i - 1))) return true;
		}
		return false;
	}

	private lineStart(text: string): number {
		let start = text.length;
		while (start > 0 && !isIn(LINE_BREAKS, text.charAt(start - 1))) start--;
		return start;
	}

	private isTruncated(text: string): boolean {
		return text.length >= this.data.context_chars;
	}

	/** The `{` still open, for a text that ends with a brace or is short; a smiley's is not one. */
	private openBraces(text: string): number {
		if (this.isTruncated(text)) {
			return Math.max(0, this.braces + (text.endsWith('{') ? 1 : -1));
		}
		let open = 0;
		for (let i = 0; i < text.length; i++) {
			if (i > 0 && (text.charAt(i - 1) === ':' || text.charAt(i - 1) === ';')) continue;
			if (text.charAt(i) === '{') open++;
			else if (text.charAt(i) === '}') open = Math.max(0, open - 1);
		}
		return open;
	}

	/** Whether the caret is in code: braces, a fence, a marked line or a formula. */
	private isCode(text: string, startKnown: boolean): boolean {
		if ((this.isTruncated(text) ? this.braces : this.openBraces(text)) > 0) return true;
		if (text.split('```').length % 2 === 0) return true;
		if (this.settings.quotes && this.openQuotes(text).straight) return true;
		const start = this.lineStart(text);
		const line = text.slice(start);
		if ((start > 0 || startKnown) && line.trimStart().startsWith('=')) return true;
		if (this.data.code.line_markers.some((marker) => line.includes(marker))) return true;
		return this.isInCall(line);
	}

	/** Whether the line ends inside the parentheses of a call, `name(…`. */
	private isInCall(line: string): boolean {
		const calls: boolean[] = [];
		for (let i = 0; i < line.length; i++) {
			if (line.charAt(i) === '(') calls.push(i > 0 && this.isNameEnd(line.charAt(i - 1)));
			else if (line.charAt(i) === ')') calls.pop();
		}
		return calls.includes(true);
	}
}
