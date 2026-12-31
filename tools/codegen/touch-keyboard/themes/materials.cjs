// tools/codegen/touch-keyboard/themes/materials.cjs

/**
 * ==============================================================================
 * MODULE: Scenes Of Materials
 * DESCRIPTION:
 * Carbon, wood, paper, glass, metal, fabric, marble, leather and slate.
 * ==============================================================================
 */

'use strict';

const { mix, curve, circle, ellipse, poly, rect, round, line } = require('./paths.cjs');
const R = Math.round;
const scenes = {
	carbon(b) {
		b.sky([0, '#23272b'], [1, '#111315']);
		const s = 40;
		b.symbol('w', (k) =>
			k
				.linear(0, 0, s, 0, [0, '#0d0f11'], [0.5, '#3a4046'], [1, '#0f1113'])
				.fill(rect(1, 1, s - 2, s * 2 - 2))
		);
		const at = [];
		for (let i = -1; i < 26; i++)
			for (let j = -1; j < b.h / s + 1; j++) if ((i + j) % 4 === 0) at.push([i * s, j * s]);
		b.use('w', at);
		b.symbol('h', (k) =>
			k
				.linear(0, 0, 0, s, [0, '#15181b'], [0.5, '#2b3035'], [1, '#121416'])
				.fill(rect(1, 1, s * 2 - 2, s - 2))
		);
		b.use(
			'h',
			at.map(([x, y]) => [x + s, y + s])
		).use(
			'h',
			at.map(([x, y]) => [x + s, y])
		);
		b.linear(
			0,
			0,
			1000,
			b.h,
			[0, '#ffffff', 0.13],
			[0.35, '#ffffff', 0],
			[0.7, '#ffffff', 0.08],
			[1, '#000000', 0.3]
		).all();
	},
	wood(b) {
		b.sky([0, '#a8703f'], [1, '#8a5730']);
		const count = 5,
			h = b.h / count;
		for (let i = 0; i < count; i++) {
			const y = i * h,
				tone = b.pick(['#b57c48', '#a56b3a', '#99602f', '#b07443']);
			b.linear(0, y, 0, y + h, [0, mix(tone, '#ffdfb0', 0.18)], [1, tone]).fill(
				rect(0, y, 1000, h)
			);
			const kx = b.between(150, 850),
				ky = y + h * b.between(0.4, 0.6);
			for (let k = 0; k < 11; k++) {
				const v = y + (h * (k + 0.5)) / 11,
					away = v - ky,
					bump = (away < 0 ? -1 : 1) * h * 0.22 * Math.exp(-Math.abs(away) / (h * 0.22));
				b.color(b.pick(['#5f3514', '#74451f', '#e3b27c']), b.between(0.14, 0.34)).stroke(
					b.between(1.2, 3.4),
					curve([
						[-10, v + b.between(-3, 3)],
						[kx - 190, v],
						[kx - 60, v + bump * 0.75],
						[kx, v + bump],
						[kx + 60, v + bump * 0.75],
						[kx + 200, v],
						[1010, v + b.between(-3, 3)]
					])
				);
			}
			b.radial(kx, ky, 26, [0, '#4c280e', 0.75], [1, '#5f3514', 0.15]).fill(
				ellipse(kx, ky, 26, h * 0.08)
			);
			b.color('#3f200b', 0.7)
				.fill(rect(0, y + h - 3, 1000, 4))
				.color('#ffe3b8', 0.25)
				.fill(rect(0, y, 1000, 2));
		}
	},
	paper(b) {
		b.sky([0, '#fdfaf3'], [1, '#f3ecdc']);
		const rnd = b.between.bind(b);
		// Torn sheets laid on each other, each with its shadow and its pale edge.
		['#f8f2e4', '#f1e8d4', '#e9dcc2', '#dfcfae'].forEach((hex, i) => {
			const y = b.h * (0.3 + i * 0.19),
				edge = Array.from({ length: 27 }, (_, k) => [
					-20 + k * 40,
					y + Math.sin(k * 0.55 + i * 2) * b.h * 0.035 + rnd(-7, 7)
				]);
			const shut = (d) => `${line(d)}L1020 ${R(b.h + 10)}L-20 ${R(b.h + 10)}Z`;
			b.linear(0, y - 30, 0, y + 14, [0, '#8a7448', 0], [1, '#8a7448', 0.3])
				.fill(shut(edge.map(([p, q]) => [p, q - 15])))
				.color('#fffdf8')
				.fill(shut(edge.map(([p, q], k) => [p, q - 5 - (k % 3) * 2])))
				.color(hex)
				.fill(shut(edge));
		});
		b.color('#9a865e', 0.28);
		let d = '';
		for (let i = 0; i < 90; i++) {
			const x = rnd(0, 1000),
				y = rnd(0, b.h);
			d += `M${R(x)} ${R(y)}Q${R(x + rnd(-9, 9))} ${R(y + rnd(-9, 9))} ${R(x + rnd(-20, 20))} ${R(y + rnd(-14, 14))}`;
		}
		b.stroke(1, d);
	},
	glass(b) {
		b.sky([0, '#6c8df5'], [0.5, '#b58cf0'], [1, '#f59cc0']);
		b.glow(180, b.h * 0.2, 380, '#8fe3ff', 0.85)
			.glow(880, b.h * 0.85, 420, '#ffc59c', 0.9)
			.glow(760, b.h * 0.1, 300, '#d3b4ff', 0.8);
		for (const [x, y, w, h, a] of [
			[70, 0.12, 330, 0.42, -12],
			[520, 0.3, 390, 0.5, 9],
			[250, 0.62, 300, 0.34, 5]
		]) {
			const [W, H] = [w, b.h * h];
			b.symbol('g' + x, (s) =>
				s
					.linear(0, 0, W, H, [0, '#ffffff', 0.5], [0.5, '#ffffff', 0.14], [1, '#ffffff', 0.3])
					.fill(round(0, 0, W, H, 34))
					.linear(0, 0, W, H, [0, '#ffffff', 0.95], [0.5, '#ffffff', 0.15], [1, '#ffffff', 0.6])
					.stroke(3, round(0, 0, W, H, 34))
			).use('g' + x, [[x, b.h * y, 1, a]]);
		}
	},
	bubbles(b) {
		b.sky([0, '#d8f1f7'], [1, '#e6dcf8']);
		b.symbol('bub', (s) =>
			s
				.radial(
					0,
					0,
					100,
					[0, '#ffffff', 0.05],
					[0.72, '#c8f0ff', 0.2],
					[0.88, '#e3b8ff', 0.5],
					[0.95, '#ffd6a8', 0.55],
					[1, '#a8ffe6', 0.6]
				)
				.fill(circle(0, 0, 100))
				.color('#ffffff', 0.85)
				.stroke(7, 'M-72 -24Q-62 -62 -28 -74')
				.dots([[-10, -80, 4]])
				.color('#ffffff', 0.5)
				.stroke(5, 'M74 20Q66 54 40 72')
		);
		b.use(
			'bub',
			[
				[150, 0.26, 1.2],
				[800, 0.7, 1.55],
				[420, 0.72, 0.7],
				[610, 0.22, 0.85],
				[930, 0.18, 0.6],
				[60, 0.82, 0.8],
				[330, 0.4, 0.3],
				[520, 0.5, 0.34],
				[700, 0.42, 0.24],
				[280, 0.92, 0.36],
				[480, 0.08, 0.28],
				[960, 0.44, 0.3]
			].map(([x, y, s]) => [x, b.h * y, s, b.between(-15, 15)])
		);
	},
	steel(b) {
		b.linear(
			0,
			0,
			1000,
			b.h,
			[0, '#c9ced3'],
			[0.22, '#f1f3f5'],
			[0.45, '#a9b0b7'],
			[0.7, '#e4e7ea'],
			[1, '#969ea6']
		).all();
		for (const [hex, a] of [
			['#ffffff', 0.4],
			['#5c646c', 0.16],
			['#ffffff', 0.25],
			['#5c646c', 0.22]
		]) {
			let d = '';
			for (let i = 0; i < 62; i++) {
				const x = b.between(-200, 900),
					y = b.between(0, b.h);
				d += `M${R(x)} ${R(y)}L${R(x + b.between(150, 700))} ${R(y)}`;
			}
			b.color(hex, a).stroke(1, d);
		}
		for (const [x, y] of [
			[36, 36],
			[964, 36],
			[36, b.h - 36],
			[964, b.h - 36]
		])
			b.radial(x - 5, y - 6, 24, [0, '#ffffff'], [1, '#7d858d'])
				.fill(circle(x, y, 17))
				.color('#4c545b', 0.8)
				.stroke(4, `M${x - 9} ${R(y - 5)}L${x + 9} ${R(y + 5)}`);
	},
	gold(b) {
		b.linear(
			0,
			0,
			1000,
			b.h,
			[0, '#5f430f'],
			[0.25, '#c99a3a'],
			[0.42, '#f7e2a0'],
			[0.6, '#b98526'],
			[0.8, '#f0cf7a'],
			[1, '#6d4c12']
		).all();
		let d = '';
		for (let i = 0; i < 90; i++) {
			const x = b.between(-200, 900),
				y = b.between(0, b.h);
			d += `M${R(x)} ${R(y)}L${R(x + b.between(150, 600))} ${R(y - 20)}`;
		}
		b.color('#fff6d6', 0.2).stroke(1.2, d);
	},
	linen(b) {
		b.sky([0, '#e9e1d1'], [1, '#d9cdb6']);
		for (const [hex, a] of [
			['#ffffff', 0.5],
			['#8f7f62', 0.26]
		]) {
			let d = '';
			const o = hex === '#ffffff' ? 0 : 5;
			for (let y = o; y < b.h; y += 11) d += `M0 ${y}Q500 ${R(y + b.between(-5, 5))} 1000 ${y}`;
			for (let x = o; x < 1000; x += 11)
				d += `M${x} 0Q${R(x + b.between(-5, 5))} ${R(b.h / 2)} ${x} ${b.h}`;
			b.color(hex, a).stroke(3, d);
		}
	},
	denim(b) {
		b.sky([0, '#3e5f8f'], [1, '#26436e']);
		for (const [hex, a, o] of [
			['#9db8dc', 0.3, 0],
			['#12264a', 0.4, 7]
		]) {
			let d = '';
			for (let x = -b.h + o; x < 1000; x += 14) d += `M${R(x)} ${b.h}L${R(x + b.h)} 0`;
			b.color(hex, a).stroke(3, d);
		}
		b.glow(500, b.h * 0.5, 480, '#a9c4e8', 0.28);
		for (const y of [30, b.h - 30])
			for (const k of [0, 12]) {
				let d = '';
				for (let x = 8; x < 1000; x += 30)
					d += `M${x} ${R(y + (y < 99 ? k : -k))}L${x + 18} ${R(y + (y < 99 ? k : -k))}`;
				b.color('#e5a04a', 0.95).stroke(3.6, d);
			}
	},
	knit(b) {
		b.sky([0, '#8e2f3a'], [1, '#6d1f2b']);
		const [w, h] = [40, 34];
		b.symbol('st', (s) => {
			for (const k of [1, -1])
				s.linear(0, 0, k * 20, -26, [0, '#7a2430'], [1, '#c4565f']).fill(
					`M${k} 14C${k * 4} -2 ${k * 9} -16 ${k * 18} -20C${k * 22} -10 ${k * 14} 8 ${k} 20Z`
				);
		});
		const all = [];
		for (let y = 0; y <= b.h + h; y += h) for (let x = 20; x < 1010; x += w) all.push([x, y]);
		b.use('st', all);
		b.symbol('lt', (s) => {
			for (const k of [1, -1])
				s.linear(0, 0, k * 20, -26, [0, '#e9dccb'], [1, '#fffaf0']).fill(
					`M${k} 14C${k * 4} -2 ${k * 9} -16 ${k * 18} -20C${k * 22} -10 ${k * 14} 8 ${k} 20Z`
				);
		});
		const pat = ['..X..', '.XXX.', 'XX.XX', '.XXX.', '..X..'];
		const put = [];
		const rows = [1, R(b.h / h) - 5];
		for (const r0 of rows)
			pat.forEach((r, j) => {
				for (let i = 0; i < 25; i++) if (r[i % 5] === 'X') put.push([20 + i * w, (r0 + j) * h]);
			});
		b.use('lt', put);
	},
	marble(b) {
		b.sky([0, '#f7f7f8'], [1, '#e6e7ea']);
		for (let i = 0; i < 9; i++) {
			const x = b.between(-100, 1000),
				pts = [[x, -20]];
			while (pts.at(-1)[1] < b.h + 20) {
				const [a, c] = pts.at(-1);
				pts.push([a + b.between(-40, 130), c + b.between(50, 110)]);
			}
			const w = b.between(8, 40);
			b.color('#a9afb8', 0.13)
				.stroke(w, curve(pts))
				.color('#8d949f', 0.2)
				.stroke(w / 3, curve(pts))
				.color(i % 3 ? '#6d7581' : '#c39a4a', 0.55)
				.stroke(b.between(1, 2.6), curve(pts.map(([p, q]) => [p + b.between(-6, 6), q])));
			if (pts[2])
				b.color('#7d8590', 0.35).stroke(
					1.2,
					curve([pts[2], [pts[2][0] + 80, pts[2][1] + 14], [pts[2][0] + 170, pts[2][1] + 70]])
				);
		}
	},
	leather(b) {
		b.sky([0, '#6b4128'], [1, '#472716']);
		const cells = [];
		for (let y = 0; y < b.h + 24; y += 24)
			for (let x = (y / 24) % 2 ? 14 : 0; x < 1020; x += 28)
				cells.push([
					x + b.between(-5, 5),
					y + b.between(-4, 4),
					b.between(0.8, 1.2),
					b.between(0, 360)
				]);
		b.symbol('grain', (s) =>
			s
				.radial(-3, -4, 16, [0, '#a06a46', 0.75], [1, '#5a331d', 0.1])
				.fill('M-12 -3C-9 -13 6 -13 12 -5C15 4 7 12 -2 11C-11 11 -15 4 -12 -3Z')
		).use('grain', cells);
		b.glow(420, b.h * 0.3, 460, '#d9a477', 0.22);
		let d = '';
		for (const y of [26, b.h - 26])
			for (let x = 10; x < 1000; x += 34) d += `M${x} ${R(y)}L${x + 20} ${R(y)}`;
		b.color('#e8cda6', 0.9).stroke(4.5, d);
	},
	slate(b) {
		b.sky([0, '#4b545e'], [1, '#2c333b']);
		for (let i = 0; i < 16; i++) {
			const y = b.between(-10, b.h),
				t = Array.from({ length: 12 }, (_, k) => [-20 + k * 95, y + b.between(-10, 10) + k * 3]);
			b.linear(0, y - 10, 0, y + 70, [0, '#9fb0bf', b.between(0.12, 0.3)], [1, '#9fb0bf', 0])
				.fill(`${line(t)}L1025 ${R(y + 90)}L-20 ${R(y + 70)}Z`)
				.color('#171c21', 0.45)
				.stroke(1.6, line(t));
		}
		b.color('#d5e0ea', 0.3).dots(
			Array.from({ length: 110 }, () => [
				b.between(0, 1000),
				b.between(0, b.h),
				b.between(0.7, 1.8)
			])
		);
	}
};
module.exports = { scenes };
