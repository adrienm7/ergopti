// packages/features/touch-keyboard/tests/common/unit/config.test.js

/**
 * ==============================================================================
 * MODULE: The Settings File Of The Phones
 * DESCRIPTION:
 * Holds the names config.toml gives the settings of the phones to those of the
 * computers: a path that no computer has, or that takes other values there, would
 * make one side refuse what the other wrote.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const { createRequire } = require('node:module');
const rootRequire = createRequire(path.join(process.cwd(), 'package.json'));
const repoPaths = rootRequire('#paths');
const { parse } = rootRequire('smol-toml');

const SETTINGS = repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/settings');
const read = (name) => JSON.parse(fs.readFileSync(path.join(SETTINGS, name), 'utf8'));
const config = read('config.json');
const english = read('en.json');
const [french, words] = ['fr', 'en'].map((locale) =>
	JSON.parse(fs.readFileSync(repoPaths.abs('i18n.package', `locales/${locale}.json`), 'utf8'))
);
const lists = read('choices.json');
const { pages, stored } = read('pages.json');
const rows = new Map(
	[...Object.values(pages).flatMap((page) => page.flatMap((section) => section.rows)), ...stored]
		.filter(({ id }) => id)
		.map((row) => [row.id, row])
);
const { features } = parse(
	fs.readFileSync(repoPaths.abs('ergoptia.shared', 'settings/data/features/manifest.toml'), 'utf8')
);
const schema = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'settings/data/value_schema/value_schema.json'),
		'utf8'
	)
).settings;

/** What a computer says of a path: its row in the manifest, or its rule among the values. */
function onComputers(dotted) {
	const names = dotted.split('.');
	const id = names.pop();
	// A list of rows that has a list of its own keeps it in one of its rows.
	const below = (at, name) =>
		Array.isArray(at) ? at.map((one) => one[name]).find(Boolean) : at?.[name];
	const table = names.reduce(below, features);
	return {
		row: Array.isArray(table) ? table.find((feature) => feature.id === id) : undefined,
		rule: schema[dotted]
	};
}

test('every shared path is a setting of the computers, with values both sides take', () => {
	assert.ok(config.desktop.length > 20);
	for (const { id, path: dotted } of config.desktop) {
		if (id.startsWith('family_')) continue;
		const row = rows.get(id);
		const { row: feature, rule } = onComputers(dotted);
		assert.ok(row, `${id} is no setting of the phones`);
		assert.ok(feature || rule, `${dotted} is no setting of the computers`);
		if (!feature) {
			assert.equal(rule.type, 'integer', dotted);
			assert.ok(row.min >= rule.min && row.max <= rule.max, `${dotted} takes less than ${id}`);
			continue;
		}
		const kind = typeof (feature.default ?? Object.values(feature.default_per_platform)[0]);
		assert.equal(typeof row.default, kind, dotted);
		if (kind !== 'string') continue;
		const [, list] = row.choices.split('.');
		const values = feature.enum_values.map((value) => value.value ?? value);
		assert.deepEqual(lists[list].map((choice) => choice.id).sort(), [...values].sort(), dotted);
	}
});

test('a shared setting starts the same on a phone and on a computer, or says why not', () => {
	const shared = new Set(config.desktop.map(({ id }) => id));
	for (const id of Object.keys(config.differs)) assert.ok(shared.has(id), `${id} is not shared`);
	for (const { id, path: dotted } of config.desktop) {
		const differs = config.differs[id];
		const { row: feature } = onComputers(dotted);
		if (!feature || id.startsWith('family_')) continue;
		const usual = [feature.default ?? Object.values(feature.default_per_platform)[0]];
		if (differs === undefined) {
			assert.deepEqual([rows.get(id).default], usual, `${id} and ${dotted} start apart: say why`);
			continue;
		}
		assert.ok(differs.length > 20, `${id} says why`);
		assert.notDeepEqual([rows.get(id).default], usual, `${id} no longer differs from ${dotted}`);
	}
});

test('a shared setting has the same words on a phone and on a computer, or says why not', () => {
	const shared = new Set(config.desktop.map(({ id }) => id));
	for (const id of Object.keys(config.named)) assert.ok(shared.has(id), `${id} is not shared`);
	for (const { id, path: dotted } of config.desktop) {
		const { row: feature } = onComputers(dotted);
		const row = rows.get(id);
		// A switch of a whole family has no words of its own in the menus of the computers.
		if (!feature || !row || !(feature.description_key in french)) continue;
		const phone = [row.label, english.rows[id].label];
		const computer = [french, words].map((locale) => locale[feature.description_key]);
		if (config.named[id] === undefined) {
			assert.deepEqual(phone, computer, `${id} and ${dotted} are named apart: say why`);
			continue;
		}
		assert.ok(config.named[id].length > 20, `${id} says why`);
		assert.notDeepEqual(phone, computer, `${id} is no longer named apart from ${dotted}`);
	}
});

test('no two names lead to one place', () => {
	const places = [
		...config.desktop.map((one) => one.path),
		...config.groups.map((one) => one.table)
	];
	assert.equal(new Set(places).size, places.length);
	const begins = [...config.apartBegins, ...config.groups.map((one) => one.begins)];
	for (const one of begins)
		for (const other of begins)
			assert.ok(one === other || !one.startsWith(other), `${one} begins with ${other}`);
});

test('names written in small letters stay apart', () => {
	const small = (id) => id.replace(/([^_])([A-Z])/g, '$1_$2').toLowerCase();
	const own = [...rows.keys()].filter((id) => !config.desktop.some((one) => one.id === id));
	assert.equal(new Set(own.map(small)).size, own.length);
});
