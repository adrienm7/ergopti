// _shared/core/ui/data/tooltip/caret.js

/**
 * ==============================================================================
 * MODULE: Tooltip Caret Geometry
 * DESCRIPTION:
 * Pure rules that turn what an accessibility API answered into one caret
 * rectangle, and the order in which a driver asks its caret sources.
 *
 * FEATURES & RATIONALE:
 * 1. A collapsed caret range has no width, and many providers (Chromium,
 *    Electron, Word, AppKit text views at the end of a line) answer its bounds
 *    with nothing, a zero-height box or the (0, 0) origin. The bounds of the
 *    character before the caret (its right edge) or after it (its left edge)
 *    stand in for it. A caller drops a "previous" box that holds a line break:
 *    its bounds are on the line above the caret.
 * 2. A rectangle is used only when it is plausible: finite, a positive height
 *    no taller than the shared max_caret_height, not the bare screen origin and
 *    inside the focused window (with one caret height of slack). An implausible
 *    answer falls through to the next source instead of placing the tooltip in
 *    the wrong place silently.
 * 3. Each process remembers the source that last answered, for
 *    [tooltip] caret_layer_memory_ms: that source is asked first next time,
 *    so an Electron app does not pay for the sources it never answers.
 *
 * Every driver replays _shared/tests/corpus/tooltip/caret_vectors.json, which
 * tools/test/test-tooltip-corpus-parity.cjs compares with caretTestVectors().
 * Implementations: _shared/core/ui/engine/tooltip/caret.lua (macOS, Linux) and
 * windows/core/ui/engine/caret_geometry.ahk (Windows).
 * ==============================================================================
 */

'use strict';

// ===============================================
// ===============================================
// ======= 1/ Rectangles =========================
// ===============================================
// ===============================================

/**
 * Whether a value is a finite number.
 * @param {*} value
 * @returns {boolean}
 */
function isFiniteNumber(value) {
	return typeof value === 'number' && Number.isFinite(value);
}

/**
 * Whether a box can locate a caret: four finite numbers, a positive height, a
 * non-negative width, and not the all-zero box providers return for "unknown".
 * @param {object|null} box { x, y, w, h }
 * @returns {boolean}
 */
function isUsableBox(box) {
	if (!box || typeof box !== 'object') return false;
	if (![box.x, box.y, box.w, box.h].every(isFiniteNumber)) return false;
	if (box.h <= 0 || box.w < 0) return false;
	return !(box.x === 0 && box.y === 0);
}

/**
 * The caret rectangle from the bounds of the collapsed caret range and of the
 * characters around it.
 * @param {object|null} caret Bounds of the collapsed range.
 * @param {object|null} previous Bounds of the character before the caret
 *   (null when it is a line break or there is none).
 * @param {object|null} next Bounds of the character after the caret.
 * @returns {object|null} { x, y, w: 0, h, from } or null.
 */
function caretRectFromBoxes(caret, previous, next) {
	if (isUsableBox(caret)) return { x: caret.x, y: caret.y, w: 0, h: caret.h, from: 'caret' };
	if (isUsableBox(previous)) {
		return { x: previous.x + previous.w, y: previous.y, w: 0, h: previous.h, from: 'previous' };
	}
	if (isUsableBox(next)) return { x: next.x, y: next.y, w: 0, h: next.h, from: 'next' };
	return null;
}

/**
 * Whether a caret rectangle may place the tooltip.
 * @param {object|null} rect { x, y, w, h }
 * @param {object|null} frame Focused window { x, y, w, h }, or null when unknown.
 * @param {number} maxHeight Shared max_caret_height, in the rect's units.
 * @returns {boolean}
 */
function caretRectIsPlausible(rect, frame, maxHeight) {
	if (!isUsableBox(rect) || rect.h > maxHeight) return false;
	if (!frame) return true;
	const slack = maxHeight;
	const midY = rect.y + rect.h / 2;
	return (
		rect.x >= frame.x - slack &&
		rect.x <= frame.x + frame.w + slack &&
		midY >= frame.y - slack &&
		midY <= frame.y + frame.h + slack
	);
}

// ===============================================
// ===============================================
// ======= 2/ Source order =======================
// ===============================================
// ===============================================

/**
 * The order to ask the caret sources in: the one this process last answered
 * with first, then the others in the driver's measured cheapest-first order.
 * @param {string[]} layers Default order.
 * @param {string|null} learned Source remembered for the process.
 * @returns {string[]}
 */
function orderCaretLayers(layers, learned) {
	if (!learned || !layers.includes(learned)) return layers.slice();
	return [learned, ...layers.filter((layer) => layer !== learned)];
}

/**
 * The remembered source of a process, or null once it is older than the TTL.
 * @param {object|null} entry { layer, atMs }
 * @param {number} nowMs Monotonic now.
 * @param {number} ttlMs [tooltip] caret_layer_memory_ms.
 * @returns {string|null}
 */
function learnedCaretLayer(entry, nowMs, ttlMs) {
	if (!entry || typeof entry.layer !== 'string' || !isFiniteNumber(entry.atMs)) return null;
	const age = nowMs - entry.atMs;
	return age >= 0 && age < ttlMs ? entry.layer : null;
}

// ===============================================
// ===============================================
// ======= 3/ Corpus =============================
// ===============================================
// ===============================================

/**
 * Vectors of caretRectFromBoxes(): which box stands in for the caret.
 * @returns {object[]}
 */
