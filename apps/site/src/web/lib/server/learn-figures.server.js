// apps/site/src/web/lib/server/learn-figures.server.js

/**
 * ==============================================================================
 * MODULE: Learn Figures
 * DESCRIPTION:
 * The keyboards an article draws: a line `::figure{…}` of its Markdown becomes a
 * picture made at build time, with its caption and, where it shows amounts, a
 * table of the same figures.
 *
 * FEATURES & RATIONALE:
 * 1. Every letter and amount comes from data_keys.json, the table the text
 *    quotes: the picture and the sentence beside it cannot disagree.
 * 2. Colour is never the only cue: the most used keys are listed in order, and
 *    a key that changes carries its new letter.
 * 3. No script: the page stays a plain document.
 * ==============================================================================
 */

import { LAYOUT_CODES } from '@ergopti/keyviz';
import { dataValue, requiredValue } from './data.server.js';
import { readLocale } from './driver-files.server.js';
import {
	ARROW,
	BETWEEN,
	DEEPEST_TINT,
	drawKeyboard,
	engine,
	figure,
	keycap,
	layoutOf,
	measureCells,
	table,
	tinted
} from './learn-keyboards.server.js';

/** The key names keyviz draws together, by the name their presses are counted under. */
const SHIFT = 'Shift';
const SPACE = 'Space';
/** How many keys the table lists. */
const LISTED = 10;
/** How many letters the table of their places lists: the eight resting keys, and those left out. */
const LISTED_LETTERS = 14;
const LETTERS = [...'abcdefghijklmnopqrstuvwxyz'];
const WHOLE = 100;
/** One attribute of a figure's line. */
const ATTRIBUTE = /(\w+)="([^"]*)"/g;

/** What stands between two layouts of a line. */
const LIST = ',';
/** The keys that tell each shape of keyboard from the others. */
const TELLTALE = Object.freeze({
	iso: ['Enter', 'ShiftLeft', 'IntlBackslash'],
	ansi: ['Enter', 'ShiftLeft', 'Backslash'],
	jis: ['Enter', 'IntlYen', 'IntlRo', 'NonConvert', 'Convert']
});
/** What a Japanese keyboard prints on the two keys no other one has among its letters. */
const JAPANESE_CAPS = Object.freeze({ IntlYen: '¥', IntlRo: 'ろ' });

/** The board the usual layouts are drawn on, as the analyzer names it. */
const ISO = 'iso';
/** The fingers, as the analyzer orders them. */
const FINGERS = ['lp', 'lr', 'lm', 'li', 'lt', 'rt', 'ri', 'rm', 'rr', 'rp'];
const THUMB = 't';
/** A vowel, whatever its accent. */
const VOWEL = /^[aeiouy]\p{M}?$/iu;
/** The hands, as the analyzer's finger names begin. */
const LEFT = 'l';
const RIGHT = 'r';

/** The hand that types a letter on a layout. */
const handOf = (layout, letter) =>
	engine.traceText(layoutOf(layout), letter.toLowerCase(), {}).keys[0].finger[0];

/** Each key's share of the presses on a corpus, most used first. */
function shares(layout, corpus) {
	return [...LAYOUT_CODES, SHIFT]
		.map((code) => ({ code, share: dataValue(`key_use.${layout}.${corpus}.${code}`) ?? 0 }))
		.sort((a, b) => b.share - a.share);
}

