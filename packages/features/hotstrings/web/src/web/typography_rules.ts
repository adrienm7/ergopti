// packages/features/hotstrings/web/src/web/typography_rules.ts

/**
 * One rule per character the typography concerns, and what the next character
 * does to a conversion that was only provisional (design page typography.md).
 * A rule receives the text before the caret and answers an edit or null.
 */

import {
	closesAfter,
	closesStraightQuote,
	isStringPrefix,
	openBraces,
	openQuotes,
	type OpenQuotes
} from './typography_code.js';
import {
	endsName,
	endsProse,
	isCodeWord,
	isDigit,
	isIn,
	isLetter,
	LINE_BREAKS,
	opensWord,
	wordBefore
} from './typography_text.js';
import type {
	Provisional,
	TypographyData,
	TypographyEdit,
	TypographyProfile,
	TypographySettings,
	TypographyState
} from './typography_types.js';

/** The rule of one character. */
export type TypographyRule = (
	state: TypographyState,
	text: string,
	startKnown: boolean,
	char: string
) => TypographyEdit | null;

/** From here on, scripts whose words no space separates, and their punctuation. */
const FIRST_WIDE = '\u3000';

const edit = (kind: TypographyEdit['kind'], erase: string, insert: string): TypographyEdit => ({
	kind,
	erase,
	insert,
	undoable: true
});

/**
 * What the next character does to each provisional conversion: true takes it
 * back, an edit completes it, false confirms it.
 */
const SETTLE: Record<
	Provisional['kind'],
	(state: TypographyState, held: Provisional, char: string) => TypographyEdit | boolean
> = {
	leading({ data, profile }, held, char) {
		if (isDigit(char)) return edit('apostrophe', held.tail + char, data.apostrophe + char);
		if (!isLetter(data, char) || profile.leading_apostrophe === '') return false;
		return edit('apostrophe', held.tail + char, profile.leading_apostrophe + char);
	},
	// « "" » is no quotation.
	quote: (_state, _held, char) => char === '"',
	// In Hebrew, a letter shows that the mark stood inside a word.
	closing: ({ data }, _held, char) => isLetter(data, char),
	apostrophe: ({ data }, _held, char) => isIn(data.code.after_apostrophe, char),
	ellipsis: ({ data }, held, char) =>
		isIn(data.code.after_ellipsis, char) ||
		(isDigit(held.detail!) && isDigit(char)) ||
		(isIn(data.code.spread_openers, held.detail!) && isLetter(data, char)),
	sign(state, held, char) {
		if (isIn(` \t${LINE_BREAKS}${state.data.no_break}`, char)) return false;
		if (!isIn(state.data.after_sign[held.detail!] as string, char)) return true;
		// « ?! », « ?) »: still a sentence, still provisional.
		state.provisional = { ...held, tail: held.tail + char, original: held.original + char };
		return false;
	}
};

/** Confirms, completes or takes back the provisional conversion. */
export function settle(state: TypographyState, char: string, text: string): TypographyEdit | null {
	const held = state.provisional;
	if (held === null) return null;
	state.provisional = null;
	if (!text.endsWith(held.tail)) return null;
	const verdict = SETTLE[held.kind](state, held, char);
	if (typeof verdict === 'object') return verdict;
	if (!verdict) return null;
	if (held.kind === 'quote' || held.kind === 'closing')
		state.quoteOpen = state.quoteOpenOnLine = held.kind === 'closing';
	return {
		kind: 'restore',
		erase: held.tail + char,
		insert: held.original + char,
		undoable: false
	};
}

/** `'`: an apostrophe after a letter, provisional at a word start. */
const apostrophe: TypographyRule = (state, text, startKnown) => {
	const { data } = state;
	const prev = text.slice(-1);
	if (opensWord(state, prev, startKnown) || prev === '[') {
		// Stryker disable next-line StringLiteral: a leading apostrophe is completed or confirmed, never given back, so its `original` is not read.
		state.provisional = { kind: 'leading', tail: "'", original: "'" };
		return null;
	}
	if (!isLetter(data, prev) || isStringPrefix(state, text)) return null;
	if (isCodeWord(data, wordBefore(data, text)) || closesStraightQuote(state, text)) return null;
	state.provisional = { kind: 'apostrophe', tail: data.apostrophe, original: "'" };
	return edit('apostrophe', "'", data.apostrophe);
};

