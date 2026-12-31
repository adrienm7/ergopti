// tools/test/mutation/tools/build/ios-resources.test.js

/**
 * ==============================================================================
 * MODULE: iOS Keyboard Resources Tests
 * DESCRIPTION:
 * Runs make-resources.mjs and make-project.mjs ({ergoptia.ios}/tools) on a small
 * repository with a scripted Swift: each file the keyboard carries, and each mistake
 * of the settings that stops the build.
 *
 * ROOT CAUSE ENCODED:
 * The keyboard reads these files without checking them, and a setting that is not
 * sound shows on a phone as a page that is empty. The build is where it must stop.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import { stringify } from 'smol-toml';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { runModule, sandbox, toolOf } from './lib/phone-tools.js';

const PACK = pathToFileURL(repoPaths.abs('ergoptia.android', 'tools', 'layout-pack.mjs')).href;
const { writeLayout } = await import(PACK);
const PAGES = repoPaths.abs('tools.lib', 'menu', 'phone-pages.cjs');
const TOUCH = path.join('packages', 'features/touch-keyboard');
const [IOS, ANDROID] = ['ergoptia.ios', 'ergoptia.android'];
const OUT = `${IOS}/out`;
const CARRIED = `${OUT}/carried`;

const choice = (id, name = id) => ({ id, name });
/** What only Android has. */
const GRAY = { platforms: ['android'], unavailable: 'grey', reason_key: 'why' };
const SHARED = {
	look: { accents: ['blue'], sets: ['flat'], themes: [choice('dark'), choice('light')] },
	shapes: { last: 'cut,copy' },
	arrangements: {
		...{ actions: [choice('enter', 'Entrée'), choice('droid')], androidOnly: ['droid'] },
		...{ bottom: ['enter'], rows: { compact: 'enter,space' } }
	},
	gestures: {
		moves: [
			{ id: 'tap', name: 'Toucher', two: 'copy' },
			{ id: 'up', name: 'Haut', two: 'text' }
		],
		actions: [choice('none', 'Nothing'), choice('copy', 'Copier'), choice('text'), choice('droid')],
		androidOnly: ['droid'],
		layers: [{ id: 'enter', shift: 'copy', alt: 'none' }]
	},
	'settings/choices': { sizes: [choice('big'), choice('small')] },
	'settings/profiles': {
		profiles: [
			{ id: 'plain', name: 'Plain', help: 'As it was', set: ['sound=false', 'height*=7'] },
			{ id: 'own', name: 'Own', help: 'Of the phone', set: ['theme=light'] }
		]
	},
	hotstrings: { families: [choice('dates')] },
	themes: { groups: [choice('calm')], ready: [choice('night')] },
	typing: { accents: { e: 'éè' } },
	morse: { _comment: 'why', figures: { drawn: 1 }, codes: { a: '.-' } },
	emoji: { usual: 'a' },
	mail: { most: 1 },
	texts: { settings: { missing: '{name}, not on {system}' } },
	'settings/pages': {
		menu: [{ id: 'main', title: 'One', help: 'What it holds', pages: [] }],
		pages: {
			main: [
				{
					id: 'part',
					title: 'Part',
					rows: [
						{ id: 'sound', type: 'switch', default: true, label: 'Sound', when: { id: 'gone' } },
						{
							id: 'theme',
							type: 'choice',
							default: 'dark',
							label: 'Theme',
							choices: 'look.themes'
						},
						{ type: 'slot', slot: 'preview', label: 'Preview' },
						{ id: 'phone', type: 'switch', default: false, label: 'Phone', ...GRAY },
						{ type: 'slot', slot: 'place', label: 'Place' }
					]
				}
			]
		}
	}
};
const CLIPBOARD = { days: [{ count: 7, name: 'A week' }], usual: 7 };
/** The name of the rows that iOS alone has. */
const LABEL = 'Own';
const ROWS = [
	{ id: 'sound', help: 'Heard' },
	{ id: 'theme' },
	{ id: 'slot:preview' },
	{ label: LABEL, id: 'height', type: 'slider', default: 5, min: 1, max: 9, step: 1 },
	{ label: LABEL, id: 'days', type: 'choice', default: 7, choices: 'clipboard.days' },
	{
		label: LABEL,
		id: 'size',
		type: 'choice',
		default: 'small',
		choices: 'choices.sizes',
		without: ['big']
	},
	{ label: LABEL, id: 'keys', type: 'row', default_of: 'arrangements.rows.compact' },
	{
		label: LABEL,
		id: 'edits',
		type: 'text',
		default_of: 'shapes.last',
		follows: 'sound',
		when: { id: 'sound' }
	},
	{ label: LABEL, id: 'tint', type: 'color', default: '' },
	{ label: LABEL, id: 'forget', type: 'action', forgets: 'words' },
	{ label: LABEL, id: 'again', type: 'action', restores: ['sound', 'height'] }
];
const ON_PAGES = new Set(['sound', 'theme', 'slot:preview']);
/** The rows of iOS alone stand where the shared pages have one place for them. */
const fillsFor = (rows) => ({
	'slot:place': rows
		.map((row) => row.id ?? `slot:${row.each}`)
		.filter((name) => !ON_PAGES.has(name))
});

