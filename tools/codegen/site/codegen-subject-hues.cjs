// tools/codegen/site/codegen-subject-hues.cjs

/**
 * ==============================================================================
 * MODULE: Subject Hues Codegen
 * DESCRIPTION:
 * Derives, from the one hue _shared/core/ui/data/subject_hues.toml gives each
 * subject of the dashboards and the analyser, every colour its tab, its answer
 * block, its charts and its links use, and writes them as plain hex custom
 * properties into _shared/ui/_generated/subject_hues.css.
 *
 * FEATURES & RATIONALE:
 * 1. A `.subject-<hue>` class carries the properties, so one component is
 *    written once and wears the hue of whichever subject holds it.
 * 2. Text is solved for its contrast, not typed: 7:1 on the grounds of
 *    web_theme_scale.toml and on the answer block, 3:1 for marks and edges.
 *    A ground too light for white text at 7:1 declares itself `large`: its
 *    sheet makes every text of the block large, and
 *    app-windows-accessibility.playwright.cjs measures it on the drawn page.
 * 3. Fail fast: a missed contrast, a hue twice in a window, or two neighbour
 *    tabs a colour-blind reader confuses stop the build.
 *
 * USAGE:  node {tools.codegen}/site/codegen-subject-hues.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const toml = require('smol-toml');
const { shared } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { contrast, oklchToHex } = require('../../lib/colors/oklch.cjs');
const { smallestDistance } = require('../../lib/colors/colour-vision.cjs');
const themeScale = require('../app/codegen-web-theme-scale.cjs');

const SOURCE = shared('core', 'ui', 'data', 'subject_hues.toml');
const TARGET = shared('ui', '_generated', 'subject_hues.css');
const APPEARANCES = ['light', 'dark'];
const INKS = ['light', 'dark', 'plain', 'large'];
const AAA = 7;
const AAA_LARGE = 4.5;
const MARK = 3;
// Above the contract, so that the rounding to 8 bits never falls under it.
const MARGIN = 0.15;
// smallestDistance() below which two neighbour tabs could be confused.
const NEIGHBOURS = 8;
const SOLVE_STEPS = 24;
const BLACK_TEXT = [0.16, 0.01];
// The tints of a keyboard map, from the least to the most used.
const HEAT = {
	light: [0.955, 0.92, 0.885, 0.845, 0.805, 0.76],
	dark: [0.325, 0.343, 0.361, 0.378, 0.394, 0.41]
};
const HEAT_CHROMA = [0.018, 0.04, 0.062, 0.084, 0.106, 0.128];

/** Reads and parses the hue table. */
function readSource() {
	return toml.parse(fs.readFileSync(SOURCE, 'utf8'));
}

/**
 * The colour of a hue that meets a contrast on every ground, as close to them
 * as it may be: the lightness is solved, the chroma kept.
 * @param {number} hue
 * @param {number} chroma
 * @param {number} ratio
 * @param {string[]} grounds
 * @returns {string} #rrggbb
 */
function solved(hue, chroma, ratio, grounds) {
	const worst = (hex) => Math.min(...grounds.map((ground) => contrast(hex, ground)));
	const target = ratio + MARGIN;
	// Toward black or toward white, whichever these grounds leave more room to.
	const end = worst('#000000') >= worst('#ffffff') ? 0 : 1;
	if (worst(oklchToHex(end, 0, hue)) < target)
		throw new Error(`no colour of hue ${hue} reaches ${target}:1 on ${grounds.join(', ')}`);
	let far = end;
	let near = 1 - end;
	for (let step = 0; step < SOLVE_STEPS; step++) {
		const middle = (far + near) / 2;
		if (worst(oklchToHex(middle, chroma, hue)) >= target) far = middle;
		else near = middle;
	}
	return oklchToHex(far, chroma, hue);
}

/** The text and mark colours of an answer block. */
function blockInks(look, block, ink) {
	const white = '#ffffff';
	const black = oklchToHex(...BLACK_TEXT, look.hue);
	const main = ink === 'light' || ink === 'large' ? white : black;
	const edges = {
		'block-line': solved(look.hue, 0.09 * look.chroma, 2.2, [block]),
		'block-edge': solved(look.hue, 0.08 * look.chroma, MARK, [block])
	};
	if (ink === 'plain' || ink === 'large')
		return { 'block-ink': main, 'block-muted': main, 'block-mark': main, ...edges };
	return {
		'block-ink': main,
		'block-muted': solved(look.hue, 0.012 * look.chroma, AAA, [block]),
		'block-mark': solved(look.hue, 0.07 * look.chroma, AAA, [block]),
		...edges
	};
}

/**
 * Every property of one hue in one appearance.
 * @param {object} look A [hue.<name>] table.
 * @param {string} appearance light or dark.
 * @param {Record<string, string>} scale The window greys of that appearance.
 * @returns {Record<string, string>} property -> #rrggbb
 */
