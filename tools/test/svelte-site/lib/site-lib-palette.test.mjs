// tools/test/svelte-site/lib/site-lib-palette.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Palette Solver
 * DESCRIPTION:
 * palette.js against published WCAG ratios and OKLCH primaries, then with
 * small token sets of its own, so a change of tokens.json changes nothing here.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';

const { contrast, palette, tokensCss } = await load('design/palette.js');

const NONE = { count: 0, light: {}, glow: {} };

/** The color of one role of lightness and chroma. */
function solid(lightness, chroma, hue = 0) {
	const themes = { light: { x: { hue: 'h', lightness, chroma } } };
	return palette({ hues: { h: hue }, themes, fingers: NONE }, 'light').x;
}

/** A gray role of a contrast over gray grounds of these lightnesses. */
function greyOver(ratio, ...lightnesses) {
	const roles = {};
	lightnesses.forEach((lightness, i) => (roles[`g${i}`] = { hue: 'h', lightness, chroma: 0 }));
	roles.x = { hue: 'h', chroma: 0, contrast: ratio, on: Object.keys(roles) };
	const colours = palette({ hues: { h: 0 }, themes: { light: roles }, fingers: NONE }, 'light');
	return { x: colours.x, grounds: lightnesses.map((_, i) => colours[`g${i}`]) };
}

const grey = (level) => `#${level.toString(16).padStart(2, '0').repeat(3)}`;
const level = (hex) => parseInt(hex.slice(1, 3), 16);
const close = (actual, expected) =>
	assert.ok(Math.abs(actual - expected) < 0.0005, `${actual} is not ${expected}`);

test('contrast ratios are those of WCAG, in either order', () => {
	close(contrast('#000000', '#ffffff'), 21);
	close(contrast('#ffffff', '#000000'), 21);
	close(contrast('#777777', '#777777'), 1);
	close(contrast('#777777', '#ffffff'), 4.4781);
	close(contrast('#ff0000', '#000000'), 5.252);
	close(contrast('#00ff00', '#000000'), 15.304);
	close(contrast('#0000ff', '#000000'), 2.444);
	// Either side of the linear part of the sRGB curve.
	close(contrast('#0a0a0a', '#000000'), 1.0607);
	close(contrast('#0b0b0b', '#000000'), 1.0669);
});

test('the OKLCH primaries are the sRGB primaries', () => {
	assert.equal(solid(0.627955, 0.257683, 29.2339), '#ff0000');
	assert.equal(solid(0.86644, 0.294827, 142.4953), '#00ff00');
	assert.equal(solid(0.452014, 0.313214, 264.052), '#0000ff');
	assert.equal(solid(1, 0), '#ffffff');
	assert.equal(solid(0, 0), '#000000');
	assert.equal(solid(0.5, 0), '#636363');
});

test('very dark grays use the linear part of the curve', () => {
	assert.equal(solid(0.1, 0), '#030303');
	assert.equal(solid(0.14, 0), '#090909');
});

test('a color outside sRGB loses chroma, and light outside it is clipped', () => {
	assert.equal(solid(0.6, 0.4, 262), '#3276fb');
	assert.equal(solid(0.9, 0.3, 30), '#fed2ca');
	assert.equal(solid(0.3, 0.3, 140), '#0b3900');
	assert.equal(solid(0.55, 0.2, 200), '#018287');
	assert.equal(solid(0.15, 0.05, 100), '#0f0b00');
	assert.equal(solid(1.1, 0), '#ffffff');
	assert.equal(solid(-0.1, 0), '#000000');
	const around = {
		0: ['#fe5999', '#782445'],
		30: ['#fe6653', '#7c271c'],
		90: ['#c09913', '#594502'],
		140: ['#3fbd13', '#1c560b'],
		200: ['#17b4bb', '#025256'],
		262: ['#699cfc', '#214487'],
		320: ['#e056fe', '#632d6f']
	};
	for (const [hue, [bright, deep]] of Object.entries(around)) {
		assert.equal(solid(0.7, 0.5, Number(hue)), bright, hue);
		assert.equal(solid(0.4, 0.12, Number(hue)), deep, hue);
	}
});

test('a text is the closest gray that reaches its ratio, darker on light grounds', () => {
	const { x, grounds } = greyOver(7, 0.97, 0.9);
	for (const ground of grounds) assert.ok(contrast(x, ground) >= 7);
	assert.ok(grounds.some((ground) => contrast(grey(level(x) + 1), ground) < 7));
});

test('and lighter on dark grounds, over the lightest of them', () => {
	const { x, grounds } = greyOver(7, 0.15, 0.3);
	for (const ground of grounds) assert.ok(contrast(x, ground) >= 7);
	assert.ok(grounds.some((ground) => contrast(grey(level(x) - 1), ground) < 7));
});

test('the side searched turns at the middle luminance of the ground', () => {
	// #747474 is just under that luminance, #787878 just over it.
	const under = greyOver(4.55, 0.56);
	const over = greyOver(4.5, 0.572);
	assert.deepEqual([under.grounds[0], over.grounds[0]], ['#747474', '#787878']);
	assert.ok(level(under.x) > level(under.grounds[0]));
	assert.ok(level(over.x) < level(over.grounds[0]));
});

test('the whole ratio of black on white is still reached; more is refused', () => {
	assert.equal(greyOver(21, 1).x, '#000000');
	assert.equal(greyOver(21, 0).x, '#ffffff');
	assert.throws(() => greyOver(21.1, 1), {
		message: 'palette: no color of hue 0 reaches 21.1:1'
	});
});

