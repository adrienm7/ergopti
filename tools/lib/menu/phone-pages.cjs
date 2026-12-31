// tools/lib/menu/phone-pages.cjs

/**
 * ==============================================================================
 * MODULE: The Settings of the Phones, for One System
 * DESCRIPTION:
 * The touch-keyboard module's settings/pages.json is the one manifest of the
 * settings of the phones: Android and iOS show the same pages, sections and rows,
 * in the same order, under the same names (maintainer, 2026-12-31). Both builds
 * take their pages here.
 *
 * FEATURES & RATIONALE:
 * 1. The words are those of the menu of the computers (menu_manifest.json):
 *    `platforms` names the systems that have a row, `unavailable: "grey"` keeps
 *    its place on the others, and `reason_key` says why, in the i18n package. A
 *    phone hides nothing, so "hide" is refused.
 * 2. `pending: true` marks what the system allows and nobody wrote yet: a gate
 *    lets their number only shrink.
 * 3. A section or a page that says it speaks for each of its rows. A slot, which
 *    only code can draw, lists in `lines` those of its rows that a system lacks.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { leavesSomeOut } = require('./platforms-left-out.cjs');

/** The systems, as a sentence names them. */
const NAMES = Object.freeze({ android: 'Android', ios: 'iOS' });
const PHONES = Object.freeze(Object.keys(NAMES));
const GREY = 'grey';
/** What says where a row is and why not elsewhere. */
const FIELDS = Object.freeze(['platforms', 'unavailable', 'reason_key', 'pending']);
/** What a system reads of a row it lacks. */
const KEPT = Object.freeze(['id', 'slot', 'label', 'help', 'when', 'perMode']);

/** What begins the name of a link, before that of the row it leads to. */
const LINK = 'link:';

/** The name of a row: a slot has no setting of its own, nor a link. */
const nameOf = (row) => {
	if (row.type === 'link') return LINK + row.to;
	return row.slot ? `slot:${row.slot}` : row.id;
};

/**
 * Refuses what the phones cannot draw.
 * @param {object} item A page of the menu, a section, a row or a line of a slot.
 * @param {string} where Error prefix.
 * @param {string} title The field that names it.
 */
function check(item, where, title) {
	const said = FIELDS.filter((field) => item[field] !== undefined);
	if (said.length === 0) return;
	if (!leavesSomeOut(item.platforms, PHONES))
		throw new Error(`${where}: platforms names some of ${PHONES.join(', ')}, each once`);
	if (item.unavailable !== GREY)
		throw new Error(`${where}: a phone hides no row: unavailable is ${JSON.stringify(GREY)}`);
	if (typeof item.reason_key !== 'string' || item.reason_key === '')
		throw new Error(`${where}: a grayed row needs its reason_key`);
	if (item.pending !== undefined && item.pending !== true)
		throw new Error(`${where}: pending is true or absent`);
	if (!item[title]) throw new Error(`${where}: a grayed row needs its ${title}`);
}

/** What an item says of the systems, or what the one around it does. */
const inherited = (item, around) =>
	item.platforms
		? item
		: { ...item, ...Object.fromEntries(FIELDS.map((field) => [field, around[field]])) };

const without = (item) =>
	Object.fromEntries(Object.entries(item).filter(([field]) => !FIELDS.includes(field)));

/**
 * The pages with the name of each link, its help and its page, all taken from the row it leads to.
 * @param {object} pages The pages of settings.
 * @returns {object}
 */
function linked(pages) {
	const places = new Map();
	for (const [page, sections] of Object.entries(pages))
		for (const section of sections)
			for (const row of section.rows)
				if (row.type !== 'link')
					places.set(nameOf(row), { page, row, when: row.when ?? section.when });
	const led = (link) => {
		if (link.type !== 'link') return link;
		const place = places.get(link.to);
		if (!place) throw new Error(`settings: a link leads to ${link.to}, which no page holds`);
		// What another setting hides has no place to lead to while it is.
		if (place.when) throw new Error(`settings: a link leads to ${link.to}, which may be hidden`);
		const { label, help } = place.row;
		const lack = Object.fromEntries(
			FIELDS.filter((field) => field in place.row).map((field) => [field, place.row[field]])
		);
		return { ...link, ...lack, id: nameOf(link), page: place.page, label, ...(help && { help }) };
	};
	return Object.fromEntries(
		Object.entries(pages).map(([page, sections]) => [
			page,
			sections.map((section) => ({ ...section, rows: section.rows.map(led) }))
		])
	);
}

