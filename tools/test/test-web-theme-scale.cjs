// tools/test/test-web-theme-scale.cjs

/**
 * ==============================================================================
 * MODULE: Web Theme Scale Hue Sweep
 * DESCRIPTION:
 * Proves that the app windows' colour scale keeps its contrasts for any base
 * hue, as skill quality-bar requires: the generator's own buildScale() runs
 * with every accent hue and every neutral hue of the wheel, in the light and
 * the dark appearance, and each run must meet every contract of
 * web_theme_scale.toml (AAA 7:1 for text, 3:1 for control edges).
 *
 * Also checks the colour math against known values, that a planted lightness
 * too close to the surface is refused, and that the committed stylesheet is
 * the generator's output for the committed hues.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { oklchToHex, contrast, veiled } = require('../lib/colors/oklch.cjs');
const scale = require('../codegen/app/codegen-web-theme-scale.cjs');

// 1. Colour math: the sRGB corners, CSS Color 4's oklch() of pure red, and
//    the WCAG ratio of black on white.
assert.equal(oklchToHex(1, 0, 0), '#ffffff');
assert.equal(oklchToHex(0, 0, 0), '#000000');
assert.equal(oklchToHex(0.62796, 0.25768, 29.2339), '#ff0000');
assert.equal(contrast('#000000', '#ffffff'), 21);
// Out of gamut: the chroma shrinks, the lightness stays.
assert.equal(oklchToHex(0.5, 2, 140), oklchToHex(0.5, 0.5, 140));

// 2. The committed hues meet every contract, and the committed stylesheet is
//    their output.
const source = scale.readSource();
assert.deepEqual(scale.contractFailures(source, scale.buildScale(source)), []);
const committed = fs.readFileSync(shared('ui', '_generated', 'theme_scale.css'), 'utf8');
for (const [role, hex] of Object.entries(scale.buildScale(source).light))
	assert.ok(committed.includes(`--scale-${role}: ${hex};`), `theme_scale.css is stale for ${role}`);

// 3. The sweep: every whole degree of each base hue, alone and together.
const failures = [];
for (let hue = 0; hue < 360; hue++)
	for (const hues of [
		{ accent_hue: hue },
		{ neutral_hue: hue },
		{ accent_hue: hue, neutral_hue: hue }
	])
		for (const line of scale.contractFailures(source, scale.buildScale(source, hues)))
			failures.push(`${JSON.stringify(hues)} ${line}`);
assert.deepEqual(
	failures.slice(0, 20),
	[],
	`${failures.length} contract failure(s) across the wheel`
);

// 4. A role moved too close to its background is refused.
const planted = structuredClone(source);
planted.role.find((role) => role.name === 'muted').light[0] = 0.62;
assert.ok(
	scale
		.contractFailures(planted, scale.buildScale(planted))
		.some((line) => line.startsWith('light muted on surface')),
	'a muted text at 62 % lightness must fail its 7:1 contract'
);

// 5. A category is measured on its own tint: an ink that holds on the bare
//    ground but not on its veil is refused.
const washed = structuredClone(source);
washed.categories.steps.ink.dark = [0.74, 0.1];
assert.ok(
	scale
		.contractFailures(washed, scale.buildScale(washed))
		.some((line) => line.startsWith('dark red-ink on card')),
	'a dark ink at 74 % lightness must fail its 7:1 contract'
);
assert.equal(veiled('#ff0000', '#ffffff', 0.5), '#ff8080');

console.log('[OK] web theme scale keeps AAA text and 3:1 edges for every base hue, light and dark');
