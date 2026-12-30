// tools/test/test-heat-scale.cjs

/**
 * ==============================================================================
 * MODULE: Lab Heat Scale Gate
 * DESCRIPTION:
 * Holds the Lab's heat scale to what it was chosen for (maintainer,
 * 2026-12-23): one hue per figure, a deeper shade for a larger value, readable
 * in the light and the dark theme, and read by every count figure and by every
 * heat key from the hue's own shades (subject_hues.css). Holds the keyboard's
 * finger hues to the site's design tokens too.
 *
 * ROOT CAUSE ENCODED:
 * 1. The editor kept a blue-to-red rainbow after the Comparer had moved to one
 *    hue: two scales on one page, one of them the former site's.
 * 2. The ink must stay at 7:1 (WCAG 1.4.6) on every point of a scale, not only
 *    at its stops.
 * 3. Colour is never the only cue: the keys keep their edge against the
 *    surface, and each heat figure keeps its legend from 0 to its largest value.
 * 4. The keyboard drew its fingers in hues of its own, so one finger had two
 *    colors between a page of the site and the Lab embedded in it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const toml = require('smol-toml');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { shared } = require('../lib/paths.cjs');

const HUES = fs.readFileSync(shared('ui', '_generated', 'subject_hues.css'), 'utf8');
const KEYVIZ_CSS = fs.readFileSync(shared('ui', 'keyviz.css'), 'utf8');
const SITE_TOKENS = fs.readFileSync(
	path.join(repoPaths.abs('site'), 'lib', 'design', '_generated', 'tokens.css'),
	'utf8'
);
const SCALE = fs.readFileSync(shared('ui', '_generated', 'theme_scale.css'), 'utf8');
const STUDIO_CSS = fs.readFileSync(shared('ui', 'layout_analysis', 'style.css'), 'utf8');
const EDITOR_CSS = fs.readFileSync(shared('ui', 'layout_editor', 'style.css'), 'utf8');
const COMPARER = fs.readFileSync(shared('ui', 'layout_analysis', 'comparer_page.js'), 'utf8');
const KEYVIZ_BOARD = fs.readFileSync(
	shared('ui', 'layout_analysis', 'board', 'keyviz_board.js'),
	'utf8'
);
const KEYVIZ_BOARD_CSS = fs.readFileSync(
	shared('ui', 'layout_analysis', 'board', 'keyviz_board.css'),
	'utf8'
);
const EDITOR = fs.readFileSync(shared('ui', 'layout_editor', 'editor_page.js'), 'utf8');
const TEXT_CONTRAST = 7;
const NON_TEXT_CONTRAST = 3;
// The two ends of a one-hue scale: told apart at a glance.
const ENDS_DELTA_E = 9;
// The shades of a hue a heat figure runs through, from the least to the most.
const SHADES = [0, 1, 2, 3, 5];

/** A custom property's value in a stylesheet (its first definition). */
function token(css, name) {
	const match = css.match(new RegExp('--' + name + ':\\s*([^;]+);'));
	assert.ok(match, 'No --' + name);
	return match[1].trim();
}

/** The declarations of the first CSS block whose selector is exactly the given text. */
function block(css, selector) {
	const start = css.indexOf('\n' + selector + ' {');
	assert.ok(start >= 0, 'No block ' + selector);
	return css.slice(start, css.indexOf('}', start));
}

