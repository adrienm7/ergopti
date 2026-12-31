// apps/ergoptia/src/ios/tools/settings-pages.mjs

/**
 * ==============================================================================
 * MODULE: iOS Pages Of Settings
 * DESCRIPTION:
 * Puts the rows of iOS (data/settings.toml) at their places on the pages both
 * phones share, and refuses what would show on a phone as a page that is empty:
 * a place without its row, a row without a place, a condition nobody can change.
 * ==============================================================================
 */

import { isSound } from './sound-row.mjs';

/** The layout in use, which a condition may name although it is chosen on a page of its own. */
const LAYOUT = 'layout';
/** The group of the rows that no page shows. */
const LISTS = 'lists';

/** A condition and those it asks for besides, one after the other. */
const conditions = (when) => {
	if (!when) return [];
	const { and, ...own } = when;
	return [own, ...conditions(and)];
};

/** What a row waits for, as the keyboard reads it. That on a setting iOS lacks is that of its default, which holds. */
function known(all, ids) {
	const [first, ...others] = all.filter(({ id }) => id === LAYOUT || ids.has(id));
	return first && { ...first, ...(others.length && { and: others }) };
}

/**
 * The rows of iOS that stand at the place of a shared one: itself, or what [fills] says of a slot. A row that is
 * alone there without a name takes that of the place. What iOS lacks of a slot comes after them.
 */
function standing(row, { nameOf, own, pool, used }) {
	const place = nameOf(row);
	if (row.type === 'missing') return [{ ...row, id: place }];
	// The first of the rows of a slot: the page opens there.
	if (row.type === 'link') return [{ ...row, to: own.fills[row.to]?.[0] ?? row.to }];
	const filled = own.fills[place] ?? [place];
	const rows = filled.flatMap((name) => {
		const found = pool.get(name);
		if (!found) throw new Error(`settings.toml: nothing stands for ${name}, on ${place}`);
		used.add(name);
		return found.map((one) => ({
			...one,
			...(!one.label && { label: row.label, help: one.help ?? row.help })
		}));
	});
	const lacking = (row.lines ?? [])
		.filter(({ reason }) => reason)
		.map(({ id, label, reason }) => ({ id, type: 'missing', label, reason }));
	return [...rows, ...lacking].map((one) => ({
		...one,
		when: [...conditions(one.when), ...row.when]
	}));
}

/** Whether a shared row stands at its own place, and not where [fills] puts it. */
const isHere = (row, own) =>
	row.type === 'slot' || !Object.values(own.fills).some((names) => names.includes(row.id));

/** A page whose rows this keyboard draws by code, all of them: the search alone reads their names. */
const isCode = (sections, system) =>
	sections.every(({ rows }) => rows.every(({ byCode }) => byCode?.includes(system)));

/** A row that code draws, as the search reads it. */
const drawn = (row, id) => ({
	...{ id, type: 'slot', label: row.label, help: row.help, default: '' }
});

/** One page of the menu, with what stands at each of its places. */
function builtPage({ id, title, help, words, part, reason }, given) {
	const { nameOf, own, pages, system } = given;
	const symbol = own.symbols[id];
	if (!symbol) throw new Error(`settings.toml: the page ${id} has no symbol`);
	const page = { id, title, help, words, part, symbol, reason };
	if (reason) return { ...page, sections: [] };
	const code = isCode(pages[id], system);
	const placed = (row, when) =>
		standing({ ...row, when: [...conditions(row.when), ...conditions(when)] }, given);
	const sections = pages[id].map(
		({ id: name, title: called, help: says, words: also, when, rows }) => ({
			id: name,
			title: called,
			help: says,
			words: also,
			rows: rows
				.filter((row) => isHere(row, own))
				.flatMap((row) => (code ? [drawn(row, nameOf(row))] : placed(row, when)))
		})
	);
	return { ...page, isCode: code || undefined, sections };
}

/** Every row has a place, and every place its row. */
function checkPlaces({ own, pool, used }, lists) {
	const lost = [...pool.keys()].filter((name) => !used.has(name) && !lists.has(name));
	if (lost.length) throw new Error(`settings.toml: no page has a place for ${lost.join(', ')}`);
	const strays = Object.keys(own.fills).filter((name) =>
		own.fills[name].some((id) => !used.has(id))
	);
	if (strays.length) throw new Error(`settings.toml: no page has ${strays.join(', ')}`);
}

/** The search names what hides a row, and leads there: it must stand on a page. */
function checkCauses(row, rows, seen) {
	const causes = row.when ? [row.when, ...(row.when.and ?? [])] : [];
	for (const { id } of causes) {
		const cause = rows.find((one) => one.id === id);
		if (cause && !seen.has(cause.setBy ?? cause.id))
			throw new Error(`settings.toml: ${row.id} depends on ${id}, which no page shows`);
	}
}

/** What a phone could not draw, or not change. */
function checkRow(row, ids) {
	if (!row.label) throw new Error(`settings.toml: ${row.id} has no label`);
	if (row.follows && !ids.has(row.follows))
		throw new Error(`settings.toml: ${row.id} follows ${row.follows}, which iOS lacks`);
	if (!isSound(row, ids)) throw new Error(`settings.toml: ${row.id} is no sound ${row.type}`);
}

/**
 * The pages of settings in the order of the menu, checked once here rather than on each phone.
 * @param {{menu: object[], pages: object, own: object, pool: Map<string, object[]>, system: string, nameOf: Function}} given
 *   The shared menu and pages, what iOS says of them, its rows by name, its own name, and what a shared row is called.
 * @returns {object[]} The pages, the hidden one of the lists last.
 */
export function settingsPages(given) {
	const { menu, own, pool } = given;
	const all = { ...given, used: new Set() };
	const pages = menu
		.flatMap(({ pages: inside, ...first }) =>
			[first, ...inside].map((page) => ({ ...page, part: first.id }))
		)
		.map((page) => builtPage(page, all));
	const lists = new Set(own.rows[LISTS].map((row) => row.id));
	checkPlaces(all, lists);
	const rowsOf = (page) => page.sections.flatMap((section) => section.rows);
	const seen = new Set(pages.flatMap(rowsOf).map((row) => row.id));
	pages.push({
		...{ id: LISTS, title: LISTS, symbol: 'list.bullet', isHidden: true },
		sections: [{ id: LISTS, title: LISTS, rows: [...lists].flatMap((id) => pool.get(id)) }]
	});
	const rows = pages.flatMap(rowsOf);
	const held = rows.filter(({ type }) => type !== 'missing' && type !== 'link');
	const ids = new Set(held.map((row) => row.id));
	for (const row of rows)
		row.when = known(Array.isArray(row.when) ? row.when : conditions(row.when), ids);
	for (const { id, to } of rows.filter(({ type }) => type === 'link'))
		if (!ids.has(to)) throw new Error(`settings.toml: ${id} leads to ${to}, which iOS lacks`);
	for (const row of held) {
		checkRow(row, ids);
		checkCauses(row, rows, seen);
	}
	return pages;
}
