// packages/features/hotstrings/web/tests/web/unit/typography_rules.test.ts

/**
 * What each concerned character does on screen at its boundaries, what the
 * next one does to a provisional conversion, and the edit the caller is given.
 */

import { describe, expect, it } from 'vitest';
import { TypographyEngine, type TypographySettings } from '../../../src/web/index.js';
import { DATA, DEFAULTS, typeText } from './typing_session.js';

const fr = DATA.languages.fr!;
const S = fr.quote_space;
const Q = fr.sign_spaces['?']!;
const C = fr.sign_spaces[':']!;
const OPEN = `«${S}`;
const CLOSE = `${S}»`;

const EN = { language: 'en' };
const HE = { language: 'he' };
const JA = { language: 'ja' };
const SV = { language: 'sv' };

/** Declares one screen per `[typed, shown]` pair. */
function shows(
	name: string,
	pairs: [string, string][],
	changes: Partial<TypographySettings> = {}
): void {
	it.each(pairs)(`${name}: %j`, (typed, shown) => {
		expect(typeText(typed, changes)).toBe(shown);
	});
}

const engine = (changes: Partial<TypographySettings> = {}) =>
	new TypographyEngine(DATA, { ...DEFAULTS, ...changes });

describe('the edit the caller is given', () => {
	it.each([
		['mot', '?', 'spaces', '?', `${Q}?`, {}],
		['l', "'", 'apostrophe', "'", '’', {}],
		["'", '9', 'apostrophe', "'9", '’9', {}],
		["'", 'a', 'apostrophe', "'a", '‘a', EN],
		['a..', '.', 'ellipsis', '...', '…', {}],
		['a --', ' ', 'dashes', '-- ', '— ', {}],
		['', '"', 'quotes', '"', OPEN, {}],
		[`${OPEN}a `, '"', 'quotes', '"', '“', {}],
		['“a', '"', 'quotes', '"', '”', {}],
		['', '«', 'spaces', '«', OPEN, {}],
		['mot', '»', 'spaces', '»', CLOSE, {}],
		['mot ', '»', 'spaces', ' »', CLOSE, {}],
		[OPEN, ' ', 'spaces', `${S} `, S, {}],
		['1:', ' ', 'spaces', ': ', `${C}: `, {}]
	])('%j then %j', (before, char, kind, erase, insert, changes) => {
		const typing = engine(changes);
		// A leading apostrophe waits for the character after it.
		if (before === "'") expect(typing.typed("'", '', true)).toBeNull();
		expect(typing.typed(char, before, true)).toEqual({ kind, erase, insert, undoable: true });
	});

	it('confirms a leading apostrophe without an edit', () => {
		const typing = engine();
		typing.typed("'", '', true);
		expect(typing.typed(' ', "'", true)).toBeNull();
	});

	it('gives the typed text back as an edit Backspace does not undo', () => {
		const typing = engine();
		typing.typed('?', 'mot', true);
		expect(typing.typed('a', `mot${Q}?`, true)).toEqual({
			kind: 'restore',
			erase: `${Q}?a`,
			insert: '?a',
			undoable: false
		});
	});
});

describe('apostrophes', () => {
	shows('waits at a word start', [
		["'9", '’9'],
		["'a", "'a"],
		["' x", "' x"],
		["['9", '[’9']
	]);
	shows(
		'reads the next letter in English',
		[
			["'a", '‘a'],
			["x 'a", 'x ‘a'],
			["['a", '[‘a'],
			["'?", "'?"]
		],
		EN
	);
	shows('leaves code and literals alone', [
		["l'a", 'l’a'],
		["f'", "f'"],
		["a/b'", "a/b'"],
		["5'", "5'"],
		["'mot'", "'mot'"],
		["!'", "!'"]
	]);
	it.each(Array.from(DATA.code.after_apostrophe))('gives the mark back before %s', (next) => {
		expect(typeText(`l'${next}`)).toBe(`l'${next}`);
	});
});

