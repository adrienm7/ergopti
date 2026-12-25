// packages/features/hotstrings-web/src/web/typography_types.ts

/** The data, settings, edits and memory of the typography engine (typography.ts). */

/** The spacing and quotes of one language. */
export interface TypographyProfile {
	quote_open: string;
	quote_close: string;
	quote_space: string;
	inner_open: string;
	inner_close: string;
	sign_spaces: Record<string, string>;
	leading_apostrophe: string;
	dash: string;
	/** No space separates a quotation from the text before it (Chinese, Japanese). */
	glued_quotes: boolean;
	/** The mark also stands inside a word (Hebrew acronyms). */
	quote_in_word: boolean;
	/** What the first-run wizard shows: a text as typed, then the result. */
	example: { typed: string; shown: string };
}

/** The rule data, typography.json. */
export interface TypographyData {
	context_chars: number;
	letters: [number, number][];
	apostrophe: string;
	ellipsis: string;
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
export interface Provisional {
	kind: 'sign' | 'apostrophe' | 'leading' | 'ellipsis' | 'quote' | 'closing';
	/** What the screen holds since the conversion. */
	tail: string;
	/** What was typed for it. */
	original: string;
	/** The sign, or the character before the ellipsis; only those two conversions have one. */
	detail?: string;
}

/** The engine's memory of the current text, shared by its rules. */
export interface TypographyState {
	readonly data: TypographyData;
	readonly settings: TypographySettings;
	readonly profile: TypographyProfile;
	/** What a quote can follow, the language's own quotes each on their side. */
	readonly beforeOpening: string;
	readonly beforeClosing: string;
	provisional: Provisional | null;
	/** The user puts spaces inside the quotes just opened. */
	spacedQuote: boolean;
	/** A quotation is open, for a text longer than the context. */
	quoteOpen: boolean;
	quoteOpenOnLine: boolean;
	/** The `{` open when the text outgrew the context. */
	braces: number;
}
