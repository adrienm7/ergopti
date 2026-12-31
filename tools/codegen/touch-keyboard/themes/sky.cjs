// tools/codegen/touch-keyboard/themes/sky.cjs

/**
 * ==============================================================================
 * MODULE: Scenes Of The Sky
 * DESCRIPTION:
 * Stars, planets, the moon, the northern lights and the sun near the sea.
 * ==============================================================================
 */

'use strict';

const { mix, curve, circle, ellipse, poly, crescent, star } = require('./paths.cjs');
const night = (b, count, low = 1, hex = '#ffffff') => {
	const put = (c, r0, r1, a) =>
		b
			.color(hex, a)
			.dots(
				Array.from({ length: c }, () => [
					b.between(0, b.w),
					b.between(0, b.h * low),
					b.between(r0, r1)
				])
			);
	put(count, 0.8, 1.5, 0.45);
	put(count / 2, 1.2, 2.2, 0.7);
	put(count / 9, 2.2, 3.2, 0.85);
};
const sparkle = (b, x, y, r, hex, a = 0.9) =>
	b
		.glow(x, y, r * 1.6, hex, a * 0.35)
		.color(hex, a)
		.fill(star(x, y, r, 4, 0.12));
/** A ridge of hills or mountains, closed under the picture. */
function ridge(b, y, high, step, rough = 0.5, soft = false) {
	let pts = [
			[-40, y],
			[b.w + 40, y]
		].map(([x, v]) => [x, v + b.between(-high, high) * 0.4]),
		h = high;
	while ((b.w + 80) / (pts.length - 1) > step) {
		const next = [];
		for (let i = 0; i < pts.length - 1; i++)
			next.push(pts[i], [
				(pts[i][0] + pts[i + 1][0]) / 2,
				(pts[i][1] + pts[i + 1][1]) / 2 + b.between(-h, h)
			]);
		pts = [...next, pts.at(-1)];
		h *= rough;
	}
	const top = soft
		? curve(pts)
		: 'M' + pts.map(([x, v]) => `${Math.round(x)} ${Math.round(v)}`).join('L');
	return { path: `${top}L${b.w + 40} ${b.h + 10}L-40 ${b.h + 10}Z`, pts };
}
function clouds(b, y, hex, alpha, count, size) {
	for (let i = 0; i < count; i++) {
		const x = b.between(-60, b.w + 60),
			w = size * b.between(0.7, 1.4),
			v = y + b.between(-size * 0.25, size * 0.25);
		const pts = [
			[x - w, v],
			[x - w * 0.8, v - w * 0.13],
			[x - w * 0.5, v - w * 0.14],
			[x - w * 0.32, v - w * 0.33],
			[x, v - w * 0.36],
			[x + w * 0.25, v - w * 0.24],
			[x + w * 0.5, v - w * 0.24],
			[x + w * 0.72, v - w * 0.09],
			[x + w, v]
		];
		b.linear(0, v - w * 0.36, 0, v + w * 0.04, [0, hex, alpha], [1, hex, alpha * 0.15]).fill(
			curve(pts) + 'Z'
		);
	}
}
const scenes = {
	stars(b) {
		b.sky([0, '#050818'], [0.55, '#111a3d'], [1, '#1d2450']);
		for (let i = 0; i < 9; i++) {
			const t = i / 8,
				x = b.w * (0.05 + t * 0.9),
				y = b.h * (0.92 - t * 0.85);
			b.glow(x, y, b.between(130, 230), b.pick(['#5566c8', '#8455b8', '#3c79c0', '#b0649e']), 0.33);
		}
		for (let i = 0; i < 6; i++) {
			const t = 0.1 + i / 7;
			b.glow(b.w * (0.05 + t * 0.9), b.h * (0.92 - t * 0.85), 70, '#f2dcf0', 0.22);
		}
		night(b, 230);
		sparkle(b, 170, b.h * 0.2, 16, '#ffffff');
		sparkle(b, 840, b.h * 0.72, 12, '#cfe0ff');
		sparkle(b, 610, b.h * 0.12, 9, '#ffe7c9');
	},
	aurora(b) {
		b.sky([0, '#040b1e'], [0.6, '#0b2338'], [1, '#123846']);
		night(b, 120, 0.7);
		const bands = [
			['#38e8a0', 0.18, 0.55],
			['#5af0c8', 0.3, 0.42],
			['#8a6cf0', 0.1, 0.4],
			['#2fd0b0', 0.42, 0.3]
		];
		for (const [hex, at, a] of bands) {
			const base = Array.from({ length: 8 }, (_, i) => [
				-60 + (i * (b.w + 120)) / 7,
				b.h * (at + 0.22) + Math.sin(i * 1.15 + at * 20) * b.h * 0.1
			]);
			const up = base.map(([x, y], i) => [
				x + 20,
				y - b.h * (0.24 + 0.1 * Math.sin(i * 2.1 + at * 9))
			]);
			b.linear(0, b.h * (at - 0.12), 0, b.h * (at + 0.34), [0, hex, 0], [0.7, hex, a], [1, hex, 0]);
			b.fill(curve(base) + 'L' + curve(up.reverse()).slice(1) + 'Z');
		}
		b.color('#0a2130').fill(ridge(b, b.h * 0.8, 60, 50).path);
		b.color('#06141f').fill(ridge(b, b.h * 0.92, 35, 40).path);
	},
	planets(b) {
		b.sky([0, '#0b0a26'], [0.6, '#241a4e'], [1, '#46255f']);
		night(b, 130);
		b.glow(150, b.h * 0.95, 320, '#e0607e', 0.35);
		const ball = (x, y, r, light, dark) =>
			b
				.glow(x, y, r * 1.45, light, 0.25)
				.radial(x - r * 0.4, y - r * 0.45, r * 1.5, [0, light], [1, dark])
				.fill(circle(x, y, r));
		const [x, y, r] = [790, b.h * 0.3, Math.min(b.h * 0.21, 120)];
		const arc = (side) =>
			`M${(-r * 1.8) | 0} 0C${(-r * 1.8) | 0} ${(side * r * 0.5) | 0} ${(r * 1.8) | 0} ${(side * r * 0.5) | 0} ${(r * 1.8) | 0} 0`;
		b.symbol('far', (s) =>
			s
				.color('#e8bd8c', 0.8)
				.stroke(r * 0.17, arc(-1))
				.color('#7a4a5a', 0.5)
				.stroke(r * 0.03, arc(-0.97))
		);
		b.symbol('near', (s) =>
			s
				.color('#ffe6bf', 0.95)
				.stroke(r * 0.17, arc(1))
				.color('#b07a68', 0.5)
				.stroke(r * 0.03, arc(0.97))
		);
		b.use('far', [[x, y, 1, -18]]);
		ball(x, y, r, '#ffcf8c', '#a14a4a');
		b.symbol('bands', (s) => {
			for (const d of [-0.5, -0.12, 0.3, 0.62]) {
				const q = r * Math.sqrt(1 - d * d) * 0.97;
				s.color('#ffe9c8', 0.22).stroke(
					r * 0.1,
					`M${-q | 0} ${(d * r) | 0}Q0 ${((d + 0.16) * r) | 0} ${q | 0} ${(d * r) | 0}`
				);
			}
		});
		b.use('bands', [[x, y, 1, -18]]).use('near', [[x, y, 1, -18]]);
		ball(170, b.h * 0.74, Math.min(b.h * 0.14, 80), '#8fd8e8', '#28507e');
		ball(330, b.h * 0.22, 26, '#d9c6ff', '#6b4ca0');
		ball(560, b.h * 0.84, 17, '#ff9f9f', '#8a2f52');
	},
	moonlit(b) {
		b.sky([0, '#0d1836'], [0.55, '#2a3f6e'], [1, '#6f83ad']);
		night(b, 90, 0.55);
		const [x, y] = [760, b.h * 0.3],
			r = Math.min(75, b.h * 0.17);
		b.glow(x, y, r * 4, '#dbe6ff', 0.45)
			.radial(x - 20, y - 20, r * 1.6, [0, '#fffdf2'], [1, '#d5dcf0'])
			.fill(circle(x, y, r));
		b.color('#b9c4e0', 0.5).dots([
			[x - 22, y - 14, r * 0.2],
			[x + 20, y + 22, r * 0.26],
			[x + 28, y - 26, r * 0.12],
			[x - 14, y + 34, r * 0.12]
		]);
		clouds(b, b.h * 0.62, '#8fa3cc', 0.55, 5, 190);
		clouds(b, b.h * 0.8, '#b4c2e0', 0.6, 6, 220);
		clouds(b, b.h * 1.0, '#d5def0', 0.7, 7, 240);
	},
	sunset(b) {
		b.sky(
			[0, '#2b2459'],
			[0.3, '#8a3a74'],
			[0.5, '#ee6e5f'],
			[0.62, '#ffb56b'],
			[0.64, '#8c3f63'],
			[1, '#1f1a44']
		);
		const y = b.h * 0.63,
			r = Math.min(110, b.h * 0.25);
		b.glow(500, y, r * 3.4, '#ffd98a', 0.6)
			.linear(0, y - r, 0, y, [0, '#fff1b8'], [1, '#ff9a5c'])
			.fill(
				`M${500 - r} ${Math.round(y)}C${500 - r} ${Math.round(y - r * 0.55)} ${Math.round(500 - r * 0.55)} ${Math.round(y - r)} 500 ${Math.round(y - r)}C${Math.round(500 + r * 0.55)} ${Math.round(y - r)} ${500 + r} ${Math.round(y - r * 0.55)} ${500 + r} ${Math.round(y)}Z`
			);
		for (let i = 0; i < 7; i++) {
			const v = b.h * b.between(0.12, 0.5),
				x = b.between(0, b.w),
				w = b.between(120, 320);
			b.color(b.pick(['#ffc79a', '#f58f86', '#c65a86']), 0.35).fill(
				ellipse(x, v, w, b.between(4, 10))
			);
		}
		for (let i = 0; i < 16; i++) {
			const t = i / 16,
				v = y + 6 + t * (b.h - y),
				w = r * (1.1 - t * 0.5) * b.between(0.5, 1.2);
			b.color('#ffd08c', 0.65 * (1 - t * 0.7)).fill(
				ellipse(500 + b.between(-20, 20), v, w, 1.5 + t * 4)
			);
		}
		b.color('#1c1540').fill(
			ridge({ ...b, w: b.w, h: y, between: b.between.bind(b) }, y - 14, 18, 60).path.replace(
				/L1040 \d+L-40 \d+Z/,
				`L1040 ${Math.round(y)}L-40 ${Math.round(y)}Z`
			)
		);
	},
	dawn(b) {
		b.sky([0, '#8fb7e8'], [0.5, '#f6cfe0'], [1, '#ffe9cf']);
		b.glow(300, b.h * 0.78, 420, '#fff4d6', 0.8);
		clouds(b, b.h * 0.4, '#ffffff', 0.6, 4, 170);
		clouds(b, b.h * 0.66, '#ffeaf0', 0.8, 5, 210);
		clouds(b, b.h * 0.86, '#ffffff', 0.85, 6, 240);
		clouds(b, b.h * 1.04, '#fff6ee', 0.95, 7, 260);
	},
	meteors(b) {
		b.sky([0, '#060c22'], [0.6, '#13284f'], [1, '#2a4a74']);
		night(b, 160, 0.85);
		for (const [x, y, l, w] of [
			[820, 0.12, 260, 5],
			[480, 0.08, 170, 3.5],
			[930, 0.42, 200, 4],
			[300, 0.3, 140, 3],
			[640, 0.4, 120, 2.6]
		]) {
			const [a, c] = [x - l, b.h * y + l * 0.55];
			b.linear(x, b.h * y, a, c, [0, '#ffffff', 0], [1, '#eaf4ff', 0.95])
				.stroke(w, `M${x} ${Math.round(b.h * y)}L${a} ${Math.round(c)}`)
				.glow(a, c, w * 6, '#e8f2ff', 0.8);
		}
		b.color('#0b1b36').fill(ridge(b, b.h * 0.84, 46, 45).path);
		b.color('#050e20').fill(ridge(b, b.h * 0.94, 26, 30).path);
	},
	eclipse(b) {
		b.sky([0, '#07060f'], [0.7, '#1a1026'], [1, '#3a1a2c']);
		night(b, 110);
		const [x, y, r] = [500, b.h * 0.44, Math.min(130, b.h * 0.27)];
		b.glow(x, y, r * 3.2, '#ff9a4a', 0.5)
			.glow(x, y, r * 2, '#ffe0a8', 0.7)
			.color('#fff2d2')
			.fill(circle(x, y, r * 1.035))
			.color('#0a0711')
			.fill(circle(x + 2, y + 2, r));
		b.glow(x + r * 0.72, y - r * 0.72, r * 0.5, '#ffffff', 0.9);
	}
};
module.exports = { scenes, ridge, clouds, night, sparkle };
