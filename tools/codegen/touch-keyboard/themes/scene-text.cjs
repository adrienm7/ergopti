// tools/codegen/touch-keyboard/themes/scene-text.cjs

/**
 * ==============================================================================
 * MODULE: The Text Of A Scene
 * DESCRIPTION:
 * Reads the picture of a theme as the phones do, refuses a line they could not draw,
 * and says how dark and how bright any point of it can be.
 *
 * FEATURES & RATIONALE:
 * 1. Every point of a picture is a mix of the colors laid on it, so its darkest and
 *    its brightest channels are known without drawing: no screen size hides a spot.
 * ==============================================================================
 */

'use strict';

const { channels, contrast, veiled } = require('../../../lib/colors/oklch.cjs');
const { hexOf } = require('./paths.cjs');

/** What parts the picture of a tall keyboard from the one of a wide keyboard. */
const PART = '\n\n';
/** The heights of the two pictures, whose width is 1000: a phone upright, then a tablet or a phone on its side. */
const HEIGHTS = Object.freeze([700, 360]);

const NUMBER = '-?\\d+(?:\\.\\d+)?';
const STOPS = `(?: ${NUMBER} [0-9a-f]{6} \\d+){2,}`;
const PATH = `M${NUMBER} ${NUMBER}(?:[LQCZM](?:${NUMBER}(?: ${NUMBER})*)?)*`;
/** What a line may hold, by its first letter. */
const LINES = Object.freeze({
	C: /^C [0-9a-f]{6} \d+$/,
	L: new RegExp(`^L(?: ${NUMBER}){4}${STOPS}$`),
	R: new RegExp(`^R(?: ${NUMBER}){3}${STOPS}$`),
	B: /^B$/,
	F: new RegExp(`^F ${PATH}$`),
	S: new RegExp(`^S ${NUMBER} ${PATH}$`),
	O: new RegExp(`^O(?: ${NUMBER} ${NUMBER} ${NUMBER})+$`),
	D: /^D [a-z]\w*$/i,
	E: /^E$/,
	U: new RegExp(`^U [a-zA-Z]\\w*(?: ${NUMBER}){4}(?: ${NUMBER} ${NUMBER} ${NUMBER} ${NUMBER})*$`)
});
/** The numbers of a point, by the letter of the path before them. */
const POINTS = Object.freeze({ M: 2, L: 2, Q: 4, C: 6, Z: 0 });
const PAINTS = 'CLR';
/** How many numbers stand before the stops of a gradient. */
const BEFORE_STOPS = Object.freeze({ L: 4, R: 3 });
/** Laying a symbol again this many times brings it as near its own colors as any point gets. */
const LAYERS = 6;

/** Whether each letter of the path has the numbers it needs. */
const isPath = (path) =>
	path
		.match(/[A-Z][^A-Z]*/g)
		.every((part) => part.slice(1).split(' ').filter(Boolean).length === POINTS[part[0]]);

/** The colors of a paint with their opacity in percent. */
function colorsOf(line) {
	const words = line.slice(2).split(' ');
	if (line[0] === 'C') return [[`#${words[0]}`, Number(words[1])]];
	const colors = [];
	for (let i = BEFORE_STOPS[line[0]]; i < words.length; i += 3)
		colors.push([`#${words[i + 1]}`, Number(words[i + 2])]);
	return colors;
}

/** The lines at the top of a picture and those of each symbol; throws at a line no phone could draw. */
function parse(text) {
	const symbols = new Map();
	const open = [{ name: '', lines: [] }];
	for (const line of text.split('\n')) {
		if (!LINES[line[0]]?.test(line))
			throw new Error(`no line of a scene: « ${line.slice(0, 60)} »`);
		const path = line[0] === 'F' ? line.slice(2) : line[0] === 'S' && line.replace(/^S \S+ /, '');
		if (path && !isPath(path)) throw new Error(`a path lacks a number: « ${line.slice(0, 60)} »`);
		if (line[0] === 'D') open.push({ name: line.slice(2), lines: [] });
		else if (line[0] === 'E') {
			const { name, lines } = open.pop();
			if (!open.length) throw new Error('a symbol ends that never began');
			symbols.set(name, lines);
		} else {
			const used = line[0] === 'U' && line.split(' ')[1];
			if (used && !symbols.has(used)) throw new Error(`no symbol ${used} before its use`);
			open.at(-1).lines.push(line);
		}
	}
	if (open.length !== 1) throw new Error(`the symbol ${open.at(-1).name} never ends`);
	return { lines: open[0].lines, symbols };
}

/**
 * The darkest and the brightest each channel of a point can be.
 * @param {string} text One picture.
 * @returns {[string, string]} Two #rrggbb colors.
 */
function ends(text) {
	const { lines, symbols } = parse(text);
	let low = [255, 255, 255];
	let high = [0, 0, 0];
	const cover = (colors) => {
		const [under, over] = [low, high].map((end) => [...end]);
		for (const [color, percent] of colors)
			channels(color).forEach((value, i) => {
				under[i] = Math.min(under[i], low[i] + ((value - low[i]) * percent) / 100);
				over[i] = Math.max(over[i], high[i] + ((value - high[i]) * percent) / 100);
			});
		[low, high] = [under, over];
	};
	const fillAll = (colors) => {
		if (colors.some(([, percent]) => percent < 100)) return cover(colors);
		low = [255, 255, 255];
		high = [0, 0, 0];
		for (const [color] of colors)
			channels(color).forEach((value, i) => {
				low[i] = Math.min(low[i], value);
				high[i] = Math.max(high[i], value);
			});
	};
	const lay = (list, given) => {
		let paint = given;
		for (const line of list) {
			if (PAINTS.includes(line[0])) paint = colorsOf(line);
			else if (line === 'B') fillAll(paint);
			else if (line[0] === 'U') {
				const [name, ...places] = line.slice(2).split(' ');
				for (let i = 0; i < Math.min(places.length / 4, LAYERS); i++) lay(symbols.get(name), paint);
			} else cover(paint);
		}
	};
	lay(lines, [['#000000', 100]]);
	return [hexOf(low.map(Math.floor)), hexOf(high.map(Math.ceil))];
}

/** The first and the last color of the ground of a picture, for whoever shows it without the picture. */
function groundOf(text) {
	const colors = colorsOf(text.split('\n').find((line) => PAINTS.includes(line[0])));
	return [colors[0][0], colors.at(-1)[0]];
}

/**
 * How opaque a key must be for its sign to read over every point of a picture, in percent.
 * @param {string} sign The color of the sign.
 * @param {string} key The color of the key.
 * @param {string[]} behind The darkest and the brightest point behind it.
 * @param {number} least The contrast to reach.
 * @returns {number} From 0 to 100; throws when the key itself is not enough.
 */
function opacity(sign, key, behind, least) {
	for (let percent = 0; percent <= 100; percent++)
		if (behind.every((point) => contrast(sign, veiled(key, point, percent / 100)) >= least))
			return percent;
	throw new Error(`${sign} does not read at ${least} on ${key}`);
}

module.exports = { HEIGHTS, PART, ends, groundOf, opacity, parse };
