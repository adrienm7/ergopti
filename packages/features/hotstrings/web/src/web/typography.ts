// packages/features/hotstrings/web/src/web/typography.ts

/**
 * Typography while typing (design page typography.md): the browser's port of
 * the shared rules (packages/features/hotstrings/src/common/dynamic/typography/).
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
 *    it is (a pause in typing), so a quote still finds its opening one. It stays
 *    kept when Backspace empties the buffer again; a caret that moves calls `forget`.
 */

import { isCode } from './typography_code.js';
import { quoteSides } from './typography_text.js';
import { dispatch, settle, type TypographyRule } from './typography_rules.js';
import type {
	TypographyData,
	TypographyEdit,
	TypographySettings,
	TypographyState
} from './typography_types.js';

/** How much text before a restored place identifies it. */
const PLACE_CHARS = 32;

/** An edit's place: the end of the text before it and what it took away. */
interface Place {
	before: string;
	erase: string;
	/** The quotation memory before the edit, which its undo returns to. */
	quoteOpen: boolean;
	quoteOpenOnLine: boolean;
	/** What was held before the edit's own text was. */
	heldBefore?: string;
}

/** The rules with their memory of the current text. */
export class TypographyEngine {
	private readonly state: TypographyState;
	private readonly rules: Map<string, TypographyRule>;
	private held = '';
	// Stryker disable next-line BooleanLiteral: only read while `held` holds text, which `hold` marks fresh itself.
	private heldIsFresh = false;
	private last: Place | null = null;
	private kept: Place | null = null;

	/**
	 * @param data The content of typography.json.
	 * @param settings The switches and the language, one of `data.languages`.
	 */
	constructor(data: TypographyData, settings: TypographySettings) {
		const profile = data.languages[settings.language];
		if (profile === undefined)
			throw new RangeError(`unknown typography language ${settings.language}`);
		this.rules = dispatch(data, settings, profile);
		this.state = {
			data,
			settings,
			profile,
			...quoteSides(data, profile),
			provisional: null,
			spacedQuote: false,
			quoteOpen: false,
			// Stryker disable next-line BooleanLiteral: only read while `quoteOpen` is set, and whatever sets it sets this too.
			quoteOpenOnLine: false,
			braces: 0
		};
	}

	/** Forgets everything: the caret went elsewhere. */
	forget(): void {
		this.held = '';
		this.last = null;
		this.kept = null;
		Object.assign(this.state, {
			provisional: null,
			spacedQuote: false,
			quoteOpen: false,
			braces: 0
		});
	}

	/**
	 * Keeps the text a buffer reset is about to forget although the caret does not move.
	 * @param buffer The buffer before the reset.
	 */
	hold(buffer: string): void {
		// The first hold after an edit: what an undo of that edit returns to.
		if (this.last !== null) this.last.heldBefore ??= this.held;
		this.held = (this.held + buffer).slice(-this.state.data.context_chars);
		this.heldIsFresh = true;
	}

	/**
	 * Records that Backspace just undid an edit: its place is left alone.
	 * @param erase The text given back, the edit's `erase`.
	 */
	undone(erase: string): void {
		const last = this.last;
		if (last !== null && last.erase === erase) {
			this.kept = last;
			// The driver puts back the text before the edit too: what the engine took
			// over from it, and the quotation the edit opened or closed, are undone.
			this.held = last.heldBefore ?? this.held;
			this.state.quoteOpen = last.quoteOpen;
			this.state.quoteOpenOnLine = last.quoteOpenOnLine;
		}
		this.last = null;
	}

	/**
	 * Records that Backspace erased one character before the caret.
	 * @param char The character the caller removed from its own text, null when
	 * that text was already empty and the held text ends on screen.
	 * @param leftEmpty Whether that emptied the caller's text: the caret is back
	 * where the held text ends, which still precedes it.
	 */
	erased(char: string | null, leftEmpty = false): void {
		if (char !== null && leftEmpty) this.heldIsFresh = true;
		this.state.provisional = null;
		this.last = null;
		let gone = char;
		if (gone === null) {
			gone = Array.from(this.held).pop() ?? null;
			if (gone === null) return;
			this.held = this.held.slice(0, -gone.length);
		}
		const { quote_open, quote_close } = this.state.profile;
		if (gone === quote_open && quote_open !== quote_close)
			this.state.quoteOpen = this.state.quoteOpenOnLine = false;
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
		this.noteTypedMark(char);
		// Stryker disable next-line ConditionalExpression: without it `settle` and `convert` answer null for the same characters, only later.
		if (this.state.provisional === null && !this.rules.has(char)) return null;
		// What a reset forgot, then the buffer, until the buffer alone fills the context.
		const text = before.length < this.state.data.context_chars ? this.held + before : before;
		const { quoteOpen, quoteOpenOnLine } = this.state;
		const edit = settle(this.state, char, text) ?? this.convert(char, text, startKnown);
		if (edit === null || !edit.undoable) return edit;
		const start = text.length + char.length - edit.erase.length;
		if (this.isKept(text + char, start)) {
			this.state.provisional = null;
			return null;
		}
		// After a pause the edit may reach into the held text: the buffer that
		// follows it then holds that part.
		// Stryker disable next-line EqualityOperator: at equal length the edit starts where the buffer does, and `held` is already the text before it.
		if (edit.erase.length > before.length + char.length) this.held = text.slice(0, start);
		const place = text.slice(0, start).slice(-PLACE_CHARS);
		this.last = { before: place, erase: edit.erase, quoteOpen, quoteOpenOnLine };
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
			start < found + before.length + erase.length
		);
	}

	/** The rule of the typed character, unless the caret is in code. */
	private convert(char: string, text: string, startKnown: boolean): TypographyEdit | null {
		const edit = this.rules.get(char)?.(this.state, text, startKnown, char) ?? null;
		if (edit === null) return null;
		if (isCode(this.state, text, startKnown)) {
			this.state.provisional = null;
			return null;
		}
		// Stryker disable next-line ConditionalExpression: no other edit leaves a provisional quote, and a closing mark it inserts was already noted as typed.
		if (edit.kind === 'quotes') this.noteQuote(edit.insert);
		return edit;
	}

	/**
	 * A closing mark typed by hand ends the quotation too, though no quote rule
	 * wrote it. Where one mark both opens and closes, only the rules can tell.
	 */
	private noteTypedMark(char: string): void {
		const { quote_open, quote_close } = this.state.profile;
		if (char !== quote_close || quote_close === quote_open) return;
		this.state.quoteOpen = this.state.quoteOpenOnLine = false;
	}

	/** Remembers whether a quotation is open, for a text longer than the context. */
	private noteQuote(insert: string): void {
		const { quote_close, quote_space } = this.state.profile;
		// The two marks may be the same one: only an opening one awaits what follows.
		const opens = this.state.provisional?.kind === 'quote';
		if (!opens && insert !== quote_space + quote_close) return;
		this.state.quoteOpen = this.state.quoteOpenOnLine = opens;
		this.state.spacedQuote = false;
	}
}
