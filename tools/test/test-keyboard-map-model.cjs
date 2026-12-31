// tools/test/test-keyboard-map-model.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Model Test
 * DESCRIPTION:
 * « My keyboard » shows what every key does. This test replays the shared
 * corpus through its model (common/ui/keyboard_map/model.js): each row becomes
 * an entry, in the driver's order, with the physical key of every key id the
 * drivers use, and the entries that hide one another are found, no other. A
 * snapshot that cannot be read whole is refused, naming the row.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const TOML = require('smol-toml');
const { appPath } = require('../lib/paths.cjs');

const read = (...parts) => fs.readFileSync(appPath('common', ...parts), 'utf8');
const model = vm.runInNewContext(
	`${read('ui', 'keyboard_map', 'model.js')};KeyboardMapModel`,
	{},
	{ filename: appPath('common', 'ui', 'keyboard_map', 'model.js') }
);
const plain = (value) => JSON.parse(JSON.stringify(value));

// Every key a tap-hold can sit on, on any driver, is a physical key.
const keys = JSON.parse(read('layouts', 'data', 'keycodes', 'physical_keys.json')).keys;
const catalog = TOML.parse(read('tap_hold', 'data', 'defaults.toml')).tap_hold.catalog.keys;
const ids = new Set(catalog.flatMap(({ ahk, hs, linux }) => [ahk, hs, linux].filter(Boolean)));
assert.ok(ids.size > 20, `${ids.size} key ids read`);
// Keys with no position on the drawn keyboards the registry describes.
const UNDRAWN = new Set(['Fn', 'Copilot']);
for (const id of ids) {
	const code = model.codeOf(id);
	assert.ok(keys[code] || UNDRAWN.has(code), `${id} reads as ${code}, no physical key`);
}

const corpus = JSON.parse(read('tests', 'corpus', 'keyboard_map', 'snapshots.json'));
assert.ok(corpus.cases.length >= 5);
for (const { id, os, rows, conflicts } of corpus.cases) {
	const map = plain(model.read({ schema: model.SCHEMA, os, labels: corpus.labels, rows }));
	assert.equal(map.entries.length, rows.length, `${id}: every row is an entry`);
	assert.equal(new Set(map.entries.map((entry) => entry.id)).size, rows.length, `${id}: ids`);
	map.entries.forEach((entry, index) => {
		assert.equal(entry.on, rows[index].on, `${id}: row ${index + 1}`);
		assert.equal(entry.label, rows[index].action ? corpus.labels[rows[index].action] : null);
	});
	const place = (entryId) => map.entries.findIndex((entry) => entry.id === entryId) + 1;
	assert.deepEqual(
		map.conflicts.map((found) => ({
			...found,
			winner: place(found.winner),
			hidden: found.hidden.map(place)
		})),
		conflicts,
		id
	);
}

const refused = (rows, message) =>
	assert.throws(
		() => model.read({ schema: model.SCHEMA, os: 'linux', labels: { copy: 'Copy' }, rows }),
		message
	);
const row = { family: 'tap_hold', keys: ['caps_lock'], action: 'copy', on: true };
refused([row, { ...row, action: 'paste' }], /rows\[1\] runs « paste », which has no label/);
refused([{ ...row, keys: [] }], /rows\[0\]\.keys names no key/);
refused([{ ...row, where: 'Swipe' }], /rows\[0\]\.keys names no key/);
refused([{ ...row, keys: undefined, where: 'Swipe' }], /rows\[0\]\.where names its gesture/);
refused([{ ...row, keys: undefined, steps: [] }], /rows\[0\]\.steps must list/);
refused([{ ...row, scope: 'some' }], /rows\[0\]\.scope « some » is unknown/);
refused([{ ...row, keys: ['caps lock'] }], /rows\[0\]\.keys « caps lock »/);
refused([{ ...row, family: 'remap' }], /rows\[0\]\.family « remap » is unknown/);
refused([{ ...row, opens: 'nav' }], /rows\[0\] needs an action, or a layer to open/);
refused([{ ...row, taps: 0 }], /rows\[0\]\.taps/);
refused([{ ...row, on: undefined }], /rows\[0\]\.on/);
refused([{ ...row, family: 'layer' }], /rows\[0\]\.layer/);
assert.throws(() => model.read({ schema: 2, os: 'linux', rows: [] }), /schema/);
assert.throws(() => model.read({ schema: 1, os: 'beos', rows: [] }), /os/);

console.log(`keyboard map model: ok (${corpus.cases.length} cases, ${ids.size} key ids)`);