/**
 * Whether `"` after this opener belongs to the value of a command's option,
 * « -m "message" ». A call's `name("` is already a line of code (`isCode`).
 */
function opensCode({ data }: TypographyState, text: string): boolean {
	// A shell takes any number of spaces between an option and its value.
	return text.endsWith(' ') && /^-+[a-z]/i.test(wordBefore(data, text.replace(/ +$/, '')));
}

/** `"` where a word can start. */
function openingQuote(
	state: TypographyState,
	text: string,
	open: OpenQuotes
): TypographyEdit | null {
	const { quote_open, quote_space, inner_open } = state.profile;
	if (opensCode(state, text)) return null;
	// The user puts spaces inside the quotes: this one closes. A quotation
	// opened in an earlier paragraph closes only where a sentence ends.
	const endsSentence = isIn(state.data.sentence_ends, text.slice(-2, -1));
	const closes = open.outerOnLine || (open.outer && endsSentence);
	if (text.endsWith(' ') && state.spacedQuote && closes) return closingQuote(state, ' "');
	if (open.outerOnLine && inner_open !== '')
		return open.inner > 0 ? null : edit('quotes', '"', inner_open);
	const insert = quote_open + quote_space;
	state.provisional = { kind: 'quote', tail: insert, original: '"' };
	return edit('quotes', '"', insert);
}

/** The quote that closes the quotation; `erase` is what the user typed for it. */
function closingQuote(state: TypographyState, erase: string): TypographyEdit {
	const insert = state.profile.quote_space + state.profile.quote_close;
	if (state.profile.quote_in_word)
		state.provisional = { kind: 'closing', tail: insert, original: erase };
	return edit('quotes', erase, insert);
}

/** `"`: opens or closes according to what precedes it. */
const quote: TypographyRule = (state, text, startKnown) => {
	const { inner_close, glued_quotes } = state.profile;
	const prev = text.slice(-1);
	const open = openQuotes(state, text);
	if (open.straightOnLine) return null;
	const opensGlued = glued_quotes && !open.outer && prev >= FIRST_WIDE;
	if (opensGlued || opensWord(state, prev, startKnown)) return openingQuote(state, text, open);
	// « 'word'" »: single quotes left straight end inside the quotation.
	const closes = closesAfter(state, prev) || (prev === "'" && open.outerOnLine);
	if (!closes) return null;
	// A language without inner quotes never counts one.
	if (open.inner > 0) return edit('quotes', '"', inner_close);
	return open.outer ? closingQuote(state, '"') : null;
};

/** A space of any kind after `«` and its own space: the user's habit, not doubled. */
const afterQuote: TypographyRule = (state, text, _startKnown, typed) => {
	const { quote_open, quote_space } = state.profile;
	const prev = text.slice(-1);
	if (quote_space === '' || !(state.settings.spaces || state.settings.quotes)) return null;
	if (!isIn(state.data.no_break, prev) || text.slice(-2, -1) !== quote_open) return null;
	if (typed === ' ') state.spacedQuote = true;
	return edit('spaces', prev + typed, prev);
};

/** Whether `sign` typed right after the text is punctuation of a prose word. */
function takesGluedSign({ data }: TypographyState, text: string, sign: string): boolean {
	if (!endsProse(data, text.slice(-1), data.before_glued_sign)) return false;
	const word = wordBefore(data, text);
	if (isCodeWord(data, word)) return false;
	if (sign !== ':') return true;
	// A drive letter, an emoji code or an address, a URL scheme.
	return (
		!/^[a-z]$/i.test(word) &&
		!word.includes(':') &&
		!data.code.url_schemes.includes(word.toLowerCase())
	);
}

/** What the user typed for a sign, the space before it included, or null when it is no punctuation. */
function typedSign(state: TypographyState, text: string, sign: string): string | null {
	const { data } = state;
	if (text.endsWith(' '))
		return endsProse(data, text.slice(-2, -1), data.before_spaced_sign) ? ` ${sign}` : null;
	if (!takesGluedSign(state, text, sign)) return null;
	// « 12:30 »: a number takes its space only once a space follows the colon.
	return sign === ':' && /^\d+$/.test(wordBefore(data, text)) ? null : sign;
}

