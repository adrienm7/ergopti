// packages/features/hotstrings/web/tests/web/unit/typography.test.ts

/**
 * The typography rules: the vectors every Ergopti engine replays, then the
 * properties of design page typography.md on whole texts. Correct typography
 * never changes, code and addresses never change, and three French novels
 * typed the plain way come back as their typographic originals.
 */

import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { TypographyEngine, type TypographySettings } from '../../../src/web/index.js';
import { repositoryPath } from './repository_root.js';
import { DATA, DEFAULTS, typeText } from './typing_session.js';

const NBSP = '\u00a0';
const NNBSP = '\u202f';

interface Corpus {
	vectors: {
		name: string;
		typed: string;
		screen: string;
		settings?: Partial<TypographySettings>;
	}[];
	neutral: string[];
	correct: string[];
}

const corpus = JSON.parse(
	readFileSync(
		repositoryPath('ergoptia.shared', 'tests/corpus/hotstrings/typography.cases.json'),
		'utf8'
	)
) as Corpus;

describe('the shared vectors', () => {
	it.each(corpus.vectors)('$name', ({ typed, screen, settings }) => {
		expect(typeText(typed, settings)).toBe(screen);
	});
	it.each(corpus.neutral)('leaves %j as it is', (text) => {
		expect(typeText(text)).toBe(text);
	});
	it.each(corpus.correct)('never changes %j', (text) => {
		expect(typeText(text)).toBe(text);
	});
});

describe('the examples of the first-run wizard', () => {
	it.each(Object.entries(DATA.languages))(
		'%s: typing gives the text shown',
		(language, profile) => {
			expect(typeText(profile.example.typed, { language })).toBe(profile.example.shown);
			expect(typeText(profile.example.shown, { language })).toBe(profile.example.shown);
		}
	);
});

describe('the value of a command option', () => {
	it.each(['git commit -m  "', 'run --msg   "'])(
		'keeps its quote straight after several spaces: %j',
		(typed) => {
			expect(typeText(typed, { language: 'fr' })).toBe(typed);
		}
	);
});

describe('the engine', () => {
	it('refuses an unknown language', () => {
		expect(() => new TypographyEngine(DATA, { ...DEFAULTS, language: 'klingon' })).toThrow(
			RangeError
		);
	});

	it('forgets the text before a caret that moved, and an undo that is not its own', () => {
		const engine = new TypographyEngine(DATA, DEFAULTS);
		engine.hold('un «\u00a0mot');
		engine.forget();
		expect(engine.typed('"', '', true)?.insert).toBe(`«${NBSP}`);
		engine.undone('another text');
		expect(engine.typed("'", 'l', true)?.insert).toBe('’');
	});

	it('keeps the held text once Backspace erased what was typed since', () => {
		const engine = new TypographyEngine(DATA, DEFAULTS);
		engine.hold('l');
		engine.typed('a', '', true);
		engine.erased('a', true);
		expect(engine.typed("'", '', true)?.insert).toBe('’');
	});

	it.each([
		['a letter is left', 'b', false],
		['the text was already empty', null, true]
	])('says nothing of the caret when %s', (_name, erased, leftEmpty) => {
		const engine = new TypographyEngine(DATA, DEFAULTS);
		engine.hold('ml');
		engine.typed('a', '', true);
		engine.erased(erased, leftEmpty);
		expect(engine.typed("'", '', true)).toBeNull();
	});

	it('forgets a held text once another reset emptied the buffer', () => {
		const engine = new TypographyEngine(DATA, DEFAULTS);
		engine.hold('mot');
		expect(engine.typed(' ', '', true)).toBeNull();
		// The caret went elsewhere: an empty buffer that no pause explains.
		expect(engine.typed('?', '', true)).toBeNull();
	});
});

/** A small seeded generator, so a failure can be replayed. */
function randomFrom(seed: number): (limit: number) => number {
	let state = seed;
	return (limit) => {
		state = (state * 1103515245 + 12345) % 2147483648;
		return Math.floor((state / 2147483648) * limit);
	};
}

