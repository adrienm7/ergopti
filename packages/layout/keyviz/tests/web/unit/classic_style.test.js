// packages/layout/keyviz/tests/web/unit/classic_style.test.js

/**
 * keyviz.css holds the classic look as Ergopti's first site drew it: finger
 * hues along a rainbow (left index 0, middle 35, ring 60, pinky 115 degrees;
 * right pinky 180, ring 225, middle 270, index 315), translucent keys (100 %
 * saturation, 70 % lightness, 35 % opacity) with an edge 20 points darker,
 * black function keys, light white Noto Sans type and the old frame. The
 * stylesheet is read as text: the package carries no CSS engine. The face of
 * a key whose white type read under 7:1 is darkened as little as reaches it,
 * in its hue; the others keep the old 100 % saturation and 70 % lightness.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const CSS = fs.readFileSync(new URL('../../../src/web/keyviz.css', import.meta.url), 'utf8');
const LOOK = ".keyviz-root[data-look='classic']";

/** The declarations of the first rule whose selector is exactly this one. */
function rule(selector) {
	const escaped = selector.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	const match = new RegExp(`(?:^|\\n|\\})\\s*${escaped}\\s*\\{([^}]*)\\}`).exec(CSS);
	assert.ok(match, `keyviz.css has a rule for ${selector}`);
	return Object.fromEntries(
		match[1]
			.split(';')
			.map((line) => line.trim())
			.filter(Boolean)
			.map((line) => {
				const colon = line.indexOf(':');
				return [
					line.slice(0, colon).trim(),
					line
						.slice(colon + 1)
						.replace(/\s+/g, ' ')
						.trim()
				];
			})
	);
}

test('the classic finger hues are the first site rainbow, faces darkened only to 7:1', () => {
	// [hue, face saturation, face lightness]: the old 100 % and 70 % where white
	// type reads at 7:1, the least darkening that reaches it elsewhere.
	const fingers = {
		'left.keyviz-finger-index': ['0deg', '100%', '70%'],
		'left.keyviz-finger-middle': ['35deg', '92%', '67.3%'],
		'left.keyviz-finger-ring': ['60deg', '61%', '51%'],
		'left.keyviz-finger-pinky': ['115deg', '71%', '58.4%'],
		'right.keyviz-finger-pinky': ['180deg', '90%', '39.5%'],
		'right.keyviz-finger-ring': ['225deg', '100%', '70%'],
		'right.keyviz-finger-middle': ['270deg', '100%', '70%'],
		'right.keyviz-finger-index': ['315deg', '100%', '70%']
	};
	for (const [finger, [hue, saturation, lightness]] of Object.entries(fingers)) {
		const declared = rule(`[data-colors='fingers'] ${LOOK} .keyviz-hand-${finger}`);
		assert.deepEqual(
			[
				declared['--keyviz-classic-hue'],
				declared['--keyviz-classic-face-saturation'],
				declared['--keyviz-classic-face-lightness']
			],
			[hue, saturation, lightness],
			finger
		);
	}
});

