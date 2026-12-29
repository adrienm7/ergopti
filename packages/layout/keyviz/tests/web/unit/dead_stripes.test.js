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
const FINGERS = ['pinky', 'ring', 'middle', 'index', 'thumb'];
const TYPES = ['text', 'text-secondary', 'text-option', 'dead'];
const CLASSIC_FINGERS = ['left', 'right'].flatMap((hand) =>
	['index', 'middle', 'ring', 'pinky'].map((finger) => `hand-${hand}.keyviz-finger-${finger}`)
);

/** The values a custom property takes: the light one, then the dark one. */
function themed(name) {
	const written = new RegExp(
		`\\s--keyviz-${name}: var\\(--keyviz-light, ([^)]+)\\) var\\(--keyviz-dark, ([^)]+)\\);`
	).exec(CSS);
	assert.ok(written, `keyviz.css has a light and a dark ${name}`);
	return written.slice(1);
}

/** The first value of a property written once, after a place in the file. */
function valueOf(name, after = '') {
	const from = CSS.indexOf(after);
	assert.ok(from >= 0, `keyviz.css has ${after}`);
	const written = new RegExp(`--keyviz-${name}:\\s*([^;]+);`).exec(CSS.slice(from));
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
function hsl(hue, saturation, lightness) {
	const range = saturation * Math.min(lightness, 1 - lightness);
	return [0, 8, 4].map((step) => {
		const at = (step + hue / 30) % 12;
		return 255 * (lightness - range * Math.max(-1, Math.min(at - 3, 9 - at, 1)));
	});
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

test('the stripes of the classic look are its keys a little darker, white type at 7:1', () => {
	const look = ".keyviz-root[data-look='classic']";
	const backdrop = valueOf('classic-backdrop').match(/\d+/g).map(Number);
	const opacity = parseFloat(valueOf('classic-opacity')) / 100;
	const strength = Number(valueOf('classic-stripe-strength'));
	const white = [['white', rgb(valueOf('classic-text'))]];
	for (const after of [look, ...CLASSIC_FINGERS.map((finger) => `${look} .keyviz-${finger}`)]) {
		const [hue, saturation, lightness] = ['hue', 'face-saturation', 'face-lightness'].map((name) =>
			parseFloat(valueOf(`classic-${name}`, after))
		);
		const face = over(hsl(hue, saturation / 100, lightness / 100), opacity, backdrop);
		for (const stripe of STRIPES) expectBand(face, [stripe, strength], white, after);
	}
	// A pointed key turns pale, its type dark.
	const [red, green, blue, share] = valueOf('classic-hover')
		.match(/[\d.]+/g)
		.map(Number);
	expectBand(
		over([red, green, blue], share, backdrop),
		[STRIPES[0], Number(valueOf('classic-stripe-hover-strength'))],
		[['hover text', rgb(valueOf('classic-hover-text'))]],
		'a pointed key'
	);
});