/** The keys coloured by how often a text presses them, and the first ones in a table. */
function keyUse({ layout, corpus }, id, { t, number }) {
	const ranked = shares(layout, corpus);
	// The space bar would leave every letter pale: the letters share the scale, it takes its end.
	const most = ranked.find(({ code }) => code !== SPACE).share;
	const tint = (share) => Math.min(DEEPEST_TINT, Math.round((share / most) * DEEPEST_TINT));
	const keys = Object.fromEntries(
		ranked
			.filter(({ code }) => code !== SHIFT)
			.map(({ code, share }) => [code, { style: tinted(tint(share)) }])
	);
	const name = (code) =>
		({ [SPACE]: t('learn.figures.space'), [SHIFT]: t('learn.figures.shift') })[code] ??
		keycap(layout, code);
	const percent = (value) =>
		number(value / 100, { style: 'percent', minimumFractionDigits: 1, maximumFractionDigits: 1 });
	const rows = ranked.slice(0, LISTED).map(({ code, share }) => [name(code), percent(share)]);
	const words = { layout: t(`learn.figures.layouts.${layout}`) };
	const caption = t('learn.figures.key_use.caption', {
		...words,
		text: t(`learn.figures.corpora.${corpus}`),
		count: LISTED,
		share: percent(requiredValue(`key_use.${layout}.${corpus}.top`))
	});
	const listed = table(
		t('learn.figures.key_use.table', words),
		[t('learn.figures.key'), t('learn.figures.presses')],
		rows
	);
	return (
		figure(drawKeyboard({ id, layout, keys }), t('learn.figures.key_use.label', words), caption) +
		listed
	);
}

/** The letter keys of one usual layout that type another letter under a second one. */
function changes({ printed, active }, id, { t }) {
	const letters = LAYOUT_CODES.map((code) => ({
		code,
		from: keycap(printed, code),
		to: keycap(active, code)
	})).filter(({ from, to }) => /^\p{Lu}$/u.test(from ?? '') && to !== undefined);
	const moved = letters.filter(({ from, to }) => from !== to);
	if (moved.length === 0) throw new Error(`learn: ${printed} and ${active} type the same letters`);
	const keys = Object.fromEntries(LAYOUT_CODES.map((code) => [code, { style: tinted(0) }]));
	for (const { code, to } of moved) keys[code] = { style: tinted(DEEPEST_TINT), badge: to };
	const words = {
		printed: t(`learn.figures.layouts.${printed}`),
		active: t(`learn.figures.layouts.${active}`),
		keys: moved.map(({ from, to }) => `${from}${ARROW}${to}`).join(BETWEEN)
	};
	return figure(
		drawKeyboard({ id, layout: printed, keys }),
		t('learn.figures.changes.label', words),
		t('learn.figures.changes.caption', words)
	);
}

/** The pairs of letters one finger types most often, on the board and in a table. */
function sameFinger({ layout, corpus }, id, { t, number }) {
	const name = `same_finger.${layout}.${corpus}`;
	const pairs = [];
	for (let rank = 1; dataValue(`${name}.pair_${rank}`) !== undefined; rank++)
		pairs.push({
			letters: dataValue(`${name}.pair_${rank}`).toUpperCase(),
			share: requiredValue(`${name}.share_${rank}`)
		});
	if (pairs.length === 0) throw new Error(`learn: no same-finger pair of ${layout} on ${corpus}`);
	const paired = new Set(pairs.flatMap(({ letters }) => [...letters]));
	const keys = Object.fromEntries(
		LAYOUT_CODES.map((code) => [
			code,
			{ style: tinted(paired.has(keycap(layout, code)) ? DEEPEST_TINT : 0) }
		])
	);
	const words = {
		layout: t(`learn.figures.layouts.${layout}`),
		pairs: pairs.map(({ letters }) => letters).join(', ')
	};
	const rows = pairs.map(({ letters, share }) => [
		letters,
		number(share / 100, { style: 'percent', minimumFractionDigits: 2 })
	]);
	return (
		figure(
			drawKeyboard({ id, layout, keys }),
			t('learn.figures.same_finger.label', words),
			t('learn.figures.same_finger.caption', words)
		) +
		table(
			t('learn.figures.same_finger.table', words),
			[t('learn.figures.pair'), t('learn.figures.pair_share')],
			rows
		)
	);
}

