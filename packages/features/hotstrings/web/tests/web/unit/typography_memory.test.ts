// packages/features/hotstrings/web/tests/web/unit/typography_memory.test.ts

/**
 * What the typography engine remembers: the text a pause forgot, an undone
 * place, a provisional conversion, the open quotes and braces.
 */

import { describe, expect, it } from 'vitest';
import { TypographyEngine } from '../../../src/web/index.js';
import { DATA, DEFAULTS } from './typing_session.js';

const fr = DATA.languages.fr!;
const S = fr.quote_space;
const Q = fr.sign_spaces['?']!;
const OPEN = `«${S}`;
const CLOSE = `${S}»`;
const LIMIT = DATA.context_chars;

/** A buffer that fills the context and ends with `tail`. */
const long = (tail: string) => 'b '.repeat(LIMIT / 2) + tail;

const engine = (language = 'fr') => new TypographyEngine(DATA, { ...DEFAULTS, language });

/** Types one character after a buffer, as a driver that knows its start does. */
const typed = (typing: TypographyEngine, char: string, before: string) =>
	typing.typed(char, before, true);

/** An engine whose conversion of `?` after `before` was undone. */
function undone(before: string): TypographyEngine {
	const typing = engine();
	typing.undone(typed(typing, '?', before)!.erase);
	return typing;
}

describe('a new engine', () => {
	it('names the language it does not know', () => {
		expect(() => engine('klingon')).toThrow(/unknown typography language klingon/);
	});
	it('reads the buffer it is given alone', () => {
		expect(typed(engine(), ' ', '--')?.insert).toBe('— ');
	});
	it('remembers no quotation and no spacing habit', () => {
		expect(typed(engine(), '"', long('b'))).toBeNull();
		expect(typed(engine(), '"', `${OPEN}a `)?.insert).toBe('“');
	});
});

describe('what a pause forgets', () => {
	it('finds the opening quote after one pause, not after a second', () => {
		let typing = engine();
		typing.hold(`${OPEN}mot`);
		expect(typed(typing, 'a', '')).toBeNull();
		expect(typed(typing, '"', 'a')?.insert).toBe(CLOSE);
		typing = engine();
		typing.hold(`${OPEN}mot`);
		typed(typing, 'a', '');
		typed(typing, 'b', '');
		expect(typed(typing, '"', 'ab')).toBeNull();
	});

	it('keeps no more than the context', () => {
		const typing = engine();
		typing.hold(`\`\`\`${'a '.repeat(LIMIT)}`);
		expect(typed(typing, '.', '..')?.insert).toBe('…');
	});

	it('leaves it out once the buffer fills the context', () => {
		for (const before of [long('mot'), long('mot').slice(-LIMIT)]) {
			const typing = engine();
			typing.hold('``` ');
			expect(typed(typing, '?', before)?.insert).toBe(`${Q}?`);
		}
		const typing = engine();
		typing.hold('``` ');
		expect(typed(typing, '?', 'mot')).toBeNull();
	});

	it('remembers an edit that reached into the held text', () => {
		const dash = engine();
		dash.hold('a --');
		expect(typed(dash, ' ', '')?.insert).toBe('— ');
		expect(dash['held']).toBe('a ');
	});

	it('keeps the held text for an edit inside the buffer', () => {
		const typing = engine();
		typing.hold('x ');
		typing.typed(' ', '--', false);
		expect(typing['held']).toBe('x ');
	});
});

describe('a caret that moved', () => {
	it('drops the pending conversion', () => {
		const typing = engine();
		typed(typing, '?', 'mot');
		typing.forget();
		expect(typed(typing, 'a', `mot${Q}?`)).toBeNull();
	});

	it('drops the held text and the braces', () => {
		const typing = engine();
		typing.hold('{ ');
		typed(typing, '{', 'a');
		typing.forget();
		expect(typed(typing, '?', 'mot')?.insert).toBe(`${Q}?`);
		expect(typed(typing, '?', long('mot'))?.insert).toBe(`${Q}?`);
	});

	it('drops the quotation and the spacing habit', () => {
		const typing = engine();
		typed(typing, '"', '');
		typed(typing, ' ', OPEN);
		typing.forget();
		expect(typed(typing, '"', long('b'))).toBeNull();
		expect(typed(typing, '"', `${OPEN}a `)?.insert).toBe('“');
	});

	it('is what an emptied buffer without held text does not say', () => {
		const typing = engine();
		typed(typing, '"', 'x ');
		typed(typing, 'a', '');
		expect(typed(typing, '"', long('b'))?.insert).toBe(CLOSE);
	});
});

