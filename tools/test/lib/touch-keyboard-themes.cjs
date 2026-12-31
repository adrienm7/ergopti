// tools/test/lib/touch-keyboard-themes.cjs

/**
 * ==============================================================================
 * MODULE: Themes Of The Phone Keyboard, Checks
 * DESCRIPTION:
 * Holds each ready-made theme to AAA over the darkest and the brightest point of
 * its picture, its settings and its picture to what a phone knows, and the files
 * to the designs they are written from.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { contrast } = require('../../lib/colors/oklch.cjs');

const DESIGNS = ['tools', 'codegen', 'touch-keyboard', 'themes'];
const sceneText = require(repoPaths.abs(...DESIGNS, 'scene-text.cjs'));
const { build } = require(repoPaths.abs(...DESIGNS, 'build-themes.cjs'));

const SCENES = repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/scenes');
/** Above this, in percent, the keys would hide the picture they stand on. */
const MOST_OPAQUE = 90;

/** Whether a theme may put on a setting written « id=value ». */
function settingsJudge(data) {
	const rows = Object.values(JSON.parse(data('settings/pages.json')).pages)
		.flatMap((sections) => sections.flatMap((section) => section.rows))
		.filter(({ id }) => id);
	const lists = JSON.parse(data('settings/choices.json'));
	return (worn) => {
		const [id, value] = worn.split('=');
		const row = rows.find((item) => item.id === id);
		if (row?.type === 'slider') return Number(value) >= row.min && Number(value) <= row.max;
		return Boolean(lists[row?.choices?.split('.')[1]]?.some((choice) => choice.id === value));
	};
}

/**
 * Checks themes.json and the pictures.
 * @param {(name: string) => string} data Reads a file of the shared catalog.
 */
function checkThemes(data) {
	const { contrast: least, themes: madeOfHues } = JSON.parse(data('look.json'));
	const { groups, palettes, ready } = JSON.parse(data('themes.json'));
	assert.equal(Math.round(contrast('#000000', '#ffffff')), 21, 'the contrast is that of WCAG');
	const canWear = settingsJudge(data);
	assert.equal(canWear('look=bare'), true);
	assert.equal(canWear('look=nothing') || canWear('round=9000') || canWear('nothing=1'), false);
	const scenePictures = (scene) => data(`scenes/${scene}.txt`).trimEnd().split(sceneText.PART);
	for (const theme of ready) {
		const named = `themes.json: ${theme.id}`;
		assert.ok(!madeOfHues.some(({ id }) => id === theme.id), `${named} is in look.json`);
		assert.ok(
			groups.some(({ id }) => id === theme.group),
			`${named} has no group « ${theme.group} »`
		);
		for (const on of ['key', 'top', 'back'])
			assert.ok(contrast(theme.ink, theme[on]) >= least.text, `${named}, ink on ${on}`);
		assert.ok(contrast(theme.accent, theme.key) >= least.sign, `${named}, accent`);
		assert.ok(!theme.night || ready.some(({ id }) => id === theme.night), `${named}, night`);
		assert.ok(
			!theme.palette || palettes.some(({ id }) => id === theme.palette),
			`${named}, palette`
		);
		assert.match(theme.season, /^(?:\d\d-\d\d\.\.\d\d-\d\d)?$/, `${named}, season`);
		for (const worn of theme.wears)
			assert.ok(canWear(worn), `${named} wears no setting « ${worn} »`);
		if (!theme.scene) continue;
		// Every sign reads over the darkest and the brightest point of both pictures, and the picture still shows.
		const pictures = scenePictures(theme.scene);
		assert.equal(pictures.length, sceneText.HEIGHTS.length, `${named}, pictures`);
		for (const picture of pictures) {
			const behind = sceneText.ends(picture);
			for (const [sign, need] of [
				[theme.ink, least.text],
				[theme.accent, least.sign]
			])
				assert.ok(
					sceneText.opacity(sign, theme.key, behind, need) <= MOST_OPAQUE,
					`${named}: its keys would hide its picture`
				);
		}
	}
	for (const field of ['id', 'name', 'en']) {
		const all = ready.map((theme) => theme[field]);
		assert.deepEqual(all, [...new Set(all)], `themes.json: two themes have the same ${field}`);
	}
	for (const { id } of groups)
		assert.ok(
			ready.some(({ group }) => group === id),
			`themes.json: the group ${id} is empty`
		);

	/** The themes are those of their designs. */
	const built = build();
	assert.deepEqual(JSON.parse(data('themes.json')), built.themes, 'run build-themes.cjs');
	assert.deepEqual(
		fs.readdirSync(SCENES).sort(),
		[...built.scenes.keys()].map((name) => `${name}.txt`).sort(),
		'run build-themes.cjs'
	);
	for (const [name, text] of built.scenes)
		assert.equal(data(`scenes/${name}.txt`), `${text}\n`, `${name}: run build-themes.cjs`);
}

/** A picture no phone could draw is refused, and the reading of its spots is that of a known case. */
for (const wrong of ['X', 'F M0 0L5', 'U sun 0 0 100 0', 'D sun\nC ffffff 100', 'C fff 100'])
	assert.throws(() => sceneText.parse(wrong), undefined, `a picture may hold « ${wrong} »`);
assert.deepEqual(sceneText.ends('C 000000 100\nB\nC ffffff 50\nO 5 5 2'), ['#000000', '#808080']);
assert.equal(sceneText.opacity('#ffffff', '#000000', ['#000000', '#ffffff'], 21), 100);
assert.throws(() => sceneText.opacity('#777777', '#000000', ['#000000'], 7));

module.exports = { checkThemes };