describe('generated code and addresses never change', () => {
	const random = randomFrom(20261222);
	const pick = (list: readonly string[]): string => list[random(list.length)] as string;
	const word = (): string =>
		pick(['page', 'user', 'l1', 'data', 'été', 'x', 'main', 'id', 'aujourdhui']);
	const digits = (limit: number): string => String(random(limit)).padStart(2, '0');
	const value = (depth: number): unknown =>
		depth === 0 || random(3) === 0
			? pick(["l'eau ?", 'a: b', '...', 'mot ; fin', 'c -- d', 'é "x" !'])
			: random(2) === 0
				? Object.fromEntries([1, 2].map((i) => [word() + i, value(depth - 1)]))
				: { list: [value(depth - 1), random(100), null, true] };
	const makers: Record<string, () => string> = {
		URLs: () =>
			`${pick(['http', 'https', 'ftp'])}://${word()}.fr:${random(9000)}/${word()}?${word()}=${word()}&a=b;c!d#e`,
		'e-mail addresses': () => `${word()}.${word()}+${word()}@${word()}.org`,
		times: () => `à ${digits(24)}:${digits(60)}:${digits(60)}, puis ${random(24)}:${digits(60)}`,
		'IPv6 addresses': () =>
			Array.from({ length: 8 }, () => random(65536).toString(16))
				.join(':')
				.replace(/:.{1,4}:/, '::'),
		'compact JSON': () => JSON.stringify({ a: value(3) }),
		'indented JSON': () => JSON.stringify({ a: value(3) }, null, '\t')
	};
	it.each(Object.keys(makers))('%s', (kind) => {
		for (let i = 0; i < 200; i++) {
			const text = `voir ${(makers[kind] as () => string)()} fin`;
			expect(typeText(text)).toBe(text);
		}
	});
});

describe('French novels typed the plain way', () => {
	const NOVELS = [
		'hemon_maria_chapdelaine',
		'renard_poil_de_carotte',
		'philippe_bubu_de_montparnasse'
	];
	/** Each novel's file, with this repository's width for each no-break space. */
	const original = (name: string): string =>
		readFileSync(repositoryPath('corpus', `catalog/languages/french/original/${name}.txt`), 'utf8')
			.replace(/[\u00a0\u202f]([?!;])/g, `${NNBSP}$1`)
			.replace(/[\u00a0\u202f]([:»])/g, `${NBSP}$1`)
			.replace(/«[\u00a0\u202f]/g, `«${NBSP}`)
			.replace(/(?<!«)[\u00a0\u202f](?![?!;:»])/g, ' ');
	const plain = (text: string, spaced: boolean): string =>
		text
			.replace(/[\u00a0\u202f]/g, spaced ? ' ' : '')
			.replace(/’/g, "'")
			.replace(/[«»“”]/g, '"')
			.replace(/…/g, '...')
			.replace(/—/g, '--');
	/** The marks the rules decide, each with the space it takes. */
	const marks = (text: string): string[] =>
		text.match(
			/['’]|[«“][\u00a0\u202f ]?|[\u00a0\u202f ]?[»”]|"|[\u00a0\u202f ]?[?!:;]|…|\.{3}|—|--/g
		) ?? [];

	// The rates measured on 2026-12-22. What is left is mostly the files' own
	// plain marks and quotations they never close (design page typography.md).
	it.each([
		['hemon_maria_chapdelaine', true, 0.995],
		['hemon_maria_chapdelaine', false, 0.994],
		['renard_poil_de_carotte', true, 0.999],
		['renard_poil_de_carotte', false, 0.999],
		['philippe_bubu_de_montparnasse', true, 0.994],
		['philippe_bubu_de_montparnasse', false, 0.994]
	] as const)('%s, habit spaces %s: at least %d of the marks', (name, spaced, least) => {
		const text = original(name);
		const wanted = marks(text);
		const got = marks(typeText(plain(text, spaced)));
		expect(wanted.length).toBeGreaterThan(2000);
		expect(got.length).toBe(wanted.length);
		const right = wanted.filter((mark, index) => mark === got[index]).length;
		expect(right / wanted.length).toBeGreaterThanOrEqual(least);
	});

	it('leaves the typographic novels as they are, their own plain marks aside', () => {
		for (const name of NOVELS) {
			const text = original(name);
			const lines = typeText(text).split('\n');
			const changed = text.split('\n').filter((line, index) => line !== lines[index]);
			// A changed line holds a mark the file itself left plain.
			for (const line of changed)
				expect(line).toMatch(/[A-Za-zé]'|[^\u00a0\u202f][!:]|«\s{2}|«$|\.{3}/);
			expect(changed.length).toBeLessThanOrEqual(5);
		}
	});
});