describe('the quotation and the braces remembered', () => {
	it('closes a quotation out of sight, and only once', () => {
		const typing = engine();
		typed(typing, '"', 'x ');
		expect(typed(typing, '"', long('b'))?.insert).toBe(CLOSE);
		expect(typed(typing, '"', long('b'))).toBeNull();
	});

	it('keeps the quotation through an inner quote and other edits', () => {
		const typing = engine();
		typed(typing, '"', 'x ');
		expect(typed(typing, '"', `${OPEN}a (`)?.insert).toBe('“');
		typed(typing, '.', 'a..');
		expect(typed(typing, '"', long('b'))?.insert).toBe(CLOSE);
	});

	it.each(['\n', '\r'])('opens a quotation again after the line break %j', (lineBreak) => {
		const typing = engine();
		typed(typing, '"', 'x ');
		expect(typed(typing, lineBreak, `x ${OPEN}`)).toBeNull();
		expect(typed(typing, '"', long(''))?.insert).toBe(OPEN);
	});

	it('forgets the quotation given back as two straight quotes', () => {
		const typing = engine();
		typed(typing, '"', '');
		expect(typed(typing, '"', OPEN)?.kind).toBe('restore');
		expect(typed(typing, '"', long('b'))).toBeNull();
	});

	it('reopens a Hebrew quotation whose closing mark is taken back', () => {
		const typing = engine('he');
		typed(typing, '"', '');
		typed(typing, 'a', '”');
		typed(typing, '"', '”a');
		expect(typed(typing, 'b', '”a”')?.kind).toBe('restore');
		expect(typed(typing, '"', long('b'))?.insert).toBe('”');
	});

	it('keeps a quotation closed when another conversion is taken back', () => {
		const typing = engine();
		typed(typing, '?', 'mot');
		typed(typing, 'a', `mot${Q}?`);
		expect(typed(typing, '"', long('b'))).toBeNull();
	});

	it('keeps a quotation open when another conversion is taken back', () => {
		const typing = engine();
		typed(typing, '"', 'x ');
		typed(typing, '?', `${OPEN}mot`);
		expect(typed(typing, 'a', `${OPEN}mot${Q}?`)?.kind).toBe('restore');
		expect(typed(typing, '"', long('b'))?.insert).toBe(CLOSE);
	});

	it('counts the braces typed, out of sight', () => {
		const typing = engine();
		typed(typing, '{', 'a ');
		expect(typed(typing, '?', long('mot'))).toBeNull();
		typed(typing, '}', 'a {');
		expect(typed(typing, '?', long('mot'))?.insert).toBe(`${Q}?`);
	});
});

describe('an undone place', () => {
	it('is left alone', () => {
		const typing = undone('mot');
		expect(typed(typing, '?', 'mot')).toBeNull();
		expect(typed(typing, 'a', 'mot?')).toBeNull();
		expect(typed(typing, '?', 'autre')?.insert).toBe(`${Q}?`);
	});

	it('is only the last edit, undone with its own text', () => {
		let typing = engine();
		typed(typing, '?', 'mot');
		typing.undone('something else');
		expect(typed(typing, '?', 'mot')?.insert).toBe(`${Q}?`);
		typing = engine();
		typed(typing, '?', 'mot');
		typed(typing, 'x', 'mot');
		typing.undone('?');
		expect(typed(typing, '?', 'mot')?.insert).toBe(`${Q}?`);
		expect(() => engine().undone('?')).not.toThrow();
	});

	it('survives an undo that answers no edit', () => {
		const typing = undone('mot');
		typing.undone('zz');
		expect(typed(typing, '?', 'mot')).toBeNull();
	});

	it('is left alone when the edit took back a space too', () => {
		const typing = undone('mot ');
		expect(typed(typing, '?', 'mot ')).toBeNull();
	});

	it('does not reach further on in the same text', () => {
		expect(typed(undone('mot'), '?', 'mot? et')?.insert).toBe(`${Q}?`);
		const typing = engine();
		typing.undone(typed(typing, "'", 'l')!.erase);
		expect(typed(typing, '«', "l'")?.insert).toBe(OPEN);
	});

	it('tells a short beginning from the same words further on', () => {
		expect(typed(undone('mot'), '?', 'le mot')?.insert).toBe(`${Q}?`);
		expect(typed(undone('mot'), '?', 'xmot')?.insert).toBe(`${Q}?`);
		const short = `a${' b'.repeat(15)}`;
		expect(typed(undone(short), '?', `x ${short}`)?.insert).toBe(`${Q}?`);
		const full = `ab${' b'.repeat(15)}`;
		expect(typed(undone(full), '?', `x ${full}`)).toBeNull();
		expect(typed(undone(full), '?', full)).toBeNull();
	});

	it('is recognized by its last 32 characters', () => {
		const tail = `cd${' e'.repeat(15)}`;
		expect(typed(undone(`zzz ${tail}`), '?', `yyy ${tail}`)).toBeNull();
		expect(typed(undone(`zzz ${tail}`), '?', `zzzQ${tail}`)).toBeNull();
		expect(typed(undone(`zzz ${tail}`), '?', `zzz Xd${tail.slice(2)}`)?.insert).toBe(`${Q}?`);
	});

	it('is not found where its text does not stand', () => {
		const tail = `cd${' e'.repeat(15)}`;
		expect(typed(undone(tail), '?', 'mot')?.insert).toBe(`${Q}?`);
	});

	it('is the latest of two identical places', () => {
		const place = `cd${' e'.repeat(15)}`;
		expect(typed(undone(place), '?', `${place}? ${place}`)).toBeNull();
	});

	it('is forgotten when the caret moves', () => {
		let typing = undone('mot');
		typing.forget();
		expect(typed(typing, '?', 'mot')?.insert).toBe(`${Q}?`);
		typing = engine();
		const edit = typed(typing, '?', 'mot')!;
		typing.forget();
		typing.undone(edit.erase);
		expect(typed(typing, '?', 'mot')?.insert).toBe(`${Q}?`);
	});
});