/** Why a system lacks something, when it does, and what it then calls it. */
function lacking(system, { reasons, missing }) {
	if (!PHONES.includes(system)) throw new Error(`no phone is called ${system}`);
	return {
		reasonOf(item, where) {
			if (!item.platforms || item.platforms.includes(system)) return undefined;
			const reason = reasons[item.reason_key];
			if (!reason) throw new Error(`${where}: no text is called ${item.reason_key}`);
			return reason;
		},
		called: (name) => missing.replace('{name}', name).replace('{system}', NAMES[system])
	};
}

/**
 * What a system reads.
 * @param {{menu: object[], pages: object}} manifest The settings of the phones.
 * @param {string} system One of PHONES.
 * @param {{reasons: Object<string, string>, missing: string}} texts The sentences of the i18n package, in the language
 *   of the settings, and how a row the system lacks is called, with {name} and {system}.
 * @returns {{menu: object[], pages: object}} The same pages and rows in the same order. One the system lacks is
 *   `{type: "missing", label, reason}`, and a page it lacks has its reason; their names say so, never a color alone.
 */
function forSystem({ menu, pages }, system, texts) {
	const { reasonOf, called } = lacking(system, texts);
	const page = (item) => {
		const where = `settings: page ${item.id}`;
		check(item, where, 'title');
		const reason = reasonOf(item, where);
		return {
			...without(item),
			...(reason && { reason, title: called(item.title) }),
			...(item.pages && { pages: item.pages.map(page) })
		};
	};
	const line = (where) => (item) => {
		check(item, `${where}, ${item.id}`, 'label');
		const reason = reasonOf(item, where);
		return {
			id: item.id,
			label: reason ? called(item.label) : item.label,
			...(reason && { reason })
		};
	};
	const row = (section, where) => (item) => {
		const named = `${where}, ${nameOf(item)}`;
		check(item, named, 'label');
		if (item.type === 'slot' && !item.label) throw new Error(`${named}: a slot needs its label`);
		const reason = reasonOf(inherited(item, section), named);
		if (reason)
			return {
				type: 'missing',
				...Object.fromEntries(KEPT.filter((field) => field in item).map((f) => [f, item[f]])),
				label: called(item.label),
				reason
			};
		return { ...without(item), ...(item.lines && { lines: item.lines.map(line(named)) }) };
	};
	const section = (id) => (item) => {
		const where = `settings: page ${id}, section ${item.id}`;
		check(item, where, 'title');
		return { ...without(item), rows: item.rows.map(row(item, where)) };
	};
	return {
		menu: menu.map(page),
		pages: Object.fromEntries(
			Object.entries(linked(pages)).map(([id, sections]) => [id, sections.map(section(id))])
		)
	};
}

/**
 * The settings of a phone, from the files of the repository.
 * @param {object} repoPaths The paths of the repository.
 * @param {string} system One of PHONES.
 * @returns {object} The manifest with the menu and the pages of the system.
 */
function read(repoPaths, system) {
	const readJson = (...file) => JSON.parse(fs.readFileSync(repoPaths.abs(...file), 'utf8'));
	const touch = (file) =>
		readJson('packages', 'features', 'touch-keyboard', 'catalog', 'common', file);
	const manifest = touch('settings/pages.json');
	const texts = {
		reasons: readJson('i18n.package', 'locales', 'fr.json'),
		missing: touch('texts.json').settings.missing
	};
	const own = { ...manifest, ...forSystem(manifest, system, texts) };
	return { ...own, situations: situationsOf(touch('situations.json'), own, system, texts) };
}

