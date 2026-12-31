/**
 * ==============================================================================
 * MODULE: iOS Keyboard Resources
 * DESCRIPTION:
 * Writes what the keyboard carries, from the repository's own data: the layouts,
 * the hotstrings and the emojis as the Android build prepares them, an image of
 * each vocabulary that the keyboard maps in memory, and the settings, whose
 * defaults and lists are those both phones share. Everything goes to out/, which
 * Git ignores.
 *
 * USAGE:
 *   node make-resources.mjs           writes everything (needs a Swift toolchain)
 *   node make-resources.mjs settings  only checks the settings, on any host
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { parse } from 'smol-toml';
import repoPaths from '#paths';
import { EVEN, isSound } from './sound-row.mjs';

const IOS = repoPaths.abs('ergoptia.ios');
const ANDROID = repoPaths.abs('ergoptia.android');
const { readLayout } = await import(pathToFileURL(path.join(ANDROID, 'tools', 'layout-pack.mjs')));
const { default: makeData } = await import(
	pathToFileURL(path.join(ANDROID, 'tools', 'make-data.cjs'))
);
const { default: phonePages } = await import(
	pathToFileURL(repoPaths.abs('tools.lib', 'menu', 'phone-pages.cjs'))
);
const DICTIONARY = repoPaths.abs('dictionary.package');
const TOUCH = path.join(
	repoPaths.abs('packages'),
	'features',
	'touch-keyboard',
	'catalog',
	'common'
);
/** The cases every phone keyboard answers. */
const CASES = repoPaths.abs('packages', 'features/touch-keyboard/tests/android/unit');
/** The layouts whose file of macOS the tests read. */
const KEYLAYOUTS = ['ergopti', 'ergol', 'optimot'];
/** What learned words and addresses do, on every system. */
const LEARNED_CASES = path.join(DICTIONARY, 'tests', 'common', 'unit', 'learned_vectors.json');
/** The speed of the moment, which the computers replay too. */
const SPEED_CASES = repoPaths.abs(
	'metrics',
	'tests/common/unit/live_wpm_produced_text_vectors.json'
);
/** The hotstrings that trigger one another, which every system replays. */
const CHAIN_CASES = repoPaths.abs('hotstrings', 'tests/common/unit/cascade.cases.json');
/** The characters that decide of the space after a hotstring, which every system reads. */
const SPACES = path.join(repoPaths.abs('hotstrings.catalog'), 'common', 'magic_key_space.json');
const OUT = path.join(IOS, 'out');
/** Never « resources »: iOS would take the keyboard for a bundle of the old Mac kind and miss its Info.plist. */
const RESOURCES = path.join(OUT, 'carried');
const PREPARED = path.join(ANDROID, 'out');
/** What the Android build prepares that both keyboards read, and what each folder of it becomes here. */
const SHARED = [
	'braille',
	'layouts',
	'hotstrings',
	'index.json',
	'boards.json',
	'scores.tsv',
	'emoji-list.txt',
	'emoji-license.txt'
];
/** The languages with a vocabulary, and the folder of their context. */
const LANGUAGES = { fr: 'french', en: 'english' };

const run = (command, args) =>
	execFileSync(command, args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });

/** The data of each way to write whose keys are signals, by its name; the scanning has none. */
const WAYS = ['morse', 'chords', 'loops', 'pen'];

/**
 * Puts what the signals of a board mean in the file of its layout: the keyboard then holds the
 * code of the board in use, and nothing of the others. Braille has files of its own, since the
 * settings choose its code.
 * @param {string} text The layout, as JSON.
 * @returns {string} The same, with « data » beside the way that reads it.
 */
function withSignals(text) {
	const layout = JSON.parse(text);
	const { board } = layout;
	if (!board || !WAYS.includes(board.way)) return text;
	const { _comment, figures, ...data } = common(board.way);
	return JSON.stringify({ ...layout, board: { ...board, data } });
}

/**
 * Gives every layout a file of its own again: Android carries them several to a file, with signs
 * no text holds between their parts (layout-pack.mjs), which only its own reader takes.
 */