describe('ellipsis', () => {
	shows('makes three dots one mark', [
		['a...', 'a…'],
		['...', '…'],
		['a..b', 'a..b'],
		['a/b...', 'a/b...'],
		['a[...', 'a[...'],
		['[...', '[…'],
		['[x...', '[x…'],
		['(x)...', '(x)…'],
		['a ...', 'a …'],
		['x.a..', 'x.a..'],
		['/x...', '/x...'],
		['[/x...', '[/x...']
	]);
	shows('takes the mark back', [
		['a....', 'a....'],
		['a.../', 'a.../'],
		['a...\\', 'a...\\'],
		['3...4', '3...4'],
		['a...4', 'a…4'],
		['3...a', '3…a'],
		['a...b', 'a…b']
	]);
	shows('keeps the dots of a spread', [
		['(...a', '(...a'],
		['[...a', '[...a'],
		['x, ...a', 'x, ...a'],
		[',...a', ',...a'],
		['x ...a', 'x …a'],
		['x ,x ...a', 'x ,x …a'],
		['(...)', '(…)'],
		['x, ...1', 'x, …1'],
		['x ,a...b', 'x ,a…b']
	]);
	it('leaves a fourth dot alone', () => {
		expect(engine().typed('.', 'a...', true)).toBeNull();
		expect(engine().typed('.', '.a.', true)).toBeNull();
	});
});

describe('punctuation signs', () => {
	shows('takes its space', [
		['mot?', `mot${Q}?`],
		['mot ?', `mot${Q}?`],
		['5 ?', `5${Q}?`],
		[') ?', `)${Q}?`],
		['mot »?', `mot${CLOSE}${Q}?`],
		['12?', `12${Q}?`],
		['c?', `c${Q}?`],
		['a1:', `a1${C}:`],
		['1a:', `1a${C}:`],
		['ab:', `ab${C}:`],
		['):', `)${C}:`]
	]);
	shows(
		'is no punctuation',
		[
			[' ?', ' ?'],
			['?', '?'],
			['( ?', '( ?'],
			[']:', ']:'],
			['c:', 'c:'],
			['a::', 'a::'],
			['a:b:', 'a:b:'],
			['12:', '12:'],
			['x http:', 'x http:'],
			['HTTP:', 'HTTP:'],
			['a/b?', 'a/b?'],
			['mot-?', 'mot-?']
		],
		{}
	);
	shows('waits for the next character', [
		['mot?a', 'mot?a'],
		['mot ?a', 'mot ?a'],
		['mot? ', `mot${Q}? `],
		['mot?\t', `mot${Q}?\t`],
		['mot?\n', `mot${Q}?\n`],
		['mot?\r', `mot${Q}?\r`],
		[`mot?${S}`, `mot${Q}?${S}`],
		['mot??', `mot${Q}??`],
		['mot??a', 'mot??a'],
		['mot?!)a', 'mot?!)a'],
		['mot;)', 'mot;)']
	]);
	shows('is confirmed by its space after a number', [
		['étape 1: ', `étape 1${C}: `],
		['c: ', 'c: '],
		['a ( : ', 'a ( : ']
	]);
	shows('is left alone with spaces off', [['étape 1: ', 'étape 1: ']], { spaces: false });
});

