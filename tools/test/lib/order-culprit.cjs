// tools/test/lib/order-culprit.cjs

/**
 * ==============================================================================
 * MODULE: Search Of The Earlier Tests That Turn One Red
 * DESCRIPTION:
 * Narrows the tests that ran before a red one to a smallest set that still turns
 * it red, by halves, then by removing parts (delta debugging). Most often one
 * test is left: the one that left its state behind.
 * ==============================================================================
 */

'use strict';

/** Cuts a list into parts of nearly equal length. */
function parts(list, count) {
	const size = Math.ceil(list.length / count);
	return Array.from({ length: Math.ceil(list.length / size) }, (_, index) =>
		list.slice(index * size, (index + 1) * size)
	);
}

/** The first candidate that is still red, or null. */
async function firstRed(candidates, isRed) {
	for (const candidate of candidates)
		if (candidate.length > 0 && (await isRed(candidate))) return candidate;
	return null;
}

/**
 * @template T
 * @param {T[]} earlier What ran before, in order.
 * @param {(kept: T[]) => Promise<boolean>} isRed Whether the test is red after these alone.
 * @param {(count: number) => void} [progress] Told the size of each smaller set.
 * @returns {Promise<T[]>} A set no part of which can be left out.
 */
async function smallestCause(earlier, isRed, progress = () => {}) {
	let kept = earlier;
	let count = 2;
	while (kept.length > 1) {
		const pieces = parts(kept, count);
		const alone = await firstRed(pieces, isRed);
		const without = pieces.map((piece) => kept.filter((one) => !piece.includes(one)));
		const smaller = alone ?? (count > 2 ? await firstRed(without, isRed) : null);
		if (smaller) {
			kept = smaller;
			count = alone ? 2 : Math.max(count - 1, 2);
			progress(kept.length);
		} else if (count >= kept.length) break;
		else count = Math.min(count * 2, kept.length);
	}
	return kept;
}

module.exports = { smallestCause };
