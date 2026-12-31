// tools/codegen/touch-keyboard/themes/nature.cjs

/**
 * ==============================================================================
 * MODULE: Scenes Of Nature
 * DESCRIPTION:
 * The sea, the mountain, the sand and the rain.
 * ==============================================================================
 */

'use strict';

const { mix, curve, circle, ellipse, poly } = require('./paths.cjs');
const { ridge } = require('./sky.cjs');

/** A wave across the picture, closed below. */
const wave = (b, y, high, long, phase) =>
	curve(
		Array.from({ length: Math.ceil((b.w / long) * 4) + 3 }, (_, i) => [
			-long / 4 + (i * long) / 4,
			y + Math.sin((i * Math.PI) / 2 + phase) * high
		])
	) + `L${b.w + long} ${b.h + 10}L-40 ${b.h + 10}Z`;
const pine = (b) => {
	let d = '';
	const l = 6;
	for (let i = 0; i < l; i++) {
		const y = -200 + i * 32,
			w = 14 + i * 11;
		d += `M0 ${y}L${w} ${y + 48}L${Math.round(w * 0.3)} ${y + 42}L0 ${y + 48}L${-Math.round(w * 0.3)} ${y + 42}L${-w} ${y + 48}Z`;
	}
	b.fill(d + 'M-5 0L-5 -20L5 -20L5 0Z');
};
const scenes = {
	waves(b) {
		b.sky([0, '#bfe6f0'], [0.35, '#e9f7f4'], [1, '#ffffff']);
		b.glow(780, b.h * 0.18, 260, '#fff6cf', 0.9);
		[
			['#a6dbe3', 0.3],
			['#7cc6d6', 0.41],
			['#4fabc4', 0.53],
			['#2f8caf', 0.66],
			['#1c6c94', 0.8],
			['#12507a', 0.93]
		].forEach(([hex, at], i) => {
			const y = b.h * at;
			b.linear(0, y - 24, 0, y + b.h * 0.24, [0, hex], [1, mix(hex, '#0d3f66', 0.35)]).fill(
				wave(b, y, 16 + i * 3, 330 + i * 50, i * 1.7)
			);
			b.color('#ffffff', 0.35).stroke(
				2.5,
				wave(b, y + 7, 16 + i * 3, 330 + i * 50, i * 1.7).split('L')[0]
			);
		});
	},
	abyss(b) {
		b.sky([0, '#1f9fc4'], [0.4, '#0d5f92'], [1, '#04203f']);
		for (let i = 0; i < 7; i++) {
			const x = b.between(60, 940),
				w = b.between(25, 80);
			b.linear(0, 0, 0, b.h * 0.85, [0, '#bdf3ff', 0.35], [1, '#bdf3ff', 0]).fill(
				poly([
					[x, -5],
					[x + w, -5],
					[x + w * 2.4 + 60, b.h * 0.9],
					[x + 10, b.h * 0.9]
				])
			);
		}
		b.symbol('jelly', (s) => {
			s.radial(0, 0, 120, [0, '#ffd6f2', 0.5], [1, '#ffd6f2', 0]).fill(circle(0, 0, 120));
			for (const [x, l] of [
				[-34, 130],
				[-17, 165],
				[0, 185],
				[17, 160],
				[34, 125]
			])
				s.linear(0, 0, 0, l, [0, '#ffc4ec', 0.75], [1, '#ffc4ec', 0]).stroke(
					4,
					curve([
						[x, 6],
						[x + 10, l * 0.35],
						[x - 8, l * 0.7],
						[x + 6, l]
					])
				);
			s.radial(-12, -30, 80, [0, '#ffeefb', 0.95], [1, '#e58fd0', 0.8]).fill(
				'M-54 8C-54 -78 54 -78 54 8C40 -4 30 -2 22 8C12 -4 -2 -4 -10 8C-20 -4 -34 -4 -54 8Z'
			);
		});
		b.use('jelly', [
			[190, b.h * 0.36, 0.9, 10],
			[820, b.h * 0.52, 1.1, -12],
			[560, b.h * 0.22, 0.45, 6]
		]);
		b.color('#d9f8ff', 0.5).dots(
			Array.from({ length: 46 }, () => [b.between(0, 1000), b.between(0, b.h), b.between(1.5, 6)])
		);
		b.color('#031930');
		for (let i = 0; i < 26; i++) {
			const x = b.between(0, 1000),
				l = b.between(40, 150);
			b.stroke(
				b.between(5, 11),
				curve([
					[x, b.h + 5],
					[x + 14, b.h - l * 0.4],
					[x - 10, b.h - l * 0.75],
					[x + 8, b.h - l]
				])
			);
		}
	},
	mountains(b) {
		b.sky([0, '#f7c9a4'], [0.45, '#f9e3cf'], [1, '#dfe9f0']);
		b.glow(300, b.h * 0.3, 300, '#fff3da', 1)
			.color('#fffaf0', 0.95)
			.fill(circle(300, b.h * 0.3, 46));
		['#b9c6d8', '#93a9c4', '#6c8bad', '#486c93', '#2a4c73', '#163353'].forEach((hex, i) => {
			const y = b.h * (0.42 + i * 0.105);
			b.linear(0, y - 90, 0, y + 130, [0, hex], [1, mix(hex, '#eef2f5', 0.45 - i * 0.07)]).fill(
				ridge(b, y, 78 - i * 9, 34, 0.52).path
			);
		});
	},
	forest(b) {
		b.sky([0, '#dfeee4'], [0.5, '#b5d2c0'], [1, '#7fa893']);
		b.glow(620, b.h * 0.2, 340, '#fffde2', 0.9);
		b.symbol('pine', pine);
		['#a3c4b1', '#76a38c', '#477b65', '#245743', '#0e3528'].forEach((hex, i) => {
			const y = b.h * (0.5 + i * 0.13);
			b.color(hex)
				.fill(ridge(b, y, 24, 90, 0.5, true).path)
				.use(
					'pine',
					Array.from({ length: 17 - i * 2 }, (_, k) => [
						(k + b.between(0.1, 0.9)) * (1000 / (17 - i * 2)),
						y + 26,
						b.between(0.45, 0.85) + i * 0.16
					])
				);
			if (i < 4)
				b.linear(0, y - 30, 0, y + b.h * 0.14, [0, '#eef7f0', 0], [1, '#eef7f0', 0.45]).fill(
					`M0 ${Math.round(y - 30)}L1000 ${Math.round(y - 30)}L1000 ${Math.round(b.h)}L0 ${Math.round(b.h)}Z`
				);
		});
	},
	dunes(b) {
		b.sky([0, '#f3b27a'], [0.5, '#fbdcae'], [1, '#fbe8c9']);
		b.glow(740, b.h * 0.2, 260, '#fffbe6', 1)
			.color('#fffdf0')
			.fill(circle(740, b.h * 0.2, 40));
		[
			['#e9b376', 0.44, 1.2],
			['#d99554', 0.58, 3.1],
			['#c2773a', 0.73, 5.2],
			['#9c5426', 0.9, 0.4]
		].forEach(([hex, at, ph], i) => {
			const y = b.h * at,
				l = 720 - i * 60,
				crest = Array.from({ length: 9 }, (_, k) => [
					-100 + k * 150,
					y + Math.sin(((k * 150) / l) * 6.28 + ph) * (32 + i * 6)
				]);
			b.linear(0, y - 40, 0, y + b.h * 0.26, [0, mix(hex, '#ffe2b0', 0.4)], [1, hex]).fill(
				curve(crest) + `L1140 ${Math.round(b.h + 10)}L-40 ${Math.round(b.h + 10)}Z`
			);
			b.linear(0, y - 30, 0, y + 120, [0, '#5d2a12', 0.32], [1, '#5d2a12', 0]).fill(
				curve(crest) +
					'L' +
					curve(
						crest.map(([x, v], k) => [x, v + 26 + 44 * Math.abs(Math.sin(k * 1.3 + ph))]).reverse()
					).slice(1) +
					'Z'
			);
		});
	},
	rain(b) {
		b.sky([0, '#22303f'], [0.6, '#3e5468'], [1, '#5d7688']);
		for (let i = 0; i < 26; i++)
			b.color(b.pick(['#f5c16c', '#e07f6a', '#8fd0e0', '#f3e3b0']), b.between(0.12, 0.34)).fill(
				circle(b.between(0, 1000), b.between(b.h * 0.3, b.h), b.between(18, 60))
			);
		b.symbol('drop', (s) =>
			s
				.linear(0, -20, 0, 18, [0, '#ffffff', 0.25], [1, '#eaf6ff', 0.75])
				.fill('M0 -20C4 -8 13 0 13 9C13 22 -13 22 -13 9C-13 0 -4 -8 0 -20Z')
				.color('#ffffff', 0.9)
				.dots([[-4, 8, 3]])
		);
		for (let i = 0; i < 14; i++) {
			const x = b.between(0, 1000),
				y = b.between(0, b.h * 0.7),
				l = b.between(40, 160);
			b.linear(0, y, 0, y + l, [0, '#ffffff', 0], [1, '#ffffff', 0.35]).stroke(
				5,
				`M${Math.round(x)} ${Math.round(y)}L${Math.round(x)} ${Math.round(y + l)}`
			);
			b.use('drop', [[x, y + l + 6, 0.75]]);
		}
		b.use(
			'drop',
			Array.from({ length: 70 }, () => [
				b.between(0, 1000),
				b.between(0, b.h),
				b.between(0.2, 0.75)
			])
		);
	},
	lake(b) {
		const y = b.h * 0.56;
		b.linear(0, 0, 0, y, [0, '#3a4d86'], [0.6, '#c98fa8'], [1, '#ffd9b5']).all();
		b.glow(560, y - 20, 300, '#fff0cc', 0.9);
		const a = ridge(b, y - 70, 70, 40, 0.52).pts,
			c = ridge(b, y - 26, 30, 36, 0.5).pts;
		const up = (p) =>
			`M${p.map(([x, v]) => `${Math.round(x)} ${Math.round(Math.min(v, y))}`).join('L')}L1040 ${Math.round(y)}L-40 ${Math.round(y)}Z`;
		b.color('#6d6596')
			.fill(up(a))
			.color('#38406e')
			.fill(up(c))
			.linear(0, y, 0, b.h, [0, '#f2c0b0'], [0.4, '#8c709f'], [1, '#232f5e'])
			.fill(
				`M0 ${Math.round(y)}L1000 ${Math.round(y)}L1000 ${Math.round(b.h + 5)}L0 ${Math.round(b.h + 5)}Z`
			);
		const down = (p) =>
			`M${p.map(([x, v]) => `${Math.round(x)} ${Math.round(2 * y - Math.min(v, y))}`).join('L')}L1040 ${Math.round(y)}L-40 ${Math.round(y)}Z`;
		b.color('#5a5488', 0.55).fill(down(a)).color('#2c3462', 0.6).fill(down(c));
		for (let i = 0; i < 26; i++) {
			const v = y + b.rnd() ** 1.4 * (b.h - y);
			b.color('#ffe6d2', 0.28).fill(ellipse(b.between(0, 1000), v, b.between(30, 130), 1.4));
		}
	}
};

module.exports = { scenes, wave, pine };
