// tools/codegen/touch-keyboard/themes/retro.cjs

/**
 * ==============================================================================
 * MODULE: Scenes Of Old Machines
 * DESCRIPTION:
 * Screens, circuits and keys of the machines people grew up with, none of a brand.
 * ==============================================================================
 */

'use strict';

const { circle, ellipse, rect, round, star } = require('./paths.cjs');
const { ridge, night } = require('./sky.cjs');
const { wave } = require('./nature.cjs');
const R = Math.round;

/** Our own: a jellyfish in a dome, a manta and a kite, one letter for each lit square. */
const ART = {
	dome: [
		'....XX....',
		'...XXXX...',
		'..X.XX.X..',
		'.XXXXXXXX.',
		'XX.XX.XX.X',
		'.XXXXXXXX.',
		'...X..X...'
	],
	manta: [
		'X..........X',
		'XX........XX',
		'.XXX.XX.XXX.',
		'..XXXXXXXX..',
		'...XX..XX...',
		'....XXXX....',
		'.....XX.....',
		'.....X......',
		'....X.......'
	],
	kite: ['...X...', '..XXX..', '..X.X..', '.XXXXX.', 'XX.X.XX', 'X..X..X']
};
const scenes = {
	synthwave(b) {
		const y = R(b.h * 0.58);
		b.linear(0, 0, 0, y, [0, '#12082f'], [0.6, '#56207a'], [1, '#ff5fa8']).all();
		night(b, 80, 0.35);
		const r = Math.min(190, b.h * 0.33);
		b.glow(500, y - r * 0.55, r * 1.9, '#ff9ad0', 0.5)
			.linear(0, y - r * 1.5, 0, y + r * 0.4, [0, '#fff07a'], [0.5, '#ff9a5c'], [1, '#ff3f94'])
			.fill(circle(500, y - r * 0.5, r));
		let bars = '';
		for (let i = 0; i < 6; i++)
			bars += rect(500 - r - 5, y - r * 0.62 + i * r * 0.21, r * 2 + 10, 3 + i * 2.6);
		b.color('#8a2c86').fill(bars);
		b.color('#2a0f52').fill(
			ridge({ w: 1000, h: y, between: b.between.bind(b) }, y - 26, 44, 60, 0.6).path
		);
		b.linear(0, y, 0, b.h, [0, '#3a0f5c'], [1, '#10062a']).fill(rect(0, y, 1000, b.h - y + 5));
		let d = '';
		for (let i = -14; i <= 14; i++) d += `M${500 + i * 34} ${y}L${500 + i * 190} ${b.h}`;
		for (let i = 0; i < 9; i++) {
			const v = R(y + (b.h - y) * (i / 8.4) ** 2);
			d += `M0 ${v}L1000 ${v}`;
		}
		b.color('#ff6fd8', 0.75).stroke(2.4, d).color('#aef3ff').stroke(3, `M0 ${y}L1000 ${y}`);
	},
	pixels(b) {
		const s = 20,
			H = Math.ceil(b.h / s),
			put = (hex, cells) =>
				b
					.color(hex)
					.fill(cells.map(([x, y, w = 1, h = 1]) => rect(x * s, y * s, w * s, h * s)).join(''));
		const sky = ['#2b2a5e', '#473a7a', '#6d4a90', '#9c5b9a', '#cf7396', '#f0958a', '#f9bf8f'];
		sky.forEach((hex, i) => put(hex, [[0, Math.floor((i * H) / 7), 50, Math.ceil(H / 7) + 1]]));
		put('#fff3c9', [
			[36, 5, 6, 8],
			[35, 6, 8, 6]
		]);
		put('#ffe19a', [
			[38, 7],
			[40, 9, 2],
			[37, 10]
		]);
		put(
			'#ffffff',
			Array.from({ length: 26 }, () => [R(b.between(0, 49)), R(b.between(0, H * 0.45)), 0.3, 0.3])
		);
		const hill = (hex, base, amp, k) =>
			put(
				hex,
				Array.from({ length: 50 }, (_, x) => {
					const t = Math.round(base + amp * Math.sin(x / k) + amp * 0.5 * Math.sin(x / (k * 0.37)));
					return [x, H - t, 1, t + 1];
				})
			);
		hill('#6b4a86', 12, 3, 6);
		hill('#46356e', 8, 2, 4);
		hill('#2a2450', 4, 1, 7);
		put('#1b1738', [
			[6, H - 12, 5, 8],
			[5, H - 13, 7],
			[7, H - 15, 3, 2],
			[8, H - 17]
		]);
		put('#ffd98a', [
			[7, H - 10, 1, 2],
			[9, H - 10, 1, 2]
		]);
		put('#c98bd0', [
			[20, H - 17, 4],
			[21, H - 18, 2],
			[27, H - 22, 5],
			[28, H - 23, 3],
			[12, H - 24, 4],
			[13, H - 25, 2]
		]);
	},
	arcade(b) {
		b.sky([0, '#060714'], [1, '#141338']);
		const s = 11,
			px = (hex, a, l) => b.color(hex, a).fill(l.map(([x, y]) => rect(x, y, 6, 6)).join(''));
		px(
			'#ffffff',
			0.7,
			Array.from({ length: 50 }, () => [R(b.between(0, 990)), R(b.between(0, b.h))])
		);
		px(
			'#8fb7ff',
			0.6,
			Array.from({ length: 40 }, () => [R(b.between(0, 990)), R(b.between(0, b.h))])
		);
		for (const [k, hex] of [
			['dome', '#6de8ff'],
			['manta', '#ff9f6b'],
			['kite', '#ffe14d']
		])
			b.symbol(k, (q) =>
				q
					.color(hex)
					.fill(
						ART[k]
							.flatMap((r, y) =>
								[...r].flatMap((c, x) =>
									c === 'X' ? [rect((x - r.length / 2) * s, (y - 4) * s, s, s)] : []
								)
							)
							.join('')
					)
			);
		const g = b.h;
		b.use('dome', [
			[130, g * 0.2, 1],
			[870, g * 0.36, 1.2],
			[420, g * 0.12, 0.7],
			[250, g * 0.62, 0.7]
		])
			.use('manta', [
				[640, g * 0.2, 1],
				[300, g * 0.38, 0.8],
				[820, g * 0.7, 0.9]
			])
			.use('kite', [[500, g * 0.84, 1.1]]);
		b.color('#c9a7ff').fill(
			[
				[497, 0.68],
				[497, 0.58],
				[497, 0.48]
			]
				.map(([x, y]) => rect(x, y * g, 7, 26))
				.join('')
		);
		b.color('#ff6fa8').fill(
			Array.from({ length: 50 }, (_, i) => rect(i * 20 + 3, g - 16, 14, 7)).join('')
		);
	},
	circuit(b) {
		b.sky([0, '#0c4a3a'], [1, '#07302a']);
		const pads = [],
			lit = [];
		let d = '';
		for (let i = 0; i < 34; i++) {
			let x = R(b.between(0, 24)) * 42,
				y = R(b.between(0, b.h / 42)) * 42;
			pads.push([x, y, 8]);
			d += `M${x} ${y}`;
			for (let k = 0; k < 3; k++) {
				const l = R(b.between(1, 4)) * 42,
					t = b.pick([
						[1, 0],
						[0, 1],
						[1, 1],
						[-1, 1],
						[-1, 0]
					]);
				x += t[0] * l;
				y += t[1] * l;
				d += `L${x} ${y}`;
			}
			pads.push([x, y, 8]);
			if (i % 6 === 0) lit.push([x, y]);
		}
		b.color('#2fae84', 0.75)
			.stroke(5, d)
			.color('#e8c264')
			.dots(pads)
			.color('#07302a')
			.dots(pads.map(([x, y]) => [x, y, 3.4]));
		for (const [x, y] of lit) b.glow(x, y, 46, '#9affd8', 0.7);
		const [cx, cy, q] = [500, b.h / 2, Math.min(90, b.h * 0.2)];
		let legs = '';
		for (let i = -3; i <= 3; i++) {
			const o = (i * q) / 4;
			legs +=
				rect(cx + o - 5, cy - q - 18, 10, 2 * q + 36) +
				rect(cx - q - 18, cy + o - 5, 2 * q + 36, 10);
		}
		b.color('#c9ced3')
			.fill(legs)
			.linear(cx - q, cy - q, cx + q, cy + q, [0, '#34393f'], [1, '#14171a'])
			.fill(round(cx - q, cy - q, 2 * q, 2 * q, 10))
			.color('#8d969e')
			.dots([[cx - q + 18, cy - q + 18, 6]])
			.fill(star(cx, cy, q * 0.42));
	},
	phosphor(b) {
		b.sky([0, '#04140a'], [1, '#020a05']);
		b.glow(500, b.h * 0.5, 560, '#1f9a4d', 0.4);
		let d = '';
		for (let y = 0; y < b.h; y += 8) d += `M0 ${y}L1000 ${y}`;
		b.color('#000000', 0.35).stroke(2.4, d);
		b.color('#5dff9a', 0.4);
		let t = '';
		for (let y = 34; y < b.h; y += 34) {
			let x = 30;
			const end = b.between(120, 820);
			while (x < end) {
				const w = b.between(18, 90);
				t += rect(x, y, w, 9);
				x += w + 14;
			}
		}
		b.fill(t);
	},
	typewriter(b) {
		b.sky([0, '#f6efdf'], [1, '#e7dcc3']);
		b.color('#8a7a5c', 0.2);
		let t = '';
		for (let y = 60; y < b.h; y += 46) {
			let x = 90;
			const end = y % 5 ? 930 : b.between(300, 800);
			while (x < end - 30) {
				const w = R(b.between(2, 9)) * 12;
				t += round(x, y, Math.min(w, end - x), 8, 4);
				x += w + 16;
			}
		}
		b.fill(t).color('#c0392b', 0.3).stroke(2.6, `M66 0L66 ${b.h}`);
		for (let y = 40; y < b.h; y += 90) b.color('#b9a98a', 0.45).fill(circle(26, y, 12));
		b.glow(860, b.h * 0.8, 160, '#a8793f', 0.18)
			.color('#8a5a2a', 0.2)
			.stroke(8, circle(860, b.h * 0.8, 70));
	},
	cassette(b) {
		b.sky([0, '#f2a65a'], [1, '#e4572e']);
		for (const [i, hex] of ['#f7e3af', '#f3b562', '#f06060', '#8c4a6b', '#3b3355'].entries())
			b.color(hex).fill(
				`M-10 ${R(b.h * (0.42 + i * 0.09))}C260 ${R(b.h * (0.42 + i * 0.09))} 300 ${R(b.h * (0.12 + i * 0.09))} 560 ${R(b.h * (0.12 + i * 0.09))}C800 ${R(b.h * (0.12 + i * 0.09))} 820 ${R(b.h * (0.5 + i * 0.09))} 1010 ${R(b.h * (0.5 + i * 0.09))}L1010 ${R(b.h * (0.6 + i * 0.09))}C800 ${R(b.h * (0.6 + i * 0.09))} 790 ${R(b.h * (0.22 + i * 0.09))} 560 ${R(b.h * (0.22 + i * 0.09))}C320 ${R(b.h * (0.22 + i * 0.09))} 270 ${R(b.h * (0.52 + i * 0.09))} -10 ${R(b.h * (0.52 + i * 0.09))}Z`
			);
	},
	aqua(b) {
		b.sky([0, '#dff1ff'], [0.5, '#8ec9f7'], [1, '#2f86d8']);
		b.glow(250, 0, 460, '#ffffff', 0.9);
		for (const [y, a] of [
			[0.55, 0.35],
			[0.68, 0.3],
			[0.82, 0.35]
		])
			b.linear(0, b.h * y - 60, 0, b.h * y + 120, [0, '#ffffff', a + 0.25], [1, '#ffffff', 0]).fill(
				wave(b, b.h * y, 46, 1300, y * 9)
			);
		b.symbol('orb', (s) =>
			s
				.radial(0, 30, 70, [0, '#c7f1ff', 0.75], [1, '#4fa8ea', 0.35])
				.fill(circle(0, 0, 50))
				.linear(0, -46, 0, 0, [0, '#ffffff', 0.95], [1, '#ffffff', 0.1])
				.fill(ellipse(0, -22, 34, 22))
		);
		b.use(
			'orb',
			[
				[130, 0.75, 1.1],
				[860, 0.3, 1.2],
				[740, 0.6, 0.5],
				[930, 0.62, 0.35],
				[300, 0.42, 0.4],
				[60, 0.45, 0.3]
			].map(([x, y, s]) => [x, b.h * y, s])
		);
	}
};

module.exports = { scenes };