function unpackLayouts() {
	const folder = path.join(RESOURCES, 'layouts');
	for (const pack of fs.readdirSync(folder)) {
		for (const line of fs.readFileSync(path.join(folder, pack), 'utf8').split('\n')) {
			if (!line) continue;
			const tab = line.indexOf('\t');
			const text = line.slice(tab + 1);
			// The boards of big keys stay JSON: they hold more than a layout.
			const json = text.startsWith('{') ? withSignals(text) : JSON.stringify(readLayout(text));
			fs.writeFileSync(path.join(folder, `${line.slice(0, tab)}.json`), json);
		}
		fs.rmSync(path.join(folder, pack));
	}
}

/** Takes what the Android build prepares, and the cases its engine is held to. */
function shared() {
	run('node', [path.join(ANDROID, 'tools', 'make-assets.mjs')]);
	for (const name of SHARED)
		fs.cpSync(path.join(PREPARED, 'assets', name), path.join(RESOURCES, name), {
			recursive: true
		});
	// Android packs the names of the emojis its own way: this keyboard reads them as they are written.
	fs.copyFileSync(path.join(TOUCH, 'emoji', 'words.txt'), path.join(RESOURCES, 'emoji-words.txt'));
	unpackLayouts();
	for (const name of ['cases.tsv', 'braille.tsv', 'braille-likely.tsv'])
		fs.copyFileSync(path.join(PREPARED, name), path.join(OUT, name));
	fs.copyFileSync(SPACES, path.join(RESOURCES, path.basename(SPACES)));
}

/** The words: what the engine reads as text, and one image for each language. */
function words() {
	const catalog = (...parts) => path.join(DICTIONARY, 'catalog', ...parts);
	const to = (name) => path.join(RESOURCES, 'words', name);
	fs.mkdirSync(to(''), { recursive: true });
	const charset = catalog('common', 'charset.txt');
	fs.copyFileSync(charset, to('charset.txt'));
	fs.copyFileSync(catalog('languages', 'context.toml'), to('context.toml'));
	for (const [language, folder] of Object.entries(LANGUAGES))
		fs.copyFileSync(
			catalog('languages', folder, 'never_suggested.txt'),
			to(`never_${language}.txt`)
		);
	const build = [
		'build',
		'-c',
		'release',
		'--package-path',
		DICTIONARY,
		'--scratch-path',
		path.join(OUT, 'dictionary')
	];
	run('swift', [...build, '--product', 'vocabulary-image']);
	const tool = path.join(run('swift', [...build, '--show-bin-path']).trim(), 'vocabulary-image');
	for (const [language, folder] of Object.entries(LANGUAGES))
		run(tool, [
			charset,
			catalog('common', 'dictionaries', `${language}.txt`),
			catalog('languages', folder, 'context.txt'),
			to(`${language}.words`),
			to(`${language}.tree`)
		]);
}

/** A file of the data both phones share. */
const common = (name) => JSON.parse(fs.readFileSync(path.join(TOUCH, `${name}.json`), 'utf8'));
/** The clipboard history both phones share, whose choices are numbers. */
const clipboard = JSON.parse(
	fs.readFileSync(repoPaths.abs('clipboard.package', 'catalog', 'common', 'clipboard.json'), 'utf8')
);
/** What the lists over the keys say, and what the typing rules read, given to the keyboard as it is. */
const TEXTS = ['emoji', 'mail', 'typing'];
const FILES = {
	clipboard: Object.fromEntries(
		Object.entries(clipboard).map(([name, list]) => [
			name,
			Array.isArray(list) && list[0]?.count !== undefined
				? list.map(({ count, name }) => ({ id: count, name }))
				: list
		])
	),
	look: common('look'),
	themes: common('themes'),
	typing: common('typing'),
	shapes: common('shapes'),
	arrangements: common('arrangements'),
	gestures: common('gestures'),
	choices: common('settings/choices'),
	profiles: common('settings/profiles').profiles
};

/** What a name such as « shapes.last » or « arrangements.rows.compact » stands for. */
function named(name) {
	const found = name.split('.').reduce((value, key) => value?.[key], FILES);
	if (found === undefined) throw new Error(`settings.toml: the shared data has no ${name}`);
	return found;
}

/** The name of this system in the settings of the phones. */
const SYSTEM = 'ios';

/** The layout in use, which a condition may name although it is chosen on a page of its own. */
const LAYOUT = 'layout';

/** The menu and the pages both phones share, the rows this one lacks at their place. */
const manifest = () => phonePages.read(repoPaths, SYSTEM);

