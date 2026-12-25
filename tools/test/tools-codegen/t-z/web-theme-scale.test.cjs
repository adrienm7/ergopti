// tools/test/tools-codegen/t-z/web-theme-scale.test.cjs

/**
 * ==============================================================================
 * MODULE: Web Theme Scale Codegen Behaviour
 * DESCRIPTION:
 * The scale generator promises derived colours, contracts that stop the build,
 * and one CSS, AHK and Lua projection. Each promise is exercised on a fixture
 * whose colours are known: lightness 0 is black, lightness 1 is white.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { sandbox, runLua } = require('../helpers/script-tree-lua.cjs');
const codegen = require('../../../codegen/app/codegen-web-theme-scale.cjs');
const { oklchToHex } = require('../../../lib/colors/oklch.cjs');

const fixture = () => ({
	base: { accent_hue: 250, accent_chroma: 0.2, neutral_hue: 90, neutral_chroma: 0.02 },
	status: { ok_hue: 140, fail_hue: 30, chroma: 0.15 },
	role: [
		{ name: 'canvas', family: 'neutral', light: [1, 0], dark: [0, 0] },
		{ name: 'text', family: 'neutral', light: [0, 0], dark: [1, 0] },
		{ name: 'link', family: 'accent', light: [0.5, 0.5], dark: [0.7, 1] },
		{ name: 'good', family: 'ok', light: [0.5, 1], dark: [0.6, 1] },
		{ name: 'bad', family: 'fail', light: [0.5, 1], dark: [0.6, 1] }
	],
	categories: {
		hue: { red: 25, teal: 190 },
		share: { teal: 0.5 },
		steps: { series: { light: [0.6, 0.12], dark: [0.7, 0.1] } },
		contract: []
	},
	contract: [{ fore: 'text', back: ['canvas'], min: 20 }],
	fixed: { 'chart-1': ['#102030', '#a0b0c0'] }
});

// ===================================
// ===================================
// ======= 1/ Derivation =============
// ===================================
// ===================================

test('each role takes its lightness, a share of the family chroma and its hue', () => {
	const scale = codegen.buildScale(fixture());
	assert.equal(scale.light.canvas, '#ffffff');
	assert.equal(scale.dark.canvas, '#000000');
	assert.equal(scale.light.text, '#000000');
	assert.equal(scale.dark.text, '#ffffff');
	assert.equal(scale.light.link, oklchToHex(0.5, 0.1, 250));
	assert.equal(scale.dark.link, oklchToHex(0.7, 0.2, 250));
	assert.equal(scale.light.good, oklchToHex(0.5, 0.15, 140));
	assert.equal(scale.light.bad, oklchToHex(0.5, 0.15, 30));
});

test('categories share the steps, scaled by their own chroma share', () => {
	const scale = codegen.buildScale(fixture());
	assert.equal(scale.light['red-series'], oklchToHex(0.6, 0.12, 25));
	assert.equal(scale.dark['red-series'], oklchToHex(0.7, 0.1, 25));
	assert.equal(scale.light['teal-series'], oklchToHex(0.6, 0.06, 190));
	assert.equal(scale.light['chart-1'], '#102030');
	assert.equal(scale.dark['chart-1'], '#a0b0c0');
});

test('a base hue override moves its family only', () => {
	const plain = codegen.buildScale(fixture());
	const turned = codegen.buildScale(fixture(), { accent_hue: 20 });
	assert.equal(turned.light.link, oklchToHex(0.5, 0.1, 20));
	assert.equal(turned.light.good, plain.light.good);
	assert.equal(turned.light['red-series'], plain.light['red-series']);
});

test('an unknown family or a bad fixed pair stops the derivation', () => {
	const unknown = fixture();
	unknown.role[2].family = 'warm';
	assert.throws(() => codegen.buildScale(unknown), /role "link" has unknown family "warm"/);
	for (const pair of [
		['#102030'],
		['#102030', '#a0b0c0', '#000000'],
		['#102030', '#A0B0C0'],
		['#102030', 'a0b0c0'],
		['#1020300', '#a0b0c0'],
		['x#102030', '#a0b0c0'],
		['#abc', '#a0b0c0']
	]) {
		const source = fixture();
		source.fixed['chart-1'] = pair;
		assert.throws(
			() => codegen.buildScale(source),
			/fixed "chart-1" needs a light and a dark #rrggbb/,
			pair.join()
		);
	}
});

// ===================================
// ===================================
// ======= 2/ Contracts ==============
// ===================================
// ===================================

test('a contrast below its contract is reported per appearance and ground', () => {
	const source = fixture();
	source.contract = [{ fore: 'text', back: ['canvas', 'text'], min: 20 }];
	assert.deepEqual(codegen.contractFailures(source, codegen.buildScale(source)), [
		'light text on text: 1.00 < 20',
		'dark text on text: 1.00 < 20'
	]);
	// A ratio equal to the minimum holds.
	source.contract = [{ fore: 'text', back: ['text'], min: 1 }];
	assert.deepEqual(codegen.contractFailures(source, codegen.buildScale(source)), []);
});

test('a category contract is measured on the tint of its series, per appearance', () => {
	const source = fixture();
	source.categories.hue = { red: 25 };
	source.categories.steps.series = { light: [0, 0], dark: [1, 0] };
	source.categories.contract = [{ fore: 'series', back: ['canvas'], min: 15, veil: [0, 1] }];
	// Light: no veil, black on white passes. Dark: a full veil hides the text.
	assert.deepEqual(codegen.contractFailures(source, codegen.buildScale(source)), [
		'dark red-series on canvas: 1.00 < 15'
	]);
});

test('a contract naming no role stops the build', () => {
	for (const [fore, back] of [
		['nothing', 'canvas'],
		['text', 'nothing']
	]) {
		const source = fixture();
		source.contract = [{ fore, back: [back], min: 1 }];
		assert.throws(
			() => codegen.contractFailures(source, codegen.buildScale(source)),
			new RegExp(`contract ${fore}/${back} names no role`)
		);
	}
});

// ===================================
// ===================================
// ======= 3/ Written files ==========
// ===================================
// ===================================

const SCRIPT = 'app/codegen-web-theme-scale.cjs';
const SOURCE = `${repoPath('{ergoptia.shared}')}/core/ui/data/web_theme_scale.toml`;
const CSS = `${repoPath('{lab.ui}')}/_generated/theme_scale.css`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/page_background.ahk`;
const LUA = `${repoPath('{ergoptia.linux}')}/_generated/page_canvas.lua`;

const toml = (min) => `
[base]
accent_hue = 250
accent_chroma = 0.2
neutral_hue = 90
neutral_chroma = 0.02
[status]
ok_hue = 140
fail_hue = 30
chroma = 0.15
[[role]]
name = "canvas"
family = "neutral"
light = [1, 0]
dark = [0, 0]
[[role]]
name = "text"
family = "neutral"
light = [0, 0]
dark = [1, 0]
[[role]]
name = "shadow-soft"
family = "neutral"
light = [0, 0]
dark = [0, 0]
[[role]]
name = "on-night"
family = "neutral"
light = [1, 0]
dark = [1, 0]
[[role]]
name = "shadow"
family = "neutral"
light = [0, 0]
dark = [0, 0]
[categories.hue]
[categories.steps]
[[categories.contract]]
fore = "series"
back = ["canvas"]
min = 1
veil = [0, 0]
[[contract]]
fore = "text"
back = ["canvas"]
min = ${min}
[fixed]
x-series = ["#102030", "#a0b0c0"]
`;

const tree = (t, min) =>
	sandbox(t, [SCRIPT], {
		[SOURCE]: toml(min),
		[`${repoPath('{ergoptia.windows}')}/_generated/.keep`]: '',
		[`${repoPath('{ergoptia.linux}')}/_generated/.keep`]: ''
	});

test('the stylesheet declares light, then both dark selectors, with rgb for tints', (t) => {
	const box = tree(t, 20);
	const result = box.run(SCRIPT);
	assert.equal(result.status, 0, result.stderr);
	assert.equal(result.stdout.trim(), `[codegen-web-theme-scale] wrote ${CSS}`);
	const block = (canvas, ink, series, rgb, indent) =>
		[
			`--scale-canvas: ${canvas};`,
			`--scale-text: ${ink};`,
			`--scale-text-rgb: ${rgb.ink};`,
			'--scale-shadow-soft: #000000;',
			'--scale-on-night: #ffffff;',
			'--scale-on-night-rgb: 255, 255, 255;',
			'--scale-shadow: #000000;',
			'--scale-shadow-rgb: 0, 0, 0;',
			`--scale-x-series: ${series};`,
			`--scale-x-series-rgb: ${rgb.series};`
		]
			.map((line) => indent + line)
			.join('\n');
	const light = block(
		'#ffffff',
		'#000000',
		'#102030',
		{ ink: '0, 0, 0', series: '16, 32, 48' },
		'\t'
	);
	const dark = (indent) =>
		block(
			'#000000',
			'#ffffff',
			'#a0b0c0',
			{ ink: '255, 255, 255', series: '160, 176, 192' },
			indent
		);
	assert.equal(
		box.read(CSS),
		[
			'/* _shared/ui/_generated/theme_scale.css */',
			'',
			`/* Generated by ${repoPath('{tools.codegen}')}/app/codegen-web-theme-scale.cjs from the base hues of`,
			'   _shared/core/ui/data/web_theme_scale.toml; do not edit. */',
			'',
			`:root {\n${light}\n}`,
			'',
			"@media (prefers-color-scheme: dark) {\n\t:root:not([data-theme='light']) {",
			dark('\t\t'),
			'\t}\n}',
			'',
			`:root[data-a11y-contrast='high'],\n:root[data-theme='dark'] {\n${dark('\t')}\n}`,
			''
		].join('\n')
	);
});

