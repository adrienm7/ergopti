// tools/codegen/app/codegen-web-theme-scale.cjs

/**
 * ==============================================================================
 * MODULE: Web Theme Scale Codegen
 * DESCRIPTION:
 * Derives the app windows' colour scale from the base hues and lightness
 * steps of _shared/core/ui/data/web_theme_scale.toml and writes it as plain
 * hex custom properties into _shared/ui/_generated/theme_scale.css, light
 * first, then the dark appearance in the selectors theme.css flips on.
 *
 * WHY THIS EXISTS:
 * Skill quality-bar asks for one or two base hues from which every shade is
 * derived, AAA for any hue. The oldest WebViews the app supports know neither
 * oklch() nor color-mix(), so the derivation runs here, at build, from the
 * same tokens, instead of in the browser or by hand.
 *
 * FEATURES & RATIONALE:
 * 1. Fail fast: a role, family or contract that does not resolve, or a
 *    contrast below its contract for the configured hues, stops the build.
 * 2. Pure core: `buildScale()` and `contractFailures()` take the parsed source
 *    (hues overridable), so the hue-sweep test runs the generator's own code.
 * 3. A category (red, teal, ...) is one hue in the source; its series, title,
 *    ink and deep fill come from the shared steps, and its contracts are
 *    measured on the tint a page lays under the text, as the eye sees it.
 * 4. A palette validated as a set (the charts') is copied, not derived; its
 *    contracts are measured like the others.
 *
 * The Windows host paints a window before its page answers: the canvas of both
 * appearances also goes into windows/_generated/page_background.ahk, so that
 * first colour is the page's own.
 *
 * USAGE:  node {tools.codegen}/app/codegen-web-theme-scale.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const toml = require('smol-toml');
const { shared } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { oklchToHex, contrast, channels, veiled } = require('../../lib/colors/oklch.cjs');

const SOURCE = shared('core', 'ui', 'data', 'web_theme_scale.toml');
const TARGET = shared('ui', '_generated', 'theme_scale.css');
const AHK_TARGET = repoPaths.abs('ergoptia.windows', '_generated', 'page_background.ahk');
const GENERATOR = repoPaths.rel('tools.codegen', 'app', path.basename(__filename));
const LUA_TARGET = repoPaths.abs('ergoptia.linux', '_generated', 'page_canvas.lua');
const APPEARANCES = ['light', 'dark'];
const HEX = /^#[0-9a-f]{6}$/;

/** Reads and parses the scale source. */
function readSource() {
	return toml.parse(fs.readFileSync(SOURCE, 'utf8'));
}

/** The hue and chroma of each family. */
function families(source) {
	const { base, status } = source;
	return {
		accent: { hue: base.accent_hue, chroma: base.accent_chroma },
		neutral: { hue: base.neutral_hue, chroma: base.neutral_chroma },
		ok: { hue: status.ok_hue, chroma: status.chroma },
		fail: { hue: status.fail_hue, chroma: status.chroma }
	};
}

/**
 * Derives every role's hex in both appearances.
 * @param {object} source The parsed TOML.
 * @param {{accent_hue?: number, neutral_hue?: number}} [hues] Base hue overrides.
 * @returns {Record<string, Record<string, string>>} appearance -> role -> #rrggbb
 */
function buildScale(source, hues = {}) {
	const family = families({ ...source, base: { ...source.base, ...hues } });
	const scale = { light: {}, dark: {} };
	for (const role of source.role) {
		const f = family[role.family];
		if (!f)
			throw new Error(
				`web_theme_scale.toml: role "${role.name}" has unknown family "${role.family}"`
			);
		for (const appearance of APPEARANCES) {
			const [lightness, share] = role[appearance];
			scale[appearance][role.name] = oklchToHex(lightness, f.chroma * share, f.hue);
		}
	}
	for (const [category, hue] of Object.entries(source.categories.hue))
		for (const [step, look] of Object.entries(source.categories.steps))
			for (const appearance of APPEARANCES) {
				const [lightness, chroma] = look[appearance];
				const share = source.categories.share[category] ?? 1;
				scale[appearance][`${category}-${step}`] = oklchToHex(lightness, chroma * share, hue);
			}
	for (const [name, pair] of Object.entries(source.fixed)) {
		if (pair.length !== APPEARANCES.length || !pair.every((hex) => HEX.test(hex)))
			throw new Error(`web_theme_scale.toml: fixed "${name}" needs a light and a dark #rrggbb`);
		APPEARANCES.forEach((appearance, index) => {
			scale[appearance][name] = pair[index];
		});
	}
	return scale;
}

/** Every contract as a pair of role names, the categories' ones spelled out. */
function* contracts(source) {
	for (const { fore, back, min } of source.contract)
		for (const ground of back) yield { fore, back: ground, min };
	for (const category of Object.keys(source.categories.hue))
		for (const { fore, back, min, veil } of source.categories.contract)
			for (const ground of back)
				yield {
					fore: `${category}-${fore}`,
					back: ground,
					min,
					veil: { of: `${category}-series`, share: veil }
				};
}