test('grounds on both sides of the middle are searched from the dark end', () => {
	const { x, grounds } = greyOver(2, 0.55, 0.97);
	for (const ground of grounds) assert.ok(contrast(x, ground) >= 2);
	assert.ok(level(x) < level(grounds[0]));
});

test('a chroma at the smallest step is kept, and the search runs its own steps', () => {
	// Just over white with that chroma, one more reduction would print white.
	assert.equal(solid(0.9995, 0.0005, 65), '#fffffe');
	// A ratio whose limit sits on a rounding edge, where one more step changes the color.
	const roles = {
		g: { hue: 'n', lightness: 0.15, chroma: 0 },
		x: { hue: 'h', chroma: 0.1, contrast: 7, on: ['g'] }
	};
	const edge = { hues: { h: 30, n: 0 }, themes: { light: roles }, fingers: NONE };
	assert.equal(palette(edge, 'light').x, '#d58678');
});

const TOKENS = {
	hues: { accent: 300, neutral: 140 },
	halo: { light: 0, dark: 0.5 },
	stripe: { light: { strength: 0.2 }, dark: { strength: 0.3, of: 'bg' } },
	themes: {
		light: {
			bg: { hue: 'neutral', lightness: 0.97, chroma: 0.01 },
			ink: { hue: 'accent', chroma: 0.18, contrast: 7, on: ['bg'] },
			link: { same: 'ink' }
		},
		dark: {
			bg: { hue: 'neutral', lightness: 0.15, chroma: 0.01 },
			ink: { hue: 'accent', chroma: 0.11, contrast: 12, on: ['bg'] },
			link: { same: 'bg' }
		}
	},
	fingers: {
		count: 3,
		light: { lightness: 0.9, chroma: 0.05 },
		dark: { chroma: 0.07, contrast: 8, on: ['ink'] },
		glow: { lightness: 0.72, chroma: 0.15 }
	}
};

test('a theme holds its roles in order, then a key and a glow per finger', () => {
	const light = palette(TOKENS, 'light');
	assert.deepEqual(Object.keys(light), [
		'bg',
		'ink',
		'link',
		'finger-1',
		'glow-1',
		'finger-2',
		'glow-2',
		'finger-3',
		'glow-3'
	]);
	assert.equal(light.bg, solid(0.97, 0.01, 140));
	assert.equal(light.link, light.ink);
	assert.ok(contrast(light.ink, light.bg) >= 7);
	[300, 60, 180].forEach((hue, i) => {
		assert.equal(light[`finger-${i + 1}`], solid(0.9, 0.05, hue));
		assert.equal(light[`glow-${i + 1}`], solid(0.72, 0.15, hue));
	});
});

test('the dark theme is solved from its own roles and fingers', () => {
	const dark = palette(TOKENS, 'dark');
	assert.equal(dark.link, dark.bg);
	for (const i of [1, 2, 3]) assert.ok(contrast(dark[`finger-${i}`], dark.ink) >= 8);
});

test('other hues than the tokens’ can be swept', () => {
	const swept = palette(TOKENS, 'light', { accent: 0, neutral: 30 });
	assert.equal(swept.bg, solid(0.97, 0.01, 30));
	assert.equal(swept['glow-2'], solid(0.72, 0.15, 120));
});

test('a role naming an unknown hue or a later role is refused', () => {
	const themed = (roles) => ({ hues: { h: 0 }, themes: { dark: roles }, fingers: NONE });
	const late = { a: { same: 'b' }, b: { hue: 'h', lightness: 1, chroma: 0 } };
	assert.throws(() => palette(themed(late), 'dark'), {
		message: 'palette: dark has no b yet'
	});
	const unknown = { a: { hue: 'nope', lightness: 1, chroma: 0 } };
	assert.throws(() => palette(themed(unknown), 'dark'), {
		message: 'palette: a has no hue nope'
	});
	const inherited = { a: { hue: 'toString', lightness: 1, chroma: 0 } };
	assert.throws(() => palette(themed(inherited), 'dark'), /has no hue toString/);
});

test('the stylesheet declares light, dark by preference and the chosen themes', () => {
	const block = (selector, theme, indent = '\t') =>
		[
			`${indent}${selector} {`,
			`${indent}\tcolor-scheme: ${theme};`,
			`${indent}\t--halo: ${TOKENS.halo[theme]};`,
			// The light stripes are their finger's glow, whatever theme a block stands in.
			`${indent}\t--stripe: ${theme === 'light' ? 'initial' : 'var(--bg)'};`,
			`${indent}\t--stripe-strength: ${theme === 'light' ? 0.2 : 0.3};`,
			// A picture made for one theme shows in that theme alone.
			`${indent}\t--only-light: ${theme === 'light' ? 'block' : 'none'};`,
			`${indent}\t--only-dark: ${theme === 'dark' ? 'block' : 'none'};`,
			...Object.entries(palette(TOKENS, theme)).map(
				([name, hex]) => `${indent}\t--${name}: ${hex};`
			),
			`${indent}}`
		].join('\n');
	const chosen = (theme) =>
		`:root:is([data-theme='${theme}'], :not([data-theme]):has([name='theme'][value='${theme}']:checked))`;
	assert.equal(
		tokensCss(TOKENS),
		[
			'@layer tokens {',
			block(':root', 'light'),
			'\t@media (prefers-color-scheme: dark) {',
			block(':root', 'dark', '\t\t'),
			'\t}',
			block(chosen('light'), 'light'),
			block(chosen('dark'), 'dark'),
			block('.night', 'dark'),
			'}'
		].join('\n')
	);
});

await run('site-lib-palette');