describe('guillemets and dashes', () => {
	shows('spaces a guillemet typed as such', [
		['«', OPEN],
		['mot »', `mot${CLOSE}`],
		['mot»', `mot${CLOSE}`],
		['»', '»'],
		[`mot${S}»`, `mot${CLOSE}`],
		['mot\n»', 'mot\n»']
	]);
	shows('does not double the space after an opening quote', [
		['« a', `${OPEN}a`],
		[`«${S}a`, `${OPEN}a`],
		[`a${S} `, `a${S} `]
	]);
	it('keeps that space while either of its switches is on', () => {
		expect(engine({ quotes: false }).typed(' ', OPEN, true)).not.toBeNull();
		expect(engine({ spaces: false }).typed(' ', OPEN, true)).not.toBeNull();
		expect(engine({ spaces: false, quotes: false }).typed(' ', OPEN, true)).toBeNull();
		expect(engine({ language: 'de' }).typed(' ', `„${S}`, true)).toBeNull();
	});
	it('keeps a no-break space typed away from an opening quote', () => {
		expect(engine().typed(S, '«a', true)).toBeNull();
		expect(engine().typed(' ', `x${S}`, true)).toBeNull();
	});
	it('takes only a plain space as the habit of spacing inside quotes', () => {
		const typing = engine();
		typing.typed(S, OPEN, true);
		expect(typing.typed('"', `${OPEN}mot `, true)?.insert).toBe('“');
	});
	shows('turns two hyphens standing alone into a dash', [
		['a -- ', 'a — '],
		['-- ', '— '],
		['a\n-- ', 'a\n— '],
		['a-- ', 'a-- '],
		['- ', '- '],
		['a - ', 'a - ']
	]);
	it('knows no dash when the start of the line is unknown', () => {
		expect(engine().typed(' ', '--', false)).toBeNull();
	});
});

describe('double quotes', () => {
	shows('opens and closes by what precedes', [
		['"', OPEN],
		['"a"', `${OPEN}a${CLOSE}`],
		['""', '""'],
		['"a "b"', `${OPEN}a “b”`],
		['"a "b" c"', `${OPEN}a “b” c${CLOSE}`],
		['x "', `x ${OPEN}`],
		['12"', '12"']
	]);
	shows('leaves the quotes of code straight', [
		['f("', 'f("'],
		['git -m "', 'git -m "'],
		['("', `(${OPEN}`],
		['a ("', `a (${OPEN}`],
		['a-m "', `a-m ${OPEN}`],
		['- "', `- ${OPEN}`],
		['-1 "', `-1 ${OPEN}`]
	]);
	it('opens right after a dash glued to an option', () => {
		expect(engine().typed('"', '-a—', true)?.insert).toBe(OPEN);
	});
	shows('does not open an inner quote twice', [['"a “ "', `${OPEN}a “ "`]]);
	shows('has no inner quote to open in English', [['"a "', '“a “']], EN);
	shows('closes over single quotes left straight', [['"a \'b\'"', `${OPEN}a 'b'${CLOSE}`]]);
	shows('stays straight where nothing closes', [['"a -"', '“a -"']], EN);
	it('keeps a straight quotation straight', () => {
		expect(engine().typed('"', "x '", true)).toBeNull();
		expect(engine().typed('"', 'say "x ', true)).toBeNull();
	});
	shows('closes for an author who types the inner space', [
		['" mot "', `${OPEN}mot${CLOSE}`],
		['" mot.\nfin. "', `${OPEN}mot.\nfin.${CLOSE}`],
		['" mot\nfin "', `${OPEN}mot\nfin ${OPEN}`],
		['" mot. "', `${OPEN}mot.${CLOSE}`]
	]);
	shows(
		'opens glued in a script written without spaces',
		[
			['彼"', '彼「'],
			['あ"', 'あ「'],
			['\u3000"', '\u3000「'],
			['é"', 'é"'],
			['€"', '€"'],
			['あ"い"', 'あ「い」'],
			['彼"は"と', '彼「は」と']
		],
		JA
	);
	shows('takes a Hebrew closing mark back when the word goes on', [['"כן"ה', '”כן"ה']], HE);
	shows('closes in Swedish', [['x ”a"', 'x ”a”']], SV);
});

describe('what each switch owns', () => {
	shows('apostrophe', [["l'", "l'"]], { apostrophe: false });
	shows('quotes', [['"a', '"a']], { quotes: false });
	shows('ellipsis', [['a...', 'a...']], { ellipsis: false });
	shows('spaces', [['mot ? «a»', 'mot ? «a»']], { spaces: false });
	shows('dashes', [['a -- ', 'a -- ']], { dashes: false });
});