function rangeVectors() {
	return [
		{
			id: 'range_caret_box',
			description: 'A provider that answers the collapsed range keeps its own box.',
			op: 'range',
			input: { caret: { x: 400, y: 300, w: 1, h: 20 }, previous: null, next: null },
			expected: { x: 400, y: 300, w: 0, h: 20, from: 'caret' }
		},
		{
			id: 'range_zero_height_uses_previous',
			description:
				'Chromium answers a zero-height box: the previous character’s right edge stands in.',
			op: 'range',
			input: {
				caret: { x: 400, y: 300, w: 0, h: 0 },
				previous: { x: 390, y: 302, w: 9, h: 18 },
				next: { x: 400, y: 302, w: 9, h: 18 }
			},
			expected: { x: 399, y: 302, w: 0, h: 18, from: 'previous' }
		},
		{
			id: 'range_origin_uses_next',
			description:
				'At the start of a line (previous dropped) the next character’s left edge stands in.',
			op: 'range',
			input: {
				caret: { x: 0, y: 0, w: 0, h: 0 },
				previous: null,
				next: { x: 120, y: 340, w: 8, h: 18 }
			},
			expected: { x: 120, y: 340, w: 0, h: 18, from: 'next' }
		},
		{
			id: 'range_nothing',
			description: 'An empty field with no usable box resolves nothing.',
			op: 'range',
			input: { caret: null, previous: { x: 0, y: 0, w: 0, h: 0 }, next: null },
			expected: null
		}
	];
}

/**
 * Vectors of caretRectIsPlausible(): which rectangles may place the tooltip.
 * @returns {object[]}
 */
function plausibleVectors() {
	const frame = { x: 100, y: 100, w: 1200, h: 800 };
	return [
		{
			id: 'plausible_inside_window',
			description: 'A caret inside the focused window is used.',
			op: 'plausible',
			input: { rect: { x: 500, y: 400, w: 0, h: 20 }, frame, maxHeight: 80 },
			expected: true
		},
		{
			id: 'plausible_too_tall',
			description: 'A box taller than max_caret_height is the field, not the caret.',
			op: 'plausible',
			input: { rect: { x: 500, y: 400, w: 0, h: 120 }, frame, maxHeight: 80 },
			expected: false
		},
		{
			id: 'plausible_outside_window',
			description: 'A stale caret of another window is refused.',
			op: 'plausible',
			input: { rect: { x: 1800, y: 400, w: 0, h: 20 }, frame, maxHeight: 80 },
			expected: false
		},
		{
			id: 'plausible_origin',
			description: 'The bare origin is a provider’s "unknown", never a caret.',
			op: 'plausible',
			input: { rect: { x: 0, y: 0, w: 0, h: 20 }, frame: null, maxHeight: 80 },
			expected: false
		}
	];
}

/**
 * Vectors of orderCaretLayers(): the source asked first.
 * @returns {object[]}
 */
function orderVectors() {
	return [
		{
			id: 'order_default',
			description: 'Without memory the driver order is kept.',
			op: 'order',
			input: { layers: ['native', 'msaa', 'uia_caret', 'uia_selection'], learned: null },
			expected: ['native', 'msaa', 'uia_caret', 'uia_selection']
		},
		{
			id: 'order_learned_first',
			description: 'The source that last answered for the process is asked first.',
			op: 'order',
			input: { layers: ['native', 'msaa', 'uia_caret', 'uia_selection'], learned: 'uia_caret' },
			expected: ['uia_caret', 'native', 'msaa', 'uia_selection']
		},
		{
			id: 'order_unknown_learned',
			description: 'A remembered source the driver does not have is ignored.',
			op: 'order',
			input: { layers: ['native', 'msaa'], learned: 'atspi' },
			expected: ['native', 'msaa']
		}
	];
}

/**
 * Vectors of learnedCaretLayer(): how long a source is remembered.
 * @returns {object[]}
 */
function memoryVectors() {
	return [
		{
			id: 'memory_fresh',
			description: 'A source remembered within the TTL is returned.',
			op: 'memory',
			input: { entry: { layer: 'msaa', atMs: 1000 }, nowMs: 5000, ttlMs: 30000 },
			expected: 'msaa'
		},
		{
			id: 'memory_expired',
			description: 'A source remembered past the TTL is forgotten.',
			op: 'memory',
			input: { entry: { layer: 'msaa', atMs: 1000 }, nowMs: 31000, ttlMs: 30000 },
			expected: null
		}
	];
}

/**
 * The vectors every driver replays.
 * @returns {object[]}
 */
function caretTestVectors() {
	return [...rangeVectors(), ...plausibleVectors(), ...orderVectors(), ...memoryVectors()];
}

/**
 * Runs one corpus vector through the functions above.
 * @param {object} vector One entry of caretTestVectors().
 * @returns {*} What the vector's op returns.
 */
function runCaretVector(vector) {
	const input = vector.input;
	switch (vector.op) {
		case 'range':
			return caretRectFromBoxes(input.caret, input.previous, input.next);
		case 'plausible':
			return caretRectIsPlausible(input.rect, input.frame, input.maxHeight);
		case 'order':
			return orderCaretLayers(input.layers, input.learned);
		case 'memory':
			return learnedCaretLayer(input.entry, input.nowMs, input.ttlMs);
		default:
			throw new Error(`unknown caret vector op "${vector.op}"`);
	}
}

module.exports = { caretTestVectors, runCaretVector };
