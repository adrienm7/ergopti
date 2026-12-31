// tools/test/coverage/source-map.cjs

/**
 * ==============================================================================
 * MODULE: Source Map Reader
 * DESCRIPTION:
 * Reads which place of which source each piece of a compiled or bundled text
 * comes from.
 * ==============================================================================
 */

'use strict';

const DIGITS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
const VALUES = new Map([...DIGITS].map((digit, value) => [digit, value]));
const CONTINUES = 32;
const DIGIT_BITS = 5;
const INLINE = /\/\/# sourceMappingURL=data:application\/json;[^,]*base64,([\w+/=]+)\s*$/;

/** The numbers of one segment, each written as base 64 digits with its sign last. */
function numbersOf(segment) {
	const numbers = [];
	let [value, shift] = [0, 0];
	for (const digit of segment) {
		const bits = VALUES.get(digit);
		value += (bits & (CONTINUES - 1)) << shift;
		if (bits & CONTINUES) {
			shift += DIGIT_BITS;
			continue;
		}
		numbers.push(value & 1 ? -(value >> 1) : value >> 1);
		[value, shift] = [0, 0];
	}
	return numbers;
}

/** Where each line of a text starts. */
function lineStarts(text) {
	const starts = [0];
	for (let at = text.indexOf('\n'); at !== -1; at = text.indexOf('\n', at + 1)) starts.push(at + 1);
	return starts;
}

/**
 * Lists the segments of a map as offsets.
 * @param {{mappings: string}} map The source map.
 * @param {string} text The text it is the map of.
 * @param {(string|null)[]} contents The text of each source.
 * @returns {{at: number, source: number, from: number}[]} The offset in the text, the number of the source and the offset there.
 */
function segmentsOf(map, text, contents) {
	const own = lineStarts(text);
	const theirs = contents.map((content) => lineStarts(content || ''));
	const found = [];
	let [source, line, column] = [0, 0, 0];
	map.mappings.split(';').forEach((row, index) => {
		let at = 0;
		for (const segment of row.split(',').filter(Boolean)) {
			const [step, ...origin] = numbersOf(segment);
			at += step;
			if (origin.length === 0) continue;
			source += origin[0];
			line += origin[1];
			column += origin[2];
			const start = theirs[source]?.[line];
			if (start !== undefined) found.push({ at: own[index] + at, source, from: start + column });
		}
	});
	return found;
}

/** The map a text carries at its end, or null. */
function inlineMap(text) {
	const carried = INLINE.exec(text);
	return carried ? JSON.parse(Buffer.from(carried[1], 'base64').toString('utf8')) : null;
}

module.exports = { inlineMap, segmentsOf };
