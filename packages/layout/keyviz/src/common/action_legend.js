// packages/layout/keyviz/src/common/action_legend.js

/**
 * ==============================================================================
 * MODULE: Action Legend
 * DESCRIPTION:
 * What a key that runs an action shows (keys[id].action): a sign over one or
 * two lines of words, and the character the key usually types in its corner.
 * Words wrap at a size a reader can read; they are never squeezed.
 *
 * FEATURES & RATIONALE:
 * 1. A word breaks at its soft hyphens (U+00AD), which the page's translations
 *    place, and shows a hyphen there; Chinese and Japanese break anywhere.
 * 2. Words that do not fit at the smallest size end with an ellipsis: the
 *    key's name, tooltip and magnifier keep the whole text.
 * 3. What a key does while held is a filled band at its bottom, so the short and
 *    the long press read apart without colour. The short one keeps one line.
 * 4. A key less than a unit high shows its sign alone, or one line of words.
 * 5. Widths are estimated from the kind of each letter, or measured by the page in
 *    the font it draws with (ems): some system fonts are a fifth wider.
 * 6. renderSvg takes this drawing as an option (actionLegend), so a page whose
 *    keys run no action does not load it (drawing.js).
 * ==============================================================================
 */

import { SOFT_HYPHEN, escapeXml, wholeWords } from './text.js';

const ELLIPSIS = '…';

// A key drawn lower than this, in key units, has room for one line only.
const SHORT_KEY = 0.7;

/**
 * Sizes and places, in key units from the key's top left corner. The words'
 * lines are centred in the space the sign leaves above them.
 */
const ACTION = Object.freeze({
	sign: 0.28,
	signMinimum: 0.17,
	signY: 0.24,
	signAloneY: 0.4,
	word: 0.19,
	wordMinimum: 0.15,
	wordShrink: 0.01,
	lineHeight: 1,
	wordsY: 0.6,
	wordsAloneY: 0.42,
	lines: 2,
	linesAlone: 3,
	corner: 0.16,
	cornerX: 0.14,
	cornerY: 0.15,
	// With a band below: the sign, one line of words, then the band.
	signBandY: 0.18,
	wordsBandY: 0.45,
	wordsBandAloneY: 0.32,
	bandY: 0.62,
	bandHeight: 0.26,
	bandInset: 0.05,
	bandRadius: 0.06,
	// The room the corner takes on each side of a centred sign.
	cornerRoom: 0.2,
	// Past the rim round the key's top (render.js, TOP_INSET), whose hue may be any, with room for
	// a font a little wider than the estimate (« Dupliquer » touched the rim).
	padding: 0.085
});

// Scripts written without spaces, whose words break between any two characters.
const IDEOGRAPH = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー]/u;

