// packages/layout/keyviz/src/common/navigation.js

/**
 * Where a board's one Tab stop goes next: the nearest key under an arrow, the
 * end of the row under Home and End. Pure, so that a page drawing a board
 * without mounting it moves inside it the same way.
 */

/** The centre of a key, for moving between keys with the arrows. */
function centre(key) {
	return { x: key.x + key.w / 2, y: key.y + key.h / 2 };
}

/**
 * The nearest key in one direction, or null.
 * @param {object[]} keys - View keys.
 * @param {object} from - The current key.
 * @param {'left'|'right'|'up'|'down'} direction
 * @returns {object|null}
 */
export function nearestKey(keys, from, direction) {
	const origin = centre(from);
	let best = null;
	let bestScore = Infinity;
	for (const key of keys) {
		if (key === from) continue;
		const point = centre(key);
		const dx = point.x - origin.x;
		const dy = point.y - origin.y;
		const along = { left: -dx, right: dx, up: -dy, down: dy }[direction];
		const across = direction === 'left' || direction === 'right' ? Math.abs(dy) : Math.abs(dx);
		if (along <= 0.01) continue;
		const score = along + across * 2;
		if (score < bestScore) {
			bestScore = score;
			best = key;
		}
	}
	return best;
}

/**
 * The first or the last key of a key's row: the keys whose centre sits within
 * half the key's height of its own, the leftmost or the rightmost of them.
 * @param {object[]} keys - View keys.
 * @param {object} from - The current key.
 * @param {'start'|'end'} edge
 * @returns {object} The key itself when it is the row's edge.
 */
export function rowEdge(keys, from, edge) {
	if (edge !== 'start' && edge !== 'end') throw new Error(`keyviz: no row edge ${edge}`);
	const origin = centre(from);
	let best = from;
	for (const key of keys) {
		const point = centre(key);
		if (Math.abs(point.y - origin.y) >= from.h / 2) continue;
		if (edge === 'start' ? point.x < centre(best).x : point.x > centre(best).x) best = key;
	}
	return best;
}
