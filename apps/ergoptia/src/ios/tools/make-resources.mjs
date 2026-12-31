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
import { writeWidgets } from './make-widgets.mjs';
import { EVEN, isSound } from './sound-row.mjs';

const IOS = repoPaths.abs('ergoptia.ios');
const ANDROID = repoPaths.abs('ergoptia.android');
const { readLayout } = await import(pathToFileURL(path.join(ANDROID, 'tools', 'layout-pack.mjs')));
const { default: makeData } = await import(
	pathToFileURL(path.join(ANDROID, 'tools', 'make-data.cjs'))
);
/** The names and the texts of the widgets, in the languages this keyboard speaks. */
const LOCALES = repoPaths.abs('i18n.package', 'locales');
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
/** The .keylayout files that every reader of the repository gives one form, or refuses. */
const FORM_CASES = repoPaths.abs('ergoptia.shared', 'tests/corpus/keylayout/edge_cases.json');
/** The speed of the moment, which the computers replay too. */
const SPEED_CASES = repoPaths.abs(
	'metrics',
	'tests/common/unit/live_wpm_produced_text_vectors.json'
);
/** The characters that decide of the space after a hotstring, which every system reads. */
const SPACES = path.join(repoPaths.abs('hotstrings.catalog'), 'common', 'magic_key_space.json');
/** What each widget shows for what a phone has stored: both phones answer the same. */
const WIDGET_CASES = path.join(TOUCH, '..', '..', 'tests', 'common', 'unit', 'widget_vectors.json');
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
/**
 * What the widgets carry in their own folder: iOS reads the names of their choices there, before any code runs.
 */
const WIDGETS = path.join(OUT, 'widgets');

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
	for (const name of ['cases.tsv', 'braille.tsv', 'braille-likely.tsv', 'braille-mixed.tsv'])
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

/** Whether a shared row or page is for this keyboard: one that names its systems is for them alone. */
const isForIos = ({ platforms }) => !platforms || platforms.includes('ios');

/** The layout in use, which a condition may name although it is chosen on a page of its own. */
const LAYOUT = 'layout';

/**
 * Every row of the shared pages by its id, and every slot as « slot:name »; those of other systems
 * left out. The rows of a card made for some layouts keep its condition, which no page here has.
 */
function sharedRows() {
	const rows = new Map();
	const visit = (value, when) => {
		if (!value || typeof value !== 'object' || !isForIos(value)) return;
		const own = value.when?.id === LAYOUT ? { when: value.when } : when;
		if (value.type)
			rows.set(value.type === 'slot' ? `slot:${value.slot}` : value.id, { ...own, ...value });
		else for (const part of Object.values(value)) visit(part, own);
	};
	visit(common('settings/pages').pages);
	return rows;
}

/** Stops when a shared row is neither used nor left out on purpose, or when one left out is gone. */
function checkSkipped(shared, used, skipped) {
	const left = Object.values(skipped).flatMap((names) => Object.keys(names));
	const wrong = [
		...[...shared.keys()]
			.filter((name) => !used.has(name) && !left.includes(name))
			.map((name) => `${name} is shared, but neither used nor skipped`),
		...left.filter((name) => !shared.has(name)).map((name) => `${name} is skipped, but not shared`),
		...left.filter((name) => used.has(name)).map((name) => `${name} is both used and skipped`)
	];
	if (wrong.length) throw new Error(`settings.toml:\n  ${wrong.join('\n  ')}`);
}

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

/** What « each » stands for, under the names that Android gives the settings. */
const EACH = {
	/** Two fingers, three, then one that slides from a letter: its tap writes the letter. */
	gestures: () =>
		[
			[2, 'Deux doigts'],
			[3, 'Trois doigts'],
			[1, 'Un doigt, sur une lettre']
		].flatMap(([fingers, title]) =>
			FILES.gestures.moves
				.filter(({ id }) => fingers > 1 || id !== 'tap')
				.map(({ id, name, two }) =>
					action(
						`gesture_${fingers}_${id}`,
						fingers === 2 ? two : 'none',
						`${title} : ${name.toLowerCase()}`,
						'Rien'
					)
				)
		),
	layers: () =>
		[
			['shift', 'Majuscule'],
			['alt', 'AltGr']
		].flatMap(([layer, title]) =>
			FILES.gestures.layers.map((key) =>
				action(
					`on_${layer}_${key.id}`,
					key[layer],
					`${keyName(key.id)} avec ${title}`,
					'Comme d’habitude'
				)
			)
		)
};

/** The rows that « each » stands for. */
function each(row) {
	if (!row.each) return [row];
	if (!EACH[row.each]) throw new Error(`settings.toml: nothing is called ${row.each}`);
	return EACH[row.each]();
}