test('the Windows and Linux hosts get the canvas of each appearance', (t) => {
	const box = tree(t, 20);
	assert.equal(box.run(SCRIPT).status, 0);
	const ahk = box.read(AHK);
	assert.ok(ahk.startsWith('\uFEFF; _generated/page_background.ahk\n'));
	assert.ok(ahk.includes('PageBackgroundOf(Dark) {\n\treturn Dark ? "0x000000" : "0xffffff"\n}'));
	assert.ok(ahk.includes('PageInkOf(Dark) {\n\treturn Dark ? "0xffffff" : "0x000000"\n}'));
	const lua = box.read(LUA);
	assert.equal(
		runLua(t, `local f = function() ${lua}\nend return f()`, 'print(M.light, M.dark)'),
		'#ffffff\t#000000\n'
	);
});

test('a missed contract stops the build before any file is written', (t) => {
	const box = tree(t, 22);
	const result = box.run(SCRIPT);
	assert.notEqual(result.status, 0);
	assert.match(result.stderr, /misses its contracts:\n {2}light text on canvas: 21\.00 < 22/);
	assert.match(result.stderr, /dark text on canvas: 21\.00 < 22/);
	for (const file of [CSS, AHK, LUA]) assert.equal(box.exists(file), false, file);
});

test('readSource parses the committed scale, and requiring writes nothing', (t) => {
	const box = tree(t, 20);
	const module = box.require(SCRIPT);
	assert.equal(module.readSource().role[0].name, 'canvas');
	assert.equal(box.exists(CSS), false);
});
