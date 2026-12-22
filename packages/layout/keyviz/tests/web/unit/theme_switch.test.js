/**
 * ==============================================================================
 * MODULE: Theme Switch Tests
 * DESCRIPTION:
 * keyviz.css writes each colour once, light then dark, and picks the side with
 * two switches. The four blocks that repeated the whole palette drifted when
 * one of them was edited alone; these tests hold the single writing and the
 * four places a theme can be chosen from.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { test } from 'node:test';

const CSS = fs
	.readFileSync(new URL('../../../src/web/keyviz.css', import.meta.url), 'utf8')
	.replace(/\/\*[\s\S]*?\*\//g, '');

/** The declarations of the rule a selector opens. */
function declarations(selector) {
	const start = CSS.indexOf(`${selector} {`);
	assert.ok(start >= 0, `keyviz.css has a rule for ${selector}`);
	return CSS.slice(CSS.indexOf('{', start) + 1, CSS.indexOf('}', start));
}

const LIGHT = /--keyviz-light: initial;\s*--keyviz-dark:\s*;/;
const DARK = /--keyviz-light:\s*;\s*--keyviz-dark: initial;/;

test('every colour of the board has its light and its dark value, written once', () => {
	const paired = [...CSS.matchAll(/(--keyviz-[\w-]+):\s*var\(--keyviz-light,/g)].map((m) => m[1]);
	assert.ok(paired.length > 20, `${paired.length} paired colour(s)`);
	for (const name of paired) {
		const written = [...CSS.matchAll(new RegExp(`\\s${name}:([^;]+);`, 'g'))];
		assert.equal(written.length, 1, `${name} is written once`);
		assert.match(written[0][1], /var\(--keyviz-dark,/, `${name} has a dark value`);
	}
});

test('the board is light by default, and dark or light where a page or the system asks', () => {
	assert.match(declarations('.keyviz-root'), LIGHT);
	assert.match(declarations(".keyviz-root:not([data-theme='light'])"), DARK);
	assert.match(declarations(".keyviz-root[data-theme='dark']"), DARK);
	assert.match(declarations(".keyviz-root[data-theme='light']"), LIGHT);
});
