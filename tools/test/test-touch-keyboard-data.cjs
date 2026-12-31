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
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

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

/** The computers read what each limit of the history is until the user chooses in its rules, the phones in the settings. */
const MINUTE_MS = 60000;
const MEGABYTE = 1 << 20;
const { pictures } = clipboard;
for (const [id, limit] of Object.entries({
	clipDays: clipboard.usualDays,
	clipLongest: clipboard.longest,
	clipMost: clipboard.most,
	clipWeight: clipboard.heaviest,
	clipCodes: clipboard.codeMs / MINUTE_MS,
	clipSensitive: clipboard.sensitiveMs / MINUTE_MS,
	clipPicturesDays: pictures.usualDays,
	clipPicturesMost: pictures.usualCount,
	clipPicturesEach: pictures.heaviest / MEGABYTE,
	clipPicturesTotal: pictures.heaviestTogether / MEGABYTE
}))
	assert.equal(
		rows.find((row) => row.id === id)?.default,
		limit,
		`« ${id} » differs from the rules`
	);
const settings = new Map(rows.filter(({ id }) => id).map((row) => [row.id, row]));
assert.equal(settings.size, rows.filter(({ id }) => id).length, 'a setting is described twice');
const feedback = JSON.parse(data('feedback.json'));
const { soundChoices } = require(repoPaths.abs('ergoptia.android', 'tools', 'make-data.cjs'));
const lists = {
	feedback: { sounds: soundChoices() },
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

/** The vibrations, the sounds and the events: each name once, each reference to one that exists, within its limits. */
{
	const { events, groups, bases, roles, patterns, families, voices, styles, tries, limits } =
		feedback;
	for (const [what, list] of Object.entries({
		events,
		groups,
		bases,
		roles,
		patterns,
		families,
		voices,
		styles
	}))
		assert.equal(
			new Set(list.map(({ id }) => id)).size,
			list.length,
			`feedback: ${what} has a twin`
		);
	const named = (list, id) => list.some((it) => it.id === id);
	for (const { id, group, base, first, role } of events) {
		assert.ok(named(groups, group), `feedback: ${id} is in no group`);
		assert.ok(base === '' || named(bases, base), `feedback: ${id} has no base`);
		assert.ok(
			first === '' || (base === '' && named(patterns, first)),
			`feedback: ${id} has no first vibration`
		);
		assert.ok(named(roles, role), `feedback: ${id} has no role`);
	}
	/** A key told before what it does would hide it: what ranks first is what matters most. */
	const firstKey = events.findIndex(({ key }) => key);
	assert.ok(
		firstKey > 0 && events.slice(firstKey).every(({ key }) => key),
		'feedback: the keys come last'
	);
	for (const { event } of tries) assert.ok(named(events, event), `feedback: tries ${event}`);
	for (const { id, strokes } of patterns) {
		assert.ok(strokes.length > 0 && strokes.length <= limits.strokes, id);
		let total = 0;
		for (const [length, pause, force] of strokes) {
			assert.ok(length >= limits.leastLength && length <= limits.mostLength, id);
			assert.ok(pause >= 0 && pause <= limits.mostPause, id);
			assert.ok(force >= limits.leastForce && force <= limits.mostForce, id);
			total += length + pause;
		}
		assert.ok(total <= limits.mostTotal, `feedback: ${id} lasts ${total} ms`);
		assert.equal(strokes.at(-1)[1], 0, `feedback: ${id} ends with a pause`);
	}
	assert.ok(patterns.length >= 20 && voices.length >= 60);
	/** Two sounds that are written alike would be one sound under two names. */
	const written = voices.map(({ id: _id, name: _name, family: _family, ...recipe }) =>
		JSON.stringify(recipe)
	);
	assert.equal(new Set(written).size, voices.length, 'feedback: two voices sound the same');
	for (const { id, family, parts, roles: own, adds, scale, follows } of voices) {
		assert.ok(named(families, family), `feedback: ${id} is in no family`);
		assert.ok(parts.length > 0, `feedback: ${id} has no part`);
		for (const role of Object.keys({ ...own, ...adds }))
			assert.ok(named(roles, role), `feedback: ${id} has no role ${role}`);
		assert.ok(follows === undefined || (follows === 'word' && scale), `feedback: ${id} follows`);
	}
	for (const { id } of families)
		assert.ok(
			voices.some(({ family }) => family === id),
			`feedback: no voice in ${id}`
		);
	/** What a choice may name besides a pattern or a voice. */
	const PLAIN = ['group', 'usual', 'none', 'main'];
	const CHOSEN = ['all', ...groups.map(({ id }) => `group_${id}`), ...events.map(({ id }) => id)];
	for (const { id, set } of styles)
		for (const line of set) {
			const [name, value] = [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)];
			assert.ok(feedback.settings.includes(name), `feedback: ${id} sets ${name}`);
			if (!name.endsWith('_events')) continue;
			const list = name.startsWith('vibrate') ? patterns : voices;
			for (const [event, choice] of Object.entries(JSON.parse(value))) {
				assert.ok(CHOSEN.includes(event), `feedback: ${id} names no event ${event}`);
				assert.ok(PLAIN.includes(choice) || named(list, choice), `feedback: ${id} names ${choice}`);
			}
		}
	for (const name of feedback.settings)
		assert.ok(
			settings.has(name) || stored.some(({ id }) => id === name),
			`feedback: no setting ${name}`
		);
	/** Every text of this page has its English. */
	const english = JSON.parse(data('settings', 'en.json')).texts;
	for (const text of [
		...Object.values(JSON.parse(data('texts.json')).feedback),
		...[...events, ...groups, ...patterns, ...families, ...voices, ...styles, ...tries].map(
			({ name }) => name
		),
		...styles.map(({ help }) => help)
	])
		assert.ok(english[text], `en.json: no English for « ${text} »`);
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

console.log('[OK] the data of the phone keyboards agrees with itself.');
