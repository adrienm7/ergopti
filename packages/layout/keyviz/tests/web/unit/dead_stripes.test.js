// packages/layout/keyviz/tests/web/unit/dead_stripes.test.js

/**
 * ==============================================================================
 * MODULE: Dead Key Stripes Tests
 * DESCRIPTION:
 * A dead key's stripes are its own color, a little darker (maintainer, 2026-12-29).
 * keyviz.css is read as text and its colors are laid over each other here: each
 * band stands out from the key, stays in its hue, and holds the type at 7:1.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { test } from 'node:test';

const CSS = fs
	.readFileSync(new URL('../../../src/web/keyviz.css', import.meta.url), 'utf8')
	.replace(/\/\*[\s\S]*?\*\//g, '');
const AAA = 7;
/** Under this a band and its key read as one flat color; over the other it is a drawing of its own. */
const SEEN = 1.08;
const SOFT = 1.75;
const FINGERS = ['left', 'right'].flatMap((hand) =>
	['pinky', 'ring', 'middle', 'index'].map((finger) => `${hand}-${finger}`)
);
const TYPES = ['text', 'text-secondary', 'text-option', 'dead'];

/** The values a custom property takes: the light one, then the dark one. */
function themed(name) {
	const written = new RegExp(
		`\\s--keyviz-${name}: var\\(--keyviz-light, ([^)]+)\\) var\\(--keyviz-dark, ([^)]+)\\);`
	).exec(CSS);
	assert.ok(written, `keyviz.css has a light and a dark ${name}`);
	return written.slice(1);
}

/** The first value of a property written once. */
function valueOf(name) {
	const written = new RegExp(`--keyviz-${name}:\\s*([^;]+);`).exec(CSS);
	assert.ok(written, `keyviz.css has ${name}`);
	return written[1];
}

const rgb = (hex) => [1, 3, 5].map((at) => parseInt(hex.slice(at, at + 2), 16));
const over = (top, share, under) => top.map((part, at) => part * share + under[at] * (1 - share));
function luminance(color) {
	const [r, g, b] = color.map((part) => {
		const value = part / 255;
		return value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4;
	});
	return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
function contrast(one, other) {
	const [low, high] = [luminance(one), luminance(other)].sort((a, b) => a - b);
	return (high + 0.05) / (low + 0.05);
}

// The stripe names another color in each theme: both are read where they are written.
const STRIPES = [...valueOf('stripe').matchAll(/var\(--keyviz-(?!light|dark)([\w-]+)\)/g)].map(
	([, name], side) => rgb(themed(name)[side])
);
assert.equal(STRIPES.length, 2, 'a stripe for each theme');

/** A band is seen, soft, and leaves the type its contrast. */
function expectBand(face, [stripe, strength], types, what) {
	const band = over(stripe, strength, face);
	const step = contrast(face, band);
	assert.ok(step >= SEEN && step <= SOFT, `${what}: a band ${step.toFixed(2)}:1 from its key`);
	assert.ok(luminance(band) < luminance(face), `${what}: the band is the darker one`);
	for (const [name, type] of types)
		for (const [part, color] of Object.entries({ face, band }))
			assert.ok(contrast(type, color) >= AAA, `${what}: ${name} on the ${part}`);
}

test('the stripes of every finger are its color a little darker, the type at 7:1 on both', () => {
	const strengths = themed('stripe-strength').map(Number);
	for (const [side, theme] of ['light', 'dark'].entries()) {
		const types = TYPES.map((name) => [name, rgb(themed(name)[side])]);
		for (const face of ['key-bg', ...FINGERS.map((finger) => `finger-${finger}`)])
			expectBand(
				rgb(themed(face)[side]),
				[STRIPES[side], strengths[side]],
				types,
				`${theme} ${face}`
			);
	}
});