test('classic keys are translucent, 100 % saturated, 70 % light, with a lighter rim of their hue', () => {
	const root = rule(LOOK);
	assert.equal(root['--keyviz-classic-saturation'], '100%');
	assert.equal(root['--keyviz-classic-lightness'], '70%');
	assert.equal(root['--keyviz-classic-opacity'], '35%');
	// The default hue's face, darkened as little as reaches 7:1.
	assert.equal(root['--keyviz-classic-hue'], '190deg');
	assert.equal(root['--keyviz-classic-face-saturation'], '87%');
	assert.equal(root['--keyviz-classic-face-lightness'], '65.5%');
	assert.equal(root['--keyviz-classic-text'], '#ffffff');
	// The face takes its own saturation and lightness; the edge and the border the old ones.
	assert.match(
		rule(`${LOOK} .keyviz-cap`).fill,
		/^hsla\( var\(--keyviz-classic-hue\), var\(--keyviz-classic-face-saturation\), var\(--keyviz-classic-face-lightness\),/
	);
	assert.match(
		rule(`${LOOK} .keyviz-cap`).stroke,
		/^hsla\( var\(--keyviz-classic-hue\), var\(--keyviz-classic-saturation\), var\(--keyviz-classic-lightness\), 30% \)$/
	);
	// One rim rule for every hue: the face as it shows over the board's
	// backdrop, raised by the first site's light-blue step in OKLab.
	assert.equal(root['--keyviz-classic-rim-lift'], '0.09');
	assert.equal(root['--keyviz-classic-rim-chroma'], '1.15');
	const rim = rule(`${LOOK} .keyviz-shadow`).fill;
	assert.match(
		rim,
		/^oklch\( from color-mix\( in srgb, hsl\( var\(--keyviz-classic-hue\) var\(--keyviz-classic-face-saturation\) var\(--keyviz-classic-face-lightness\) \) var\(--keyviz-classic-opacity\), var\(--keyviz-classic-backdrop\) \)/
	);
	assert.match(
		rim,
		/calc\(l \+ var\(--keyviz-classic-rim-lift\)\) calc\(c \* var\(--keyviz-classic-rim-chroma\)\) h \)$/
	);
	assert.equal(
		rule(`${LOOK} :is(.keyviz-function, .keyviz-dead-whole) .keyviz-shadow`).fill,
		'hsla(0, 0%, 80%, 70%)',
		'black and wholly dead keys keep a grey edge'
	);
	// A dead half is hatched in the key's face over the clear board, the other half keeps that face:
	// tints no lighter than the faces measured at 7:1 under white type.
	const face = rule(`${LOOK} .keyviz-key`)['--keyviz-classic-dead-face'];
	assert.match(face, /var\(--keyviz-classic-face-lightness\),\s*35%\s*\)$/);
	assert.equal(rule(`${LOOK} .keyviz-dead-hatch`).stroke, 'var(--keyviz-classic-dead-face)');
	assert.equal(rule(`${LOOK} .keyviz-dead-live`).fill, 'var(--keyviz-classic-dead-face)');
	assert.equal(rule(`${LOOK} .keyviz-dead-hatched .keyviz-cap`).fill, 'transparent');
	assert.equal(rule(`${LOOK} .keyviz-drop`).fill, 'rgba(0, 0, 0, 0.3)');
});

test('classic function keys are black, its type light white Noto Sans', () => {
	assert.equal(rule(`${LOOK} .keyviz-function .keyviz-cap`).fill, 'var(--keyviz-classic-function)');
	assert.equal(rule(LOOK)['--keyviz-classic-function'], 'rgb(10, 10, 10)');
	assert.match(rule(LOOK)['--keyviz-font'], /^'Noto Sans', 'Noto Sans Symbols'/);
	const legend = rule(`${LOOK} .keyviz-legend`);
	assert.equal(legend['font-weight'], '300');
	assert.equal(legend.fill, 'var(--keyviz-classic-text)');
	// Symbols light, words and the caption regular, Shift bold.
	assert.equal(
		rule(`${LOOK} :is(.keyviz-kind-function, .keyviz-kind-caption)`)['font-weight'],
		'300'
	);
	assert.equal(rule(`${LOOK} :is(.keyviz-size-word, .keyviz-kind-caption)`)['font-weight'], '400');
	assert.equal(rule(`${LOOK} .keyviz-fn-shift`)['font-weight'], '700');
	assert.equal(rule(`${LOOK} .keyviz-stacked`)['font-weight'], '500', 'a stacked pair is medium');
	const corner = rule(`${LOOK} .keyviz-corner`);
	assert.equal(corner['font-weight'], '300');
	assert.ok(!('fill-opacity' in corner), 'corner legends keep full ink (4.5:1 on cyan keys)');
});

test('the classic board is the first site frame', () => {
	const board = rule(`${LOOK} .keyviz-board`);
	assert.equal(board['background-color'], 'rgba(60, 60, 60, 0.15)');
	assert.equal(board.border, '1px solid hsla(225, 100%, 8%, 0.8)');
	assert.equal(board['box-shadow'], 'rgba(255, 255, 255, 0.8) 0 1px 4px');
});
