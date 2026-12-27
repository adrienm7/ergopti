// tools/test/test-mutation-shared-data-caret.cjs

/**
 * ==============================================================================
 * MODULE: Tooltip Caret Geometry Behaviors
 * DESCRIPTION:
 * Which box locates a caret, which rectangle may place the tooltip, which
 * source is asked first and how a physical caret maps to driver units, at the
 * exact limits, through the shared reference module itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');

const { shared } = require('../lib/paths.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');

const caret = loadCjsModule(shared('core', 'ui', 'data', 'tooltip', 'caret.js'));
const { runCaretVector: run, caretRectToDriver: toDriver } = caret;

const range = (box, previous = null, next = null) =>
	run({ op: 'range', input: { caret: box, previous, next } });
const plausible = (rect, frame, maxHeight = 80) =>
	run({ op: 'plausible', input: { rect, frame, maxHeight } });
const order = (layers, learned) => run({ op: 'order', input: { layers, learned } });
const memory = (entry, nowMs, ttlMs = 100) => run({ op: 'memory', input: { entry, nowMs, ttlMs } });

// ===============================
// ===== 1) Boxes and source =====
// ===============================

const good = { x: 10, y: 20, w: 3, h: 15 };
assert.deepEqual(range(good), { x: 10, y: 20, w: 0, h: 15, from: 'caret' });
for (const key of ['x', 'y', 'w', 'h']) {
	for (const bad of [NaN, Infinity, '5', undefined]) {
		assert.equal(range({ ...good, [key]: bad }), null, `${key}=${String(bad)}`);
	}
}
assert.equal(range({ ...good, h: 0 }), null);
assert.equal(range({ ...good, h: -1 }), null);
assert.equal(range({ ...good, h: 0.5 }).h, 0.5);
assert.equal(range({ ...good, w: 0 }).x, 10);
assert.equal(range({ ...good, w: -1 }), null);
assert.equal(range({ ...good, x: 0, y: 0 }), null);
assert.equal(range({ ...good, x: 0 }).from, 'caret');
assert.equal(range({ ...good, y: 0 }).from, 'caret');
assert.equal(range(undefined), null);
assert.equal(range('10,20'), null);
assert.equal(range(Object.assign(() => {}, good)), null, 'a function is not a box');
assert.deepEqual(range(null, good, { x: 90, y: 91, w: 1, h: 2 }), {
	x: 13,
	y: 20,
	w: 0,
	h: 15,
	from: 'previous'
});
assert.deepEqual(range(null, null, good), { x: 10, y: 20, w: 0, h: 15, from: 'next' });
assert.equal(range(null, null, null), null);

// ===============================
// ===== 2) Plausibility =========
// ===============================

const frame = { x: 1000, y: 2000, w: 500, h: 300 };
const at = (x, midY, h = 20) => ({ x, y: midY - h / 2, w: 0, h });
assert.equal(plausible(at(1200, 2100), frame), true);
assert.equal(plausible(at(1200, 2100, 80), frame), true, 'exactly the maximum height');
assert.equal(plausible(at(1200, 2100, 81), frame), false);
assert.equal(plausible(null, frame), false);
assert.equal(plausible({ x: 5, y: 5, w: 0, h: 20 }, null), true);
for (const [x, midY, expected] of [
	[920, 2100, true],
	[919, 2100, false],
	[1580, 2100, true],
	[1581, 2100, false],
	[1200, 1920, true],
	[1200, 1919, false],
	[1200, 2380, true],
	[1200, 2381, false]
]) {
	assert.equal(plausible(at(x, midY), frame), expected, `${x},${midY}`);
}

// ===============================
// ===== 3) Order and memory =====
// ===============================

const layers = ['native', 'msaa', 'uia'];
for (const learned of [null, undefined, '', 'atspi']) {
	const ordered = order(layers, learned);
	assert.deepEqual(ordered, layers, String(learned));
	assert.notEqual(ordered, layers, 'the caller keeps its own order');
}
assert.deepEqual(order(layers, 'uia'), ['uia', 'native', 'msaa']);

const entry = { layer: 'msaa', atMs: 1000 };
assert.equal(memory(entry, 1000), 'msaa');
assert.equal(memory(entry, 1099), 'msaa');
assert.equal(memory(entry, 1100), null);
assert.equal(memory(entry, 999), null, 'a future entry is not trusted');
assert.equal(memory(null, 1000), null);
assert.equal(memory({ layer: 7, atMs: 1000 }, 1000), null);
assert.equal(memory({ layer: 'msaa', atMs: '1000' }, 1000), null);
assert.equal(memory({ layer: 'msaa', atMs: -Infinity }, 1000, Infinity), null);
assert.throws(() => run({ op: 'teleport', input: {} }), /unknown caret vector op "teleport"/);

// ===============================
// ===== 4) Monitor mapping ======
// ===============================

/** A monitor `w` physical pixels wide whose driver units are `scale` per pixel. */
const monitor = (x, y, w, h, driverX, driverY, scale) => ({
	physical: { x, y, w, h },
	driver: { x: driverX, y: driverY, w: w * scale, h: h * scale }
});
const rect = (x, y, w = 2, h = 10) => ({ x, y, w, h });

