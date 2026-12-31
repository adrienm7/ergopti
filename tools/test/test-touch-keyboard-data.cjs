// tools/test/test-touch-keyboard-data.cjs

/**
 * ==============================================================================
 * MODULE: Phone Keyboard Data Gate
 * DESCRIPTION:
 * Holds the data the phone keyboards share: each file to the others and to the
 * catalogs it names. Android and iOS read it at build time, so a wrong line would
 * otherwise show on a phone first.
 *
 * ROOT CAUSES:
 * 1. The words of the emojis are found by line number: one line more or less in
 *    either file gives every emoji after it the words of its neighbor.
 * 2. A widget of the home screen is drawn by each phone from shared data: one that
 *    teaches a hotstring that is gone, or has no case, is wrong on both.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { FIELDS, refused, shown } = require('./lib/composed-widget.cjs');

const data = (...parts) =>
	fs.readFileSync(
		repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common', ...parts),
		'utf8'
	);

/**
 * What is wrong with the emojis and their words.
 * @param {string} list The content of list.txt.
 * @param {string} words The content of words.txt.
 * @returns {string[]} The problems, none when the files agree.
 */
function emojiProblems(list, words) {
	const [versions, ...lines] = list.trimEnd().split('\n');
	const emojis = lines.filter((line) => !line.startsWith('# ')).map((line) => line.split('\t'));
	const found = words.trimEnd().split('\n');
	const problems = [];
	if (!/^# Unicode [\d.]+, CLDR [\d.]+$/.test(versions)) problems.push('no versions');
	if (emojis.length !== found.length)
		problems.push(`${emojis.length} emojis, ${found.length} lines of words`);
	if (new Set(emojis.map(([emoji]) => emoji)).size !== emojis.length) problems.push('a twin');
	for (const line of found) {
		const others = line.slice(line.indexOf('|') + 1).split(' ');
		// In order, they compress better, and the npm package has no room to lose.
		if (others.join() !== [...new Set(others)].sort().join())
			problems.push(`out of order: ${line}`);
	}
	emojis.forEach(([emoji, name], i) => {
		// The French name comes first on both sides, so it ties the two lines together.
		const plain = (name ?? '')
			.toLowerCase()
			.replaceAll('œ', 'oe')
			.replaceAll('æ', 'ae')
			.normalize('NFD')
			.replace(/\p{M}/gu, '')
			.split(/[^\p{L}\p{N}]+/u)
			.filter(Boolean)
			.join(' ');
		if (!plain || found[i]?.split(/[;|]/)[0] !== plain) problems.push(`${emoji}: other words`);
	});
	return problems;
}

const list = data('emoji', 'list.txt');
const words = data('emoji', 'words.txt');
assert.deepEqual(emojiProblems(list, words), []);
const shifted = words.split('\n').slice(1).join('\n');
assert.match(emojiProblems(list, shifted)[0], /lines of words/, 'a line lost is seen');
assert.ok(
	emojiProblems(list, `${shifted.trimEnd()}\nx|\n`).length > 1000,
	'words that slid by one line are seen'
);
assert.match(data('emoji', 'license.txt'), /UNICODE LICENSE V3/, 'the data keeps its license');

/** The choices of a file must be told apart, and a phone stores their ids. */
for (const file of [
	'shapes',
	'arrangements',
	'look',
	'themes',
	'hotstrings',
	'emoji',
	'mail',
	'gestures',
	'statistics'
])
	for (const [name, value] of Object.entries(JSON.parse(data(`${file}.json`)))) {
		if (!Array.isArray(value) || value[0]?.id === undefined) continue;
		const ids = value.map(({ id }) => id);
		assert.deepEqual(ids, [...new Set(ids)], `${file}.json: ${name} names an id twice`);
	}
const catalog = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('hotstrings', '_generated', 'web', 'catalogue', 'index.json'),
		'utf8'
	)
).families.flatMap(({ id, sections }) => [id, ...sections.map((s) => `${id}.${s.id}`)]);
for (const { id } of JSON.parse(data('hotstrings.json')).families)
	assert.ok(catalog.includes(id), `hotstrings.json: the catalog has no family « ${id} »`);