function subjectColours(look, appearance, scale) {
	const light = appearance === 'light';
	const { hue, chroma } = look;
	const block = oklchToHex(look[appearance][0], look[appearance][1], hue);
	const tint = light ? oklchToHex(0.905, 0.05 * chroma, hue) : oklchToHex(0.36, 0.06 * chroma, hue);
	const grounds = [scale.page, scale.card, scale.inset, tint];
	return {
		block,
		...blockInks(look, block, look.ink[APPEARANCES.indexOf(appearance)]),
		tint,
		accent: solved(hue, 0.17 * chroma, AAA, grounds),
		mark: solved(hue, 0.17 * chroma, light ? 3.4 : 5, [scale.card]),
		second: solved(hue, 0.09 * chroma, MARK, [scale.card]),
		...Object.fromEntries(
			HEAT[appearance].map((lightness, i) => [
				`heat-${i}`,
				oklchToHex(lightness, HEAT_CHROMA[i] * chroma, hue)
			])
		)
	};
}

/** The contracts one hue misses, one line each. */
function missedContracts(name, look, appearance, colours, scale) {
	const ink = look.ink[APPEARANCES.indexOf(appearance)];
	if (!INKS.includes(ink)) throw new Error(`subject_hues.toml: ${name} has unknown ink "${ink}"`);
	const onBlock = ink === 'large' ? AAA_LARGE : AAA;
	const heat = HEAT[appearance].map((_, i) => colours[`heat-${i}`]);
	const checks = [
		...['block-ink', 'block-muted', 'block-mark'].map((fore) => [fore, colours.block, onBlock]),
		['block-edge', colours.block, MARK],
		['accent', scale.page, AAA],
		['accent', scale.card, AAA],
		['accent', scale.inset, AAA],
		['accent', colours.tint, AAA],
		['mark', scale.card, MARK],
		['second', scale.card, MARK]
	].map(([fore, ground, min]) => [fore, contrast(colours[fore], ground), min]);
	for (const [i, ground] of [colours.tint, ...heat].entries())
		checks.push([`text on tint ${i}`, contrast(scale.text, ground), AAA]);
	return checks
		.filter(([, ratio, min]) => ratio < min)
		.map(([what, ratio, min]) => `${name} ${appearance} ${what}: ${ratio.toFixed(2)} < ${min}`);
}

/**
 * Derives the whole table.
 * @param {object} source The parsed TOML.
 * @returns {{colours: object, failures: string[]}} appearance -> hue -> property.
 */
function buildSubjects(source) {
	const scale = themeScale.buildScale(themeScale.readSource());
	const colours = { light: {}, dark: {} };
	const failures = [];
	for (const appearance of APPEARANCES)
		for (const [name, look] of Object.entries(source.hue)) {
			const own = subjectColours(look, appearance, scale[appearance]);
			colours[appearance][name] = own;
			failures.push(...missedContracts(name, look, appearance, own, scale[appearance]));
		}
	for (const [window, tabs] of Object.entries(source.tabs)) {
		const hues = Object.values(tabs);
		for (const hue of hues)
			if (!source.hue[hue]) throw new Error(`subject_hues.toml: ${window} names no hue "${hue}"`);
		if (new Set(hues).size !== hues.length) failures.push(`${window} uses a hue twice`);
		for (let i = 1; i < hues.length; i++)
			for (const appearance of APPEARANCES) {
				const [a, b] = [hues[i - 1], hues[i]].map((hue) => colours[appearance][hue].block);
				const { vision, distance } = smallestDistance(a, b);
				if (distance < NEIGHBOURS)
					failures.push(
						`${window} ${appearance}: ${hues[i - 1]} and ${hues[i]} are ${distance.toFixed(1)} apart (${vision})`
					);
			}
	}
	return { colours, failures };
}

/** The rules of one appearance, one class per hue. */
function rules(hues, indent) {
	return Object.entries(hues)
		.map(
			([name, colours]) =>
				`${indent}.subject-${name} {\n${Object.entries(colours)
					.map(([property, hex]) => `${indent}\t--subject-${property}: ${hex};`)
					.join('\n')}\n${indent}}`
		)
		.join('\n\n');
}

/** The dark rules under a chosen appearance: same classes, below the root. */
const chosen = (hues) =>
	rules(hues, '').replace(
		/^\.subject-[a-z]+/gm,
		(name) => `:root[data-theme='dark'] ${name},\n:root[data-a11y-contrast='high'] ${name}`
	);

/** The stylesheet text. */
function render({ light, dark }) {
	const own = path.relative(path.dirname(shared()), TARGET).split(path.sep).join('/');
	return [
		`/* ${own} */`,
		'',
		`/* Generated by ${repoPaths.rel('tools.codegen', 'site', path.basename(__filename))} from`,
		'   _shared/core/ui/data/subject_hues.toml; do not edit. */',
		'',
		rules(light, ''),
		'',
		'@media (prefers-color-scheme: dark) {',
		rules(dark, '\t').replace(/^\t\.subject-/gm, "\t:root:not([data-theme='light']) .subject-"),
		'}',
		'',
		chosen(dark),
		''
	].join('\n');
}

function main() {
	const { colours, failures } = buildSubjects(readSource());
	if (failures.length)
		throw new Error(`the subject hues miss their contracts:\n  ${failures.join('\n  ')}`);
	fs.writeFileSync(TARGET, render(colours), 'utf8');
	console.log(`[codegen-subject-hues] wrote ${path.relative(repoPaths.REPO_ROOT, TARGET)}`);
}

if (require.main === module) main();

module.exports = { readSource, buildSubjects, render, TARGET };
