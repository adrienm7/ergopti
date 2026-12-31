// tools/lib/features/guide_places.cjs

/**
 * ==============================================================================
 * MODULE: Guide Places
 * DESCRIPTION:
 * Where a person finds something in the app, on one system and in one language:
 * the exact words of the menus or of the settings, from the first menu down. The
 * guides name an entry by its id, so a renamed button changes every guide and one
 * that is gone stops the build.
 *
 * FEATURES & RATIONALE:
 * 1. The way to an entry is read in the menu manifest, the one the menus are drawn
 *    from, with the rows each system lacks taken out.
 * 2. An entry of a section nobody opens by itself (a row a program places) has no
 *    way that can be written: the guide must name the group above it.
 * ==============================================================================
 */

'use strict';

const { fillText } = require('../product/products.cjs');

/** The groups of the menu whose section bears another name. */
const SECTION_OF = Object.freeze({ keyboard_layout: 'layout_menu' });
/** How the name of a group becomes the name of its section. */
const SECTION_ENDINGS = Object.freeze(['', '_menu', '_group']);
/** The groups the driver names itself, which the first menu gives without a text. */
const TITLE_OF = Object.freeze({ llm: 'menu.llm.title' });
const ROOT = 'top_level';

/** The section a group opens, null when it has none of its own. */
function sectionOf(menu, id) {
	if (SECTION_OF[id]) return SECTION_OF[id];
	return (
		SECTION_ENDINGS.map((ending) => id + ending).find((name) => Array.isArray(menu[name])) ?? null
	);
}

/** Whether a system draws a row; a gray one is there, and says why it cannot be used. */
const isDrawn = (row, driver) => !row.platforms || row.platforms.includes(driver);

/** The rows below a row: the section it opens, what it includes, or its own rows. */
function rowsBelow(menu, row) {
	if (row.type === 'include') return menu[row.section] ?? [];
	const section = row.id === undefined || row.type === 'command' ? null : sectionOf(menu, row.id);
	return [...(row.rows ?? []), ...(section ? menu[section] : [])];
}

/**
 * Keeps the way to an entry. One that several menus show (« restore the recommended values »)
 * has no way of its own: only « group/entry » says which.
 */
function addWay(ids, id, way) {
	const above = way.at(-2);
	if (above) ids.set(`${above.id}/${id}`, way);
	const known = ids.get(id);
	const isSame = known === undefined || known?.at(-2) === above;
	ids.set(id, isSame ? (known ?? way) : null);
}

/**
 * Every place of the menus on one system.
 * @param {object} menu The menu manifest.
 * @param {string} driver The driver of the system.
 * @returns {{ids: Map<string, object[]>, settings: Map<string, object[]>}} The rows from the
 *   first menu to the entry, by its id, by « group/id » and by the setting it writes; null for
 *   an id that several menus show.
 */
function menuPlaces(menu, driver) {
	const [ids, settings] = [new Map(), new Map()];
	const queue = [{ rows: menu[ROOT], way: [] }];
	const opened = new Set();
	while (queue.length > 0) {
		const { rows, way } = queue.shift();
		if (opened.has(rows)) continue;
		opened.add(rows);
		for (const given of rows.filter((one) => isDrawn(one, driver))) {
			const row = TITLE_OF[given.id] ? { ...given, i18n: TITLE_OF[given.id] } : given;
			const here = row.i18n ? [...way, row] : way;
			if (row.id && row.i18n) addWay(ids, row.id, here);
			if (row.path && !settings.has(row.path)) settings.set(row.path, here);
			queue.push({ rows: rowsBelow(menu, row), way: here });
		}
	}
	return { ids, settings };
}

/** The words of a way in one language, each as the menu shows it. */
const wordsOf = (way, texts, plainLabel) =>
	way.map((row) => {
		if (texts[row.i18n] === undefined) throw new Error(`no text « ${row.i18n} »`);
		return plainLabel(fillText(texts[row.i18n]));
	});

module.exports = Object.freeze({ menuPlaces, wordsOf });
