// tools/codegen/touch-keyboard/themes/feasts.cjs

/**
 * ==============================================================================
 * MODULE: Scenes Of Winter And Of Lights
 * DESCRIPTION:
 * The feasts of many cultures where everybody lights something, and the snow around them.
 * ==============================================================================
 */

'use strict';

const { mix, circle, ellipse, petal, rect, round, star, crescent } = require('./paths.cjs');
const { ridge, night, sparkle } = require('./sky.cjs');
const { pine } = require('./nature.cjs');
const R = Math.round;

const flake = (s) => {
	let d = '';
	for (let i = 0; i < 6; i++) {
		const a = (i * Math.PI) / 3,
			p = (r, t) => `${R(r * Math.sin(a + t))} ${R(-r * Math.cos(a + t))}`;
		d += `M0 0L${p(100, 0)}M${p(48, 0)}L${p(70, 0.32)}M${p(48, 0)}L${p(70, -0.32)}M${p(70, 0)}L${p(90, 0.22)}M${p(70, 0)}L${p(90, -0.22)}`;
	}
	s.color('#ffffff', 0.9).stroke(6, d);
};
const snow = (b, count, hex = '#ffffff') => {
	for (const [r, a, k] of [
		[2, 0.6, 0.5],
		[3.6, 0.8, 0.3],
		[6, 0.55, 0.2]
	])
		b.color(hex, a).dots(
			Array.from({ length: R(count * k) }, () => [
				b.between(0, 1000),
				b.between(0, b.h),
				r * b.between(0.7, 1.3)
			])
		);
};
const scenes = {
	christmas(b) {
		b.sky([0, '#0e3b2e'], [1, '#07241c']);
		b.glow(500, b.h * 0.5, 460, '#1f7a58', 0.45);
		b.symbol('twig', (s) => {
			for (const k of [1, -1])
				for (let i = 0; i < 15; i++)
					s.color(i % 2 ? '#2f8a5c' : '#1d6a45').stroke(
						5,
						`M0 ${-i * 13}L${k * R(50 - i * 1.8)} ${-i * 13 - 32}`
					);
			s.color('#5a3b22').stroke(5, 'M0 10L0 -200');
		});
		for (let row = 0; row < 2; row++)
			b.use(
				'twig',
				Array.from({ length: 14 }, (_, i) => [
					i * 80 - 20 + b.between(-14, 14),
					row ? 34 : -16,
					b.between(0.75, 1),
					(i % 2 ? 70 : -70) + b.between(-25, 25)
				])
			);
		const ball = (x, y, r, a, c) =>
			b
				.color('#e8d9a8', 0.8)
				.stroke(2, `M${x} 0L${x} ${R(y - r)}`)
				.radial(x - r * 0.35, y - r * 0.4, r * 1.5, [0, a], [1, c])
				.fill(circle(x, y, r))
				.color('#e6c25c')
				.fill(round(x - r * 0.22, y - r * 1.2, r * 0.44, r * 0.3, 3))
				.color('#ffffff', 0.55)
				.fill(ellipse(x - r * 0.35, y - r * 0.4, r * 0.2, r * 0.3));
		ball(120, b.h * 0.36, 48, '#ff6b5e', '#96141f');
		ball(300, b.h * 0.24, 34, '#ffe9a3', '#b9832b');
		ball(700, b.h * 0.26, 38, '#f3f5f8', '#8f9db0');
		ball(880, b.h * 0.42, 52, '#ff6b5e', '#96141f');
		ball(520, b.h * 0.18, 26, '#8fe0c0', '#1b7352');
		for (let i = 0; i < 26; i++) {
			const x = i * 40,
				y = b.h * 0.1 + Math.sin(i * 0.9) * 24;
			b.glow(x, y, 22, b.pick(['#ffd97a', '#ff8f7a', '#8fd8ff', '#b6f09a']), 0.9)
				.color('#fffbe8')
				.dots([[x, y, 4]]);
		}
		snow(b, 90);
	},
	snow(b) {
		b.sky([0, '#24406e'], [0.6, '#5f86b8'], [1, '#a9c6e2']);
		b.glow(720, b.h * 0.24, 240, '#ffffff', 0.55);
		b.symbol('pine', (s) => {
			pine(s);
			s.color('#ffffff', 0.85)
				.fill('M0 -200L14 -160L6 -166L0 -158L-8 -166L-14 -160Z')
				.stroke(7, 'M-22 -128L-6 -134M24 -96L6 -104M-42 -64L-12 -74M48 -32L12 -42M-54 -14L-16 -22');
		});
		[
			['#86a7cc', 0.6, 0.55, '#44648f'],
			['#b4cde6', 0.74, 0.8, '#2c4a75'],
			['#e6f0f9', 0.9, 1.1, '#1b3557']
		].forEach(([hex, at, s, tree], i) => {
			b.color(tree).use(
				'pine',
				Array.from({ length: 11 - i * 3 }, () => [
					b.between(0, 1000),
					b.h * at + 26,
					s * b.between(0.7, 1.1)
				])
			);
			b.color(hex).fill(ridge(b, b.h * at + 14, 20, 140, 0.5, true).path);
		});
		snow(b, 170);
	},
	frost(b) {
		b.sky([0, '#dcecf8'], [1, '#a9cbe6']);
		b.glow(500, b.h * 0.5, 460, '#ffffff', 0.7);
		b.symbol('fl', flake);
		b.use(
			'fl',
			[
				[110, 0.2, 1],
				[880, 0.76, 1.25],
				[860, 0.16, 0.7],
				[300, 0.86, 0.8],
				[520, 0.3, 0.45],
				[40, 0.66, 0.5],
				[660, 0.92, 0.45],
				[380, 0.12, 0.35],
				[690, 0.5, 0.35],
				[220, 0.5, 0.35],
				[960, 0.42, 0.42]
			].map(([x, y, s]) => [x, b.h * y, s, b.between(0, 60)])
		);
		snow(b, 60);
	},
	fireworks(b) {
		b.sky([0, '#0a0d2a'], [0.7, '#1f1b4d'], [1, '#43285f']);
		night(b, 70, 0.8);
		const burst = (x, y, r, hex, k) => {
			b.glow(x, y, r, hex, 0.45);
			let d = '';
			const ends = [];
			for (let ring = 1; ring > 0.3; ring -= 0.3)
				for (let i = 0; i < k; i++) {
					const a = (i / k) * 6.283 + ring,
						q = r * ring * b.between(0.9, 1.05);
					const [ex, ey] = [x + q * Math.cos(a), y + q * Math.sin(a) + ring * r * 0.09];
					d += `M${R(x + q * 0.42 * Math.cos(a))} ${R(y + q * 0.42 * Math.sin(a))}Q${R(x + q * 0.75 * Math.cos(a))} ${R(y + q * 0.73 * Math.sin(a))} ${R(ex)} ${R(ey)}`;
					ends.push([ex, ey, 3.2]);
				}
			b.color(hex, 0.8)
				.stroke(2.4, d)
				.color(mix(hex, '#ffffff', 0.6), 0.95)
				.dots(ends);
		};
		burst(230, b.h * 0.32, 160, '#ffcf6b', 22);
		burst(760, b.h * 0.26, 190, '#ff7fa0', 26);
		burst(520, b.h * 0.5, 110, '#7fd8ff', 18);
		burst(920, b.h * 0.6, 95, '#b7f58f', 16);
		burst(60, b.h * 0.66, 90, '#c79bff', 16);
		let d = `M-5 ${b.h + 5}`;
		for (let x = -5; x < 1000; ) {
			const w = b.between(26, 66),
				y = R(b.h - b.between(34, 110));
			d += `L${R(x)} ${y}L${R(x + w)} ${y}`;
			x += w;
		}
		b.color('#0b0a22').fill(`${d}L1005 ${b.h + 5}Z`);
		b.color('#ffd98a', 0.8);
		let win = '';
		for (let i = 0; i < 60; i++)
			win += rect(R(b.between(0, 990)), R(b.between(b.h - 32, b.h - 6)), 5, 6);
		b.fill(win);
	},
	lanterns(b) {
		b.sky([0, '#7a0f17'], [1, '#b3201f']);
		b.glow(500, b.h * 0.55, 480, '#ff7a3d', 0.45);
		b.symbol('cloud', (s) =>
			s
				.color('#f2c25a', 0.5)
				.stroke(
					6,
					'M-80 20L80 20M-80 20C-110 20 -110 -16 -78 -16C-80 -50 -30 -56 -20 -30C0 -60 50 -50 44 -14C80 -20 92 16 80 20M-40 2C-40 -18 -14 -18 -14 0'
				)
		);
		b.use('cloud', [
			[130, b.h * 0.84, 1.1],
			[840, b.h * 0.9, 1.25],
			[500, b.h * 0.96, 0.9],
			[330, b.h * 0.3, 0.6],
			[690, b.h * 0.6, 0.6]
		]);
		b.symbol('lan', (s) => {
			s.color('#f2c25a').stroke(4, 'M0 -300L0 -60');
			s.radial(0, 0, 150, [0, '#ffcf7a', 0.55], [1, '#ff8a3d', 0])
				.fill(circle(0, 0, 150))
				.radial(0, 4, 90, [0, '#ffd27a'], [0.55, '#f0452c'], [1, '#b0161c'])
				.fill(ellipse(0, 0, 78, 56));
			s.color('#8f1116', 0.55).stroke(
				3,
				'M-28 -52C-48 -20 -48 20 -28 52M28 -52C48 -20 48 20 28 52M0 -56L0 56'
			);
			s.color('#f2c25a')
				.fill(round(-30, -66, 60, 14, 5))
				.fill(round(-30, 52, 60, 14, 5))
				.stroke(3, 'M0 66L0 92M-9 92L-11 130M0 92L0 136M9 92L11 130');
		});
		b.use('lan', [
			[140, b.h * 0.34, 1.05],
			[850, b.h * 0.4, 1.15],
			[350, b.h * 0.16, 0.62],
			[660, b.h * 0.18, 0.7]
		]);
	},
	eid(b) {
		b.sky([0, '#0d2446'], [0.6, '#1d4e6e'], [1, '#e0a35f']);
		night(b, 100, 0.7);
		b.glow(730, b.h * 0.28, 210, '#ffe9b5', 0.5)
			.color('#ffe6a8')
			.fill(crescent(730, b.h * 0.28, Math.min(80, b.h * 0.18)));
		sparkle(b, 800, b.h * 0.28, 20, '#fff2cc');
		const y = b.h,
			dome = (x, r, h) =>
				`M${x - r} ${y + 5}L${x - r} ${R(y - h)}C${R(x - r * 1.18)} ${R(y - h - r * 0.8)} ${R(x - r * 0.3)} ${R(y - h - r)} ${x} ${R(y - h - r * 1.55)}C${R(x + r * 0.3)} ${R(y - h - r)} ${R(x + r * 1.18)} ${R(y - h - r * 0.8)} ${x + r} ${R(y - h)}L${x + r} ${y + 5}Z`;
		const tower = (x, h) =>
			`M${x - 11} ${y + 5}L${x - 11} ${R(y - h)}L${x - 18} ${R(y - h)}L${x - 18} ${R(y - h - 12)}L${x - 9} ${R(y - h - 12)}L${x - 9} ${R(y - h - 46)}L${x} ${R(y - h - 80)}L${x + 9} ${R(y - h - 46)}L${x + 9} ${R(y - h - 12)}L${x + 18} ${R(y - h - 12)}L${x + 18} ${R(y - h)}L${x + 11} ${R(y - h)}L${x + 11} ${y + 5}Z`;
		const k = b.h / 700;
		b.color('#2a4b66', 0.8)
			.fill(dome(250, R(60 * k), 60 * k))
			.fill(dome(760, R(66 * k), 50 * k))
			.fill(tower(640, 150 * k));
		b.color('#0a1c33')
			.fill(dome(480, R(104 * k), 80 * k))
			.fill(dome(350, R(54 * k), 60 * k))
			.fill(dome(610, R(54 * k), 60 * k))
			.fill(tower(270, 210 * k))
			.fill(tower(690, 210 * k))
			.fill(rect(-5, y - 40 * k, 1010, 50));
		b.symbol('fan', (s) =>
			s
				.color('#f0c66a')
				.stroke(3, 'M0 -260L0 -64')
				.radial(0, 0, 110, [0, '#ffd98a', 0.6], [1, '#ffb14a', 0])
				.fill(circle(0, 0, 110))
				.color('#f0c66a')
				.fill('M-14 -64L14 -64L30 -40L-30 -40ZM-26 44L26 44L16 60L-16 60Z')
				.radial(0, 0, 60, [0, '#fff3c9'], [1, '#e8953a'])
				.fill('M-30 -40L30 -40L38 0L26 44L-26 44L-38 0Z')
				.color('#8a4a16', 0.8)
				.stroke(3, 'M-10 -40L-13 0L-9 44M10 -40L13 0L9 44M-38 0L38 0')
		);
		b.use('fan', [
			[90, b.h * 0.34, 1],
			[200, b.h * 0.18, 0.62],
			[920, b.h * 0.42, 0.85]
		]);
	},
	diwali(b) {
		b.sky([0, '#2a0f3d'], [0.6, '#5b1f55'], [1, '#8a2f4d']);
		night(b, 60, 0.6);
		for (let i = 0; i < 18; i++)
			b.glow(
				b.between(0, 1000),
				b.between(0, b.h * 0.6),
				b.between(16, 50),
				b.pick(['#ffb347', '#ff7f50', '#ffd97a']),
				0.35
			);
		const c = [500, b.h * 1.02];
		for (const [r, k, hex, w] of [
			[250, 24, '#f2587a', 26],
			[200, 20, '#ffb03b', 24],
			[150, 16, '#38b6a8', 22],
			[100, 12, '#f7d154', 20]
		]) {
			const q = r * Math.min(1, b.h / 620);
			b.symbol('r' + r, (s) => s.color(hex, 0.85).fill(petal(w, 56, 0.2))).use(
				'r' + r,
				Array.from({ length: k }, (_, i) => {
					const a = (i * 360) / k;
					return [
						c[0] + q * Math.sin((a * Math.PI) / 180),
						c[1] - q * Math.cos((a * Math.PI) / 180),
						1,
						a
					];
				})
			);
		}
		b.symbol('diya', (s) =>
			s
				.radial(0, -50, 130, [0, '#ffd97a', 0.75], [0.4, '#ff9f45', 0.3], [1, '#ff9f45', 0])
				.fill(circle(0, -50, 130))
				.linear(0, -92, 0, -20, [0, '#ffb23a'], [1, '#fff6cf'])
				.fill('M0 -96C22 -62 20 -28 0 -22C-20 -28 -22 -62 0 -96Z')
				.linear(0, -20, 0, 40, [0, '#e0763a'], [1, '#8a3417'])
				.fill('M-76 -20C-50 -10 50 -10 76 -20C66 26 34 42 0 42C-34 42 -66 26 -76 -20Z')
				.color('#ffd97a')
				.dots([
					[-40, 6, 4],
					[-20, 14, 4],
					[0, 17, 4],
					[20, 14, 4],
					[40, 6, 4]
				])
				.color('#f7c25a')
				.stroke(4, 'M-72 -19C-50 -9 50 -9 72 -19')
		);
		b.use('diya', [
			[110, b.h * 0.88, 1],
			[890, b.h * 0.88, 1],
			[250, b.h * 0.95, 0.72],
			[750, b.h * 0.95, 0.72],
			[40, b.h * 0.7, 0.5],
			[960, b.h * 0.7, 0.5]
		]);
	},
	hanukkah(b) {
		b.sky([0, '#0e2350'], [1, '#24508f']);
		b.glow(500, b.h * 0.36, 460, '#ffdf9a', 0.4);
		night(b, 70);
		const k = Math.min(1, b.h / 640),
			y0 = b.h * 0.97,
			top = b.h * 0.42;
		b.color('#e3bd62');
		for (const d of [80, 150, 220, 290])
			b.stroke(
				10,
				`M${500 - d} ${R(top + 20)}C${500 - d} ${R(top + d * 1.15 * k)} ${500 + d} ${R(top + d * 1.15 * k)} ${500 + d} ${R(top + 20)}`
			);
		b.stroke(12, `M500 ${R(top)}L500 ${R(y0)}M410 ${R(y0)}L590 ${R(y0)}`);
		b.symbol('can', (s) =>
			s
				.linear(-8, 0, 8, 0, [0, '#ffffff'], [1, '#b9cdee'])
				.fill(round(-8, -58, 16, 60, 4))
				.radial(0, -78, 70, [0, '#ffe7a8', 0.8], [1, '#ffb54a', 0])
				.fill(circle(0, -78, 70))
				.linear(0, -100, 0, -60, [0, '#ffb23a'], [1, '#fffbe0'])
				.fill('M0 -104C13 -82 12 -64 0 -60C-12 -64 -13 -82 0 -104Z')
		);
		b.use(
			'can',
			[-290, -220, -150, -80, 0, 80, 150, 220, 290].map((d) => [500 + d, top + (d ? 18 : -8), k])
		);
		const six = (x, y, r) => star(x, y, r, 3, 0.5) + star(x, y, r, 3, 0.5, 90);
		b.color('#cfe0ff', 0.35)
			.stroke(5, six(110, b.h * 0.24, 56))
			.stroke(5, six(900, b.h * 0.7, 70))
			.stroke(4, six(90, b.h * 0.8, 40))
			.stroke(4, six(890, b.h * 0.2, 36));
	}
};

module.exports = { scenes };
