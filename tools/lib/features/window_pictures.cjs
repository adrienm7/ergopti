// tools/lib/features/window_pictures.cjs

/**
 * ==============================================================================
 * MODULE: Window Pictures
 * DESCRIPTION:
 * Which windows of the app the guides show, and the file of each picture: what the
 * script that draws them, the pages of the site and the gate agree on.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const { fillText, textPlaceholders } = require('../product/products.cjs');
const { WINDOWS } = require('../../test/browser/app-windows-fixtures.cjs');
const { sizeOf } = require('../../test/lib/app-window-visit.cjs');
const { plainLabel } = require('./user-features.cjs');

const LANGUAGES = Object.freeze(['en', 'fr']);
const THEMES = Object.freeze(['light', 'dark']);
const FOLDER = repoPaths.abs('site_img', 'windows');

/** The picture of a window, in one language and one theme. */
const pictureFile = (window, language, theme) =>
	path.join(FOLDER, `${window}-${language}-${theme}.webp`);

/**
 * The windows each feature shows: those it opens and a fixture can fill.
 * @param {{data: {features: object[]}}[]} files The user-features.json files, read.
 * @returns {Map<string, string[]>} By feature id; a feature without one is left out.
 */
function windowsOf(files) {
	const filled = new Set(WINDOWS.map(({ id }) => id));
	return new Map(
		files
			.flatMap(({ data }) => data.features)
			.map(({ id, covers }) => [id, (covers?.windows ?? []).filter((name) => filled.has(name))])
			.filter(([, windows]) => windows.length > 0)
	);
}

/**
 * The windows a feature shows, as the site needs them.
 * @param {object} all What readAll() gives.
 * @returns {Map<string, {window: string, title: object, width: number, height: number}[]>}
 *   By feature id, the title by language.
 * @throws {Error} When a window has no title in the locales.
 */
function shownWindows({ files, sources }) {
	const names = textPlaceholders();
	const titled = (window) => {
		const key = sources.owned.titles[window];
		const title = Object.fromEntries(
			LANGUAGES.map((language) => {
				const words = sources.locales[language][key];
				if (!words) throw new Error(`window pictures: ${window} has no ${language} title`);
				return [language, plainLabel(fillText(words, names))];
			})
		);
		return { window, title, ...sizeOf(WINDOWS.find(({ id }) => id === window)) };
	};
	return new Map([...windowsOf(files)].map(([id, windows]) => [id, windows.map(titled)]));
}

/**
 * What is wrong with the pictures on disk.
 * @param {string[]} windows Every window a guide shows.
 * @param {string[]} [present] The names of the files of the folder.
 * @returns {string[]} One line per picture that is missing or that no guide shows.
 */
function pictureProblems(windows, present = fs.readdirSync(FOLDER)) {
	const wanted = new Set(
		windows.flatMap((window) =>
			LANGUAGES.flatMap((language) =>
				THEMES.map((theme) => path.basename(pictureFile(window, language, theme)))
			)
		)
	);
	return [
		...[...wanted]
			.filter((name) => !present.includes(name))
			.map((name) => `${name} is missing: run npm run pictures:windows`),
		...present
			.filter((name) => !wanted.has(name))
			.map((name) => `${name} is shown by no guide: remove it`)
	];
}

module.exports = Object.freeze({
	FOLDER,
	LANGUAGES,
	THEMES,
	pictureFile,
	pictureProblems,
	shownWindows,
	windowsOf
});