/** A ready-made theme reads at AAA as it is written, on both ends of its background, and shares no id with another theme. */
const { contrast: least, themes: madeOfHues } = JSON.parse(data('look.json'));
const light = (color) =>
	[0.2126, 0.7152, 0.0722].reduce((sum, weight, i) => {
		const v = Number.parseInt(color.slice(1 + 2 * i, 3 + 2 * i), 16) / 255;
		return sum + weight * (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
	}, 0);
const contrastOf = (a, b) => {
	const [dark, bright] = [light(a), light(b)].sort((x, y) => x - y);
	return (bright + 0.05) / (dark + 0.05);
};
const { groups, ready } = JSON.parse(data('themes.json'));
assert.equal(Math.round(contrastOf('#000000', '#ffffff')), 21, 'the contrast is that of WCAG');
for (const theme of ready) {
	const named = `themes.json: ${theme.id}`;
	assert.ok(!madeOfHues.some(({ id }) => id === theme.id), `${named} is in look.json`);
	assert.ok(
		groups.some(({ id }) => id === theme.group),
		`${named} has no group « ${theme.group} »`
	);
	for (const on of ['key', 'top', 'back'])
		assert.ok(contrastOf(theme.ink, theme[on]) >= least.text, `${named}, ink on ${on}`);
	assert.ok(contrastOf(theme.accent, theme.key) >= least.sign, `${named}, accent`);
}

/** Each period of the statistics is longer than the one before, and the last one says how long a day is kept. */
const { periods } = JSON.parse(data('statistics.json'));
periods.forEach(({ days: length, name }, i) =>
	assert.ok(
		Number.isInteger(length) && length > (periods[i - 1]?.days ?? 0),
		`statistics.json: « ${name} » is no longer than the period before it`
	)
);

/** A name iOS skips must be the one of an action, or iOS would offer a key that does nothing. */
const { actions, androidOnly } = JSON.parse(data('arrangements.json'));
for (const id of androidOnly)
	assert.ok(
		actions.some((action) => action.id === id),
		`arrangements.json: androidOnly names no action « ${id} »`
	);

/** What a copy is must be told by its form, and by one form only. */
const clipboard = JSON.parse(
	fs.readFileSync(repoPaths.abs('clipboard.package', 'catalog', 'common', 'clipboard.json'), 'utf8')
);
const { kinds } = clipboard;
const recognized = (text) =>
	Object.entries(kinds)
		.filter(([, { pattern }]) => pattern)
		// JavaScript has no (?i) inside a pattern; Java and Swift have it.
		.filter(([, { pattern }]) => new RegExp(`^(?:${pattern.replace('(?i)', '')})$`, 'i').test(text))
		.map(([id]) => id);
for (const [text, kind] of Object.entries({
	'https://ergopti.fr/a?b': 'link',
	'moi@exemple.fr': 'mail',
	'#6cb6ff': 'color',
	'482 913': 'code',
	'le 25 décembre': undefined
}))
	assert.deepEqual(recognized(text), kind ? [kind] : [], text);
/** Each part of a copy has a kind with a name, and each tracker is written as the code compares it. */
for (const { kind } of clipboard.parts) assert.ok(kinds[kind]?.name, `no kind « ${kind} »`);
const { everywhere, sites, redirects } = clipboard.trackers;
for (const list of [everywhere, ...sites.map(({ names }) => names)]) {
	assert.equal(new Set(list).size, list.length, 'a tracker is written twice');
	for (const name of list) assert.match(name, /^[a-z0-9_.-]{2,}\*?$|^r$|^s$|^t$/, name);
}
for (const { site } of [...sites, ...redirects])
	assert.match(site, /^[a-z.]+\.(?:[a-z]+|\*)$/, site);

/** The settings: every setting once, every default among its choices, every condition on a setting that exists. */
const { pages, stored } = JSON.parse(data('settings', 'pages.json'));
const choices = JSON.parse(data('settings', 'choices.json'));
const rows = Object.values(pages).flatMap((sections) =>
	sections.flatMap((section) => section.rows)
);
const settings = new Map(rows.filter(({ id }) => id).map((row) => [row.id, row]));
assert.equal(settings.size, rows.filter(({ id }) => id).length, 'a setting is described twice');
const lists = {
	choices,
	look: JSON.parse(data('look.json')),
	themes: JSON.parse(data('themes.json')),
	clipboard
};
/** The groups of signs that wrap a selection: one switch for each group of the computers, on where theirs is. */
const wraps = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'keyboard/data/wrap_symbols/wrap_symbols.json'),
		'utf8'
	)
).groups.map((group) => [
	group.i18n.replace('menu.shortcuts.wrap_group_', 'wrap_'),
	group.default_enabled
]);
assert.deepEqual(
	rows.filter(({ id }) => id?.startsWith('wrap_')).map((row) => [row.id, row.default]),
	wraps,
	'pages.json: the signs around a selection follow wrap_symbols.json'
);
const TYPES = { switch: 'boolean', slider: 'number', color: 'string' };
for (const row of rows) {
	if (row.type === 'slot') continue;
	if (row.type === 'choice') {
		const ids = [row.choices].flat().flatMap((list) => {
			const [file, name] = list.split('.');
			return lists[file][name].map(({ id, count }) => id ?? count);
		});
		if (row.first) ids.push('');
		assert.ok(ids.includes(row.default), `${row.id}: « ${row.default} » is none of its choices`);
	} else assert.equal(typeof row.default, TYPES[row.type], row.id);
	if (row.follows) assert.ok(settings.has(row.follows), `${row.id}: no setting ${row.follows}`);
	if (row.type === 'slider')
		assert.ok(row.min <= row.default && row.default <= row.max, `${row.id}: beyond its ends`);
}
for (const { id, slot, more } of rows)
	assert.ok(
		more === undefined || (more === true && !slot),
		`${id ?? slot}: more is true, or absent`
	);