/** The pairs of signs that go around a selection, which the computers share. */
const WRAPS = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('keyboard.package', 'catalog/common/wrap_symbols/wrap_symbols.json'),
		'utf8'
	)
).groups;
/** What the name of a group of pairs begins with in the catalog. */
const WRAP_TEXT = 'menu.shortcuts.wrap_group_';

/** Writes the pairs for the keyboard. */
function wraps() {
	const groups = WRAPS.map(({ i18n, pairs }) => ({
		name: i18n.slice(WRAP_TEXT.length),
		pairs: pairs.map(({ left, right }) => [left, right])
	}));
	fs.writeFileSync(path.join(RESOURCES, 'wraps.json'), JSON.stringify({ groups }));
}

/** A choice of what a gesture or a key does, without what iOS lets no keyboard do. */
function action(id, usual, label, nothing) {
	const { actions, androidOnly } = FILES.gestures;
	// A text of the user's own is a key of the last row here, not an action.
	const list = actions.filter((action) => ![...androidOnly, 'text'].includes(action.id));
	return {
		id,
		type: 'choice',
		default: list.some((action) => action.id === usual) ? usual : 'none',
		values: list.map((action) => action.id),
		names: list.map((action) => (action.id === 'none' ? nothing : action.name)),
		label
	};
}

/** The name of a key that writes nothing. */
const keyName = (id) => FILES.arrangements.actions.find((action) => action.id === id).name;

/** Two fingers or more tap; one finger that slides from a letter does not: its tap writes the letter. */
const gestures = (fingers, title) => () =>
	FILES.gestures.moves
		.filter(({ id }) => fingers > 1 || id !== 'tap')
		.map(({ id, name, two }) =>
			action(
				`gesture_${fingers}_${id}`,
				fingers === 2 ? two : 'none',
				`${title} : ${name.toLowerCase()}`,
				'Rien'
			)
		);

/** The keys whose act changes with a layer. */
const layer = (id, title) => () =>
	FILES.gestures.layers.map((key) =>
		action(`on_${id}_${key.id}`, key[id], `${keyName(key.id)} avec ${title}`, 'Comme d’habitude')
	);

/** What « each » stands for, under the names that Android gives the settings. */
const EACH = {
	gestures1: gestures(1, 'Un doigt, sur une lettre'),
	gestures2: gestures(2, 'Deux doigts'),
	gestures3: gestures(3, 'Trois doigts'),
	layersShift: layer('shift', 'Majuscule'),
	layersAlt: layer('alt', 'AltGr')
};

/** The rows that « each » stands for. */
function each(row) {
	if (!row.each) return [row];
	if (!EACH[row.each]) throw new Error(`settings.toml: nothing is called ${row.each}`);
	return EACH[row.each]();
}

const idsOf = (name) => each({ each: name }).map((row) => row.id);

/** A row as the keyboard reads it: its choices and its default written out. */
function completed(own, shared) {
	const { default_of: source, without = [], also, restores_each: groups, ...rest } = own;
	const isShared = !own.type;
	if (isShared) {
		const { id, help: _help, needs: _needs, without: _without, byKeys: _byKeys, ...others } = own;
		const extra = Object.keys(others);
		if (extra.length) throw new Error(`settings.toml: ${id} is shared, it cannot change ${extra}`);
		if (!shared.has(own.id)) throw new Error(`settings.toml: no shared row is called ${own.id}`);
	}
	const {
		choices,
		when,
		id: _id,
		type,
		label,
		help,
		min,
		max,
		step,
		unit,
		first,
		byCode: _byCode,
		...row
	} = {
		...(isShared ? shared.get(own.id) : {}),
		...rest
	};
	if (source) row.default = `${type === 'row' ? EVEN : ''}${named(source)}`;
	if (groups) row.restores = [...(row.restores ?? []), ...groups.flatMap((name) => idsOf(name))];
	if (type === 'slot') {
		return { id: own.id, type, label, help, default: '', when };
	}
	if (choices) {
		const list = [choices]
			.flat()
			.flatMap(named)
			.filter((choice) => !without.includes(choice.id));
		if (first) list.unshift({ id: '', name: first });
		row.values = list.map((choice) => choice.id ?? choice.keys);
		row.names = list.map((choice) => choice.name);
	}
	if (also) {
		row.alsoValues = named(also).map((choice) => choice.id);
		row.alsoNames = named(also).map((choice) => choice.name);
	}
	return { id: own.id, type, label, help, min, max, step, unit, when, ...row };
}

