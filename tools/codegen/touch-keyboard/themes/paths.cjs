// tools/codegen/touch-keyboard/themes/paths.cjs

/**
 * ==============================================================================
 * MODULE: Shapes And Colors Of The Scenes
 * DESCRIPTION:
 * The shapes the scenes are made of, as paths of whole numbers, and the mixing of
 * their colors.
 * ==============================================================================
 */

'use strict';

const { channels } = require('../../../lib/colors/oklch.cjs');

/** A whole number as the scenes write it. */
const n = (v) => String(Math.round(v));
const hexOf = (c) =>
	`#${c
		.map((v) =>
			Math.round(Math.max(0, Math.min(255, v)))
				.toString(16)
				.padStart(2, '0')
		)
		.join('')}`;
/** A color between two others. */
const mix = (a, b, t) => {
	const [x, y] = [channels(a), channels(b)];
	return hexOf(x.map((v, i) => v + (y[i] - v) * t));
};

/** A closed shape through the points. */
const poly = (pts) => `M${pts.map(([x, y]) => `${n(x)} ${n(y)}`).join('L')}Z`;
/** An open line through the points. */
const line = (pts) => `M${pts.map(([x, y]) => `${n(x)} ${n(y)}`).join('L')}`;
/** A soft line through the points (Catmull-Rom). */
function curve(pts, close = false) {
	const at = (i) =>
		close ? pts[(i + pts.length) % pts.length] : pts[Math.max(0, Math.min(pts.length - 1, i))];
	let d = `M${n(pts[0][0])} ${n(pts[0][1])}`;
	for (let i = 0; i < pts.length - (close ? 0 : 1); i++) {
		const [a, b, c, e] = [at(i - 1), at(i), at(i + 1), at(i + 2)];
		d += `C${n(b[0] + (c[0] - a[0]) / 6)} ${n(b[1] + (c[1] - a[1]) / 6)} ${n(c[0] - (e[0] - b[0]) / 6)} ${n(c[1] - (e[1] - b[1]) / 6)} ${n(c[0])} ${n(c[1])}`;
	}
	return d + (close ? 'Z' : '');
}
/** A circle as four curves, which every system draws alike. */
function circle(x, y, r) {
	const k = r * 0.5523;
	return `M${n(x + r)} ${n(y)}C${n(x + r)} ${n(y + k)} ${n(x + k)} ${n(y + r)} ${n(x)} ${n(y + r)}C${n(x - k)} ${n(y + r)} ${n(x - r)} ${n(y + k)} ${n(x - r)} ${n(y)}C${n(x - r)} ${n(y - k)} ${n(x - k)} ${n(y - r)} ${n(x)} ${n(y - r)}C${n(x + k)} ${n(y - r)} ${n(x + r)} ${n(y - k)} ${n(x + r)} ${n(y)}Z`;
}
/** An ellipse as four curves. */
function ellipse(x, y, a, b) {
	const [k, l] = [a * 0.5523, b * 0.5523];
	return `M${n(x + a)} ${n(y)}C${n(x + a)} ${n(y + l)} ${n(x + k)} ${n(y + b)} ${n(x)} ${n(y + b)}C${n(x - k)} ${n(y + b)} ${n(x - a)} ${n(y + l)} ${n(x - a)} ${n(y)}C${n(x - a)} ${n(y - l)} ${n(x - k)} ${n(y - b)} ${n(x)} ${n(y - b)}C${n(x + k)} ${n(y - b)} ${n(x + a)} ${n(y - l)} ${n(x + a)} ${n(y)}Z`;
}
/** A rectangle. */
const rect = (x, y, w, h) =>
	poly([
		[x, y],
		[x + w, y],
		[x + w, y + h],
		[x, y + h]
	]);
/** A rectangle with round corners. */
function round(x, y, w, h, r) {
	return `M${n(x + r)} ${n(y)}L${n(x + w - r)} ${n(y)}Q${n(x + w)} ${n(y)} ${n(x + w)} ${n(y + r)}L${n(x + w)} ${n(y + h - r)}Q${n(x + w)} ${n(y + h)} ${n(x + w - r)} ${n(y + h)}L${n(x + r)} ${n(y + h)}Q${n(x)} ${n(y + h)} ${n(x)} ${n(y + h - r)}L${n(x)} ${n(y + r)}Q${n(x)} ${n(y)} ${n(x + r)} ${n(y)}Z`;
}
/** A star. */
function star(x, y, r, points = 5, inner = 0.42, turn = -90) {
	return poly(
		Array.from({ length: points * 2 }, (_, i) => {
			const a = ((turn + (i * 180) / points) * Math.PI) / 180,
				s = i % 2 ? r * inner : r;
			return [x + s * Math.cos(a), y + s * Math.sin(a)];
		})
	);
}
/** A petal or a leaf that points up from 0,0. */
const petal = (w, h, tip = 0.35) =>
	`M0 0C${n(w)} ${n(-h * 0.25)} ${n(w * (1 - tip))} ${n(-h * 0.85)} 0 ${n(-h)}C${n(-w * (1 - tip))} ${n(-h * 0.85)} ${n(-w)} ${n(-h * 0.25)} 0 0Z`;
/** A moon that is not full. */
const crescent = (x, y, r, bite = 0.72) => {
	const k = r * 0.5523,
		i = r * bite,
		j = i * 0.5523,
		o = r * 0.42;
	return `M${n(x + r * 0.62)} ${n(y - r * 0.78)}C${n(x - r * 0.1)} ${n(y - r * 1.28)} ${n(x - r)} ${n(y - k)} ${n(x - r)} ${n(y)}C${n(x - r)} ${n(y + k)} ${n(x - r * 0.1)} ${n(y + r * 1.28)} ${n(x + r * 0.62)} ${n(y + r * 0.78)}C${n(x - r * 0.35)} ${n(y + r * 0.62)} ${n(x - r * 0.35)} ${n(y - r * 0.62)} ${n(x + r * 0.62)} ${n(y - r * 0.78)}Z`;
};

module.exports = {
	n,
	hexOf,
	mix,
	poly,
	line,
	curve,
	circle,
	ellipse,
	rect,
	round,
	star,
	petal,
	crescent
};
