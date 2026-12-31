// tools/codegen/touch-keyboard/themes/sports.cjs

/**
 * ==============================================================================
 * MODULE: Scenes Of Sports
 * DESCRIPTION:
 * The ground each sport is played on, seen from above or from its edge, without any club.
 * ==============================================================================
 */

'use strict';

const { mix, curve, circle, ellipse, poly, rect, round } = require('./paths.cjs');
const { ridge } = require('./sky.cjs');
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
	}
};

module.exports = { scenes };
