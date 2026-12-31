// tools/codegen/touch-keyboard/themes/plants.cjs

/**
 * ==============================================================================
 * MODULE: Scenes Of Plants And Feathers
 * DESCRIPTION:
 * Flowers, leaves, stems and feathers, each drawn once then placed.
 * ==============================================================================
 */

'use strict';

const { mix, curve, ellipse, poly, petal } = require('./paths.cjs');
const { ridge, clouds } = require('./sky.cjs');

const flower = (petals, w, h, light, dark, heart) => (b) => {
	b.linear(0, 0, 0, -h, [0, dark], [1, light]);
	b.symbol('p' + petals + h, (p) => p.linear(0, 0, 0, -h, [0, dark], [1, light]).fill(petal(w, h)));
	b.use(
		'p' + petals + h,
		Array.from({ length: petals }, (_, i) => [0, 0, 1, (i * 360) / petals])
	)
		.color(heart)
		.dots([[0, 0, w * 0.5]]);
};
const scenes = {
	sakura(b) {
		b.sky([0, '#fdf3f5'], [1, '#f9d5df']);
		b.glow(200, b.h * 0.7, 400, '#ffffff', 0.9);
		b.symbol('bloom', flower(5, 17, 36, '#ffe9ef', '#f2a3b8', '#c2436c'));
		b.symbol('soft', (s) =>
			s.radial(0, -14, 30, [0, '#ffffff', 0.95], [1, '#f6b7c8', 0.9]).fill(petal(15, 32))
		);
		const branch = [
			[1030, -20],
			[900, b.h * 0.1],
			[760, b.h * 0.13],
			[610, b.h * 0.24],
			[470, b.h * 0.25]
		];
		b.color('#6b4a4c')
			.stroke(13, curve(branch))
			.stroke(
				8,
				curve([
					[760, b.h * 0.13],
					[690, b.h * 0.05],
					[600, b.h * 0.05]
				])
			)
			.stroke(
				7,
				curve([
					[880, b.h * 0.1],
					[850, b.h * 0.25],
					[780, b.h * 0.36]
				])
			)
			.stroke(
				5,
				curve([
					[610, b.h * 0.24],
					[560, b.h * 0.36],
					[520, b.h * 0.4]
				])
			);
		const spots = [
			...branch.slice(1),
			[690, b.h * 0.05],
			[600, b.h * 0.05],
			[850, b.h * 0.25],
			[780, b.h * 0.36],
			[560, b.h * 0.36],
			[520, b.h * 0.4],
			[940, b.h * 0.02],
			[820, b.h * 0.12]
		];
		b.use(
			'bloom',
			spots.flatMap(([x, y]) =>
				Array.from({ length: 4 }, () => [
					x + b.between(-44, 44),
					y + b.between(-30, 34),
					b.between(0.6, 1.15),
					b.between(0, 72)
				])
			)
		);
		b.use(
			'soft',
			Array.from({ length: 34 }, () => [
				b.between(0, 1000),
				b.between(b.h * 0.2, b.h),
				b.between(0.6, 1.3),
				b.between(0, 360)
			])
		);
	},
	jungle(b) {
		b.sky([0, '#0c3b30'], [1, '#062019']);
		b.glow(500, b.h * 0.4, 420, '#2f8a62', 0.6);
		b.symbol('palm', (s) => {
			s.color('#1f7a55').stroke(5, 'M0 0Q18 -140 0 -270');
			for (let i = 0; i < 11; i++) {
				const y = -28 - i * 22,
					l = 118 * Math.sin(((i + 1.6) / 13.5) * Math.PI);
				for (const k of [1, -1])
					s.linear(0, y, k * l, y - 50, [0, '#13563d'], [1, '#48b27c']).fill(
						`M${k * 4} ${y}Q${Math.round(k * l * 0.55)} ${y - 46} ${Math.round(k * l)} ${y - 34}Q${Math.round(k * l * 0.5)} ${y - 12} ${k * 4} ${y + 10}Z`
					);
			}
		});
		b.symbol('leaf', (s) =>
			s
				.linear(-60, 0, 60, -200, [0, '#0f4a36'], [0.5, '#1f7d56'], [1, '#6cc795'])
				.fill(petal(88, 230, 0.2))
				.color('#a8e6c1', 0.5)
				.stroke(3, 'M0 -8L0 -205M0 -60L42 -100M0 -60L-42 -100M0 -105L36 -145M0 -105L-36 -145')
		);
		b.use('palm', [
			[-10, b.h * 0.55, 1.05, 60],
			[1010, b.h * 0.42, 1.1, -72],
			[330, b.h + 40, 0.95, 14],
			[720, b.h + 50, 1, -20],
			[180, -30, 0.9, 160]
		]).use('leaf', [
			[40, b.h + 20, 1, 28],
			[140, b.h + 40, 0.8, -8],
			[960, b.h + 20, 1.05, -30],
			[850, b.h + 40, 0.85, 8],
			[970, -20, 0.95, 208],
			[20, -20, 0.85, 140],
			[560, b.h + 60, 0.7, 5]
		]);
	},
	meadow(b) {
		b.sky([0, '#cfe9fb'], [0.6, '#f3fae9'], [1, '#d6edb9']);
		clouds(b, b.h * 0.24, '#ffffff', 0.9, 4, 130);
		[
			['#b8dc8f', 0.55],
			['#93c96a', 0.68]
		].forEach(([hex, at]) => b.color(hex).fill(ridge(b, b.h * at, 26, 150, 0.5, true).path));
		b.symbol('poppy', (s) =>
			s
				.color('#4d8a3c')
				.stroke(4, 'M0 0Q8 50 0 130')
				.linear(0, -34, 0, 22, [0, '#ff7b5c'], [1, '#d8332f'])
				.fill('M0 16C-50 14 -46 -36 -14 -34C-4 -46 10 -44 16 -32C48 -36 48 14 0 16Z')
				.color('#3b1a22')
				.dots([[0, -4, 7]])
		);
		b.symbol('daisy', (s) => {
			s.color('#4d8a3c')
				.stroke(4, 'M0 0Q-8 50 0 130')
				.symbol('dp', (p) => p.color('#ffffff').fill(petal(8, 30)))
				.use(
					'dp',
					Array.from({ length: 11 }, (_, i) => [0, 0, 1, i * 32.7])
				)
				.color('#ffc73b')
				.dots([[0, 0, 11]]);
		});
		b.symbol('blue', (s) => {
			s.color('#4d8a3c')
				.stroke(4, 'M0 0Q6 50 0 130')
				.symbol('bp', (p) =>
					p.linear(0, 0, 0, -28, [0, '#5b57c9'], [1, '#8fa6f5']).fill(petal(11, 28))
				)
				.use(
					'bp',
					Array.from({ length: 6 }, (_, i) => [0, 0, 1, i * 60])
				)
				.color('#fff2c0')
				.dots([[0, 0, 6]]);
		});
		for (let row = 0; row < 3; row++) {
			const y = b.h * (0.74 + row * 0.1),
				s = 0.5 + row * 0.24;
			b.color(['#74b352', '#579a3e', '#3f7d30'][row]).fill(
				ridge(b, y + 40 * s, 14, 130, 0.5, true).path
			);
			for (const k of ['poppy', 'daisy', 'blue'])
				b.use(
					k,
					Array.from({ length: 7 - row }, () => [
						b.between(-10, 1010),
						y + b.between(-26, 26),
						s * b.between(0.8, 1.2),
						b.between(-10, 10)
					])
				);
		}
	},
	lavender(b) {
		b.sky([0, '#f7c6a8'], [0.4, '#f3dbe3'], [1, '#c9b6e6']);
		b.glow(500, b.h * 0.34, 340, '#fff2cf', 0.95)
			.color('#a59acb')
			.fill(ridge(b, b.h * 0.4, 30, 70, 0.5, true).path);
		const y = b.h * 0.45;
		b.linear(0, y, 0, b.h, [0, '#8d78c4'], [1, '#4b3391']).fill(
			`M0 ${Math.round(y)}L1000 ${Math.round(y)}L1000 ${Math.round(b.h)}L0 ${Math.round(b.h)}Z`
		);
		for (let i = -9; i <= 9; i++) {
			const x = 500 + i * 26,
				x2 = 500 + i * 190;
			b.linear(0, y, 0, b.h, [0, '#a48fd8', 0.7], [1, '#8a63d2', 0.9]).fill(
				poly([
					[x - 6, y],
					[x + 6, y],
					[x2 + 62, b.h],
					[x2 - 62, b.h]
				])
			);
			b.color('#c7b0f2', 0.55).dots(
				Array.from({ length: 26 }, () => {
					const t = b.rnd() ** 0.6;
					return [
						x + (x2 - x) * t + b.between(-6 - 50 * t, 6 + 50 * t),
						y + (b.h - y) * t,
						1.5 + t * 6
					];
				})
			);
		}
	},
	peonies(b) {
		b.sky([0, '#2c1420'], [1, '#4a1c30']);
		b.glow(480, b.h * 0.5, 460, '#8c3a5a', 0.55);
		b.symbol('peony', (s) => {
			for (const [k, r, a, c] of [
				[9, 100, 0, ['#a8315a', '#e87a9b']],
				[8, 80, 20, ['#c04a72', '#f4a0b8']],
				[7, 58, 10, ['#d76a8c', '#fbc2d0']],
				[6, 38, 30, ['#e58aa4', '#ffdde4']],
				[5, 20, 0, ['#f0a6b8', '#fff0f0']]
			]) {
				s.symbol('q' + r, (p) =>
					p.linear(0, 0, 0, -r, [0, c[0]], [1, c[1]]).fill(petal(r * 0.55, r, 0.05))
				).use(
					'q' + r,
					Array.from({ length: k }, (_, i) => [0, 0, 1, a + (i * 360) / k])
				);
			}
		});
		b.symbol('green', (s) =>
			s
				.linear(0, 0, 0, -150, [0, '#16382e'], [1, '#3f7f63'])
				.fill(petal(48, 160))
				.color('#7fbf9d', 0.4)
				.stroke(2.5, 'M0 -5L0 -140')
		);
		const at = [
			[70, b.h * 0.12, 1.15],
			[930, b.h * 0.9, 1.3],
			[250, b.h * 0.95, 0.9],
			[890, b.h * 0.14, 0.85],
			[560, b.h * 1.02, 0.75],
			[20, b.h * 0.66, 0.8],
			[620, -10, 0.8]
		];
		b.use(
			'green',
			at.flatMap(([x, y, z]) => [0, 1, 2, 3].map((i) => [x, y, z, b.between(0, 90) + i * 90]))
		).use(
			'peony',
			at.map(([x, y, z]) => [x, y, z, b.between(0, 60)])
		);
	},
	feathers(b) {
		b.sky([0, '#eef1f6'], [1, '#d4dbe8']);
		b.glow(520, b.h * 0.45, 420, '#ffffff', 0.9);
		const feather = (name, light, dark, eye) =>
			b.symbol(name, (s) => {
				for (const k of [1, -1])
					s.linear(0, 0, k * 46, -230, [0, dark], [1, light]).fill(
						`M0 0C${k * 34} -40 ${k * 58} -150 ${k * 26} -262Q${k * 10} -290 0 -300Z`
					);
				s.color('#ffffff', 0.45);
				let d = '';
				for (let i = 0; i < 20; i++) {
					const y = -36 - i * 12.5,
						w = 40 * Math.sin(((i + 3) / 25) * Math.PI);
					d += `M0 ${Math.round(y)}Q${Math.round(w * 0.5)} ${Math.round(y - 12)} ${Math.round(w)} ${Math.round(y - 30)}M0 ${Math.round(y)}Q${Math.round(-w * 0.5)} ${Math.round(y - 12)} ${Math.round(-w)} ${Math.round(y - 30)}`;
				}
				s.stroke(1.3, d);
				if (eye)
					s.radial(0, -215, 30, [0, '#0f2f5c'], [0.5, '#1fa3a8'], [1, '#c9a23c']).fill(
						ellipse(0, -215, 20, 28)
					);
				s.color(mix(dark, '#2b2b36', 0.5)).stroke(3, 'M0 40Q-6 -120 0 -292');
			});
		feather('f1', '#cfdbee', '#7d95bd');
		feather('f2', '#f1dfe2', '#c597a6');
		feather('f3', '#bfe3da', '#4f9a8f', true);
		feather('f4', '#f4ead2', '#c8ab74');
		b.use('f1', [
			[90, b.h * 0.7, 1.1, 34],
			[740, b.h * 0.42, 0.75, 70]
		])
			.use('f2', [
				[960, b.h * 0.86, 1.1, -38],
				[330, b.h * 0.36, 0.7, -64]
			])
			.use('f3', [
				[520, b.h * 1.06, 0.95, 12],
				[870, b.h * 0.3, 0.75, -22]
			])
			.use('f4', [
				[230, b.h * 1.05, 0.85, -20],
				[30, b.h * 0.24, 0.7, 80],
				[650, b.h * 0.78, 0.65, 48]
			]);
	},
	autumn(b) {
		b.sky([0, '#fbe8cf'], [1, '#f1c48f']);
		b.glow(700, b.h * 0.25, 380, '#fff7e2', 0.9);
		const maple =
			'M0 60L-3 20C-22 30 -38 28 -52 24L-44 12L-78 -8L-66 -14L-74 -40L-50 -34L-44 -46L-22 -22L-30 -70L-16 -62L0 -92L16 -62L30 -70L22 -22L44 -46L50 -34L74 -40L66 -14L78 -8L44 12L52 24C38 28 22 30 3 20Z';
		[
			['m1', '#e8662f', '#b22f1c'],
			['m2', '#f6a63a', '#d06a1b'],
			['m3', '#c43d2c', '#7d1d22'],
			['m4', '#e3bf4a', '#a97c1e']
		].forEach(([k, a, c]) =>
			b.symbol(k, (s) =>
				s
					.linear(-40, -80, 40, 40, [0, a], [1, c])
					.fill(maple)
					.color('#fff0d0', 0.4)
					.stroke(2, 'M0 20L0 -70M0 10L-52 -22M0 10L52 -22')
			)
		);
		const spots = Array.from({ length: 30 }, (_, i) => [
			(i % 6) * 190 + b.between(-60, 70),
			Math.floor(i / 6) * (b.h / 4.4) + b.between(-40, 40),
			b.between(0.45, 1.15),
			b.between(0, 360)
		]);
		['m1', 'm2', 'm3', 'm4'].forEach((k, i) =>
			b.use(
				k,
				spots.filter((_, j) => j % 4 === i)
			)
		);
	},
	bamboo(b) {
		b.sky([0, '#eaf5df'], [1, '#b9d7a4']);
		b.glow(480, b.h * 0.35, 420, '#fffff0', 0.95);
		for (const [x, w, hex, a] of [
			[120, 20, '#9cc38a', 0.6],
			[420, 18, '#a3c892', 0.55],
			[650, 22, '#94bd82', 0.6],
			[30, 40, '#5e9a50', 1],
			[250, 32, '#6fa95d', 1],
			[800, 38, '#5a954c', 1],
			[945, 46, '#477f3e', 1]
		]) {
			b.linear(
				x,
				0,
				x + w,
				0,
				[0, mix(hex, '#ffffff', 0.3), a],
				[0.35, mix(hex, '#ffffff', 0.45), a],
				[1, mix(hex, '#17401c', 0.25), a]
			).fill(`M${x} -5L${x + w} -5L${x + w} ${b.h + 5}L${x} ${b.h + 5}Z`);
			for (let y = b.between(20, 110); y < b.h; y += b.between(105, 150))
				b.color(mix(hex, '#17401c', 0.45), a).fill(
					`M${x - 3} ${Math.round(y)}L${x + w + 3} ${Math.round(y)}L${x + w + 3} ${Math.round(y + 6)}L${x - 3} ${Math.round(y + 6)}Z`
				);
		}
		b.symbol('bl', (s) =>
			s.linear(0, 0, 0, -120, [0, '#2f6b30'], [1, '#7ab765']).fill(petal(15, 125, 0.6))
		);
		b.use(
			'bl',
			[
				[70, 0.18],
				[285, 0.42],
				[800, 0.3],
				[945, 0.62],
				[285, 0.86],
				[840, 0.8]
			].flatMap(([x, y]) =>
				[-75, -40, 40, 80, 118].map((a) => [
					x,
					b.h * y,
					b.between(0.6, 1.1),
					a + b.between(-14, 14)
				])
			)
		);
	}
};

module.exports = { scenes };