/** Plants the repository the tool reads. */
function plant(
	box,
	{ rows, fills = fillsFor(rows), lists = [], symbols = { main: 'star' }, shared }
) {
	const settings = { profiles: { own: 'Of iOS' }, rows: { one: rows, lists }, fills, symbols };
	box.plant(`${IOS}/data/settings.toml`, stringify(settings));
	for (const [name, value] of Object.entries({ ...SHARED, ...shared }))
		box.plant(`${TOUCH}/catalog/common/${name}.json`, value);
	box.plant('i18n.package/locales/fr.json', { why: 'Because.' });
	box.plant(
		'tools.lib/menu/phone-pages.cjs',
		`module.exports = require(${JSON.stringify(PAGES)});\n`
	);
	box.plant('clipboard.package/catalog/common/clipboard.json', CLIPBOARD);
	const group = {
		i18n: 'menu.shortcuts.wrap_group_quotes',
		pairs: [{ left: '«', right: '»', more: 1 }]
	};
	box.plant('keyboard.package/catalog/common/wrap_symbols/wrap_symbols.json', { groups: [group] });
	box.plant(`${ANDROID}/tools/layout-pack.mjs`, `export * from ${JSON.stringify(PACK)};\n`);
	box.plant('hotstrings.catalog/common/magic_key_space.json', '"spaces"');
	box.plant(
		`${ANDROID}/tools/make-data.cjs`,
		'module.exports = { statistics: () => ({ days: 30 }) };'
	);
	box.plant(`${TOUCH}/catalog/common/emoji/words.txt`, 'words of the emojis');
	box.plant('metrics/tests/common/unit/live_wpm_produced_text_vectors.json', 'speed');
	for (const language of ['french', 'english'])
		box.plant(`dictionary.package/catalog/languages/${language}/never_suggested.txt`, language);
	box.plant(`${TOUCH}/tests/android/unit/case.json`, 'a case');
	box.plant('dictionary.package/tests/common/unit/learned_vectors.json', 'learned');
	box.plant('hotstrings/tests/common/unit/cascade.cases.json', 'chains');
	for (const id of ['ergopti', 'ergol', 'optimot'])
		box.plant(`layouts.registry/${id}/${id}.keylayout`, `keys of ${id}`);
	box.plant('dictionary.package/catalog/common/charset.txt', 'abc');
	box.plant('dictionary.package/catalog/languages/context.toml', 'weight = 1');
}

const BIG = { name: 'Big', board: {} };
const SIGNALS = { name: 'Signals', board: { way: 'morse' } };