/**
 * The contracts a scale misses, one line each.
 * @param {object} source The parsed TOML.
 * @param {Record<string, Record<string, string>>} scale A buildScale() result.
 * @returns {string[]}
 */
function contractFailures(source, scale) {
	const failures = [];
	APPEARANCES.forEach((appearance, index) => {
		const roles = scale[appearance];
		for (const { fore, back, min, veil } of contracts(source)) {
			if (!roles[fore] || !roles[back])
				throw new Error(`web_theme_scale.toml: contract ${fore}/${back} names no role`);
			const ground = veil ? veiled(roles[veil.of], roles[back], veil.share[index]) : roles[back];
			const ratio = contrast(roles[fore], ground);
			if (ratio < min)
				failures.push(`${appearance} ${fore} on ${back}: ${ratio.toFixed(2)} < ${min}`);
		}
	});
	return failures;
}

/** The roles whose channels are written too, for a page's translucent tints and the charts. */
const TINTED = /^(text|on-night|shadow)$|-series$/;

/**
 * The custom properties of one appearance, one per line. A tinted role also
 * gets « --scale-<role>-rgb: r, g, b », since no floor engine can derive a
 * translucent colour from a hex value.
 */
function properties(roles, indent) {
	return Object.entries(roles)
		.flatMap(([name, hex]) => [
			`${indent}--scale-${name}: ${hex};`,
			...(TINTED.test(name) ? [`${indent}--scale-${name}-rgb: ${channels(hex).join(', ')};`] : [])
		])
		.join('\n');
}

/** The stylesheet text of a scale. */
function render(scale) {
	// The header names the file from the shared tree's parent, as its siblings do.
	const own = path.relative(path.dirname(shared()), TARGET).split(path.sep).join('/');
	const generator = repoPaths.rel('tools.codegen', 'app', path.basename(__filename));
	return [
		`/* ${own} */`,
		'',
		`/* Generated by ${generator} from the base hues of`,
		'   _shared/core/ui/data/web_theme_scale.toml; do not edit. */',
		'',
		`:root {\n${properties(scale.light, '\t')}\n}`,
		'',
		"@media (prefers-color-scheme: dark) {\n\t:root:not([data-theme='light']) {",
		properties(scale.dark, '\t\t'),
		'\t}\n}',
		'',
		`:root[data-a11y-contrast='high'],\n:root[data-theme='dark'] {\n${properties(scale.dark, '\t')}\n}`,
		''
	].join('\n');
}

/** The AutoHotkey text of the pages' canvas and text; its BOM is what AHK sources carry. */
function renderAhk(scale) {
	const colour = (appearance, role) => `"0x${scale[appearance][role].slice(1)}"`;
	const pick = (role) => `\treturn Dark ? ${colour('dark', role)} : ${colour('light', role)}`;
	return [
		'\uFEFF; _generated/page_background.ahk',
		'; AUTO-GENERATED from _shared/core/ui/data/web_theme_scale.toml.',
		'; DO NOT EDIT BY HAND: run `npm run gen` to refresh.',
		'#Requires AutoHotkey v2.0',
		'',
		"; The canvas of the app's pages, as Gui.BackColor takes it.",
		'; @param {Boolean} Dark The appearance.',
		'; @returns {String} "0xRRGGBB".',
		'PageBackgroundOf(Dark) {',
		pick('canvas'),
		'}',
		'',
		"; The text of the app's pages, for a label Windows draws beside one.",
		'; @param {Boolean} Dark The appearance.',
		'; @returns {String} "0xRRGGBB".',
		'PageInkOf(Dark) {',
		pick('text'),
		'}',
		''
	].join('\n');
}

/** The Lua table of the pages' canvas, for the Linux windows. */
function renderLua(scale) {
	return [
		'--- _generated/page_canvas.lua',
		'',
		`--- Generated by ${GENERATOR}; do not edit.`,
		'--- Source: _shared/core/ui/data/web_theme_scale.toml.',
		"--- The canvas of the app's pages in each appearance.",
		`return { light = "${scale.light.canvas}", dark = "${scale.dark.canvas}" }`,
		''
	].join('\n');
}

function main() {
	const source = readSource();
	const scale = buildScale(source);
	const failures = contractFailures(source, scale);
	if (failures.length)
		throw new Error(`web theme scale misses its contracts:\n  ${failures.join('\n  ')}`);
	fs.mkdirSync(path.dirname(TARGET), { recursive: true });
	fs.writeFileSync(TARGET, render(scale), 'utf8');
	fs.writeFileSync(AHK_TARGET, renderAhk(scale), 'utf8');
	fs.writeFileSync(LUA_TARGET, renderLua(scale), 'utf8');
	console.log(`[codegen-web-theme-scale] wrote ${path.relative(repoPaths.REPO_ROOT, TARGET)}`);
}

if (require.main === module) main();

module.exports = { readSource, buildScale, contractFailures };