const bare = rect(4, 5, 6, 7);
assert.deepEqual(toDriver(bare, []), bare);
assert.notEqual(toDriver(bare, []), bare);

assert.deepEqual(toDriver(rect(130, 60), [monitor(100, 50, 200, 100, 1000, 500, 2)]), {
	x: 1060,
	y: 520,
	w: 4,
	h: 20
});

// Two monitors side by side, and one above the other: each pixel has one owner.
const west = monitor(0, 0, 100, 100, 0, 0, 1);
const east = monitor(100, 0, 100, 100, 5000, 0, 2);
const north = monitor(0, -100, 100, 100, 0, -7000, 3);
for (const list of [
	[west, east],
	[east, west]
]) {
	assert.equal(toDriver(rect(99, 10), list).x, 99, 'the last pixel of the west monitor');
	assert.equal(toDriver(rect(100, 10), list).x, 5000, 'the first pixel of the east monitor');
}
for (const list of [
	[west, north],
	[north, west]
]) {
	// The middle of the caret decides, not its top.
	assert.equal(toDriver(rect(10, -5), list).y, -5, 'middle at 0 is on the lower monitor');
	assert.equal(toDriver(rect(10, -6), list).y, -7000 + 94 * 3, 'middle at -1 is above');
}
// Outside every monitor: horizontal and vertical distances add up.
const origin = monitor(0, 0, 10, 10, 0, 0, 1);
const diagonal = monitor(16, 16, 10, 10, 900, 900, 1);
const sideways = monitor(30, 0, 10, 10, 300, 0, 1);
assert.equal(toDriver(rect(15, -5), [sideways, diagonal, origin]).x, 15, 'nearest is the origin');
assert.equal(toDriver(rect(14, 11), [origin, diagonal]).x, 900 - 2);

// Mirrored monitors are equally near: the first one the driver lists is used.
const mirror = monitor(0, 0, 10, 10, 700, 0, 1);
assert.equal(toDriver(rect(5, 0), [origin, mirror]).x, 5);
assert.equal(toDriver(rect(5, 0), [mirror, origin]).x, 705);

// ===============================
// ===== 5) Vectors ==============
// ===============================

/** Reads the vectors of one corpus file. */
const corpus = (name) =>
	JSON.parse(fs.readFileSync(shared('tests', 'corpus', 'tooltip', name), 'utf8')).vectors;

for (const [name, vectors] of [
	['caret_vectors.json', caret.caretTestVectors()],
	['caret_monitor_vectors.json', caret.caretMonitorVectors()]
]) {
	// Whole vectors, descriptions included: the drivers report a failure by them.
	assert.deepEqual(vectors, corpus(name), name);
}

console.log('PASS tooltip caret geometry behaviors');