/** What the Android build leaves: two layouts in one file, a board of big keys and one of signals. */
function assets(box) {
	const out = `${ANDROID}/out`;
	const layout = { name: 'One', language: 'fr', rows: { KeyA: ['a', null, null, null] }, dead: {} };
	const lines = [
		`one\t${writeLayout(layout)}`,
		`other\t${writeLayout({ ...layout, name: 'Other' })}`,
		`big\t${JSON.stringify(BIG)}`,
		`signals\t${JSON.stringify(SIGNALS)}`
	];
	box.plant(`${out}/assets/layouts/o.txt`, `${lines.join('\n')}\n`);
	box.plant(`${out}/assets/hotstrings/dates.tsv`, 'a\tb');
	box.plant(`${out}/assets/index.json`, [
		['big', 'Big'],
		['one', 'One'],
		['other', 'Other']
	]);
	for (const name of ['boards.json', 'scores.tsv', 'emoji-list.txt', 'braille/fr.json'])
		box.plant(`${out}/assets/${name}`, name);
	box.plant(`${out}/assets/emoji-license.txt`, 'who');
	for (const name of ['cases', 'braille', 'braille-likely']) box.plant(`${out}/${name}.tsv`, name);
}

/** Runs the tool; `settings` is its only argument unless the test gives others. */
async function made(t, options = {}) {
	const { argv = ['settings'], rows = ROWS, swift, ...more } = options;
	const box = sandbox(t);
	plant(box, { rows, ...more });
	box.plant(`${CARRIED}/stale.txt`, 'from the last build');
	const calls = [];
	const execFileSync = (program, args) => {
		calls.push([program, ...args]);
		if (program === 'node') assets(box);
		if (program === 'swift' && swift) throw swift;
		if (args.includes('--show-bin-path')) return `${box.at('bin')}\n`;
		if (program.endsWith('vocabulary-image'))
			for (const [i, file] of args.slice(-2).entries()) fs.writeFileSync(file, `image ${i}`);
		return '';
	};
	const said = await runModule(t, toolOf('ios', 'make-resources.mjs'), {
		argv,
		fakes: {
			'node:child_process': { execFileSync },
			'#paths': { default: box.paths }
		}
	});
	return { ...said, box, calls };
}

test('all that the keyboard carries is written, and what an earlier build left is gone', async (t) => {
	const { error, out, box, calls } = await made(t, { argv: [] });
	assert.equal(error, undefined);
	assert.deepEqual(out, [`${ROWS.length} settings, 2 vocabularies.`]);
	assert.deepEqual(fs.readdirSync(box.at(CARRIED)).sort(), [
		...['boards.json', 'braille', 'clipboard.json', 'emoji-license.txt', 'emoji-list.txt'],
		...['emoji-words.txt', 'emoji.json', 'families.json', 'hotstrings', 'index.json', 'layouts'],
		...['magic_key_space.json', 'mail.json', 'scores.tsv', 'settings.json', 'statistics.json'],
		...['typing.json', 'words', 'wraps.json']
	]);
	assert.deepEqual(box.json(`${CARRIED}/statistics.json`), { days: 30 });
	assert.equal(box.read(`${CARRIED}/emoji-words.txt`), 'words of the emojis');
	assert.deepEqual(box.json(`${CARRIED}/wraps.json`), {
		groups: [{ name: 'quotes', pairs: [['«', '»']] }]
	});
	// Each layout has its own file again; a board of signals carries what they mean, and no other does.
	const own = ['big.json', 'one.json', 'other.json', 'signals.json'];
	assert.deepEqual(fs.readdirSync(box.at(CARRIED, 'layouts')).sort(), own);
	assert.deepEqual(box.json(`${CARRIED}/layouts/big.json`), BIG);
	assert.deepEqual(box.json(`${CARRIED}/layouts/signals.json`), {
		...SIGNALS,
		board: { way: 'morse', data: { codes: { a: '.-' } } }
	});
	assert.deepEqual(box.json(`${CARRIED}/layouts/one.json`), {
		...{ name: 'One', language: 'fr', rows: { KeyA: ['a', null, null, null] }, dead: {} }
	});
	assert.deepEqual(box.json(`${CARRIED}/index.json`), [
		['big', 'Big'],
		['one', 'One'],
		['other', 'Other']
	]);
	assert.equal(path.basename(calls[0][1]), 'make-assets.mjs');
	const swift = calls.filter(([program]) => program === 'swift');
	assert.deepEqual(swift[0].slice(-2), ['--product', 'vocabulary-image']);
	const images = calls.filter(([program]) => program === box.at('bin', 'vocabulary-image'));
	const catalog = (...parts) => box.at('dictionary.package', 'catalog', ...parts);
	assert.deepEqual(images[0].slice(1, 4), [
		catalog('common', 'charset.txt'),
		catalog('common', 'dictionaries', 'fr.txt'),
		catalog('languages', 'french', 'context.txt')
	]);
	assert.deepEqual(fs.readdirSync(box.at(CARRIED, 'words')).sort(), [
		...['charset.txt', 'context.toml', 'en.tree', 'en.words', 'fr.tree', 'fr.words'],
		...['never_en.txt', 'never_fr.txt']
	]);
	assert.equal(box.read(`${CARRIED}/words/never_fr.txt`), 'french');
});