/** The vowels of a layout, and the hand that types each one. */
function vowels({ layout }, id, { t }) {
	const found = LAYOUT_CODES.map((code) => ({ code, letter: keycap(layout, code) })).filter(
		({ letter }) => VOWEL.test((letter ?? '').normalize('NFD'))
	);
	const typed = (hand) =>
		found
			.filter(({ letter }) => handOf(layout, letter) === hand)
			.map(({ letter }) => letter)
			.join(' ') || t('learn.figures.vowels.none');
	const keys = Object.fromEntries(LAYOUT_CODES.map((code) => [code, { style: tinted(0) }]));
	for (const { code } of found) keys[code] = { style: tinted(DEEPEST_TINT) };
	const words = {
		layout: t(`learn.figures.layouts.${layout}`),
		left: typed(LEFT),
		right: typed(RIGHT)
	};
	return figure(
		drawKeyboard({ id, layout, keys }),
		t('learn.figures.vowels.label', words),
		t('learn.figures.vowels.caption', words)
	);
}

/** The keys of a layout by the finger that types them, the one it rests on first. */
function fingers({ layout }, id, { language, t }) {
	const { codes, finger, homeOf } = engine.layoutKeyboard(layoutOf(layout), ISO);
	const app = readLocale(language);
	const rows = FINGERS.map((name, i) => {
		const own = codes.filter((_, key) => finger[key] === i);
		const rest = codes[homeOf[i]];
		const letters = own
			.filter((code) => code !== rest)
			.map((code) => keycap(layout, code))
			.filter(Boolean);
		return { name, rest: keycap(layout, rest), letters };
	})
		.filter(({ name }) => !name.endsWith(THUMB))
		.map(({ name, rest, letters }) => [
			app[`layout_analysis.finger.${name}`],
			rest,
			[...new Set(letters)].join(' ')
		]);
	const words = { layout: t(`learn.figures.layouts.${layout}`) };
	return (
		figure(
			drawKeyboard({ id, layout }),
			t('learn.figures.fingers.label', words),
			t('learn.figures.fingers.caption', words)
		) +
		table(
			t('learn.figures.fingers.table', words),
			['finger', 'rest', 'others'].map((name) => t(`learn.figures.fingers.${name}`)),
			rows
		)
	);
}

/** The letters most often under a resting finger, in the layouts made for a language. */
function letterPlaces({ layouts }, id, { t, number }) {
	const count = requiredValue(`letters.${layouts}.count`);
	const ranked = LETTERS.map((letter) => ({
		letter,
		share: requiredValue(`letters.${layouts}.${letter}.resting`)
	}))
		.sort((a, b) => b.share - a.share)
		.slice(0, LISTED_LETTERS);
	const cells = measureCells(
		ranked.map(({ share }) => share / WHOLE),
		(share) => number(share, { style: 'percent' })
	);
	return table(
		t('learn.figures.letters.table', {
			layouts: t(`learn.figures.letters.sets.${layouts}`, { count: number(count) })
		}),
		[t('learn.figures.letters.letter'), t('learn.figures.letters.resting')],
		ranked.map(({ letter }, i) => [letter.toUpperCase(), cells[i]])
	);
}

/** A keyboard with some keys coloured, the others pale. */
const marked = (codes) =>
	Object.fromEntries(
		[...new Set([...LAYOUT_CODES, ...codes])].map((code) => [
			code,
			{ style: tinted(codes.includes(code) ? DEEPEST_TINT : 0) }
		])
	);

/** Where a few letters sit on a layout. */
function letterKeys({ layout, letters }, id, { t }) {
	const wanted = [...letters.toUpperCase()];
	const codes = LAYOUT_CODES.filter((code) => wanted.includes(keycap(layout, code)));
	if (codes.length !== wanted.length)
		throw new Error(`learn: ${layout} has no key for each of ${letters}`);
	const words = { layout: t(`learn.figures.layouts.${layout}`), letters: wanted.join(', ') };
	return figure(
		drawKeyboard({ id, layout, keys: marked(codes) }),
		t('learn.figures.letter_keys.label', words),
		t('learn.figures.letter_keys.caption', words)
	);
}