/** A sign: the typed space before it becomes the no-break one, or it gets its own. */
const signRule: TypographyRule = (state, text, _startKnown, sign) => {
	const space = state.profile.sign_spaces[sign] as string;
	const typed = typedSign(state, text, sign);
	if (typed === null) return null;
	state.provisional = { kind: 'sign', tail: space + sign, original: typed, detail: sign };
	return edit('spaces', typed, space + sign);
};

/** `«` typed as such: the space inside it. */
const guillemetOpens: TypographyRule = (state, _text, _startKnown, char) =>
	edit('spaces', char, char + state.profile.quote_space);

/** `»` typed as such: the no-break space before it. */
const guillemetCloses: TypographyRule = (state, text, _startKnown, char) => {
	const prev = text.slice(-1);
	const insert = state.profile.quote_space + char;
	if (prev === ' ') return edit('spaces', ` ${char}`, insert);
	return prev === '' || isIn(state.data.no_break + LINE_BREAKS, prev)
		? null
		: edit('spaces', char, insert);
};

/** The third dot of `...`. */
const dots: TypographyRule = (state, text) => {
	if (!text.endsWith('..')) return null;
	const { data } = state;
	const prev = text.slice(-3, -2);
	// The two dots typed before this one change nothing to what makes a word code.
	// Stryker disable next-line StringLiteral: what replaces the `[` of « [...a » only has to hold no code character.
	const word = wordBefore(data, text).replace(/^\[/, '');
	if (prev === '.' || isCodeWord(data, word)) return null;
	// « [...a, ...b] »: what a comma separates counts as following it.
	const detail = prev === ' ' && text.slice(-4, -3) === ',' ? ',' : prev;
	state.provisional = { kind: 'ellipsis', tail: data.ellipsis, original: '...', detail };
	return edit('ellipsis', '...', data.ellipsis);
};

/** Whether the text ends with `--` standing between spaces or at a line start. */
function isDash(text: string, startKnown: boolean): boolean {
	if (!text.endsWith('--')) return false;
	const prev = text.slice(-3, -2);
	return prev === '' ? startKnown : isIn(` ${LINE_BREAKS}`, prev);
}

/** A space: doubled after an opening quote, or what settles a glued sign or a dash. */
const spaceRule: TypographyRule = (state, text, startKnown) => {
	const prev = text.slice(-1);
	if (prev === '-')
		return state.settings.dashes && isDash(text, startKnown)
			? edit('dashes', '-- ', `${state.profile.dash} `)
			: null;
	if (isIn(state.data.no_break, prev)) return afterQuote(state, text, startKnown, ' ');
	if (!state.settings.spaces) return null;
	// « étape 1: »: the no-break space a glued sign still lacks once its space confirms it.
	const space = state.profile.sign_spaces[prev];
	if (space === undefined || !takesGluedSign(state, text.slice(0, -1), prev)) return null;
	return edit('spaces', `${prev} `, `${space}${prev} `);
};

/** A brace: no edit, but the text between two of them is code. */
const brace: TypographyRule = (state, text, _startKnown, char) => {
	state.braces = openBraces(state, text + char);
	return null;
};

const lineBreak: TypographyRule = (state) => {
	state.quoteOpenOnLine = false;
	return null;
};

/** The rule of each character the settings concern. */
export function dispatch(
	data: TypographyData,
	settings: TypographySettings,
	profile: TypographyProfile
): Map<string, TypographyRule> {
	const rules = new Map<string, TypographyRule>([
		[' ', spaceRule],
		['{', brace],
		['}', brace],
		['\n', lineBreak],
		['\r', lineBreak]
	]);
	for (const char of data.no_break) rules.set(char, afterQuote);
	if (settings.apostrophe) rules.set("'", apostrophe);
	if (settings.quotes) rules.set('"', quote);
	if (settings.ellipsis) rules.set('.', dots);
	if (settings.spaces) {
		for (const sign of Object.keys(profile.sign_spaces)) rules.set(sign, signRule);
		if (profile.quote_space !== '')
			rules.set(profile.quote_open, guillemetOpens).set(profile.quote_close, guillemetCloses);
	}
	return rules;
}
