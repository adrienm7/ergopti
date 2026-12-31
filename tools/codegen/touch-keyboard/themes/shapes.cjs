// tools/codegen/touch-keyboard/themes/shapes.cjs

/**
 * ==============================================================================
 * MODULE: Scenes Of Shapes
 * DESCRIPTION:
 * Soft colors that melt into one another, then paper, stones, ribbons and keys.
 * ==============================================================================
 */

'use strict';

const { mix, curve, poly, round, star, line } = require('./paths.cjs');
const { night } = require('./sky.cjs');
const { wave } = require('./nature.cjs');
const R = Math.round;

const scenes = {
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