/** The group of the rows that no page shows. */
const LISTS = 'lists';
/** What iOS says of the settings. */
const OWN = parse(fs.readFileSync(path.join(IOS, 'data', 'settings.toml'), 'utf8'));

/** The modes of the keyboard, which end the names of what each has of its own; « * » stands for the three. */
const MODES = ['Fold', 'Open', 'Whole'];

/** What « setting=value » of a profile holds: a switch, a number or a text. */
function held(text) {
	if (text === 'true' || text === 'false') return text === 'true';
	return /^\d+$/.test(text) ? Number(text) : text;
}

/** The ready-made profiles, with the names Android gives the settings; the core knows how iOS calls them. */
function profiles(helps) {
	const wrong = Object.keys(helps).filter((id) => !FILES.profiles.some((one) => one.id === id));
	if (wrong.length) throw new Error(`settings.toml: no profile is called ${wrong}`);
	return FILES.profiles.map(({ id, name, help, set }) => ({
		id,
		name,
		help: helps[id] ?? help,
		values: Object.fromEntries(
			set.flatMap((line) => {
				const at = line.indexOf('=');
				const [name, value] = [line.slice(0, at), held(line.slice(at + 1))];
				return name.endsWith('*')
					? MODES.map((mode) => [name.slice(0, -1) + mode, value])
					: [[name, value]];
			})
		)
	}));
}

