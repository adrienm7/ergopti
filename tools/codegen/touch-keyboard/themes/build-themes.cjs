// tools/codegen/touch-keyboard/themes/build-themes.cjs

/**
 * ==============================================================================
 * MODULE: Ready-Made Themes
 * DESCRIPTION:
 * Writes the ready-made themes of the drawn keyboards (themes.json) and the picture
 * of each (scenes/) from theme-designs.cjs.
 *
 * FEATURES & RATIONALE:
 * 1. No image file: a picture is a short text that each system draws once at the size
 *    of its screen, so a hundred themes need no download and look sharp everywhere.
 * 2. A color that would not read is moved here until it does; the applications
 *    receive colors that read at AAA as they stand.
 *
 * USAGE:  node build-themes.cjs [--check]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const prettier = require('prettier');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { contrast } = require('../../../lib/colors/oklch.cjs');
const { Brush } = require('./brush.cjs');
const { hexOf, mix } = require('./paths.cjs');
const { HEIGHTS, PART, groundOf } = require('./scene-text.cjs');
const { COLORS, GROUPS, HUES, PALETTES, PICTURES } = require('./theme-designs.cjs');

const CATALOG = repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common');
const THEMES = path.join(CATALOG, 'themes.json');
const SCENES = path.join(CATALOG, 'scenes');
const { contrast: LEAST } = require(path.join(CATALOG, 'look.json'));
const COMMENT =
	'Written by build-themes.cjs: change theme-designs.cjs, then run it. Each theme names the six colors a person chooses; every other one is derived from them (look.json, contrast). top is the background above the keys and back below them. strong gives every key a border that contrasts. scene names its picture (scenes/), effect what moves over it, night the theme worn at night, season the days it is for, palette whose colors they are, and wears the settings put on with it. A theme reads at 7:1 as it stands.';
/** A little more than the contrast asked, since a system may round a color its own way. */
const MARGIN = 0.1;
/** How far a color moves at each try, from 0 to 1. */
const STEP = 0.02;
/** What a theme has when its design says nothing. */
const USUAL = Object.freeze({
	strong: false,
	scene: '',
	effect: '',
	night: '',
	season: '',
	palette: '',
	wears: []
});

/** How much of black or of white a key over a picture takes. */
const DEEPER = 0.35;

const DRAWN = Object.assign(
	{},
	...['sky', 'nature', 'plants', 'materials', 'feasts', 'parties', 'sports', 'retro', 'shapes'].map(
		(name) => require(`./${name}.cjs`).scenes
	)
);

/** The color moved toward black or white, whichever is farther from the other one, until both contrast. */
function moved(color, other, least) {
	const [dark, light] = ['#000000', '#ffffff'];
	const to = contrast(other, dark) > contrast(other, light) ? dark : light;
	for (let t = 0; t < 1; t += STEP) {
		const tried = mix(color, to, t);
		if (contrast(tried, other) >= least + MARGIN) return tried;
	}
	return to;
}

/** A theme whose colors read, with everything its design leaves out. */
function theme(id, name, en, group, colors, more = {}) {
	const { ink } = colors;
	const key = moved(colors.key, ink, LEAST.text);
	return {
		id,
		name,
		en,
		group,
		top: moved(colors.top, ink, LEAST.text),
		back: moved(colors.back, ink, LEAST.text),
		key,
		ink,
		accent: moved(colors.accent, key, LEAST.sign),
		...USUAL,
		...more
	};
}

/** #rrggbb of a hue, a saturation and a lightness. */
function hsl(hue, saturation, light) {
	const reach = saturation * Math.min(light, 1 - light);
	return hexOf(
		[0, 8, 4].map((n) => {
			const k = (n + hue / 30) % 12;
			return 255 * (light - reach * Math.max(-1, Math.min(k - 3, 9 - k, 1)));
		})
	);
}

