// tools/test/test-word-settings-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Word Settings of the Computers and the Phones
 * DESCRIPTION:
 * The rows that rule the corrections and the word suggestions are the phone's
 * (settings pages of the touch keyboard), under the same meanings: a setting
 * moved from one device to another must do the same thing. The computers declare
 * theirs in the features manifest (`hotstrings.dictionary`).
 *
 * WHAT THIS PINS:
 *   1. Each phone row that a computer has too exists there, with the same
 *      default and, for a choice, the same answers in the same order.
 *   2. The one default that differs on purpose, `correct`: off on the computers
 *      (maintainer request of 2026-12-06), corrected on the phone.
 *   3. The two readings of these settings, choices.lua (macOS, Linux) and
 *      choices.ahk (Windows), name the same ends of a word: no suite runs both.
 *
 * USAGE: npm run test:word-settings-single-source
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const toml = require('smol-toml');

const repoPaths = require('../lib/repo-paths.cjs');
const { FEATURES_MANIFEST_REL, shared } = require('../lib/paths.cjs');

const SETTINGS = repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/settings');
const DICTIONARY = path.join(repoPaths.abs('dictionary.package'), 'src');
const MANIFEST = shared(FEATURES_MANIFEST_REL);

/** The phone row each computer setting takes its meaning from. */
const PHONE_ROW = {
	correct: 'correct',
	correct_send: 'correctSend',
	grammar: 'grammar',
	learn_times: 'learnTimes',
	learn_next: 'learnNext',
	words_bold: 'wordsBold',
	words_mild: 'wordsMild'
};
/** The defaults the computers choose for themselves, and why the comment of the manifest says so. */
const OWN_DEFAULT = { correct: 'off' };

const json = (name) => JSON.parse(fs.readFileSync(path.join(SETTINGS, name), 'utf8'));

/** Every row of the phone's settings pages, by id. */
function phoneRows() {
	const rows = new Map();
	for (const sections of Object.values(json('pages.json').pages))
		for (const section of sections)
			for (const row of section.rows ?? []) if (row.id) rows.set(row.id, row);
	return rows;
}

/** The characters a source file lists between two marks, as text. */
function listed(file, pattern) {
	const found = pattern.exec(fs.readFileSync(path.join(DICTIONARY, file), 'utf8'));
	assert.ok(found, `${file} no longer declares ${pattern}`);
	return found[1];
}

const rows = phoneRows();
const choices = json('choices.json');
// A group of its own after the settings of the hotstrings is, in TOML, a table of the last of them.
const entries = new Map(
	toml
		.parse(fs.readFileSync(MANIFEST, 'utf8'))
		.features.hotstrings.flatMap((entry) => entry.dictionary ?? [])
		.map((entry) => [entry.id, entry])
);

for (const [id, phoneId] of Object.entries(PHONE_ROW)) {
	const row = rows.get(phoneId);
	const entry = entries.get(id);
	assert.ok(row, `the phone has no row ${phoneId}`);
	assert.ok(entry, `the computers have no setting hotstrings.dictionary.${id}`);
	const expected = id in OWN_DEFAULT ? OWN_DEFAULT[id] : row.default;
	assert.deepEqual(entry.default, expected, `hotstrings.dictionary.${id}: default`);
	assert.deepEqual(entry.recommended, expected, `hotstrings.dictionary.${id}: recommended value`);
	if (row.type !== 'choice') continue;
	assert.deepEqual(
		entry.enum_values ?? entry.preset_values,
		choices[row.choices.replace(/^choices\./, '')].map((choice) => choice.id),
		`hotstrings.dictionary.${id}: answers`
	);
}
for (const [id, value] of Object.entries(OWN_DEFAULT))
	assert.notDeepEqual(
		rows.get(PHONE_ROW[id]).default,
		value,
		`the phone now ships ${id} as the computers do: drop its exception`
	);

// Each Lua escape and each AutoHotkey escape names one character; the lists hold nothing else.
const ESCAPES = { '\\n': '\n', '\\r': '\r', '\\t': '\t', '`n': '\n', '`r': '\r', '`t': '\t' };
const unescaped = (text) => text.replace(/[\\`][nrt]/g, (escape) => ESCAPES[escape]);
const luaKeys = (name) =>
	[
		...listed('common/engine/choices.lua', new RegExp(`${name} = \\{([^}]*)\\}`)).matchAll(
			/\["([^"]+)"\]/g
		)
	]
		.map((found) => unescaped(found[1]))
		.sort();
// AutoHotkey writes a text as strings and character codes joined by dots.
const ahkKeys = (name) =>
	[
		...listed('windows/engine/choices.ahk', new RegExp(`^global ${name} := (.+)$`, 'm')).matchAll(
			/"([^"]*)"|Chr\((0x[0-9A-Fa-f]+)\)/g
		)
	]
		.flatMap(([, text, code]) => [...(code ? String.fromCodePoint(Number(code)) : unescaped(text))])
		.sort();
assert.deepEqual(
	ahkKeys('DICTIONARY_WORD_JOINERS'),
	luaKeys('JOINING'),
	'the signs that join a word to the next'
);
assert.deepEqual(
	ahkKeys('DICTIONARY_SENDING_KEYS'),
	luaKeys('SENDING'),
	'the ends of a word that leave the line'
);

console.log(
	`word settings: ${Object.keys(PHONE_ROW).length} settings mean the same on the computers and the phones.`
);