/** What a slot is called here. */
const nameOf = (row) => phonePages.nameOf(row);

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
function standing(row, pool, used) {
	const place = nameOf(row);
	if (row.type === 'missing') return [{ ...row, id: place }];
	const filled = OWN.fills[place] ?? [place];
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
const isHere = (row) =>
	row.type === 'slot' || !Object.values(OWN.fills).some((names) => names.includes(row.id));

/** The name in the pool of what a row of settings.toml makes. */
const poolName = (row) => row.each ?? row.id;

/** The rows of settings.toml by name; « slot:gestures1 » is what « each » makes of it. */
function rowPool(rows) {
	const pages = Object.values(manifest().pages).flat();
	const byId = new Map(pages.flatMap((section) => section.rows.map((row) => [nameOf(row), row])));
	const pool = new Map();
	for (const row of rows) {
		const name = row.each ? `slot:${row.each}` : poolName(row);
		if (pool.has(name)) throw new Error(`settings.toml: two rows are called ${name}`);
		pool.set(
			name,
			each(row).map((one) => completed(one, byId))
		);
	}
	return pool;
}

/** A page whose rows this keyboard draws by code, all of them: the search alone reads their names. */
const isCode = (sections) =>
	sections.every(({ rows }) => rows.every(({ byCode }) => byCode?.includes(SYSTEM)));

/** The pages in the order of the menu, each with what stands at each place. */
function builtPages(pool, used) {
	const { menu, pages } = manifest();
	const listed = menu.flatMap(({ pages: inside, ...first }) =>
		[first, ...inside].map((page) => ({ ...page, part: first.id }))
	);
	return listed.map(({ id, title, help, words, part, reason }) => {
		const symbol = OWN.symbols[id];
		if (!symbol) throw new Error(`settings.toml: the page ${id} has no symbol`);
		const page = { id, title, help, words, part, symbol, reason };
		if (reason) return { ...page, sections: [] };
		const code = isCode(pages[id]);
		const sections = pages[id].map(({ id: name, title: called, help: says, when, rows }) => ({
			id: name,
			title: called,
			help: says,
			rows: rows
				.filter(isHere)
				.flatMap((row) =>
					code
						? [{ id: nameOf(row), type: 'slot', label: row.label, help: row.help, default: '' }]
						: standing({ ...row, when: [...conditions(row.when), ...conditions(when)] }, pool, used)
				)
		}));
		return { ...page, isCode: code || undefined, sections };
	});
}

/** The pages of settings, checked once here rather than on each phone. */
function checkedPages() {
	const pool = rowPool(Object.values(OWN.rows).flat());
	const used = new Set();
	const pages = builtPages(pool, used);
	const lists = new Set(OWN.rows[LISTS].map((row) => row.id));
	const lost = [...pool.keys()].filter((name) => !used.has(name) && !lists.has(name));
	if (lost.length) throw new Error(`settings.toml: no page has a place for ${lost.join(', ')}`);
	const strays = Object.keys(OWN.fills).filter((name) =>
		OWN.fills[name].some((id) => !used.has(id))
	);
	if (strays.length) throw new Error(`settings.toml: no page has ${strays.join(', ')}`);
	pages.push({
		id: LISTS,
		title: LISTS,
		symbol: 'list.bullet',
		isHidden: true,
		sections: [{ id: LISTS, title: LISTS, rows: [...lists].flatMap((id) => pool.get(id)) }]
	});
	const seen = new Set();
	const rows = pages.flatMap((page) =>
		page.sections.flatMap((section) => {
			if (!page.isHidden) for (const row of section.rows) seen.add(row.id);
			return section.rows;
		})
	);
	const ids = new Set(rows.filter((row) => row.type !== 'missing').map((row) => row.id));
	for (const row of rows) {
		row.when = known(Array.isArray(row.when) ? row.when : conditions(row.when), ids);
		if (row.type === 'missing') continue;
		if (!row.label) throw new Error(`settings.toml: ${row.id} has no label`);
		// The search names what hides a row, and leads there: it must stand on a page.
		for (const { id } of row.when ? [row.when, ...(row.when.and ?? [])] : []) {
			const cause = rows.find((one) => one.id === id);
			if (cause && !seen.has(cause.setBy ?? cause.id))
				throw new Error(`settings.toml: ${row.id} depends on ${id}, which no page shows`);
		}
		if (row.follows && !ids.has(row.follows))
			throw new Error(`settings.toml: ${row.id} follows ${row.follows}, which iOS lacks`);
		if (!isSound(row, ids)) throw new Error(`settings.toml: ${row.id} is no sound ${row.type}`);
	}
	return pages;
}

/** Writes the settings and what the tests compare them with; gives how many there are. */
function settings() {
	const pages = checkedPages();
	const { accents, sets } = FILES.look;
	const { groups: themeGroups, ready: readyThemes } = FILES.themes;
	const { actions, androidOnly, bottom } = FILES.arrangements;
	fs.writeFileSync(
		path.join(RESOURCES, 'settings.json'),
		JSON.stringify({
			pages,
			accents,
			sets,
			themeGroups,
			readyThemes,
			profiles: profiles(OWN.profiles),
			letterAccents: FILES.typing.accents,
			actions: actions.filter(({ id }) => !androidOnly.includes(id)),
			rows: bottom
		})
	);
	const { families } = common('hotstrings');
	fs.writeFileSync(path.join(RESOURCES, 'families.json'), JSON.stringify(families));
	for (const name of TEXTS)
		fs.writeFileSync(path.join(RESOURCES, `${name}.json`), JSON.stringify(common(name)));
	fs.writeFileSync(path.join(RESOURCES, 'statistics.json'), JSON.stringify(makeData.statistics()));
	fs.writeFileSync(path.join(RESOURCES, 'clipboard.json'), JSON.stringify(clipboard));
	// The tests hold the colors and the rows of keys of the code to these.
	fs.writeFileSync(path.join(OUT, 'shared.json'), JSON.stringify(FILES));
	fs.cpSync(CASES, path.join(OUT, 'cases'), { recursive: true });
	for (const id of KEYLAYOUTS)
		fs.copyFileSync(
			repoPaths.abs('layouts.registry', id, `${id}.keylayout`),
			path.join(OUT, 'cases', `${id}.keylayout`)
		);
	for (const file of [LEARNED_CASES, SPEED_CASES, CHAIN_CASES])
		fs.copyFileSync(file, path.join(OUT, 'cases', path.basename(file)));
	return countOf(pages);
}

const countOf = (pages) =>
	pages
		.flatMap((page) => page.sections.flatMap((section) => section.rows))
		.filter((row) => row.type !== 'missing').length;

/** Writes all that the keyboard carries. */
function everything() {
	fs.rmSync(RESOURCES, { recursive: true, force: true });
	fs.mkdirSync(RESOURCES, { recursive: true });
	const count = settings();
	wraps();
	shared();
	words();
	console.log(`${count} settings, ${Object.keys(LANGUAGES).length} vocabularies.`);
}

const [only, ...rest] = process.argv.slice(2);
if (only === undefined) everything();
else if (only === 'settings' && rest.length === 0)
	console.log(`${countOf(checkedPages())} settings, checked.`);
else throw new Error('usage: make-resources.mjs [settings]');