/** The finger that types each of a few letters, layout by layout. */
function letterFingers({ layouts, letters }, id, { language, t }) {
	const app = readLocale(language);
	const wanted = [...letters];
	const fingerOf = (layout, letter) =>
		app[
			`layout_analysis.finger.${engine.traceText(layoutOf(layout), letter, {}).keys[0].finger}`
		].toLowerCase();
	return table(
		t('learn.figures.letter_fingers.table', { letters: letters.toUpperCase() }),
		[t('learn.figures.layout'), ...wanted.map((letter) => letter.toUpperCase())],
		layouts
			.split(LIST)
			.map((layout) => [
				t(`learn.figures.names.${layout}`),
				...wanted.map((letter) => fingerOf(layout, letter))
			])
	);
}

/** What the keys QWERTY names by a few letters type on other layouts. */
function sameKeys({ layouts, letters }, id, { t }) {
	const codes = [...letters.toUpperCase()].map((letter) => `Key${letter}`);
	return table(
		t('learn.figures.same_keys.table', { letters: letters.toUpperCase() }),
		[t('learn.figures.layout'), t('learn.figures.same_keys.typed')],
		layouts
			.split(LIST)
			.map((layout) => [
				t(`learn.figures.names.${layout}`),
				codes.map((code) => keycap(layout, code)).join(' ')
			])
	);
}

/** A usual layout with its letters in alphabetical order, row after row. */
function alphabet({ layout }, id, { t }) {
	const codes = LAYOUT_CODES.filter((code) =>
		LETTERS.includes(keycap(layout, code)?.toLowerCase())
	);
	const letter = (code) => LETTERS[codes.indexOf(code)]?.toUpperCase();
	return figure(
		drawKeyboard({
			id,
			layout,
			keys: marked(codes),
			legend: (code) => letter(code) ?? keycap(layout, code)
		}),
		t('learn.figures.alphabet.label'),
		t('learn.figures.alphabet.caption', { layout: t(`learn.figures.layouts.${layout}`) })
	);
}

/** One of the shapes a keyboard is sold in, with the keys that tell it from the others. */
function board({ geometry }, id, { t }) {
	const told = Object.fromEntries(
		TELLTALE[geometry].map((code) => [
			code,
			{ style: tinted(DEEPEST_TINT), classes: ['keyviz-told'], caption: JAPANESE_CAPS[code] }
		])
	);
	const keys = { ...marked([]), ...told };
	return figure(
		drawKeyboard({ id, layout: 'qwerty', geometry, keys }),
		t(`learn.figures.board.${geometry}.label`),
		t(`learn.figures.board.${geometry}.caption`)
	);
}

const FIGURES = Object.freeze({
	'key-use': keyUse,
	changes,
	'same-finger': sameFinger,
	vowels,
	fingers,
	letters: letterPlaces,
	'letter-keys': letterKeys,
	'letter-fingers': letterFingers,
	'same-keys': sameKeys,
	alphabet,
	board
});

/**
 * The HTML of a figure's line.
 * @param {string} line Such as `::figure{name="key-use" layout="azerty" corpus="fr_wikipedia_1m"}`.
 * @param {string} id The drawing's own name on the page.
 * @param {{language: string, t: Function, number: Function}} words The page's translator.
 * @returns {string} A figure, and its table when it shows amounts.
 * @throws {Error} When no such figure exists.
 */
export function learnFigure(line, id, words) {
	const { name, ...options } = Object.fromEntries(
		[...line.matchAll(ATTRIBUTE)].map(([, key, value]) => [key, value])
	);
	if (!Object.hasOwn(FIGURES, name)) throw new Error(`learn: no figure ${name}`);
	return FIGURES[name](options, id, words);
}