test('the tests get the cases of every system and the shared data', async (t) => {
	const { box } = await made(t, { argv: [] });
	assert.deepEqual(fs.readdirSync(box.at(OUT, 'cases')).sort(), [
		...[
			'cascade.cases.json',
			'case.json',
			'ergol.keylayout',
			'ergopti.keylayout',
			'learned_vectors.json'
		],
		...['live_wpm_produced_text_vectors.json', 'optimot.keylayout']
	]);
	for (const name of ['cases', 'braille', 'braille-likely'])
		assert.equal(box.read(`${OUT}/${name}.tsv`), name);
	const shared = box.json(`${OUT}/shared.json`);
	assert.deepEqual(shared.clipboard, { days: [{ id: 7, name: 'A week' }], usual: 7 });
	assert.deepEqual(shared.shapes, SHARED.shapes);
});

test('each row has its choices and its default written out', async (t) => {
	const { box } = await made(t, { argv: [] });
	const { pages, actions, rows: bottom, accents } = box.json(`${CARRIED}/settings.json`);
	const row = Object.fromEntries(pages[0].sections[0].rows.map((one) => [one.id, one]));
	// Its condition is on a setting iOS does not have, whose default holds.
	assert.deepEqual(row.sound, {
		...{ id: 'sound', type: 'switch', label: 'Sound', help: 'Heard', default: true }
	});
	assert.deepEqual(
		[row.theme.values, row.theme.names],
		[
			['dark', 'light'],
			['dark', 'light']
		]
	);
	assert.deepEqual(row.days.values, [7]);
	assert.deepEqual(row.size.values, ['small']);
	assert.equal(row.keys.default, 'even,enter,space');
	assert.equal(row.edits.default, 'cut,copy');
	assert.deepEqual(row.edits.when, { id: 'sound' });
	assert.deepEqual(row['slot:preview'], {
		...{ id: 'slot:preview', type: 'slot', label: 'Preview', default: '' }
	});
	const { sections, ...page } = pages[0];
	assert.deepEqual(page, {
		...{ id: 'main', title: 'One', help: 'What it holds', part: 'main', symbol: 'star' }
	});
	assert.deepEqual([sections.length, sections[0].id, sections[0].title], [1, 'part', 'Part']);
	assert.deepEqual(
		sections[0].rows.map(({ id }) => id),
		[...ROWS.slice(0, 3).map(({ id }) => id), 'phone', ...ROWS.slice(3).map(({ id }) => id)],
		'each row stands where the shared pages have it'
	);
	assert.deepEqual(row.phone, {
		...{ id: 'phone', type: 'missing', label: 'Phone, not on iOS', reason: 'Because.' }
	});
	assert.deepEqual(actions, [choice('enter', 'Entrée')], 'what only Android does is left out');
	assert.deepEqual([bottom, accents], [['enter'], ['blue']]);
});

