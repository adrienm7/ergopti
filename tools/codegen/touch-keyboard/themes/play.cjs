// tools/codegen/touch-keyboard/themes/play.cjs

/**
 * ==============================================================================
 * MODULE: Scenes Of Sports, Retro And Gradients
 * DESCRIPTION:
 * Sports grounds, computers and machines of the past, gradients, and the
 * keyboard itself. No club, no brand and no character of a game.
 * ==============================================================================
 */

'use strict';

const { mix, curve, circle, ellipse, poly, rect, round, star, line } = require('./paths.cjs');
const { ridge, clouds, night, sparkle } = require('./sky.cjs');
const { wave } = require('./nature.cjs');
const R = Math.round;
const scenes = {
	pitch(b) {
		b.sky([0, '#2f8f46'], [1, '#1f7336']);
		for (let i = 0; i < 10; i += 2) b.color('#ffffff', 0.09).fill(rect(i * 100, 0, 100, b.h));
		b.glow(500, b.h * 0.4, 520, '#c8ff9a', 0.2);
		const m = 26,
			y = b.h / 2,
			k = b.h / 700;
		b.color('#ffffff', 0.88)
			.stroke(
				5,
				rect(m, m, 1000 - 2 * m, b.h - 2 * m) +
					`M500 ${m}L500 ${b.h - m}` +
					circle(500, y, 100 * k) +
					rect(m, y - 170 * k, 150, 340 * k) +
					rect(1000 - m - 150, y - 170 * k, 150, 340 * k) +
					rect(m, y - 80 * k, 60, 160 * k) +
					rect(1000 - m - 60, y - 80 * k, 60, 160 * k) +
					`M176 ${R(y - 62 * k)}Q226 ${R(y)} 176 ${R(y + 62 * k)}M824 ${R(y - 62 * k)}Q774 ${R(y)} 824 ${R(y + 62 * k)}`
			)
			.dots([
				[500, y, 8],
				[130, y, 6],
				[870, y, 6]
			]);
	},
	court(b) {
		b.sky([0, '#d99a5b'], [1, '#b8743a']);
		for (let y = 0; y < b.h; y += 28) {
			b.color('#7a4318', 0.35).fill(rect(0, y, 1000, 1.6));
			let d = '';
			for (let x = b.between(0, 200); x < 1000; x += 220) d += `M${R(x)} ${y}L${R(x)} ${y + 28}`;
			b.stroke(1.6, d);
		}
		const y = b.h / 2,
			k = b.h / 700;
		b.color('#b23b2e', 0.55)
			.fill(rect(-5, y - 110 * k, 235, 220 * k))
			.fill(rect(770, y - 110 * k, 235, 220 * k))
			.fill(circle(500, y, 95 * k));
		b.color('#ffffff', 0.9).stroke(
			6,
			`M500 0L500 ${b.h}` +
				circle(500, y, 95 * k) +
				rect(-5, y - 110 * k, 235, 220 * k) +
				rect(770, y - 110 * k, 235, 220 * k) +
				`M230 ${R(y - 75 * k)}Q330 ${R(y)} 230 ${R(y + 75 * k)}M770 ${R(y - 75 * k)}Q670 ${R(y)} 770 ${R(y + 75 * k)}M0 ${R(y - 290 * k)}L120 ${R(y - 290 * k)}C470 ${R(y - 230 * k)} 470 ${R(y + 230 * k)} 120 ${R(y + 290 * k)}L0 ${R(y + 290 * k)}M1000 ${R(y - 290 * k)}L880 ${R(y - 290 * k)}C530 ${R(y - 230 * k)} 530 ${R(y + 230 * k)} 880 ${R(y + 290 * k)}L1000 ${R(y + 290 * k)}`
		);
	},
	clay(b) {
		b.sky([0, '#cf6a3c'], [1, '#b0512a']);
		b.color('#ffd2b0', 0.22).dots(
			Array.from({ length: 130 }, () => [b.between(0, 1000), b.between(0, b.h), b.between(1, 3)])
		);
		const h = b.h;
		b.color('#ffffff', 0.92)
			.stroke(
				7,
				`M90 ${R(h * 0.1)}L910 ${R(h * 0.1)}L910 ${R(h * 0.9)}L90 ${R(h * 0.9)}ZM90 ${R(h * 0.22)}L910 ${R(h * 0.22)}M90 ${R(h * 0.78)}L910 ${R(h * 0.78)}M270 ${R(h * 0.22)}L270 ${R(h * 0.78)}M730 ${R(h * 0.22)}L730 ${R(h * 0.78)}M270 ${R(h * 0.5)}L730 ${R(h * 0.5)}`
			)
			.color('#3d1a0c', 0.35)
			.stroke(12, `M508 0L508 ${h}`)
			.color('#ffffff', 0.95)
			.stroke(5, `M500 0L500 ${h}`);
		b.color('#5a2411', 0.35)
			.fill(ellipse(800, h * 0.4 + 36, 40, 12))
			.radial(780, h * 0.4 - 16, 70, [0, '#f4ff8a'], [1, '#a9c22a'])
			.fill(circle(796, h * 0.4, 38))
			.color('#ffffff', 0.9)
			.stroke(
				4,
				`M766 ${R(h * 0.4 - 22)}Q800 ${R(h * 0.4)} 770 ${R(h * 0.4 + 26)}M828 ${R(h * 0.4 - 20)}Q796 ${R(h * 0.4)} 824 ${R(h * 0.4 + 24)}`
			);
	},
	track(b) {
		b.sky([0, '#c8452f'], [1, '#a53221']);
		const n = 7;
		b.color('#5e160c', 0.28).dots(
			Array.from({ length: 160 }, () => [b.between(0, 1000), b.between(0, b.h), b.between(1, 2.6)])
		);
		let d = '';
		for (let i = 0; i <= n; i++)
			d += `M-10 ${R(b.h * (0.02 + i * 0.13))}C300 ${R(b.h * (0.02 + i * 0.13))} 700 ${R(b.h * (0.1 + i * 0.145))} 1010 ${R(b.h * (0.36 + i * 0.16))}`;
		b.color('#ffffff', 0.92).stroke(6, d);
		b.color('#ffffff', 0.9).stroke(14, `M150 -5L150 ${b.h}`);
		b.color('#3f8a44').fill(
			`M-10 ${R(b.h * 0.95)}C300 ${R(b.h * 0.95)} 500 ${R(b.h * 0.98)} 640 ${b.h + 10}L-10 ${b.h + 10}Z`
		);
	},
	lanes(b) {
		b.sky([0, '#5fd3ea'], [1, '#1683bb']);
		for (let i = 0; i < 34; i++) {
			const y = b.between(0, b.h),
				x = b.between(-120, 960),
				w = b.between(90, 260),
				q = b.between(6, 15);
			b.color(i % 3 ? '#e6fdff' : '#0a5f92', i % 3 ? 0.38 : 0.2).fill(
				`M${R(x)} ${R(y)}C${R(x + w * 0.3)} ${R(y - q * 2)} ${R(x + w * 0.6)} ${R(y + q)} ${R(x + w)} ${R(y - q * 0.4)}C${R(x + w * 0.6)} ${R(y + q * 2)} ${R(x + w * 0.3)} ${R(y - q)} ${R(x)} ${R(y)}Z`
			);
		}
		for (const [y, hex] of [
			[0.18, '#ff5a4d'],
			[0.5, '#ffd23f'],
			[0.82, '#ff5a4d']
		]) {
			const v = R(b.h * y);
			let d = '',
				e = '';
			for (let x = 0; x < 1000; x += 52) {
				d += round(x, v - 9, 24, 18, 7);
				e += round(x + 26, v - 9, 24, 18, 7);
			}
			b.color('#07405f', 0.25)
				.fill(rect(0, v + 14, 1000, 8))
				.color(hex)
				.fill(d)
				.color('#ffffff')
				.fill(e);
		}
	},
	slope(b) {
		b.sky([0, '#3f8fd8'], [0.6, '#bfe0f7'], [1, '#eef8ff']);
		const p = [
			[-40, b.h * 0.62],
			[150, b.h * 0.36],
			[260, b.h * 0.46],
			[440, b.h * 0.14],
			[600, b.h * 0.42],
			[720, b.h * 0.3],
			[900, b.h * 0.52],
			[1040, b.h * 0.44]
		];
		const pp = (q) =>
			'M' + q.map(([x, y]) => `${R(x)} ${R(y)}`).join('L') + `L1040 ${b.h}L-40 ${b.h}Z`;
		b.color('#7fa3c8')
			.fill(pp(p))
			.color('#ffffff')
			.fill(
				`M440 ${R(b.h * 0.14)}L372 ${R(b.h * 0.265)}L408 ${R(b.h * 0.25)}L436 ${R(b.h * 0.3)}L470 ${R(b.h * 0.24)}L518 ${R(b.h * 0.28)}ZM150 ${R(b.h * 0.36)}L104 ${R(b.h * 0.425)}L146 ${R(b.h * 0.42)}L186 ${R(b.h * 0.395)}ZM720 ${R(b.h * 0.3)}L668 ${R(b.h * 0.352)}L712 ${R(b.h * 0.366)}L770 ${R(b.h * 0.362)}Z`
			);
		b.linear(0, b.h * 0.5, 0, b.h, [0, '#ffffff'], [1, '#cfe3f5']).fill(
			ridge(b, b.h * 0.62, 34, 200, 0.45, true).path
		);
		b.color('#9fbfdd', 0.8)
			.stroke(
				4,
				curve([
					[820, b.h * 0.56],
					[560, b.h * 0.66],
					[700, b.h * 0.77],
					[420, b.h * 0.86],
					[560, b.h * 1.02]
				])
			)
			.stroke(
				4,
				curve([
					[834, b.h * 0.56],
					[576, b.h * 0.66],
					[716, b.h * 0.77],
					[438, b.h * 0.86],
					[580, b.h * 1.02]
				])
			);
		for (const [x, y, c] of [
			[640, 0.63, '#e23b3b'],
			[500, 0.72, '#2f6fe0'],
			[760, 0.74, '#e23b3b'],
			[360, 0.84, '#2f6fe0']
		])
			b.color(c)
				.fill(
					poly([
						[x, b.h * y - 44],
						[x + 40, b.h * y - 34],
						[x, b.h * y - 22]
					])
				)
				.stroke(4, `M${x} ${R(b.h * y)}L${x} ${R(b.h * y - 44)}`);
		for (const [x, y, c] of [
			[80, 0.78, 1],
			[150, 0.86, 1.3],
			[930, 0.86, 1.2]
		])
			b.symbol('t' + x, (s) =>
				s
					.color('#1f4f4a')
					.fill('M0 -110L30 -50L18 -54L42 -8L6 -14L6 0L-6 0L-6 -14L-42 -8L-18 -54L-30 -50Z')
					.color('#ffffff', 0.9)
					.fill('M0 -110L15 -80L2 -88L-14 -80Z')
			).use('t' + x, [[x, b.h * y, c]]);
	},
	climb(b) {
		b.sky([0, '#6f7a88'], [1, '#4c5663']);
		for (const [a, c, hex] of [
			[0, 0.3, '#7d8897'],
			[0.35, 0.5, '#66717f'],
			[0.7, 0.45, '#8590a0']
		])
			b.color(hex, 0.8).fill(
				poly([
					[a * 1000, 0],
					[(a + c) * 1000, 0],
					[(a + c * 0.7) * 1000, b.h],
					[(a - 0.12) * 1000, b.h]
				])
			);
		const forms = [
			'M-40 -6C-34 -34 20 -40 40 -14C50 10 20 30 -10 28C-36 26 -46 12 -40 -6Z',
			'M-26 -20C0 -36 34 -20 30 8C24 34 -20 34 -30 10Z',
			'M-54 -8C-20 -24 26 -22 54 -6C44 16 -40 20 -54 -8Z'
		];
		['#ff5d5d', '#ffc23f', '#3fc9a8', '#5d9bff', '#c77dff', '#ff8f4d'].forEach((hex, i) => {
			b.symbol('hd' + i, (s) =>
				s
					.radial(-10, -14, 60, [0, mix(hex, '#ffffff', 0.35)], [1, mix(hex, '#30202a', 0.25)])
					.fill(forms[i % 3])
					.color('#2b2f36', 0.7)
					.dots([[0, 0, 6]])
			);
			b.use(
				'hd' + i,
				Array.from({ length: 6 }, (_, j) => [
					((i * 6 + j * 7) % 13) * 80 + b.between(-20, 40),
					(((i * 5 + j * 4) % 11) / 10) * b.h + b.between(-15, 15),
					b.between(0.55, 1.1),
					b.between(0, 360)
				])
			);
		});
		let holes = [];
		for (let y = 30; y < b.h; y += 80) for (let x = 40; x < 1000; x += 80) holes.push([x, y, 3]);
		b.color('#2b2f36', 0.45).dots(holes);
	},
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
		// Our own: a jellyfish in a dome, a manta, a comet and a ring to fly through.
		const art = {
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
		for (const [k, hex] of [
			['dome', '#6de8ff'],
			['manta', '#ff9f6b'],
			['kite', '#ffe14d']
		])
			b.symbol(k, (q) =>
				q
					.color(hex)
					.fill(
						art[k]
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
	},
	mesh_peach(b) {
		mesh(b, '#ffd9c2', ['#ff9a8b', '#ffc3a0', '#f7a8c4', '#fff0d6', '#ff8fa3']);
	},
	mesh_sea(b) {
		mesh(b, '#0f6b8f', ['#1fb5b0', '#0b3f78', '#36d1c4', '#1557a6', '#0a2a5e']);
	},
	mesh_dusk(b) {
		mesh(b, '#4a2a78', ['#ff6f91', '#7b4fd0', '#2b1a5c', '#c24f9a', '#ff9a6b']);
	},
	mesh_lime(b) {
		mesh(b, '#d9f29a', ['#a8e063', '#f7f7a1', '#7bd389', '#e9ffd0', '#56c596']);
	},
	mesh_candy(b) {
		mesh(b, '#e6d3ff', ['#b8c6ff', '#ffc2e2', '#c9f2ff', '#ffe0c2', '#d9b8ff']);
	},
	mesh_lava(b) {
		mesh(b, '#3a0a12', ['#d7263d', '#ff7b00', '#1b0508', '#a4133c', '#ffb703']);
	},
	topo(b) {
		b.sky([0, '#1f3a3d'], [1, '#132628']);
		for (const [x, y, k] of [
			[260, 0.4, 8],
			[760, 0.62, 9]
		])
			for (let i = 1; i <= k; i++) {
				const r = i * 42,
					o = Array.from({ length: 9 }, (_, j) => {
						const a = (j / 9) * 6.283,
							q = r * (1 + 0.16 * Math.sin(a * 2 + x) + 0.12 * Math.sin(a * 3 + i * 0.25));
						return [x + q * Math.cos(a) * 1.2, b.h * y + q * Math.sin(a) * 0.85];
					});
				b.color('#8fd3c0', i % 4 ? 0.35 : 0.75).stroke(i % 4 ? 2 : 3.2, curve(o, true));
			}
	},
	facets(b) {
		b.color('#2a4f8f').all();
		const s = 125,
			rows = Math.ceil(b.h / s) + 1,
			at = [];
		for (let j = 0; j <= rows; j++)
			at.push(
				Array.from({ length: 10 }, (_, i) => [
					i * s - 60 + (i && i < 9 ? b.between(-38, 38) : 0),
					j * s - 30 + b.between(-30, 30)
				])
			);
		const tone = (x, y) =>
			mix(
				mix('#5fd0e6', '#3a57c4', Math.min(1, x / 1000)),
				'#7a3fb0',
				Math.min(1, Math.max(0, y / b.h)) * 0.75
			);
		for (let j = 0; j < rows; j++)
			for (let i = 0; i < 9; i++)
				for (const t of [
					[at[j][i], at[j][i + 1], at[j + 1][i]],
					[at[j][i + 1], at[j + 1][i + 1], at[j + 1][i]]
				]) {
					const [x, y] = [0, 1].map((k) => t.reduce((a, p) => a + p[k], 0) / 3);
					const hex = mix(tone(x, y), b.rnd() > 0.5 ? '#ffffff' : '#101a40', b.between(0, 0.2));
					b.color(hex).fill(poly(t)).stroke(1, poly(t));
				}
	},
	terrazzo(b) {
		b.color('#f4efe8').all();
		for (const hex of ['#e07a5f', '#3d5a80', '#81b29a', '#f2cc8f', '#6d597a', '#c9bfb2'])
			b.color(hex, 0.92).fill(
				Array.from({ length: 15 }, () => {
					const x = b.between(0, 1000),
						y = b.between(0, b.h),
						r = b.between(10, 34),
						k = R(b.between(4, 6));
					return poly(
						Array.from({ length: k }, (_, i) => {
							const a = (i / k) * 6.283 + b.between(-0.3, 0.3),
								q = r * b.between(0.6, 1.1);
							return [x + q * Math.cos(a), y + q * Math.sin(a)];
						})
					);
				}).join('')
			);
	},
	waves_paper(b) {
		b.sky([0, '#fff3e0'], [1, '#ffe0c2']);
		[
			['#ffd1a6', 0.2],
			['#ffb08a', 0.34],
			['#f58a7a', 0.48],
			['#d9657f', 0.62],
			['#9a4b86', 0.76],
			['#54367a', 0.9]
		].forEach(([hex, y], i) => {
			b.linear(0, b.h * y - 60, 0, b.h * y + 10, [0, '#4a1d3a', 0], [1, '#4a1d3a', 0.22]).fill(
				wave(b, b.h * y - 12, 38, 620 + i * 90, i * 1.9)
			);
			b.color(hex).fill(wave(b, b.h * y, 38, 620 + i * 90, i * 1.9));
		});
	},
	magic(b) {
		b.sky([0, '#15324d'], [1, '#0a1826']);
		b.glow(500, b.h * 0.5, 430, '#3f9bff', 0.38).glow(620, b.h * 0.6, 300, '#ff3c50', 0.22);
		night(b, 90);
		const pts = [
			[120, 0.3],
			[250, 0.16],
			[380, 0.34],
			[500, 0.5],
			[640, 0.38],
			[780, 0.2],
			[900, 0.36],
			[700, 0.72],
			[500, 0.5],
			[310, 0.76],
			[150, 0.66]
		].map(([x, y]) => [x, b.h * y]);
		b.color('#9fd0ff', 0.4).stroke(2, line(pts));
		const q = Math.min(76, b.h * 0.16);
		b.glow(500, b.h * 0.5, q * 2.4, '#6cb6ff', 0.6)
			.linear(0, b.h * 0.5 - q, 0, b.h * 0.5 + q, [0, '#d6ecff'], [1, '#5aa6f5'])
			.fill(star(500, b.h * 0.5, q));
		for (const [x, y] of pts)
			if (x !== 500)
				b.glow(x, y, 26, '#9fd0ff', 0.6)
					.color('#ffffff')
					.fill(star(x, y, 12));
	},
	keycaps(b) {
		b.sky([0, '#dbe9f8'], [1, '#b9d3ee']);
		const letters = 24,
			put = [];
		b.symbol('cap', (s) =>
			s
				.color('#5c7fa6', 0.35)
				.fill(round(-46, -38, 96, 98, 18))
				.linear(0, -48, 0, 48, [0, '#ffffff'], [1, '#d6e4f3'])
				.fill(round(-48, -48, 96, 96, 18))
				.linear(0, -42, 0, 30, [0, '#eef6ff'], [1, '#ffffff'])
				.fill(round(-36, -42, 72, 72, 14))
		);
		b.symbol('hot', (s) =>
			s
				.color('#5c7fa6', 0.35)
				.fill(round(-46, -38, 96, 98, 18))
				.linear(0, -48, 0, 48, [0, '#4d9ae6'], [1, '#0f5fae'])
				.fill(round(-48, -48, 96, 96, 18))
				.linear(0, -42, 0, 30, [0, '#6cb6ff'], [1, '#3f8bdc'])
				.fill(round(-36, -42, 72, 72, 14))
				.color('#ffffff')
				.fill(star(0, -6, 24))
		);
		const hot = [];
		for (let y = 0, j = 0; y < b.h + 60; y += 118, j++)
			for (let x = (j % 2) * 58 - 10, i = 0; x < 1060; x += 116, i++)
				((i * 3 + j * 5) % 11 === 4 ? hot : put).push([x, y, 1, 0]);
		b.use('cap', put).use('hot', hot);
	},
	ribbon(b) {
		b.sky([0, '#0c1927'], [1, '#15324d']);
		for (const [y, a, c, w] of [
			[0.3, '#6cb6ff', '#2f6fd0', 120],
			[0.52, '#ff7a59', '#c23a4f', 90],
			[0.72, '#8fd6c8', '#2a8a86', 70]
		]) {
			const t = Array.from({ length: 6 }, (_, i) => [
				-60 + i * 224,
				b.h * y + Math.sin(i * 1.7 + y * 10) * b.h * 0.14
			]);
			b.linear(0, 0, 1000, 0, [0, a, 0.95], [0.5, c, 0.85], [1, a, 0.95]).fill(
				curve(t) +
					'L' +
					curve(
						t.map(([x, v], i) => [x + 30, v + w * (0.55 + 0.45 * Math.sin(i * 1.3))]).reverse()
					).slice(1) +
					'Z'
			);
		}
		night(b, 30);
	}
};
function mesh(b, base, list) {
	b.color(base).all();
	const at = [
		[120, 0.15],
		[880, 0.1],
		[520, 0.5],
		[90, 0.95],
		[920, 0.9]
	];
	list.forEach((hex, i) =>
		b.radial(at[i][0], b.h * at[i][1], 620, [0, hex, 1], [0.4, hex, 0.6], [1, hex, 0]).all()
	);
}
module.exports = { scenes };
