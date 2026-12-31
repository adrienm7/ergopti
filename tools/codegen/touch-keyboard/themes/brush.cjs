// tools/codegen/touch-keyboard/themes/brush.cjs

/**
 * ==============================================================================
 * MODULE: The Brush Of The Scenes
 * DESCRIPTION:
 * Writes the picture of a theme as lines of text that any system replays with its
 * own drawing calls (the README of the package gives the format). A line is short
 * and its numbers are whole, so eighty pictures weigh less than one photo.
 * ==============================================================================
 */

'use strict';

const { seeded } = require('../../../lib/seeded-random.cjs');
const { circle, n } = require('./paths.cjs');

/** Every scene is this wide in its own units, whatever the screen. */
const WIDE = 1000;
/** Two decimals are enough for a line's width. */
const f2 = (v) => String(Math.round(v * 100) / 100);
/** Writes a scene, one line for each thing drawn. */
class Brush {
	constructor(height, seed) {
		this.w = WIDE;
		this.h = height;
		this.ops = [];
		this.symbols = new Map();
		this.rnd = seeded(seed);
	}
	between(a, b) {
		return a + (b - a) * this.rnd();
	}
	pick(list) {
		return list[Math.floor(this.rnd() * list.length)];
	}
	color(hex, alpha = 1) {
		this.ops.push(`C ${hex.slice(1)} ${n(alpha * 100)}`);
		return this;
	}
	stops(list) {
		return list
			.map(([at, hex, alpha = 1]) => `${n(at * 100)} ${hex.slice(1)} ${n(alpha * 100)}`)
			.join(' ');
	}
	linear(x1, y1, x2, y2, ...list) {
		this.ops.push(`L ${n(x1)} ${n(y1)} ${n(x2)} ${n(y2)} ${this.stops(list)}`);
		return this;
	}
	radial(x, y, r, ...list) {
		this.ops.push(`R ${n(x)} ${n(y)} ${n(r)} ${this.stops(list)}`);
		return this;
	}
	all() {
		this.ops.push('B');
		return this;
	}
	fill(path) {
		this.ops.push(`F ${path}`);
		return this;
	}
	stroke(width, path) {
		this.ops.push(`S ${f2(width)} ${path}`);
		return this;
	}
	dots(list) {
		if (list.length)
			this.ops.push(`O ${list.map(([x, y, r]) => `${n(x)} ${n(y)} ${f2(r)}`).join(' ')}`);
		return this;
	}
	/** A drawing used again: draw(brush) says it around 0,0. */
	symbol(name, draw) {
		const own = new Brush(this.h, 1);
		own.rnd = this.rnd;
		draw(own);
		this.symbols.set(name, own.ops);
		this.ops.push(`D ${name}`, ...own.ops, 'E');
		return this;
	}
	use(name, places) {
		if (places.length)
			this.ops.push(
				`U ${name} ${places.map(([x, y, s = 1, a = 0]) => `${n(x)} ${n(y)} ${n(s * 100)} ${n(a)}`).join(' ')}`
			);
		return this;
	}
	glow(x, y, r, hex, alpha = 1) {
		return this.radial(x, y, r, [0, hex, alpha], [0.35, hex, alpha * 0.45], [1, hex, 0]).fill(
			circle(x, y, r)
		);
	}
	sky(...list) {
		return this.linear(0, 0, 0, this.h, ...list).all();
	}
}

module.exports = { Brush, WIDE };