test('a profile sets each mode of the keyboard, in the words of iOS where it has its own', async (t) => {
	const { box } = await made(t, { argv: [] });
	const { profiles, themeGroups, readyThemes, letterAccents } = box.json(
		`${CARRIED}/settings.json`
	);
	assert.deepEqual(profiles, [
		{
			...{ id: 'plain', name: 'Plain', help: 'As it was' },
			values: { sound: false, heightFold: 7, heightOpen: 7, heightWhole: 7 }
		},
		{ id: 'own', name: 'Own', help: 'Of iOS', values: { theme: 'light' } }
	]);
	assert.deepEqual([themeGroups, readyThemes], [[choice('calm')], [choice('night')]]);
	assert.deepEqual(letterAccents, { e: 'éè' });
	const gone = { 'settings/profiles': { profiles: [] } };
	const { error } = await made(t, { argv: [], shared: gone });
	assert.equal(error.message, 'settings.toml: no profile is called own');
});

test('« each » stands for every gesture and every key of a layer', async (t) => {
	const names = ['gestures2', 'gestures3', 'gestures1', 'layersShift', 'layersAlt'];
	const back = { id: 'back', type: 'action', restores_each: ['gestures2'], label: LABEL };
	const rows = [...ROWS, ...names.map((each) => ({ each })), back];
	const { box, out } = await made(t, { argv: [], rows });
	assert.deepEqual(out, [`${ROWS.length + 5 + 2 + 1} settings, 2 vocabularies.`]);
	const added = box
		.json(`${CARRIED}/settings.json`)
		.pages[0].sections[0].rows.slice(ROWS.length + 1);
	assert.deepEqual(added.pop().restores, ['gesture_2_tap', 'gesture_2_up']);
	assert.deepEqual(
		added.map(({ id, default: usual, label }) => [id, usual, label]),
		[
			['gesture_2_tap', 'copy', 'Deux doigts : toucher'],
			// A text of the user's own is no action of this keyboard.
			['gesture_2_up', 'none', 'Deux doigts : haut'],
			['gesture_3_tap', 'none', 'Trois doigts : toucher'],
			['gesture_3_up', 'none', 'Trois doigts : haut'],
			['gesture_1_up', 'none', 'Un doigt, sur une lettre : haut'],
			['on_shift_enter', 'copy', 'Entrée avec Majuscule'],
			['on_alt_enter', 'none', 'Entrée avec AltGr']
		]
	);
	assert.deepEqual(added[0].values, ['none', 'copy']);
	assert.deepEqual([added[0].names[0], added[5].names[0]], ['Rien', 'Comme d’habitude']);
});

test('the settings alone are checked on a host without Swift, and nothing is written', async (t) => {
	const { error, out, calls, box } = await made(t);
	assert.equal(error, undefined);
	assert.deepEqual(out, [`${ROWS.length} settings, checked.`]);
	assert.deepEqual(calls, []);
	assert.deepEqual(fs.readdirSync(box.at(CARRIED)), ['stale.txt']);
	for (const argv of [['other'], ['settings', 'more']]) {
		const wrong = await made(t, { argv });
		assert.equal(wrong.error.message, 'usage: make-resources.mjs [settings]');
	}
});

test('a Swift that fails stops the build', async (t) => {
	const swift = new Error('swift is not installed');
	const { error, out } = await made(t, { argv: [], swift });
	assert.equal(error, swift);
	assert.deepEqual(out, []);
});

const refusal = async (t, options) => (await made(t, options)).error?.message;
const own = (...more) => ({ rows: [...ROWS, ...more] });