// Widths in ems of a semi-bold sans serif, by kind of letter: at two short
// lines a key, one width for every small letter cuts « Définition » and lets
// « Renommer » touch the edges.
const WORD_WIDTHS = Object.freeze([
	[IDEOGRAPH, 1],
	[/\p{Script=Hangul}/u, 0.92],
	[/\p{Script=Arabic}/u, 0.5],
	[/[ijlI.,:;'’|!·]/u, 0.29],
	[/[ftr\-() ]/u, 0.4],
	[/[mwMW@%…]/u, 0.93],
	[/\p{Lu}/u, 0.72],
	[/[\p{Ll}\p{N}\p{Script=Hebrew}]/u, 0.6]
]);
const OTHER_WIDTH = 0.7;

/**
 * The width of words in ems, a letter's accents left out.
 * @param {string} text
 * @returns {number}
 */
export function wordEms(text) {
	let ems = 0;
	for (const composed of Array.from(text.normalize('NFC'))) {
		if (/\p{M}/u.test(composed)) continue;
		// « É » is as wide as « E »; a Hangul syllable is one character, not its letters.
		const char = /\p{Script=Hangul}/u.test(composed) ? composed : composed.normalize('NFD')[0];
		const known = WORD_WIDTHS.find(([letters]) => letters.test(char));
		ems += known ? known[1] : OTHER_WIDTH;
	}
	return ems;
}

const n = (value) => Number(value.toFixed(3));

/** Whether a text, without its break points, fits a width in ems. */
const fits = (text, room, ems) => ems(wholeWords(text)) <= room;

/** The places a word may break: at a hyphen, seen or soft, and between ideographs, which take no hyphen. */
function breaks(word) {
	const chars = Array.from(word);
	return chars.flatMap((char, index) => {
		if (index === 0) return [];
		const [start, rest] = [chars.slice(0, index).join(''), chars.slice(index).join('')];
		if (char === SOFT_HYPHEN) return [[`${wholeWords(start)}-`, rest.slice(SOFT_HYPHEN.length)]];
		if (chars[index - 1] === '-') return [[start, rest]];
		return IDEOGRAPH.test(char) && IDEOGRAPH.test(chars[index - 1]) ? [[start, rest]] : [];
	});
}

/** The longest start of a word that fits, with its hyphen, and what follows; null when none does. */
function breakWord(word, room, ems) {
	return (
		breaks(word)
			.reverse()
			.find(([start]) => fits(start, room, ems)) || null
	);
}

/**
 * The words on lines of a width, in ems.
 * @returns {string[]|null} The lines, null when a part that cannot break is too wide.
 */
function wrap(words, room, ems) {
	const lines = [];
	let line = '';
	const queue = words.split(/\s+/).filter(Boolean);
	while (queue.length) {
		const word = queue.shift();
		const joined = line ? `${line} ${word}` : word;
		if (fits(joined, room, ems)) {
			line = joined;
			continue;
		}
		// A word that fits whole on the next line is not broken.
		if (line && fits(word, room, ems)) {
			lines.push(line);
			line = word;
			continue;
		}
		const broken = breakWord(joined, room, ems);
		if (broken) {
			lines.push(broken[0]);
			line = '';
			queue.unshift(broken[1]);
		} else if (line) {
			lines.push(line);
			line = '';
			queue.unshift(word);
		} else return null;
	}
	if (line) lines.push(line);
	return lines.map(wholeWords);
}

/** A line cut with an ellipsis, so that it fits a width in ems. */
function cut(text, room, ems) {
	const chars = Array.from(text);
	while (chars.length > 1 && ems(chars.join('').trimEnd() + ELLIPSIS) > room) chars.pop();
	return chars.join('').trimEnd() + ELLIPSIS;
}

/**
 * The words' lines and size, in key units: the largest size they fit at, else
 * the smallest with an ellipsis.
 * @param {string} words - May hold soft hyphens.
 * @param {number} room - The width, in key units.
 * @param {number} most - How many lines fit.
 * @param {function(string): number} [ems] - A text's width in ems.
 * @returns {{size: number, lines: string[]}}
 */
export function fitWords(words, room, most, ems = wordEms) {
	const steps = Math.round((ACTION.word - ACTION.wordMinimum) / ACTION.wordShrink);
	for (let step = 0; step <= steps; step++) {
		const size = ACTION.word - step * ACTION.wordShrink;
		const lines = wrap(words, room / size, ems);
		if (lines && lines.length <= most) return { size, lines };
	}
	const size = ACTION.wordMinimum;
	const width = room / size;
	// Line by line: what does not fit on the last one ends with an ellipsis.
	const lines = [];
	let rest = wholeWords(words).split(/\s+/).filter(Boolean);
	while (rest.length && lines.length < most) {
		const last = lines.length === most - 1;
		let count = rest.length;
		while (count > 1 && ems(rest.slice(0, count).join(' ')) > width) count--;
		const text = rest.slice(0, count).join(' ');
		const whole = ems(text) <= width;
		if (last && (count < rest.length || !whole)) lines.push(cut(rest.join(' '), width, ems));
		else lines.push(whole ? text : cut(text, width, ems));
		rest = rest.slice(count);
	}
	return { size, lines };
}

/** The sign, centred between the corner and its mirror. */
function signText({ sign, corner, held }, { box, short, room, words, ems }, measure) {
	if (!sign) return [];
	const signRoom = corner && !short ? room - 2 * ACTION.cornerRoom : room;
	const size = Math.min(ACTION.sign, Math.max(signRoom, 0) / Math.max(measure(sign), ems(sign)));
	const alone = short ? box.h / 2 : ACTION.signAloneY;
	return [
		{
			part: 'sign',
			text: sign,
			x: box.w / 2,
			y: held && !short ? ACTION.signBandY : words ? ACTION.signY : alone,
			size: Math.max(ACTION.signMinimum, size)
		}
	];
}

/** One line of words at a height. */
function oneLine(part, words, box, room, y, ems) {
	const { size, lines } = fitWords(words, room, 1, ems);
	return [{ part, text: lines[0], x: box.w / 2, y, size }];
}

/** The words' lines, centred in the space the sign leaves. */
function wordTexts({ sign, held }, { box, short, room, words, ems }) {
	if (!words) return [];
	if (held && !short)
		return oneLine(
			'words',
			words,
			box,
			room,
			sign ? ACTION.wordsBandY : ACTION.wordsBandAloneY,
			ems
		);
	const [most, centre] = sign
		? [ACTION.lines, ACTION.wordsY]
		: [ACTION.linesAlone, ACTION.wordsAloneY];
	const { size, lines } = fitWords(words, room, short ? 1 : most, ems);
	const middle = short ? box.h / 2 : centre;
	return lines.map((text, index) => ({
		part: 'words',
		text,
		x: box.w / 2,
		y: middle + (index - (lines.length - 1) / 2) * size * ACTION.lineHeight,
		size
	}));
}

/** The band that says what the key does while held, and its words. */
function bandOf(held, box, unit, lower, ems) {
	const y = ACTION.bandY + lower;
	const width = box.w - 2 * ACTION.bandInset;
	const at = { x: ACTION.bandInset, y, width, height: ACTION.bandHeight, rx: ACTION.bandRadius };
	const attributes = Object.entries(at).map(([name, value]) => `${name}="${n(value * unit)}"`);
	return {
		rect: `<rect class="keyviz-action-band" ${attributes.join(' ')}/>`,
		texts: oneLine('held', held, box, width - ACTION.bandInset, y + ACTION.bandHeight / 2, ems)
	};
}

/**
 * The SVG texts of an action legend.
 * @param {{sign: string, words: string, corner: string, held: string}} action
 * @param {{w: number, h: number, r?: number}} box - The key's drawn size, in
 *   key units (its first row, for an ISO Enter), and its rotation.
 * @param {number} unit - Pixels per key unit.
 * @param {function(string): number} measure - A sign's width in ems.
 * @param {function(string): number} [ems] - The words' width in ems.
 * @returns {string} The markup.
 */
export function renderActionLegend(action, box, unit, measure, ems = wordEms) {
	const short = box.h < SHORT_KEY;
	const place = {
		box,
		short,
		room: box.w - 2 * ACTION.padding,
		words: short && action.sign ? '' : action.words,
		ems
	};
	// On a key more than a unit high (a thumb key) the legend stays in the middle.
	const lower = Math.max(box.h - 1, 0) / 2;
	const texts = [...signText(action, place, measure), ...wordTexts(action, place)].map((text) => ({
		...text,
		y: text.y + lower
	}));
	if (action.corner && !short)
		texts.push({
			part: 'corner',
			text: action.corner,
			x: ACTION.cornerX,
			y: ACTION.cornerY,
			size: ACTION.corner
		});
	const band = action.held && !short ? bandOf(action.held, box, unit, lower, ems) : null;
	if (band) texts.push(...band.texts);
	const markup = texts.map(
		({ part, text, x, y, size }) =>
			`<text class="keyviz-legend keyviz-kind-action keyviz-action-${part}" x="${n(x * unit)}" ` +
			`y="${n(y * unit)}" font-size="${n(size * unit)}" text-anchor="middle" ` +
			`dominant-baseline="central">${escapeXml(text)}</text>`
	);
	const turned = box.r
		? ` transform="rotate(${n(-box.r)} ${n((box.w / 2) * unit)} ${n((box.h / 2) * unit)})"`
		: '';
	return `<g class="keyviz-action"${turned}>${band ? band.rect : ''}${markup.join('')}</g>`;
}