function channels(hex) {
	assert.match(hex, /^#[0-9a-f]{6}$/, 'A six-digit colour: ' + hex);
	return [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
}

const linear = (v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);

function luminance(rgb) {
	const [r, g, b] = rgb.map(linear);
	return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

function contrast(a, b) {
	const [x, y] = [luminance(a), luminance(b)].sort((p, q) => q - p);
	return (x + 0.05) / (y + 0.05);
}

function oklab(rgb) {
	const [r, g, b] = rgb.map(linear);
	const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
	const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
	const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
	return [
		0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
	];
}

const deltaE = (a, b) => Math.hypot(...oklab(a).map((v, i) => v - oklab(b)[i])) * 100;

// 1/ Every hue of the Lab, in each appearance: one direction from faint to deep, and the
// text ink on every point of the gradient (CSS interpolates in sRGB).
const darkScale = block(SCALE, ":root[data-theme='dark']");
const hues = Object.values(
	toml.parse(fs.readFileSync(shared('core', 'ui', 'data', 'subject_hues.toml'), 'utf8')).tabs
		.layout_analysis
).map((hue) => `.subject-${hue}`);
assert.ok(hues.length >= 5, `the hues of the Lab's tabs: ${hues.length}`);
for (const [appearance, sheet, look] of [
	['light', HUES, SCALE],
	['dark', HUES.slice(HUES.indexOf("\n:root[data-theme='dark'] ")), darkScale]
])
	for (const hue of hues) {
		const at = sheet.indexOf(`${hue} {`);
		assert.ok(at >= 0, `${appearance} ${hue} has its shades`);
		const css = sheet.slice(at, sheet.indexOf('}', at));
		const ink = channels(token(look, 'scale-text'));
		const stops = SHADES.map((shade) => channels(token(css, `subject-heat-${shade}`)));
		const depths = stops.map((stop) => contrast(ink, stop));
		for (let i = 1; i < stops.length; i++)
			assert.ok(depths[i] < depths[i - 1], `${appearance} ${hue}: shade ${i + 1} is deeper`);
		assert.ok(
			deltaE(stops[0], stops.at(-1)) >= ENDS_DELTA_E,
			`${appearance} ${hue}: the ends are told apart (ΔE ${deltaE(stops[0], stops.at(-1)).toFixed(1)})`
		);
		for (let step = 0; step <= 100; step++) {
			const at = (step / 100) * (stops.length - 1);
			const i = Math.min(stops.length - 2, Math.floor(at));
			const colour = stops[i].map((v, c) => v + (stops[i + 1][c] - v) * (at - i));
			assert.ok(
				contrast(ink, colour) >= TEXT_CONTRAST,
				`${appearance} ${hue}: the ink at ${step} %: ${contrast(ink, colour).toFixed(2)}:1`
			);
		}
	}

// 2/ The former rainbow is gone, whatever its name.
for (const css of [STUDIO_CSS, EDITOR_CSS, KEYVIZ_BOARD_CSS, KEYVIZ_BOARD])
	assert.ok(!/theme-chart-heat/.test(css), 'no multi-hue heat scale');

// 3/ The keyboard's fingers are the site's, face and edge.
const FINGERS = ['left-pinky', 'left-ring', 'left-middle', 'left-index'].concat([
	'right-index',
	'right-middle',
	'right-ring',
	'right-pinky'
]);
const siteDark = SITE_TOKENS.slice(SITE_TOKENS.indexOf(":root:is([data-theme='dark']"));
FINGERS.forEach((finger, index) => {
	const pair = token(KEYVIZ_CSS, `keyviz-finger-${finger}`);
	assert.deepEqual(
		pair.match(/#[0-9a-f]{6}/g),
		[SITE_TOKENS, siteDark].map((css) => token(css, `finger-${index + 1}`)),
		`the ${finger} finger has the site's color`
	);
	assert.equal(token(KEYVIZ_CSS, `keyviz-glow-${finger}`), token(SITE_TOKENS, `glow-${index + 1}`));
});

// 4/ Every key keeps its edge against the light and the dark surface.
const edges = [SCALE, darkScale].map((look) => [
	token(look, 'scale-chart-ramp-edge'),
	token(look, 'scale-card')
]);
for (const [edge, surface] of edges)
	assert.ok(
		contrast(channels(edge), channels(surface)) >= NON_TEXT_CONTRAST,
		`the key edge ${edge} stands out on ${surface}`
	);

// 5/ Every count figure reads the scale of its hue, in the text ink.
assert.match(
	STUDIO_CSS,
	/--la-heat-scale: linear-gradient\(\s*to right,\s*var\(--subject-heat-0\),\s*var\(--subject-heat-1\),\s*var\(--subject-heat-2\),\s*var\(--subject-heat-3\),\s*var\(--subject-heat-5\)\s*\);/
);
assert.equal(token(STUDIO_CSS, 'la-heat-fill-ink'), 'var(--scale-text)');
// A heat key, on the Comparer's maps and the editor's board alike, is a
// keyviz key mixed in sRGB between two adjacent shades of the same scale
// (keyviz_board.js heat), the same color as the gradient, in the text ink.
const heatKey = block(KEYVIZ_BOARD_CSS, '.keyviz-root .keyviz-key.la-heat');
assert.match(
	heatKey,
	/--keyviz-key-bg: color-mix\(in srgb, var\(--la-heat-to\) var\(--la-heat-at\), var\(--la-heat-from\)\);/,
	'a heat key mixes two stops of the scale'
);
assert.match(heatKey, /--keyviz-text: var\(--scale-text\);/, 'a heat key prints in the heat ink');
assert.match(
	KEYVIZ_BOARD,
	/HEAT_SHADES = Object\.freeze\(\[0, 1, 2, 3, 5\]\);\s*const heatStop = \(stop\) => `var\(--subject-heat-\$\{HEAT_SHADES\[stop\]\}\)`;[\s\S]*'--la-heat-from': heatStop\(from\),\s*'--la-heat-to': heatStop\(from \+ 1\)/,
	'heat() picks two adjacent shades of the hue'
);
for (const selector of ['.la-matrix .la-cell-count', '.la-heat-table .la-cell-count']) {
	const rule = block(STUDIO_CSS, selector);
	assert.match(
		rule,
		/background: var\(--la-heat-scale\) var\(--la-share\) 0 \/ 10000% 100% no-repeat;/,
		selector
	);
	assert.match(rule, /color: var\(--la-heat-fill-ink\);/, selector + ' prints in the heat ink');
}
assert.match(
	block(STUDIO_CSS, '.la-heat-ramp'),
	/background: var\(--la-heat-scale\);/,
	'the legend draws the scale'
);
assert.ok(!/la-heat-(low|high)/.test(STUDIO_CSS), 'no second heat ramp in the Comparer');
// The editor's board takes its heat colours from the same adapter.
assert.match(EDITOR, /KEYS\.heat\(/, 'the editor keys read the scale through keyviz_board.js');
assert.ok(!/hsl\(calc\(/.test(EDITOR_CSS), 'no second heat formula in the editor');
assert.ok(!/--le-heat\b/.test(EDITOR_CSS), 'no heat colour of the editor its own');
// The legend from 0 to the largest value, beside each heat figure.
assert.match(
	COMPARER,
	/function heatRamp\(\) \{\s*const ramp = el\('span', 'la-heat-ramp'\);/,
	'heatRamp() draws the legend ramp'
);
// Each legend calls it once; its declaration is not a call.
assert.ok(
	(COMPARER.match(/heatRamp\(\)/g) || []).length - 1 >= 4,
	'each heat figure has its legend'
);

console.log(
	"ok - heat scale: one hue per figure, readable in both themes; the fingers are the site's"
);