describe('a closing mark typed by hand', () => {
	// Longer than the text the engine reads, on one line: only its memory is left.
	const long = `${'a'.repeat(DATA.context_chars + 1)} `;

	it.each(['mot ', 'mot\u202f', 'mot\u00a0'])(
		'closes the remembered quotation after %j',
		(before) => {
			const engine = new TypographyEngine(DATA, { ...DEFAULTS, language: 'fr' });
			engine.typed('"', '', true);
			engine.typed('»', `«\u00a0${before}`, false);
			expect(engine.typed('"', long, false)?.insert.startsWith('«')).toBe(true);
		}
	);
});

describe('a Backspace and the text the engine keeps', () => {
	const french = () => new TypographyEngine(DATA, { ...DEFAULTS, language: 'fr' });
	const long = `${'a'.repeat(DATA.context_chars + 1)} `;

	/** Types `un "` as a driver does: the engine keeps the line that opens a word. */
	function opened() {
		const engine = french();
		const edit = engine.typed('"', 'un ', true)!;
		engine.hold(`un ${edit.insert}`);
		return { engine, edit };
	}

	it('forgets the quotation an undo took back', () => {
		const { engine, edit } = opened();
		engine.undone(edit.erase);
		engine.erased('"');
		expect(engine.typed('"', 'un mot', true)?.insert ?? '').not.toContain('»');
	});

	it('replaces no space that was erased', () => {
		const engine = french();
		engine.hold('«\u00a0v ');
		engine.erased(null);
		expect(engine.typed('?', '', true)?.erase).toBe('?');
	});

	it('closes the remembered quotation once its mark is erased', () => {
		const { engine } = opened();
		engine.erased(null);
		engine.erased(null);
		expect(engine.typed('"', long, false)?.insert.startsWith('«')).toBe(true);
	});

	it('closes it when the mark is erased from the caller’s own text', () => {
		const engine = french();
		engine.typed('"', '', true);
		engine.erased('«');
		expect(engine.typed('"', long, false)?.insert.startsWith('«')).toBe(true);
	});

	it('keeps the quotation when another character is erased', () => {
		const { engine } = opened();
		engine.erased('x');
		// Still open: the next quote is an inner one.
		expect(engine.typed('"', long, false)?.insert.startsWith('«')).toBe(false);
	});

	// Hebrew writes one mark at both ends: erasing or typing it says nothing of
	// which end it was.
	it('keeps a quotation whose two marks are the same when one is erased', () => {
		const engine = new TypographyEngine(DATA, { ...DEFAULTS, language: 'he' });
		engine.typed('"', '', true);
		engine.erased('”');
		expect(engine.typed('"', long.trimEnd(), false)?.insert).toBe('”');
	});

	it('keeps it when that mark is typed by hand', () => {
		const engine = new TypographyEngine(DATA, { ...DEFAULTS, language: 'he' });
		engine.typed('"', '', true);
		engine.typed('”', long, false);
		expect(engine.typed('"', long.trimEnd(), false)?.insert).toBe('”');
	});

	it('does nothing when there is nothing left to erase', () => {
		const engine = french();
		engine.erased(null);
		expect(engine.typed("'", 'l', true)?.insert).toBe('’');
	});
});
