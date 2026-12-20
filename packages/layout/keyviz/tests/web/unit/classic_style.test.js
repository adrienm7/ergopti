// packages/layout/keyviz/tests/web/unit/classic_style.test.js

/**
 * keyviz.css holds the classic look as Ergopti's first site drew it: finger
 * hues along a rainbow (left index 0, middle 35, ring 60, pinky 115 degrees;
 * right pinky 180, ring 225, middle 270, index 315), translucent keys (100 %
 * saturation, 70 % lightness, 35 % opacity) with an edge 20 points darker,
 * black function keys, light white Noto Sans type and the old frame. The
 * stylesheet is read as text: the package carries no CSS engine.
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

test('the classic finger hues are the first site rainbow', () => {
	const hues = {
		'left.keyviz-finger-index': '0deg',
		'left.keyviz-finger-middle': '35deg',
		'left.keyviz-finger-ring': '60deg',
		'left.keyviz-finger-pinky': '115deg',
		'right.keyviz-finger-pinky': '180deg',
		'right.keyviz-finger-ring': '225deg',
		'right.keyviz-finger-middle': '270deg',
		'right.keyviz-finger-index': '315deg'
	};
	for (const [finger, hue] of Object.entries(hues))
		assert.equal(
			rule(`[data-colors='fingers'] ${LOOK} .keyviz-hand-${finger}`)['--keyviz-classic-hue'],
			hue,
			finger
		);
});

test('classic keys are translucent, 100 % saturated, 70 % light, with a darker edge', () => {
	const root = rule(LOOK);
	assert.equal(root['--keyviz-classic-saturation'], '100%');
	assert.equal(root['--keyviz-classic-lightness'], '70%');
	assert.equal(root['--keyviz-classic-opacity'], '35%');
	assert.equal(root['--keyviz-classic-text'], '#ffffff');
	assert.match(rule(`${LOOK} .keyviz-cap`).fill, /^hsla\( var\(--keyviz-classic-hue\),/);
	assert.match(
		rule(`${LOOK} .keyviz-shadow`).fill,
		/calc\(var\(--keyviz-classic-lightness\) - 20%\), 70% \)$/
	);
	assert.equal(rule(`${LOOK} .keyviz-drop`).fill, 'rgba(0, 0, 0, 0.3)');
});

test('classic function keys are black, its type light white Noto Sans', () => {
	assert.equal(rule(`${LOOK} .keyviz-function .keyviz-cap`).fill, 'var(--keyviz-classic-function)');
	assert.equal(rule(LOOK)['--keyviz-classic-function'], 'rgb(10, 10, 10)');
	assert.match(rule(LOOK)['--keyviz-font'], /^'Noto Sans', 'Noto Sans Symbols'/);
	const legend = rule(`${LOOK} .keyviz-legend`);
	assert.equal(legend['font-weight'], '300');
	assert.equal(legend.fill, 'var(--keyviz-classic-text)');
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