/** The setting that says from which width a screen is wide. */
const LIMIT = 'wideFrom';

/** Whether a row holds one value for every screen, which an exception may then replace. */
const isGeneral = (row) => 'default' in row && !row.perMode;

/**
 * Where a phone may be, and which settings may have a value of their own there: a new row of a listed page may, without
 * a line of code.
 * @param {object} file situations.json.
 * @param {{pages: object}} own The settings of the system.
 * @param {string} system One of PHONES.
 * @param {object} texts As forSystem takes them.
 * @returns {{limit: object, drawing: object, table: string, mark: string, situations: object[], lacks: object[], usual: object[], rows: string[], pages: string[]}}
 */
function situationsOf(file, { pages }, system, texts) {
	const { limit, drawing, table, mark, usual, pages: listed } = file;
	const { reasonOf, called } = lacking(system, texts);
	const all = file.situations.map((item) => {
		const where = `situations.json: ${item.id}`;
		check(item, where, 'name');
		const reason = reasonOf(item, where);
		return { ...without(item), ...(reason && { reason, name: called(item.name) }) };
	});
	for (const page of listed)
		if (!pages[page]) throw new Error(`situations.json: no page is called ${page}`);
	const rows = listed
		.flatMap((page) => pages[page])
		.flatMap((section) => section.rows)
		.filter(isGeneral)
		.map(({ id }) => id);
	const own = Object.entries(usual).flatMap(([situation, values]) => {
		if (!all.some(({ id }) => id === situation))
			throw new Error(`situations.json: no situation is called ${situation}`);
		return Object.entries(values).map(([setting, value]) => {
			if (!rows.includes(setting))
				throw new Error(`situations.json: ${setting} has no exception of its own`);
			// A switch alone: nothing else needed one yet, and Java keeps one type in a table.
			if (typeof value !== 'boolean') throw new Error(`situations.json: ${setting} is no switch`);
			return { situation, setting, value };
		});
	});
	// The widest limit a user may choose, which the drawing keeps inside.
	const { max: most } = Object.values(pages)
		.flat()
		.flatMap((section) => section.rows)
		.find(({ id }) => id === LIMIT);
	return {
		drawing: { ...drawing, most },
		...{ limit, table, mark, rows, usual: own, pages: listed },
		situations: all.filter(({ reason }) => !reason),
		lacks: all.filter(({ reason }) => reason)
	};
}

/** What the reasons of a row that nobody wrote yet begin with; the others are of the system. */
const PLANNED = 'platform_reason.phone_';

/**
 * What a system lacks.
 * @param {{menu: object[], pages: object}} manifest The settings of the phones.
 * @param {string} system One of PHONES.
 * @returns {Map<string, {isPending: boolean, isPlanned: boolean}>} By the name of the row; a page is « page name ». What
 *   is planned may be for later than the next version; what is pending may not.
 */
function lacks({ menu, pages }, system) {
	const found = new Map();
	const add = (item, name) => {
		if (item.platforms && !item.platforms.includes(system))
			found.set(name, {
				isPending: item.pending === true,
				isPlanned: item.reason_key.startsWith(PLANNED)
			});
	};
	for (const page of menu.flatMap(({ pages: inside, ...first }) => [first, ...inside]))
		add(page, `page ${page.id}`);
	for (const section of Object.values(pages).flat())
		for (const row of section.rows) {
			add(inherited(row, section), nameOf(row));
			for (const line of row.lines ?? []) add(line, `${nameOf(row)} ${line.id}`);
		}
	return found;
}

/**
 * What a system could have and nobody wrote yet.
 * @param {{menu: object[], pages: object}} manifest The settings of the phones.
 * @returns {string[]} « system: name », sorted.
 */
const pending = (manifest) =>
	PHONES.flatMap((system) =>
		[...lacks(manifest, system)]
			.filter(([, { isPending }]) => isPending)
			.map(([name]) => `${system}: ${name}`)
	).sort();

module.exports = Object.freeze({
	PHONES,
	forSystem,
	lacks,
	nameOf,
	pending,
	read,
	situationsOf
});
