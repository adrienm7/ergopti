// tools/mutation/places.cjs

/**
 * ==============================================================================
 * MODULE: Places of the Listed Equivalents
 * DESCRIPTION:
 * Tells whether the « occurrence » of an equivalent still names the change its
 * reason was written for.
 *
 * FEATURES & RATIONALE:
 * 1. An occurrence counts the changes that look alike in a file. A line added or
 *    removed above moves the number of every one after it, and an entry that lands on
 *    another survivor looks right in every run: 32 entries of one file did.
 * 2. Each change is known by the lines around it. The record keeps those of ALL the
 *    changes that look alike, in their order: compared with the present ones, as two
 *    versions of a text are, they tell where each number went. No Git history is
 *    needed, so a shallow clone checks as much as a full one.
 * 3. A place whose surroundings alone were edited stays where it is.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');

const LINES_AROUND = 2;
const MARK_LENGTH = 6;
const LOOK_LENGTH = 12;

/** The start of the digest of some values, each told from the next. */
const digest = (values, length) =>
	createHash('sha256').update(JSON.stringify(values)).digest('hex').slice(0, length);

/** What an entry and the mutants it can name have in common, as a short key. */
const lookKey = ({ source, original, replacement }) =>
	digest([source, original, replacement], LOOK_LENGTH);

/**
 * Groups the mutants of a file by what they look like.
 * @param {string} source The text of the file.
 * @param {object[]} mutants Its mutants, in the order of the text.
 * @returns {Map<string, string[]>} For each look, the mark of each place.
 */
function marksByLook(source, mutants) {
	const lines = source.split('\n').map((line) => line.trim());
	const written = lines.flatMap((line, index) => (line === '' ? [] : [index]));
	const rank = new Map(written.map((index, at) => [index, at]));
	const looks = new Map();
	for (const { line, original, replacement } of mutants) {
		const text = lines[line - 1];
		const at = rank.get(line - 1);
		const around = written.slice(Math.max(0, at - LINES_AROUND), at + LINES_AROUND + 1);
		const key = lookKey({ source: text, original, replacement });
		if (!looks.has(key)) looks.set(key, []);
		looks.get(key).push(
			digest(
				around.map((index) => lines[index]),
				MARK_LENGTH
			)
		);
	}
	return looks;
}

/** The longest list of pairs of equal marks that keeps the order of both lists. */
function commonMarks(before, after) {
	const best = Array.from({ length: before.length + 1 }, () => Array(after.length + 1).fill(0));
	for (let left = before.length - 1; left >= 0; left -= 1)
		for (let right = after.length - 1; right >= 0; right -= 1)
			best[left][right] =
				before[left] === after[right]
					? best[left + 1][right + 1] + 1
					: Math.max(best[left + 1][right], best[left][right + 1]);
	const pairs = [];
	for (let left = 0, right = 0; left < before.length && right < after.length; )
		if (before[left] === after[right]) pairs.push([left++, right++]);
		else if (best[left + 1][right] >= best[left][right + 1]) left += 1;
		else right += 1;
	return pairs;
}

/**
 * Where each place went.
 * @param {string[]} before The recorded marks.
 * @param {string[]} after The present ones.
 * @returns {Map<number, number>} Former number to present number, both from 1; a place
 *   that is gone, or that nothing tells from its neighbors, is absent.
 */
function followPlaces(before, after) {
	const moved = new Map();
	let left = 0;
	let right = 0;
	for (const [nextLeft, nextRight] of [
		...commonMarks(before, after),
		[before.length, after.length]
	]) {
		// As many places between two known ones as there were: they were edited, not moved.
		if (nextLeft - left === nextRight - right)
			for (let step = 0; left + step < nextLeft; step += 1)
				moved.set(left + step + 1, right + step + 1);
		if (nextLeft < before.length) moved.set(nextLeft + 1, nextRight + 1);
		left = nextLeft + 1;
		right = nextRight + 1;
	}
	return moved;
}

/**
 * Judges the numbers the entries of one look give.
 * @param {{named: number[], marks: string[]}|undefined} known What was recorded.
 * @param {number[]} numbers The numbers the entries give now.
 * @param {string[]} marks The present marks.
 * @returns {{state: 'kept'|'new'|'moved', moves: [number, number|undefined][]}} « moves »
 *   holds the recorded numbers that changed, with where each went.
 */
function judgeNumbers(known, numbers, marks) {
	if (!known) return { state: 'new', moves: [] };
	const went = followPlaces(known.marks, marks);
	const expected = new Set(known.named.map((number) => went.get(number)));
	const strangers = numbers.filter((number) => !expected.has(number));
	if (strangers.length === 0) return { state: 'kept', moves: [] };
	const moves = known.named
		.map((number) => [number, went.get(number)])
		.filter(([from, to]) => from !== to);
	return { state: moves.length > 0 ? 'moved' : 'new', moves };
}

/** What is recorded of one look, as one line: the numbers given, then the marks. */
const packPlaces = ({ named, marks }) => `${named.join(',')} ${marks.join('')}`;

/** What packPlaces() wrote. */
function unpackPlaces(text) {
	const [numbers, marks] = text.split(' ');
	return {
		named: numbers.split(',').map(Number),
		marks: marks.match(new RegExp(`.{${MARK_LENGTH}}`, 'g')) || []
	};
}

module.exports = {
	digest,
	followPlaces,
	judgeNumbers,
	lookKey,
	marksByLook,
	packPlaces,
	unpackPlaces
};