/** A row as the keyboard reads it: its choices and its default written out. */
function completed(own, shared) {
	const { default_of: source, without = [], also, ...rest } = own;
	const isShared = !own.type;
	if (isShared) {
		// A slot has no text in the shared pages: its name is written here, for its page and for the search.
		const free = [
			'id',
			'help',
			'needs',
			'without',
			'byKeys',
			...(own.id.startsWith('slot:') ? ['label'] : [])
		];
		const extra = Object.keys(own).filter((key) => !free.includes(key));
		if (extra.length)
			throw new Error(`settings.toml: ${own.id} is shared, it cannot change ${extra}`);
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
	if (type === 'slot') {
		if (!label) throw new Error(`settings.toml: ${own.id} has no label`);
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

/** The pages of settings, checked once here rather than on each phone. */
function checkedPages() {
	const { pages, skipped } = OWN;
	const shared = sharedRows();
	for (const page of pages)
		page.rows = page.rows.flatMap(each).map((row) => completed(row, shared));
	const rows = pages.flatMap((page) => page.rows);
	const ids = new Set(rows.map((row) => row.id));
	if (ids.size !== rows.length) throw new Error('settings.toml: two rows have the same id');
	const seen = new Set(
		pages.filter((page) => !page.isHidden).flatMap((page) => page.rows.map((row) => row.id))
	);
	checkSkipped(shared, ids, skipped);
	for (const row of rows) {
		// A condition on a setting iOS does not have is that of its default, which holds.
		if (row.when && row.when.id !== LAYOUT && !ids.has(row.when.id)) delete row.when;
		// The search names what hides a row, and leads there: it must stand on a page.
		const cause = rows.find((one) => one.id === row.when?.id);
		if (cause && !seen.has(cause.setBy ?? cause.id))
			throw new Error(`settings.toml: ${row.id} depends on ${cause.id}, which no page shows`);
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
	const { hoursDays, keysMost, clips } = common('widgets').limits;
	fs.writeFileSync(
		path.join(RESOURCES, 'statistics.json'),
		JSON.stringify({ ...makeData.statistics(), widgets: { hoursDays, keysMost, clips } })
	);
	fs.writeFileSync(path.join(RESOURCES, 'clipboard.json'), JSON.stringify(clipboard));
	// The tests hold the colors and the rows of keys of the code to these.
	fs.writeFileSync(path.join(OUT, 'shared.json'), JSON.stringify(FILES));
	fs.cpSync(CASES, path.join(OUT, 'cases'), { recursive: true });
	for (const id of KEYLAYOUTS)
		fs.copyFileSync(
			repoPaths.abs('layouts.registry', id, `${id}.keylayout`),
			path.join(OUT, 'cases', `${id}.keylayout`)
		);
	for (const file of [LEARNED_CASES, SPEED_CASES, FORM_CASES, WIDGET_CASES])
		fs.copyFileSync(file, path.join(OUT, 'cases', path.basename(file)));
	return countOf(pages);
}

const countOf = (pages) => pages.flatMap((page) => page.rows).length;

/** Writes what the widgets read: the shared catalogue with the places of the keys, and what iOS asks them for. */
function widgets() {
	const catalog = common('widgets');
	const analysis = JSON.parse(
		fs.readFileSync(repoPaths.abs('analyzer', 'catalog/common/analysis_model.json'), 'utf8')
	);
	const { upper, home, lower } = FILES.shapes.rows;
	fs.writeFileSync(
		path.join(RESOURCES, 'widgets.json'),
		JSON.stringify({
			...catalog,
			fingering: analysis.fingerings.standard,
			rows: { upper, home, lower },
			usualEmojis: common('emoji').usual.split(' '),
			practice: common('practice').words,
			warm: FILES.look.orange
		})
	);
	writeWidgets(WIDGETS, catalog, (language) =>
		JSON.parse(fs.readFileSync(path.join(LOCALES, `${language}.json`), 'utf8'))
	);
}

/** Writes all that the keyboard carries. */
function everything() {
	for (const old of [RESOURCES, WIDGETS]) fs.rmSync(old, { recursive: true, force: true });
	fs.mkdirSync(RESOURCES, { recursive: true });
	const count = settings();
	wraps();
	shared();
	widgets();
	words();
	console.log(`${count} settings, ${Object.keys(LANGUAGES).length} vocabularies.`);
}

const [only, ...rest] = process.argv.slice(2);
if (only === undefined) everything();
else if (only === 'settings' && rest.length === 0)
	console.log(`${countOf(checkedPages())} settings, checked.`);
else throw new Error('usage: make-resources.mjs [settings]');
