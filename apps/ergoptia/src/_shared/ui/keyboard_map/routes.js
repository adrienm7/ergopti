// _shared/ui/keyboard_map/routes.js

/**
 * ==============================================================================
 * MODULE: Keyboard Map Routes
 * DESCRIPTION:
 * The way a link takes from one key to another on the drawn keyboard: along the
 * gaps between the rows and between the keys, as a metro line, so that it never
 * crosses a label.
 *
 * FEATURES & RATIONALE:
 * 1. Pure: keys in, points out, in key units; marks.js draws them.
 * 2. Links that share a gap run side by side, each in a lane of its own.
 * 3. A split or curved keyboard has no straight gap between its rows: its links
 *    are straight lines from key to key.
 * ==============================================================================
 */

const KeyboardMapRoutes = (function () {
	'use strict';

	// How far a link enters its keys, below or above their label.
	const ENTER = 0.17;
	// The space between two lanes of one gap.
	const LANE = 0.09;

	const middleOf = (key) => key.x + (key.w || 1) / 2;
	const bottomOf = (key) => key.y + (key.h || 1);

	/** Side by side in one gap: 0, then 1 above, 1 below, 2 above… */
	const laneOf = (index) => (index % 2 ? 1 : -1) * Math.ceil(index / 2) * LANE;

	/** The gap between two keys of a row nearest to a place. */
	function gapNear(keys, row, x) {
		const edges = keys
			.filter((key) => key.y === row)
			.flatMap((key) => [key.x, key.x + (key.w || 1)]);
		return edges.reduce((best, edge) => (Math.abs(edge - x) < Math.abs(best - x) ? edge : best));
	}

	/** From an upper key down to a lower one, through the gaps of the rows between. */
	function down(keys, upper, lower, lane) {
		const target = middleOf(lower);
		const points = [{ x: middleOf(upper), y: bottomOf(upper) - ENTER }];
		const go = (x, y) => points.push({ x, y });
		let x = middleOf(upper);
		const rows = [...new Set(keys.map((key) => key.y))]
			.filter((row) => row >= bottomOf(upper) && row < lower.y)
			.sort((a, b) => a - b);
		for (const row of rows) {
			const gap = gapNear(keys, row, x + (target - x) / 2);
			go(x, row + lane);
			go(gap, row + lane);
			x = gap;
		}
		go(x, lower.y + lane);
		go(target, lower.y + lane);
		go(target, lower.y + ENTER);
		return points;
	}

	/** Under a row, from one of its keys to another. */
	function along(from, to, lane) {
		const under = Math.max(bottomOf(from), bottomOf(to)) + lane;
		return [
			{ x: middleOf(from), y: bottomOf(from) - ENTER },
			{ x: middleOf(from), y: under },
			{ x: middleOf(to), y: under },
			{ x: middleOf(to), y: bottomOf(to) - ENTER }
		];
	}

	/**
	 * The way of one link.
	 * @param {{family: string, keys: object[]}} geometry - keyviz's.
	 * @param {string[]} codes - The two keys.
	 * @param {number} index - The link's rank among those drawn.
	 * @returns {{x: number, y: number}[]|null} null when the keyboard lacks one of the keys.
	 */
	function route(geometry, codes, index) {
		const [from, to] = codes.map((code) => geometry.keys.find((key) => key.id === code));
		if (!from || !to) return null;
		return way(geometry, from, to, laneOf(index));
	}

	function way({ family, keys }, from, to, lane) {
		if (family !== 'row_staggered' || from.r || to.r)
			return [from, to].map((key) => ({ x: middleOf(key), y: bottomOf(key) - ENTER }));
		if (from.y === to.y) return along(from, to, lane);
		return from.y < to.y ? down(keys, from, to, lane) : down(keys, to, from, lane).reverse();
	}

	return { route };
})();