test('every row has its place on the shared pages, and every place its row', async (t) => {
	assert.equal(
		await refusal(t, { rows: ROWS.slice(1).filter(({ id }) => !/again|edits/.test(id)) }),
		'settings.toml: nothing stands for sound, on sound'
	);
	assert.equal(
		await refusal(t, {
			rows: [...ROWS, { id: 'x', type: 'color', default: '' }],
			fills: fillsFor(ROWS)
		}),
		'settings.toml: no page has a place for x'
	);
	assert.equal(
		await refusal(t, { fills: { ...fillsFor(ROWS), 'slot:gone': ['nowhere'] } }),
		'settings.toml: no page has slot:gone'
	);
	assert.equal(await refusal(t, { symbols: {} }), 'settings.toml: the page main has no symbol');
	assert.equal(
		await refusal(t, {
			rows: ROWS.map((row) => (row.id === 'tint' ? { ...row, label: undefined } : row))
		}),
		undefined,
		'a row without a name takes that of its place'
	);
	assert.equal(
		await refusal(t, own({ id: 'gone' })),
		'settings.toml: no shared row is called gone'
	);
	assert.equal(await refusal(t, own({ id: 'theme' })), 'settings.toml: two rows are called theme');
	assert.equal(
		await refusal(t, { rows: [{ id: 'sound', default: false, label: 'x' }, ...ROWS.slice(1)] }),
		'settings.toml: sound is shared, it cannot change default,label'
	);
});

test('what code draws, what another setting hides and what is on no page', async (t) => {
	const pages = SHARED['settings/pages'];
	const [part] = pages.pages.main;
	const shared = (more, section = {}) => ({
		'settings/pages': {
			menu: [{ ...pages.menu[0], pages: [{ id: 'more', title: 'More', help: 'Rest' }] }],
			pages: { main: [{ ...part, ...section }], more }
		}
	});
	const symbols = { main: 'star', more: 'circle' };
	const kept = { id: 'kept', type: 'switch', default: true, label: LABEL };
	const byCode = [
		{
			id: 'all',
			title: 'All',
			rows: [{ type: 'slot', slot: 'view', label: 'View', byCode: ['ios'] }]
		}
	];
	const hidden = { when: { id: 'sound', in: [true], and: { id: 'gone', in: [1] } } };
	const { error, box } = await made(t, {
		...{ argv: [], symbols, lists: [kept], shared: shared(byCode, hidden) }
	});
	assert.equal(error, undefined);
	const [main, more, lists] = box.json(`${CARRIED}/settings.json`).pages;
	const row = Object.fromEntries(main.sections[0].rows.map((one) => [one.id, one]));
	// The section waits for a setting, and so does each of its rows; one iOS lacks is as its default, which holds.
	assert.deepEqual(row.theme.when, { id: 'sound', in: [true] });
	assert.deepEqual(row.edits.when, { id: 'sound', and: [{ id: 'sound', in: [true] }] });
	assert.deepEqual([more.isCode, more.part], [true, 'main']);
	assert.deepEqual(more.sections[0].rows, [
		{ id: 'slot:view', type: 'slot', label: 'View', default: '' }
	]);
	assert.deepEqual([lists.id, lists.isHidden], ['lists', true]);
	assert.deepEqual(
		lists.sections[0].rows.map(({ id }) => id),
		['kept']
	);
	const line = { id: 'a', label: 'A', ...GRAY };
	const slot = { type: 'slot', slot: 'preview', label: 'Preview', lines: [line] };
	const lined = { rows: part.rows.map((one) => (one.slot === 'preview' ? slot : one)) };
	const lines = await made(t, { argv: [], symbols, shared: shared(byCode, lined) });
	const ids = lines.box
		.json(`${CARRIED}/settings.json`)
		.pages[0].sections[0].rows.map(({ id }) => id);
	assert.deepEqual(
		ids.slice(2, 5),
		['slot:preview', 'a', 'phone'],
		'what a slot lacks comes after it'
	);
});

test('a name of the shared data that is gone, or of nothing, is told', async (t) => {
	const text = { id: 'x', type: 'text', label: LABEL };
	for (const name of ['shapes.gone', 'gone.last.more'])
		assert.equal(
			await refusal(t, own({ ...text, default_of: name })),
			`settings.toml: the shared data has no ${name}`
		);
	assert.equal(await refusal(t, own({ each: 'keys' })), 'settings.toml: nothing is called keys');
	assert.equal(
		await refusal(t, own({ ...text, default: '', follows: 'phone' })),
		'settings.toml: x follows phone, which iOS lacks'
	);
});