assert.ok(
	Object.values(pages).every((sections) =>
		sections.some((section) => section.rows.some((row) => !row.more))
	),
	'a page would open empty'
);
/** The rows only iOS has are declared in its own file. */
const iosRows = [
	...fs
		.readFileSync(repoPaths.abs('ergoptia.ios', 'data', 'settings.toml'), 'utf8')
		.matchAll(/\{ id = "(\w+)", type = "switch", default = (true|false)/g)
].map(([, id, on]) => ({ id, default: on === 'true' }));
for (const it of [...rows, ...Object.values(pages).flat()])
	for (let { when } = it; when; when = when.and)
		if (!settings.has(when.id))
			assert.equal(
				when.default,
				[...stored, ...iosRows].find(({ id }) => id === when.id)?.default ?? null,
				`when: « ${when.id} » is no setting, or has another default`
			);
/** What is stored without a row: declared once, and never beside a row of the same name. */
assert.equal(new Set(stored.map(({ id }) => id)).size, stored.length, 'stored: a name twice');
for (const { id } of stored) assert.ok(!settings.has(id), `stored: « ${id} » has its own row`);
const themes = lists.look.themes.map(({ id }) => id);
for (const { when } of [...rows, ...Object.values(pages).flat()])
	if (when?.id === 'theme') {
		assert.equal(when.default, themes[0], 'the first theme is the one until the user chooses');
		for (const id of when.in ?? when.notIn) assert.ok(themes.includes(id), `when: no theme ${id}`);
	}

/** The times of a physical keyboard are those of the computers, until the user chooses; a one-shot lasts seconds here. */
const tapHold = fs.readFileSync(
	repoPaths.abs('tap_hold.package', '_generated', 'android', 'engine', 'TapHoldData.java'),
	'utf8'
);
const SECOND_MS = 1000;
for (const [id, name, unit] of [
	['homeHold', 'HOME_HOLD_MS', 1],
	['homeIdle', 'HOME_IDLE_MS', 1],
	['rolesTime', 'ACTIVATION_MS', 1],
	['rolesOnce', 'ONE_SHOT_TIMEOUT_MS', SECOND_MS]
])
	assert.equal(
		settings.get(id).default * unit,
		Number(new RegExp(`\\b${name} = (\\d+)`).exec(tapHold)?.[1]),
		`${id} is not the ${name} of the computers`
	);

/** The widgets: each once, with choices that exist, and what they teach is what the keyboard does. */
const widgets = JSON.parse(data('widgets.json'));
const vectors = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('packages', 'features/touch-keyboard/tests/common/unit/widget_vectors.json'),
		'utf8'
	)
);
const SIZES = ['1x1', '2x1', '2x2', '4x1', '4x2', '4x4'];
/** What a widget may read that the phones count, and so what a case can hold. */
const COUNTED = ['days', 'hours', 'keys', 'languages', 'apps'];
const PHONES = ['android', 'ios'];
const widgetIds = widgets.widgets.map(({ id }) => id);
assert.equal(new Set(widgetIds).size, widgetIds.length, 'widgets.json: an id twice');
for (const { id, group, sizes, counts, options, platforms, reads, opens } of widgets.widgets) {
	assert.ok(widgets.groups.includes(group), `widgets.json: ${id} has no group « ${group} »`);
	assert.ok(sizes.length > 0 && sizes.every((size) => SIZES.includes(size)), `${id}: sizes`);
	assert.ok(counts === '' || reads.includes(counts), `${id} counts what it does not read`);
	for (const option of options) assert.ok(widgets.options[option], `${id}: no choice ${option}`);
	for (const phone of PHONES)
		assert.equal(
			platforms.includes(phone),
			!widgets.absent.some((it) => it.id === id && it.platform === phone && it.reason),
			`widgets.json: ${id} on ${phone} needs its place or its reason, not both`
		);
	const states = vectors.cases.filter((it) => it.widget === id).map(({ expect }) => expect.state);
	// What a composed one shows is held by the cases of its parts, below.
	if (opens !== 'composed' && reads.some((it) => COUNTED.includes(it)))
		for (const state of ['ready', 'empty'])
			assert.ok(states.includes(state), `widget_vectors.json: ${id} has no case ${state}`);
}
for (const [option, values] of Object.entries(widgets.options))
	assert.ok(values.includes(widgets.defaults[option]), `widgets.json: the default of ${option}`);