/** The dark and the light theme of one hue. */
function single([id, name, en, hue]) {
	const tone = (saturation, light) => hsl(hue ?? 0, hue === null ? 0 : saturation, light);
	const dark = {
		top: tone(0.62, 0.2),
		back: tone(0.62, 0.15),
		key: tone(0.5, 0.27),
		ink: tone(0.6, 0.97),
		accent: tone(0.85, 0.77)
	};
	const light = {
		top: tone(0.6, 0.93),
		back: tone(0.55, 0.87),
		key: tone(0.5, 0.985),
		ink: tone(0.55, 0.12),
		accent: tone(0.75, 0.29)
	};
	return [
		theme(`single_${id}`, name, en, 'single', dark),
		theme(`single_${id}_light`, `${name}, clair`, `${en}, light`, 'single', light)
	];
}

/** The two pictures of a scene, as the applications read them. */
function drawn(scene, seed) {
	return HEIGHTS.map((height) => {
		const brush = new Brush(height, seed);
		DRAWN[scene](brush);
		return brush.ops.join('\n');
	}).join(PART);
}

/**
 * Everything this script writes.
 * @returns {{themes: object, scenes: Map<string, string>}} The content of themes.json, and each picture by its name.
 */
function build() {
	const scenes = new Map(PICTURES.map(([scene, seed]) => [scene, drawn(scene, seed)]));
	for (const name of Object.keys(DRAWN))
		if (!scenes.has(name)) throw new Error(`no theme wears the scene ${name}`);
	const colored = COLORS.map(([id, name, en, group, top, back, key, ink, accent, more]) =>
		theme(id, name, en, group, { top, back, key, ink, accent }, more)
	);
	const taken = new Set(colored.map(({ id }) => id));
	const pictured = PICTURES.map(([scene, , name, en, group, key, ink, accent, more]) => {
		const [top, back] = groundOf(scenes.get(scene));
		const id = taken.has(scene) ? `scene_${scene}` : scene;
		// Over a picture a key is told from it by its color: farther from the letters, it hides less for them to read.
		const [dark, light] = ['#000000', '#ffffff'];
		const away = contrast(ink, dark) > contrast(ink, light) ? dark : light;
		const colors = { top, back, key: mix(key, away, DEEPER), ink, accent };
		return theme(id, name, en, group, colors, { ...more, scene });
	});
	const ready = [...colored, ...pictured, ...HUES.flatMap(single)];
	return {
		themes: {
			_comment: COMMENT,
			groups: GROUPS.map(([id, name, en]) => ({ id, name, en })),
			palettes: PALETTES,
			ready
		},
		scenes
	};
}

/** The files with their content. */
async function files() {
	const { themes, scenes } = build();
	const options = await prettier.resolveConfig(THEMES);
	const json = await prettier.format(JSON.stringify(themes), { ...options, filepath: THEMES });
	return new Map([
		[THEMES, json],
		...[...scenes].map(([name, text]) => [path.join(SCENES, `${name}.txt`), `${text}\n`])
	]);
}

/** Writes the files, or only says which one differs. */
async function main() {
	const all = await files();
	const isCheck = process.argv.includes('--check');
	const strangers = fs.existsSync(SCENES)
		? fs.readdirSync(SCENES).filter((name) => !all.has(path.join(SCENES, name)))
		: [];
	if (isCheck) {
		const old = [...all].filter(
			([file, text]) => !fs.existsSync(file) || fs.readFileSync(file, 'utf8') !== text
		);
		const wrong = [...old.map(([file]) => path.basename(file)), ...strangers];
		if (wrong.length) throw new Error(`run build-themes.cjs: ${wrong.join(', ')}`);
		return;
	}
	fs.mkdirSync(SCENES, { recursive: true });
	for (const name of strangers) fs.rmSync(path.join(SCENES, name));
	for (const [file, text] of all) fs.writeFileSync(file, text);
	console.log(`${all.size - 1} pictures and themes.json written.`);
}

if (require.main === module)
	main().catch((error) => {
		console.error(error.message);
		process.exit(1);
	});

module.exports = { build, files };