test('a row that is not sound is refused by its name', async (t) => {
	const slider = { type: 'slider', default: 5, min: 1, max: 9, step: 1 };
	const list = { type: 'choice', choices: 'look.themes' };
	for (const row of [
		{ type: 'color', default: 'blue' },
		{ type: 'switch', default: 'yes' },
		{ type: 'text', default: 3 },
		{ type: 'row', default: 'enter' },
		{ ...list, default: 'gone' },
		{ type: 'choice', default: 'a', values: ['a', 'b'], names: ['A'] },
		{ type: 'action', default: 'x', forgets: 'words' },
		{ type: 'action', forgets: 'everything' },
		{ type: 'action', restores: ['gone'] },
		{ ...slider, default: 0 },
		{ ...slider, default: 10 },
		{ ...slider, step: 0 },
		{ type: 'dial' }
	])
		assert.equal(
			await refusal(t, own({ id: 'x', label: LABEL, ...row })),
			`settings.toml: x is no sound ${row.type}`,
			JSON.stringify(row)
		);
});

/** make-project.mjs, from this description of the project. */
async function project(t, { text = 'id: ${APP_ID}\nteam: "${APP_TEAM}"\n', argv, env = {} } = {}) {
	const box = sandbox(t);
	box.plant(`${IOS}/project.yml`, text);
	box.plant(`${IOS}/data/release.json`, { name: '1.2.3', code: 45 });
	const calls = [];
	const manifest = {
		reverse_dns: { current: 'org.example' },
		products: { app: { current: { display: 'Shown', asset_stem: 'shown' } } }
	};
	const names = await runModule(t, toolOf('ios', 'app-names.mjs'), {
		env: { GITHUB_RUN_NUMBER: '', ...env },
		fakes: { '#paths': { default: box.paths }, '#products': { default: { manifest } } }
	});
	const said = await runModule(t, toolOf('ios', 'make-project.mjs'), {
		...{ argv, env },
		fakes: {
			'node:child_process': { execFileSync: (...call) => calls.push(call) },
			'#paths': { default: box.paths },
			'./app-names.mjs': names.module,
			'./make-icon.mjs': { ICON: 'Icon', writeIcon: async (folder) => calls.push(['icon', folder]) }
		}
	});
	return { ...said, box, calls };
}

test('the project of Xcode gets the names, the version and the team of its environment', async (t) => {
	const text =
		'${APP_ID} ${APP_GROUP} ${APP_NAME} ${APP_VERSION} ${APP_BUILD} ${APP_ICON} [${APP_TEAM}] ${APP_ROOT}';
	const { error, box, calls } = await project(t, { text });
	assert.equal(error, undefined);
	const id = 'org.example.clavier';
	assert.equal(box.read(`${OUT}/project.yml`), `${id} group.${id} Shown 1.2.3 45 Icon [] ..`);
	assert.equal(box.read(`${OUT}/app-id.txt`), `${id}\n`, 'the simulator finds the app by it');
	const asked = ['generate', '--spec', box.at(OUT, 'project.yml'), '--project', box.at(OUT)];
	assert.deepEqual(calls, [
		['icon', box.at(OUT, 'App.xcassets')],
		['xcodegen', asked, { stdio: 'inherit' }]
	]);
	const signed = await project(t, { argv: ['/my/xcodegen'], env: { APPLE_TEAM_ID: 'TEAM' } });
	assert.match(signed.box.read(`${OUT}/project.yml`), /^team: "TEAM"$/m);
	assert.equal(signed.calls[1][0], '/my/xcodegen');
	const numbered = { text: '${APP_BUILD}', env: { GITHUB_RUN_NUMBER: '7' } };
	const { box: run } = await project(t, numbered);
	assert.equal(run.read(`${OUT}/project.yml`), '45.7', 'who tries an app can say which one');
});

test('a name of the project without a value stops before Xcode', async (t) => {
	const { error, calls } = await project(t, { text: '${APP_COLOR}' });
	assert.equal(error.message, 'project.yml: APP_COLOR has no value');
	assert.ok(!calls.some(([program]) => program === 'xcodegen'));
});