for (const id of widgets.themes) assert.ok(themes.includes(id), `widgets.json: no theme ${id}`);
for (const { id, page } of widgets.tips) assert.ok(pages[page], `the tip ${id}: no page ${page}`);
const said = Object.keys(
	JSON.parse(fs.readFileSync(repoPaths.abs('i18n.package', 'locales/en.json'), 'utf8'))
);
const texts = [
	...widgetIds.flatMap((id) => [`name.${id}`, `about.${id}`]),
	...widgets.groups.map((id) => `group.${id}`),
	...widgets.tips.map(({ id }) => `tip.${id}`),
	...Object.keys(widgets.options).map((id) => `option.${id}`)
];
for (const text of texts)
	assert.ok(said.includes(widgets.texts + text), `i18n: no text ${widgets.texts}${text}`);
/** The widget its user composes: each case has its answer, and every refusal and limit has its case. */
const composed = JSON.parse(data('composed_widget.json'));
const answers = JSON.parse(
	fs.readFileSync(
		repoPaths.abs(
			'packages',
			'features/touch-keyboard/tests/common/unit/composed_widget_vectors.json'
		),
		'utf8'
	)
);
assert.deepEqual(composed.kinds.map(({ id }) => id).sort(), Object.keys(FIELDS).sort());
assert.deepEqual(
	composed.rooms.map(({ size }) => size),
	composed.sizes,
	'composed_widget.json: a size without its rooms'
);
assert.deepEqual(
	widgets.widgets.filter(({ opens }) => opens === 'composed').map(({ sizes }) => sizes),
	[composed.sizes],
	'one widget shows the composed ones, in all their sizes'
);
for (const { id, most } of composed.kinds)
	for (const room of composed.rooms)
		assert.ok(room[id] >= 1 && room[id] <= most, `composed_widget.json: ${id} in ${room.size}`);
for (const { name, description, refused: field } of answers.read)
	assert.equal(refused(description, composed, widgets.options.metric), field, name);
for (const { name, parts, drawn, left, ...where } of answers.shown)
	assert.deepEqual(shown(parts, where, composed), { drawn, left }, name);
const refusals = new Set(answers.read.map((it) => it.refused));
for (const field of ['schema', 'id', 'name', 'title', 'size', 'color', 'transparency', 'parts'])
	assert.ok(refusals.has(field), `composed_widget_vectors.json: nothing is refused for ${field}`);
for (const field of ['kind', 'metric', 'text', 'file', 'action', 'label', 'value'])
	assert.ok(refusals.has(field), `composed_widget_vectors.json: no part is refused for ${field}`);
const abbreviations = new Map(
	['french', 'english'].map((language) => [
		`${language}_magickey`,
		fs.readFileSync(
			repoPaths.abs('hotstrings.catalog', 'languages', language, 'magickey.toml'),
			'utf8'
		)
	])
);
for (const { family, trigger, text } of widgets.hotstrings)
	assert.ok(
		abbreviations
			.get(family)
			?.split('\n')
			.some((line) => line.startsWith(`"${trigger}"`) && line.includes(`"${text}"`)),
		`widgets.json: the catalog does not write « ${text} » for ${trigger}`
	);
/** The colors of a widget read at AAA, on their tile, and through the least opacity on any wallpaper. */
const WHITE = '#ffffff';
const BLACK = '#000000';
const through = (color, wallpaper, percent) =>
	`#${[1, 3, 5]
		.map((at) => {
			const [mine, behind] = [color, wallpaper].map((it) =>
				Number.parseInt(it.slice(at, at + 2), 16)
			);
			return Math.round((mine * percent + behind * (100 - percent)) / 100)
				.toString(16)
				.padStart(2, '0');
		})
		.join('')}`;
for (const { name, transparency, expect } of vectors.tones) {
	const grounds = [WHITE, BLACK]
		.flatMap((it) => [expect.top, expect.back].map((color) => through(color, it, expect.opacity)))
		.concat(expect.tile);
	for (const on of grounds)
		for (const [tone, contrast] of [
			...['ink', 'dim', 'accentText'].map((it) => [it, least.text]),
			...['accent', 'warm'].map((it) => [it, least.sign])
		])
			assert.ok(
				contrastOf(expect[tone], on) >= contrast,
				`widget_vectors.json: ${name} at ${transparency}, ${tone} on ${on}`
			);
}

console.log('[OK] the data of the phone keyboards agrees with itself.');
